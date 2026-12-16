# iOS 端工程

Swift + UIKit，iOS 16.0+，无第三方依赖，全部使用系统原生框架。

## 环境要求

- Xcode 15 及以上
- 一台真机 iPhone（模拟器没有摄像头，扫码与拍照无法验证）
- macOS

## 方式 A：用 XcodeGen 生成工程（推荐）

```bash
brew install xcodegen
cd ios
xcodegen generate
open BarcodePhotoSync.xcodeproj
```

生成后在 Xcode 里做两件事：

1. 选中 target → **Signing & Capabilities** → 勾选 *Automatically manage signing*，选择你的 Team，把 Bundle Identifier 改成自己的（如 `com.yourname.barcodephotosync`）
2. 顶部选择真机 → Run

## 方式 B：手动新建工程

1. Xcode → File → New → Project → iOS → App
2. Product Name 填 `BarcodePhotoSync`，Interface 选 **Storyboard**，Language 选 **Swift**
3. 删除模板自动生成的 `ViewController.swift` 与 `Main.storyboard`
4. 把本目录 `BarcodePhotoSync/` 下的所有 `.swift` 文件按原文件夹结构拖进工程（勾选 *Create groups* 与 *Copy items if needed*）
5. 用本目录的 `BarcodePhotoSync/Info.plist` **替换**模板生成的 Info.plist
6. Build Settings → 搜 `Info.plist`，确认 `INFOPLIST_FILE` 指向 `BarcodePhotoSync/Info.plist`；把 `GENERATE_INFOPLIST_FILE` 设为 `NO`
7. 设置 Bundle Identifier 与签名 Team，选择真机运行

## Info.plist 必须包含的权限

| Key | 值 | 触发时机 |
|---|---|---|
| `NSCameraUsageDescription` | 需要使用摄像头拍摄照片和扫描条形码 | 打开扫码页 / 拍照页 |
| `NSLocalNetworkUsageDescription` | 需要访问本地网络，将照片同步到 Mac | 首次连 Mac |
| `NSPhotoLibraryAddUsageDescription` | 需要访问相册以保存拍摄的照片 | 开启「同时保存到系统相册」后拍照 |

不使用 Bonjour 自动发现，因此**不需要** `NSBonjourServices`。

## 目录与职责

| 文件 | 职责 |
|---|---|
| `App/AppDelegate.swift` | 全局外观（深色 Tab / 导航栏） |
| `App/SceneDelegate.swift` | 创建根 Tab，启动上传调度 |
| `App/Constants.swift` | 全部可调参数：端口、扫描框尺寸、队列与重试、压缩参数、Intent 张数 |
| `Tab/MainTabBarController.swift` | 4 个 Tab 容器，传输 Tab 显示待传角标 |
| `Scan/ScanViewController.swift` | 相机扫码、框内限定、手电筒、相册识别 |
| `Scan/ScanHistoryStore.swift` | 扫码历史（最多 20 条，去重前移） |
| `Scan/ScanHistoryViewController.swift` | 历史列表、点击复制、清空 |
| `Camera/CameraViewController.swift` | 拍照、对焦、变焦、闪光灯、前后切换 |
| `Camera/PhotoPreviewViewController.swift` | 全屏预览、缩放、删除 |
| `Transfer/TransferViewController.swift` | 队列列表、进度、滑动重试/删除 |
| `Transfer/TransferCell.swift` | 列表单元格（缩略图、来源角标、状态、进度条） |
| `Transfer/TransferManager.swift` | 串行上传、失败重试、网络监听、后台续传 |
| `Transfer/UploadService.swift` | multipart 组包、SHA256、上传与 ping |
| `Transfer/PhotoQueueStore.swift` | 队列持久化（`Documents/queue.json`） |
| `Transfer/PhotoTask.swift` | 队列记录模型 |
| `Settings/SettingsViewController.swift` | Mac 地址、各项开关、测试连接 |
| `Settings/SettingsStore.swift` | UserDefaults 设置项 |
| `Shortcuts/UploadPhotosIntent.swift` | 暴露给快捷指令的 App Intent |
| `Shortcuts/AppShortcuts.swift` | 默认短语注册 |
| `Common/FileStorage.swift` | 沙盒路径、命名、缩略图、删除 |
| `Common/ImageCompressor.swift` | 上传前压缩 |
| `Common/Toast.swift` | 轻提示 |

## 上传协议（与 Mac 端一致）

`POST http://<Mac-IP>:8765/upload`，`multipart/form-data`：

| 字段 | 说明 |
|---|---|
| `file` | JPEG 二进制 |
| `fileName` | 文件名 |
| `deviceName` | iPhone 设备名 |
| `captureTime` | ISO8601 时间 |
| `sha256` | 文件 SHA256 |
| `source` | `app` / `shortcut` |

成功：`{"code":0,"msg":"ok"}`；失败：非 200 或 `code != 0`。

## 快捷指令配置

1. 先打开 App → 设置 → 填写 Mac 的 IP 与端口 → 点「测试连接」确认成功
2. 打开「快捷指令」App → 新建
3. 添加系统动作「拍照」（可连续拍多张）
4. 添加本 App 的动作「上传照片到 Mac」（在 App 分组里，图标为向上箭头）
5. 把上一步「拍照」的输出作为该动作的「照片」输入
6. 保存命名，例如「拍完传 Mac」

运行效果：快捷指令拍完照 → 后台直传（最多 10 张）→ 弹提示「已上传 N 张，排队 M 张，失败 K 张」，全程不打开 App。

> 快捷指令来源的照片上传成功后会自动删除 App 沙盒内的副本，**系统相册里的原始照片不受影响**；传输 Tab 中该记录会标注「本地已清理」，缩略图保留。

## 调试建议

- 先在设置里点「测试连接」，能通再试上传
- 上传失败看传输 Tab 的错误文案：`本地文件不存在` 说明沙盒被清理；`HTTP xxx` 看 Mac 端控制台日志
- iOS 本地网络权限被拒时，Mac 端收不到任何请求，需到「设置 → 隐私与安全性 → 本地网络」里打开本 App

## 已知限制

- 模拟器无摄像头，扫码与拍照只能在真机验证
- App 进入后台约 30 秒后会被系统挂起，未完成的续传在回到前台时自动继续
