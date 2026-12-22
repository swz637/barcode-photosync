#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Mac 端照片接收脚本（仅接收、校验、保存，无图形界面）

用法：
    python3 mac_receiver.py

只为 iOS 端提供两个接口：
    POST /upload   接收照片（multipart/form-data，字段见文档）
    GET  /ping     健康检查

仅使用 Python 标准库，无需 pip 安装任何依赖。
"""

import hashlib
import json
import os
import socket
import sys
import threading
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

# ==================== 可修改配置 ====================

# 默认照片保存目录（不存在会自动创建）。
# 菜单栏控制器选择的目录保存在 CONFIG_PATH 的 saveDir 字段中，优先于这里。
DEFAULT_SAVE_DIR = os.path.expanduser("~/Pictures/iPhoneSync")
CONFIG_PATH = os.environ.get("PHOTOSYNC_CONFIG_PATH") or os.path.expanduser(
    "~/Library/Application Support/BarcodePhotoSync/config.json"
)

# 监听所有本地网络接口，iOS 端通过 Mac 当前 Wi-Fi IP 连接。
# 不要把这里写死成某个临时 IP：DHCP 地址变化后会导致服务无法启动。
HOST = "0.0.0.0"
PORT = 8765

# 是否按日期建子目录（True: 2026-12-16/xxx.jpg；False: 直接平铺在当前保存目录下）
USE_DATE_SUBFOLDER = False

# ===================================================

GROUP_INDEX_FILENAME = ".group-folders.json"
_group_index_lock = threading.Lock()


def log(message):
    print(f"[{datetime.now().strftime('%H:%M:%S')}] {message}", flush=True)


def ensure_dir(path):
    os.makedirs(path, exist_ok=True)


def load_save_dir():
    """从用户配置读取保存目录；每次上传都读取，修改后无需重启服务。"""
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as config_file:
            config = json.load(config_file)
    except FileNotFoundError:
        return DEFAULT_SAVE_DIR
    except (OSError, ValueError) as error:
        log(f"读取照片保存目录配置失败，使用默认目录：{error}")
        return DEFAULT_SAVE_DIR

    if not isinstance(config, dict):
        log("照片保存目录配置格式错误，使用默认目录")
        return DEFAULT_SAVE_DIR

    configured = config.get("saveDir")
    if not isinstance(configured, str) or not configured.strip():
        return DEFAULT_SAVE_DIR
    return os.path.abspath(os.path.expanduser(configured.strip()))


def local_ip_list():
    ips = []
    try:
        for info in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = info[4][0]
            if ip not in ips and not ip.startswith("127."):
                ips.append(ip)
    except Exception:
        pass
    if not ips:
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.connect(("8.8.8.8", 80))
                ips.append(s.getsockname()[0])
        except Exception:
            pass
    return ips


def parse_multipart(content_type, body):
    """极简 multipart/form-data 解析，返回 {name: (filename, data)}"""
    if not content_type or "boundary=" not in content_type:
        return {}

    boundary = content_type.split("boundary=", 1)[1].strip()
    boundary = boundary.strip('"')
    delimiter = b"--" + boundary.encode("utf-8")

    fields = {}
    for part in body.split(delimiter):
        if part.startswith(b"\r\n"):
            part = part[2:]
        if not part or part == b"--" or part == b"--\r\n":
            continue
        if b"\r\n\r\n" not in part:
            continue

        head, data = part.split(b"\r\n\r\n", 1)
        if data.endswith(b"\r\n"):
            data = data[:-2]

        name = None
        filename = None
        for line in head.decode("utf-8", "replace").split("\r\n"):
            if line.lower().startswith("content-disposition"):
                for segment in line.split(";"):
                    segment = segment.strip()
                    if segment.startswith("name="):
                        name = segment[5:].strip('"')
                    elif segment.startswith("filename="):
                        filename = segment[9:].strip('"')

        if name:
            fields[name] = (filename, data)

    return fields


def safe_filename(name, fallback):
    name = (name or "").strip() or fallback
    name = os.path.basename(name)
    for char in ('/', '\\', '\x00'):
        name = name.replace(char, "_")
    return name


def safe_folder_name(name):
    """分组名只允许作为保存目录下的一层普通目录名。"""
    name = (name or "").strip()
    if not name:
        return ""
    for char in ("/", "\\", "\x00"):
        name = name.replace(char, "_")
    if name in (".", ".."):
        return ""
    return name[:120]


def _group_index_path(save_dir):
    return os.path.join(save_dir, GROUP_INDEX_FILENAME)


def _load_group_index(save_dir):
    """读取 组标识 → 短目录名 的持久化映射。"""
    try:
        with open(_group_index_path(save_dir), "r", encoding="utf-8") as fp:
            data = json.load(fp)
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    return {str(key): str(value) for key, value in data.items()
            if isinstance(key, str) and isinstance(value, str)}


def _save_group_index(save_dir, index):
    path = _group_index_path(save_dir)
    temporary = path + ".tmp"
    try:
        with open(temporary, "w", encoding="utf-8") as fp:
            json.dump(index, fp, ensure_ascii=False, indent=2, sort_keys=True)
        os.replace(temporary, path)
    except OSError as error:
        log(f"分组索引保存失败：{error}")


def resolve_group_folder(group_key, save_dir):
    """让 Mac 端给一组分配短目录：YYYYMMDD_NN，同组后续上传复用同一目录。"""
    group_key = (group_key or "").strip()
    if not group_key:
        return ""

    with _group_index_lock:
        index = _load_group_index(save_dir)

        existing = index.get(group_key, "")
        if existing and safe_folder_name(existing) == existing:
            return existing

        # 兼容旧版直接使用 groupFolder 当目录名的分组，避免拆散已有组。
        legacy = safe_folder_name(group_key)
        if legacy and os.path.isdir(os.path.join(save_dir, legacy)):
            index[group_key] = legacy
            _save_group_index(save_dir, index)
            return legacy

        used = set(index.values())
        try:
            used.update(name for name in os.listdir(save_dir)
                        if os.path.isdir(os.path.join(save_dir, name)))
        except OSError:
            pass

        day = datetime.now().strftime("%Y%m%d")
        sequence = 1
        while True:
            name = f"{day}_{sequence:02d}"
            if name not in used:
                break
            sequence += 1

        index[group_key] = name
        _save_group_index(save_dir, index)
        return name


def unique_path(directory, filename):
    """同名文件追加时间戳后缀，不覆盖已有文件"""
    target = os.path.join(directory, filename)
    if not os.path.exists(target):
        return target

    base, ext = os.path.splitext(filename)
    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    candidate = os.path.join(directory, f"{base}_{stamp}{ext}")
    index = 1
    while os.path.exists(candidate):
        candidate = os.path.join(directory, f"{base}_{stamp}_{index}{ext}")
        index += 1
    return candidate


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "PhotoSyncReceiver/1.0"

    # ---------- 通用响应 ----------

    def _send_json(self, status, payload):
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        # 关闭默认的访问日志，使用自定义日志
        pass

    # ---------- GET /ping ----------

    def do_GET(self):
        if self.path.rstrip("/") in ("/ping", "/ping/"):
            self._send_json(200, {"code": 0, "msg": "pong"})
        else:
            self._send_json(404, {"code": 1, "msg": "not found"})

    # ---------- POST /upload ----------

    def do_POST(self):
        if self.path.rstrip("/") not in ("/upload", "/upload/"):
            self._send_json(404, {"code": 1, "msg": "not found"})
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = 0
        if length <= 0:
            self._send_json(400, {"code": 1, "msg": "empty body"})
            return

        started = datetime.now()
        body = self.rfile.read(length)
        content_type = self.headers.get("Content-Type", "")
        fields = parse_multipart(content_type, body)

        if "file" not in fields:
            self._send_json(400, {"code": 1, "msg": "missing file field"})
            return

        original_name, data = fields["file"]
        device = fields.get("deviceName", ("", b""))[1].decode("utf-8", "replace") or "unknown"
        source = fields.get("source", ("", b""))[1].decode("utf-8", "replace") or "unknown"
        reported_sha = fields.get("sha256", ("", b""))[1].decode("utf-8", "replace").strip().lower()
        declared_name = fields.get("fileName", ("", b""))[1].decode("utf-8", "replace")
        group_key = fields.get("groupFolder", ("", b""))[1].decode("utf-8", "replace")

        actual_sha = hashlib.sha256(data).hexdigest()
        if reported_sha and reported_sha != actual_sha:
            log(f"校验失败 | 设备={device} | 来源={source} | {declared_name or original_name} | 期望={reported_sha[:12]}… 实际={actual_sha[:12]}…")
            self._send_json(400, {"code": 1, "msg": "checksum mismatch"})
            return

        save_dir = load_save_dir()
        group_folder = ""
        target_dir = save_dir
        try:
            if group_key.strip():
                group_folder = resolve_group_folder(group_key, save_dir)
            target_dir = save_dir
            if USE_DATE_SUBFOLDER:
                target_dir = os.path.join(save_dir, datetime.now().strftime("%Y-%m-%d"))
            if group_folder:
                target_dir = os.path.join(target_dir, group_folder)
            ensure_dir(target_dir)

            filename = safe_filename(declared_name or original_name, f"IMG_{datetime.now().strftime('%Y%m%d_%H%M%S')}.jpg")
            saved_path = unique_path(target_dir, filename)
            with open(saved_path, "wb") as fp:
                fp.write(data)
        except OSError as error:
            log(f"写入失败 | 目录={target_dir} | {error}")
            self._send_json(500, {"code": 1, "msg": f"write failed: {error}"})
            return

        elapsed = (datetime.now() - started).total_seconds()
        size_kb = len(data) / 1024
        group_log = f" | 组={group_folder}" if group_folder else ""
        log(f"已保存 | 设备={device} | 来源={source}{group_log} | {os.path.basename(saved_path)} | "
            f"{size_kb:.0f} KB | 校验通过 | 耗时 {elapsed:.2f}s | {saved_path}")

        self._send_json(200, {"code": 0, "msg": "ok", "savedPath": saved_path})


def main():
    save_dir = load_save_dir()
    try:
        ensure_dir(save_dir)
    except OSError as error:
        print(f"启动失败：无法创建照片保存目录 {save_dir}：{error}", file=sys.stderr)
        sys.exit(1)
    server = ThreadingHTTPServer((HOST, PORT), Handler)

    print("=" * 64)
    print("照片接收服务已启动")
    print(f"保存目录：{save_dir}")
    print(f"监听端口：{PORT}")
    print(f"分组规则：同组自动进入 {datetime.now().strftime('%Y%m%d')}_NN 目录（如 {datetime.now().strftime('%Y%m%d')}_01）")
    for ip in local_ip_list():
        print(f"iPhone 端填写：{ip}    端口：{PORT}")
    print("放入同一 Wi-Fi 后，在 iOS App「设置」里填写上面的 IP 与端口")
    print("按 Ctrl+C 停止服务")
    print("=" * 64, flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n已停止")
    finally:
        server.server_close()


if __name__ == "__main__":
    try:
        main()
    except OSError as error:
        print(f"启动失败：{error}", file=sys.stderr)
        print("端口可能已被占用，修改脚本顶部的 PORT 后重试", file=sys.stderr)
        sys.exit(1)
