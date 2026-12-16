# Mac 端接收脚本

只做三件事：接收照片 → 校验 SHA256 → 保存到指定文件夹。没有图形界面、没有 Bonjour 广播、不需要开机自启。

## 运行

```bash
python3 mac_receiver.py
```

启动后控制台会打印：

```
================================================================
照片接收服务已启动
保存目录：/Users/你/Pictures/iPhoneSync
监听端口：8765
iPhone 端填写：192.168.1.10    端口：8765
================================================================
```

把打印出来的 IP 和端口填进 iOS App 的「设置 → Mac 服务器」，点「测试连接」应显示连接成功。

只依赖 Python 3 标准库，无需 pip 安装。按 `Ctrl+C` 停止。

## 可改配置（脚本顶部）

```python
SAVE_DIR = os.path.expanduser("~/Pictures/iPhoneSync")  # 照片保存目录，可改成任意路径
HOST = "0.0.0.0"                                        # 监听地址
PORT = 8765                                             # 端口，需与 iOS 端一致
USE_DATE_SUBFOLDER = False                              # True 则按日期建子目录
```

## 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/ping` | 健康检查，返回 `{"code":0,"msg":"pong"}` |
| `POST` | `/upload` | 接收照片，`multipart/form-data` |

上传字段：`file`、`fileName`、`deviceName`、`captureTime`、`sha256`、`source`。

成功返回：

```json
{"code": 0, "msg": "ok", "savedPath": "/Users/你/Pictures/iPhoneSync/IMG_xxx.jpg"}
```

校验失败返回 HTTP 400：

```json
{"code": 1, "msg": "checksum mismatch"}
```

## 行为规则

- SHA256 不一致直接拒绝，**不落盘**
- 保存目录不存在会自动创建
- 同名文件自动追加时间戳后缀（如 `IMG_xxx_20261216_231500.jpg`），**不覆盖**已有文件
- 控制台逐条打印：来源设备、来源（app / shortcut）、文件名、大小、校验结果、耗时、保存路径

## 自测

```bash
# 健康检查
curl http://127.0.0.1:8765/ping

# 上传一张图（自动算 sha256）
SHA=$(shasum -a 256 photo.jpg | cut -d' ' -f1)
curl -X POST http://127.0.0.1:8765/upload \
  -F "file=@photo.jpg" \
  -F "fileName=photo.jpg" \
  -F "deviceName=iPhone" \
  -F "captureTime=2026-12-16T15:15:00Z" \
  -F "sha256=$SHA" \
  -F "source=app"
```

## 常见问题

**iPhone 连不上**

1. 确认 iPhone 与 Mac 在同一个 Wi-Fi（很多路由器开了「AP 隔离」，会导致互不可见）
2. 确认脚本还在运行，终端没有被关掉
3. 确认 iOS 端 IP 填的是脚本打印出来的那个地址
4. macOS 首次运行可能弹「是否允许接受传入连接」，选允许；也可到「系统设置 → 网络 → 防火墙」确认 python 被放行

**端口被占用**

```
启动失败：[Errno 48] Address already in use
```

改脚本顶部 `PORT`，同时把 iOS 设置里的端口改成一样。

**iOS 端一直失败但脚本没日志**

多半是 iPhone 的「本地网络」权限被拒了：设置 → 隐私与安全性 → 本地网络 → 找到本 App 打开。
