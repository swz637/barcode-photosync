# Mac 端接收脚本

核心脚本只做三件事：接收照片 → 校验 SHA256 → 按组保存到指定文件夹。可直接在终端运行，也可由「条码照片同步」菜单栏控制器管理（启动、停止、一键重启）。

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

## 菜单栏控制器与一键重启

菜单栏「条码照片同步」支持「一键重启接收服务」：它会将 launchd 中的接收服务完整停止，再从磁盘重新加载脚本并启动，因此修改脚本后重启即可生效。控制器还提供启动、停止、查看日志、更改照片文件夹等操作。

控制器源码在 [`controller/`](controller/)，其中 `main.swift` 是 AppKit 菜单栏应用，`build.sh` 负责编译和签名，`launchd/` 提供 LaunchAgent 配置模板。

也可以命令行触发同一动作：

```bash
"/Applications/条码照片同步.app/Contents/MacOS/BarcodePhotoSyncControl" --restart
```

## 照片保存目录

默认保存到 `~/Pictures/iPhoneSync`。在菜单栏控制器点「更改照片文件夹…」可选择任意文件夹；设置会立即生效，无需重启服务，已保存的照片不会被移动。

自定义目录保存在 `~/Library/Application Support/BarcodePhotoSync/config.json`：

```json
{"saveDir": "/Volumes/Photos/iPhoneSync"}
```

修改脚本顶部的默认目录、监听地址、端口或日期子目录：

```python
DEFAULT_SAVE_DIR = os.path.expanduser("~/Pictures/iPhoneSync")  # 默认照片目录
HOST = "0.0.0.0"                                        # 监听地址
PORT = 8765                                             # 端口，需与 iOS 端一致
USE_DATE_SUBFOLDER = False                              # True 则按日期建子目录
```

## 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| `GET` | `/ping` | 健康检查，返回 `{"code":0,"msg":"pong"}` |
| `POST` | `/upload` | 接收照片，`multipart/form-data` |

上传字段：`file`、`fileName`、`deviceName`、`captureTime`、`sha256`、`source`，以及可选的 `groupFolder`。

`groupFolder` 是 iOS 的拍照分组键（例如 `Group_001_20261222_172753`），Mac 端会自动为它分配短文件夹名，格式为 **`YYYYMMDD_NN`**（当天日期 + 当天序号）。例如今天第一个组：

```text
照片保存目录/
├── .group-folders.json          # 分组键 → 短目录名，后续上传复用
└── 20261222_01/
    ├── IMG_xxx.jpg
    └── IMG_yyy.jpg
```

同组的多张照片会进入同一个组文件夹；同一天下一组依次为 `20261222_02`、`20261222_03`。分组键与短目录名的映射保存在照片保存目录的 `.group-folders.json`，Mac 重启后仍会复用原目录。`groupFolder` 只作为分组键，不会直接作为路径使用，不能跳出保存目录。

不带 `groupFolder` 的旧客户端和快捷指令仍按原方式平铺保存。已有旧版 `<groupFolder>/` 分组的，继续复用旧目录，不拆散已有照片。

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
- `groupFolder` 只作为分组键，Mac 分配短目录名，不使用客户端传值拼路径
- 同名文件自动追加时间戳后缀（如 `IMG_xxx_20261216_231500.jpg`），**不覆盖**已有文件
- 控制台逐条打印：来源设备、来源（app / shortcut）、组名、文件名、大小、校验结果、耗时、保存路径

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
  -F "source=app" \
  -F "groupFolder=Group_001_20261222_172753"
```

响应里的 `savedPath` 会返回实际短目录路径，例如 `/Users/你/Pictures/iPhoneSync/20261222_01/photo.jpg`。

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
