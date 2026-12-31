# iOS 端工程

Swift + UIKit，iOS 16.0+，无第三方依赖，全部使用系统原生框架。

## 界面、扫码与相机

- 界面采用 Apple Music 浅色风格：白色背景、大号标题、红粉渐变卡片、圆角资料库列表和半透明底栏。
- 应用图标是红粉紫渐变背景上的白色条码扫描框，资源位于 `BarcodePhotoSync/Assets.xcassets/AppIcon.appiconset`。
- 扫码页后置超广角优先；有超广角时直接使用 `builtInUltraWideCamera`（0.5×），旧设备自动回退到广角。
- 扫码相机会话配置（设备创建、输入/输出装配）放到后台串行队列执行，避免首帧卡顿主线程；扫描框与识别区域（`rectOfInterest`）按几何变化缓存，布局抖动时不会反复触发元数据输出重配置。
- 底部 Tab 为「扫码 / 拍照 / 传输 / 设置」。上一版的相册监听、自动补传与后台补查均已移除。
- 拍照页采用固定的 **4:3 画幅**：竖向取景框为 3:4，横屏取景框为 4:3，成片会按当前横竖方向中心裁剪为 4:3，不会出现预览与成片比例不一致。取景框带三分构图线，点击可对焦。
- **拍照页跟随系统自动旋转**：系统未锁定屏幕方向时，在竖屏、左横屏、右横屏之间旋转；其他 Tab 始终固定竖屏。横屏时收起大标题、状态栏和底部 Tab 栏，4:3 取景框变成横向，右侧相机控制列放置分组、闪光、镜头选择与快门，镜头切换、闪光和分组按钮保持可用。横屏切换时预览层和拍照输出连接（以及照片 EXIF 方向）同步更新；转回竖屏后恢复原标题区、底部 Tab 和竖屏布局。
- 拍照页可手动切换**超广角 0.5× / 广角 1× / 长焦 / 前置**。设备没有的镜头不会出现。
- 后置拍照优先使用 `builtInTripleCamera` / `builtInDualWideCamera` 虚拟多摄，在同一个 input 内切换 zoom factor；并开启系统自动主摄切换（`setPrimaryConstituentDeviceSwitchingBehavior(.auto, ...)`），近距离时由系统自动回退超广角，实现类似系统相机的**自动微距**。没有虚拟多摄的旧设备回退到实体镜头。
- 拍照默认启用**连续自动对焦和连续自动曝光**；点击对焦后先执行单次对焦/曝光，0.8 秒后再恢复连续模式，避免对焦锁死在上一个焦点。对焦范围限制保持 `.none`，让近/远距离都能搜索。
- 闪光灯按钮循环切换 **自动 → 开启 → 关闭**；使用 `AVCapturePhotoSettings.flashMode` 生效。前置镜头或无闪光灯时按钮会禁用。
- 拍照页副标题右侧和「设置 → 相机」都有**分组拍照开关**，默认关闭；标题右侧显示「不分组」或当前组与张数。
- **相机成片不压缩 + 连拍提速**：保存 `AVCapturePhoto` 返回的原始 JPEG 字节，不缩放、不重新做 JPEG 压缩。竖屏成片保留 4032×3024 像素与方向元数据（方向标记 6），左/右横屏成片保留同样的 4:3 原图分辨率并使用对应的方向标记（1 / 3）。只有异常画幅需要中心裁成 4:3 时才会重新编码，并使用最高 JPEG 质量且不缩放。拍摄管线质量优先级使用 `.balanced`（避免 `.quality` 强制多帧合成拖慢快门间隔），并在 iOS 17+ 开启 Zero Shutter Lag、`isResponsiveCaptureEnabled`（上一张处理未完成时即可开始下一张）和 `isFastCapturePrioritizationEnabled`（快速连拍时自动避免处理阻塞）。快门可用性跟随系统 `captureReadiness`（经 `AVCapturePhotoOutputReadinessCoordinator`），不再等原图写盘、缩略图、SHA-256 和上传组包；这些耗时操作全部放到后台串行队列完成，按下快门时即快照当前分组与时间归属，未入队完成前仅临时锁定切镜头、闪光、分组切换与相册导入。
- **相机成片命名与 iPhone 原相机一致**：App 内拍的照片按 `IMG_0001.jpg` 递增（`IMG_0002`、`IMG_0003`…，到 `IMG_9999` 后回到 `IMG_0001`）。序号持久化，删除照片不会让序号回退。

## 按组拍照与按组上传

- **分组拍照默认关闭**：每张照片生成普通 `waiting` 任务，立即逐张上传，不带 `groupFolder`，Mac 端直接保存到照片保存目录。
- 打开「分组」开关后进入「当前组」，顶部显示「第 N 组 · M 张」。拍照后的任务先处于 `collecting`（组内待完成），不会上传；一组拍完后点 **「开始新组」**，当前组全部照片转为 `waiting` 并交给 `TransferManager` 上传，随后创建下一组并持久化。
- 关闭分组开关时，如果当前组还有 `collecting` 照片，会先将它们提交上传并结束该组，避免照片卡住；未分组任务不会进入任何组。
- 分组开启时每组有唯一的 `groupFolder` 分组键，上传时作为 `groupFolder` 字段发送；Mac 端自动创建短目录 `YYYYMMDD_NN`（如 `20261222_01`）并保存到 `照片保存目录/<短目录>/<文件名>`，**一组一个文件夹**。同一组后续上传会复用同一目录。
- 一张照片只属于一个组；同一组的照片共享 `groupFolder`。传输页对未完成组显示「组内待完成」，此时「全部上传」不会绕过组边界上传它。
- 「从系统相册选择照片和视频」使用 `PHPickerViewController`，支持一次多选。分组开启时选中的内容加入**当前组**；分组关闭时直接作为普通任务逐张上传。
- **相册导入和快捷指令默认不上传压缩、不改文件名**：照片直接使用系统 picker 提供的原始文件字节，文件名优先采用 `itemProvider.suggestedName` / `IntentFile.filename`，原格式、原扩展名和原始尺寸不变；视频同样复制原文件和原文件名。缩略图仍生成为 JPEG。只有设置里的「相册导入 / 快捷指令压缩图片」或快捷指令的「压缩后再上传」明确开启时，才把图片编码为 JPEG（非 JPEG 扩展名改为 `.jpg`）。
- 相机拍出的照片不走相册压缩路径，始终保留原始 JPEG。队列模型保留素材类型和组文件夹信息；App 沙盒里的本地副本如果重名会用序号区分，但 `PhotoTask.fileName` 仍保留原名。Mac 端目标目录已有同名文件时仍会自动追加 `_1`、`_2`，避免覆盖已有文件。

## 环境要求

- Xcode 15 及以上
- 一台真机 iPhone（模拟器没有摄像头，扫码和拍照无法验证）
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
| `NSCameraUsageDescription` | 需要使用摄像头拍照和扫描条形码 | 打开扫码页 / 拍照页 |
| `NSLocalNetworkUsageDescription` | 需要访问本地网络，将照片同步到 Mac | 首次连 Mac |

相册多选使用系统 `PHPickerViewController`，不需要填写 `NSPhotoLibraryUsageDescription`；也不要再声明相册监听权限。不使用 Bonjour 自动发现，因此**不需要** `NSBonjourServices`。

## 目录与职责

| 文件 | 职责 |
|---|---|
| `App/AppDelegate.swift` | 全局 Apple Music 风格外观；清理上一版相册监听遗留的基线文件和偏好 |
| `App/SceneDelegate.swift` | 创建根 Tab，启动上传调度 |
| `App/Constants.swift` | 全部可调参数：端口、扫描框尺寸、队列与重试、压缩参数、Intent 张数 |
| `Tab/MainTabBarController.swift` | 4 个 Tab 容器，传输 Tab 显示未完成角标 |
| `Scan/ScanViewController.swift` | 后置超广角优先的实时扫码、渐变扫描框、手电筒、相册识别 |
| `Scan/ScanHistoryStore.swift` | 扫码历史（最多 20 条，去重前移） |
| `Scan/ScanHistoryViewController.swift` | 历史列表、点击复制、清空 |
| `Camera/CameraViewController.swift` | 4:3 取景、横竖屏自适应布局与旋转、镜头切换、闪光灯、连续对焦/点击对焦、自动微距、相册多选入口、分组开关 |
| `Camera/CameraLens.swift` | 虚拟多摄的 0.5× 超广角 / 1× 广角 / 长焦选项、前置镜头与旧设备实体回退 |
| `Camera/CaptureGroupStore.swift` | 当前组编号、组文件夹名与持久化 |
| `Camera/PhotoPreviewViewController.swift` | 照片缩放预览、视频 AVPlayer 播放、删除 |
| `Library/PhotoLibraryImporter.swift` | PHPicker 原文件读取、原文件名保留、可选压缩、视频缩略图与组任务构造 |
| `Transfer/TransferViewController.swift` | 渐变资料库头图、队列列表、进度、滑动重试/删除 |
| `Transfer/TransferCell.swift` | 资料库风格列表单元格（缩略图、来源角标、状态、进度条） |
| `Transfer/TransferManager.swift` | 串行上传、按组提交、失败重试、网络监听、后台续传 |
| `Transfer/UploadService.swift` | 流式 multipart 文件上传、SHA256、MIME 类型与 ping |
| `Transfer/PhotoQueueStore.swift` | 队列持久化（`Documents/queue.json`） |
| `Transfer/PhotoTask.swift` | 队列记录模型（来源、媒体类型、组文件夹） |
| `Settings/SettingsViewController.swift` | Apple Music 风格设置卡片、Mac 地址、各项开关、测试连接 |
| `Settings/SettingsStore.swift` | UserDefaults 设置项 |
| `Shortcuts/UploadPhotosIntent.swift` | 暴露给快捷指令的 App Intent，原文件名/原文件直传与可选压缩 |
| `Shortcuts/AppShortcuts.swift` | 默认短语注册 |
| `Common/FileStorage.swift` | 沙盒路径、命名、缩略图、删除 |
| `Common/ImageCompressor.swift` | 相册导入/快捷指令图片压缩、横竖屏 4:3 成片归一 |
| `Common/Theme.swift` | 全局配色、字体、渐变视图、渐变按钮工厂 |
| `Common/Toast.swift` | 轻提示 |
| `Assets.xcassets/AppIcon.appiconset` | App 图标（1024 像素母版 + iPhone 各尺寸） |

## 上传协议（与 Mac 端一致）

`POST http://<Mac-IP>:8765/upload`，`multipart/form-data`：

| 字段 | 说明 |
|---|---|
| `file` | JPEG 图片或视频原文件二进制 |
| `fileName` | 文件名 |
| `deviceName` | iPhone 设备名 |
| `captureTime` | ISO8601 时间 |
| `sha256` | 文件 SHA256 |
| `source` | `app` / `library` / `shortcut`（历史记录可能含 `monitor`） |
| `groupFolder` | 可选；拍照分组上传时必填，是分组键（如 `Group_001_20261222_172753`）；Mac 端据此分配短目录，不是直接目录名 |

成功：`{"code":0,"msg":"ok"}`；失败：非 200 或 `code != 0`。

Mac 端收到 `groupFolder` 时按 **`YYYYMMDD_NN`** 自动分配短目录（例如今天的第一组为 `20261222_01`），保存到 `照片保存目录/<短目录>/<文件名>`；同组的后续上传复用同一目录，映射保存在照片保存目录的 `.group-folders.json`。没有该字段的旧客户端（例如快捷指令）仍直接保存到照片保存目录。分组只用于目录名分配，不会作为路径使用。

## 快捷指令配置

1. 先打开 App → 设置 → 填写 Mac 的 IP 与端口 → 点「测试连接」确认成功
2. 打开「快捷指令」App → 新建
3. 添加系统动作「拍照」（可连续拍多张）
4. 添加本 App 的动作「上传照片到 Mac」（在 App 分组里，图标为向上箭头）
5. 把上一步「拍照」的输出作为该动作的「照片」输入
6. 保存命名，例如「拍完传 Mac」

运行效果：快捷指令拍完照 → 后台直传（最多 10 张）→ 弹提示「已上传 N 张，排队 M 张，失败 K 张」，全程不打开 App。

「压缩后再上传」默认关闭：使用快捷指令传入的原文件、原文件名和原格式；开启后会转成 JPEG（扩展名改为 `.jpg`）。

> 快捷指令来源的照片上传成功后会自动删除 App 沙盒内的副本，**系统相册里的原始照片不受影响**；传输 Tab 中该记录会标注「本地已清理」，缩略图保留。快捷指令不参与拍照分组，也不会写 `groupFolder`。

## 调试建议

- 先在设置里点「测试连接」，能通再试上传
- 上传失败看传输 Tab 的错误文案：`本地文件不存在` 说明沙盒被清理；`HTTP xxx` 看 Mac 端控制台日志
- iOS 本地网络权限被拒时，Mac 端收不到任何请求，需到「设置 → 隐私与安全性 → 本地网络」里打开本 App
- 模拟器没有摄像头，只能验证非相机页面；镜头、闪光灯和成片比例需真机验证

## 已知限制

- 拍照取景固定 4:3（竖屏 3:4，横屏 4:3）；成片会按当前方向做 4:3 中心归一，不提供 16:9 等其他画幅。
- 前置镜头一般没有闪光灯，此时闪光灯按钮会禁用并使用无闪光拍摄；后置镜头开启闪光灯时是否实际闪光由系统结合设备温度等条件判断。
- 自动微距由系统的虚拟多摄自动切镜完成，是否切换以及切换时机由场景、对焦距离、曝光和系统策略决定；App 只负责启用系统的自动切换。
- App 进入后台约 30 秒后会被系统挂起，未完成的续传在回到前台时自动继续；需要更可靠的后台上传，需要改为后台 `URLSession`（当前版本仍使用普通上传会话）。
- 分组开启时，相册多选加入当前组，不会自动开始新组；仍由「开始新组」统一提交上传。分组关闭时多选内容直接作为普通任务逐张上传。
