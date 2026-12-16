# iOS 条码扫码 + 局域网照片同步 App 需求文档 V3.0（最终定稿）

> **本版已确认的两项关键规则**
>
> 1. 快捷指令上传的照片**必须在「传输」Tab 留记录**，来源标记 `shortcut`
> 2. 快捷指令上传成功后**自动删除手机本地副本**（系统相册原图不受影响）
>
> **用途**：整份复制发给 AI 编程工具，一次生成完整的 iOS 端 + Mac 端代码。

---

## 目录

1. 项目概述
2. 技术栈与关键 API
3. 工程文件结构
4. 底部 Tab 架构
5. 板块一：条码扫描
6. 板块二：相机拍照
7. 板块三：传输（队列与记录）
8. 板块四：设置
9. 快捷指令对接（App Intents）
10. Mac 接收端（极简）
11. 权限与 Info.plist
12. 异常与边界
13. 明确不做
14. 交付物要求
15. 验收清单
16. 一句话规格摘要

---

## 1 项目概述

开发一款 iOS 原生 App（Swift + UIKit），底部 Tab 导航，共 4 个板块：

1. **扫码**：实时识别条形码，结果自动复制并留本地历史
2. **拍照**：App 内相机拍照，进上传队列
3. **传输**：照片上传队列、进度、重试、记录
4. **设置**：Mac 地址、压缩、开关项、快捷指令引导

同时对外暴露 **App Intents**，供 iOS 快捷指令调用，把快捷指令拍的照片批量上传到 Mac。

配套 Mac 接收端：极简 Python 脚本，只做「接收 → 校验 → 存到指定文件夹」。

**硬约束**

- iOS 16.0+，Swift，UIKit，不引第三方扫码 SDK
- 局域网同一 Wi-Fi 直连，不走云、不走中转服务器
- 不引入任何需要付费/联网的第三方服务

---

## 2 技术栈与关键 API

| 用途 | API |
|---|---|
| Tab 导航 | `UITabBarController` + `UINavigationController` |
| 相机/拍照 | `AVCaptureSession`、`AVCapturePhotoOutput` |
| 条码识别 | `AVCaptureMetadataOutput`、`AVMetadataObject.ObjectType` |
| 图片条码 | `Vision` → `VNDetectBarcodesRequest` |
| 相册选择 | `PhotosUI` → `PHPickerViewController` |
| HTTP 上传 | `URLSession`（multipart 手写 boundary） |
| 网络监听 | `Network` → `NWPathMonitor` |
| 哈希校验 | `CryptoKit` → `SHA256` |
| 快捷指令 | `AppIntents` → `AppIntent` / `AppShortcutsProvider` |
| 本地持久化 | 沙盒 JSON（`Codable`） |
| 相册写入 | `PhotoKit` → `PHPhotoLibrary` |
| 后台续传 | `UIApplication.beginBackgroundTask` |

---

## 3 工程文件结构

```
Sources/
├── App/
│   ├── AppDelegate.swift
│   ├── SceneDelegate.swift
│   └── Constants.swift              // 所有可调参数集中于此
├── Tab/
│   └── MainTabBarController.swift
├── Scan/
│   ├── ScanViewController.swift
│   └── ScanHistoryStore.swift
├── Camera/
│   ├── CameraViewController.swift
│   └── PhotoPreviewViewController.swift
├── Transfer/
│   ├── TransferViewController.swift
│   ├── TransferManager.swift         // 上传调度、重试、状态机
│   ├── UploadService.swift           // multipart 组包与 POST
│   └── PhotoQueueStore.swift         // 队列持久化
├── Settings/
│   └── SettingsViewController.swift
├── Shortcuts/
│   ├── UploadPhotosIntent.swift
│   └── AppShortcuts.swift
└── Common/
    ├── FileStorage.swift             // 照片/缩略图/删除
    ├── ImageCompressor.swift
    └── Toast.swift
```

`Constants.swift` 必须包含：端口号、扫描框尺寸、历史条数上限、队列上限、重试次数与间隔、压缩参数、Intent 最大直传张数、缩略图尺寸。

---

## 4 底部 Tab 架构

`UITabBarController` 为根控制器，`overrideUserInterfaceStyle = .dark`，黑色半透明 Tab 栏，每个 Tab 独立 `UINavigationController`。

| 序号 | Tab | 图标（SF Symbol） | 职责 |
|---|---|---|---|
| 1 | 扫码 | `barcode.viewfinder` | 条码识别、相册识别、扫码历史 |
| 2 | 拍照 | `camera.fill` | 相机拍照入队 |
| 3 | 传输 | `arrow.up.circle.fill` | 队列、进度、重试、记录 |
| 4 | 设置 | `gearshape.fill` | 连接配置与各项开关 |

**切换规则（必须实现）**

- 离开扫码页：停止 `AVCaptureSession`、关闭手电筒
- 离开拍照页：停止会话、关闭闪光灯
- 进入对应页：重新启动会话
- 相机页保留 Tab 栏可见，不遮挡取景

---

## 5 板块一：条码扫描

### 5.1 界面

- 全屏后置相机预览（`AVCaptureVideoPreviewLayer`，`resizeAspectFill`）
- 居中扫描框：宽 280、高 120、圆角 8、绿色边框 2pt
- 顶部提示条：半透明黑底白字，未识别时显示「将条形码放入框内」
- 左下：手电筒圆形按钮；右下：相册识别按钮；右上：历史记录按钮；底部：识别成功后出现「重新扫描」按钮

### 5.2 识别逻辑

- 用 `previewLayer.metadataOutputRectConverted(fromLayerRect:)` 把扫描框坐标换算成 `metadataOutput.rectOfInterest`，**只有框内条码生效**
- 支持码制：`.ean13`、`.ean8`、`.upce`、`.code128`、`.code39`、`.itf14`、`.interleaved2of5`、`.qr`
- 识别成功流程：震动反馈（`UINotificationFeedbackGenerator`）→ 暂停扫描 → **自动复制到剪贴板** → 顶部文字更新为识别结果 → Toast「已自动复制到剪贴板」→ 显示「重新扫描」→ 写入历史
- 防抖：成功后锁定，直到点击「重新扫描」

### 5.3 手电筒

- 切换 `AVCaptureDevice.torchMode`，开=黄色图标 `flashlight.on.fill`，关=白色 `flashlight.off.fill`
- 无闪光灯设备按钮置灰不可点，不崩溃
- 离开页面、进入后台自动关闭

### 5.4 相册识别

- `PHPickerViewController` 选 1 张图
- `VNDetectBarcodesRequest`，`symbologies` 与相机保持一致
- 成功走与相机完全相同的后续逻辑；失败 Toast「未识别到条形码」

### 5.5 扫码历史

- `UserDefaults` 存 `[String]`，上限 20 条
- 新记录插入头部；已存在的条码先移除再插入头部（去重 + 前移）
- 历史页列表：点击某条复制并弹窗提示；右上「清空」二次确认；空态显示「暂无扫码记录」；左上关闭返回

### 5.6 权限

`NSCameraUsageDescription`；未授权弹窗引导 `UIApplication.openSettingsURLString`。

---

## 6 板块二：相机拍照

### 6.1 界面

- 全屏预览 + 底部控制区：左=最近一张缩略图（点击进入传输页）、中=白色圆形快门、右=前后摄像头切换；顶部右=闪光灯
- 点击画面任意位置对焦：设置 `focusPointOfInterest` + 显示对焦方框动画
- 双指捏合变焦：`videoZoomFactor`，上限取 `min(maxAvailableVideoZoomFactor, 5.0)`

### 6.2 拍照流程

1. `AVCapturePhotoOutput.capturePhoto`，`isHighResolutionPhotoEnabled = true`
2. 生成的 JPEG 存入 `Documents/Photos/`，命名 `IMG_yyyyMMdd_HHmmss_SSS.jpg`
3. 同步生成 200×200 缩略图存入 `Documents/Thumbnails/`（约 15KB，供列表展示）
4. 写入一条上传队列记录（`source = app`，状态 `waiting`）
5. 震动反馈 + 快门音（`AudioServicesPlaySystemSound(1108)`）+ 快门动画
6. 若设置「拍完自动上传」开启 → 立即触发上传
7. 若设置「同时保存到系统相册」开启 → `PHPhotoLibrary` 保存（默认关闭）

### 6.3 预览删除

- 预览页支持缩放、左右切换未上传照片
- 删除照片 = 删除沙盒原图 + 缩略图 + 对应队列记录

---

## 7 板块三：传输（队列与记录）

### 7.1 上传协议（与 Mac 端严格一致）

- `POST http://<Mac-IP>:8765/upload`
- `Content-Type: multipart/form-data`

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `file` | binary | 是 | JPEG 二进制 |
| `fileName` | text | 是 | 文件名 |
| `deviceName` | text | 是 | `UIDevice.current.name` |
| `captureTime` | text | 是 | ISO8601 时间戳 |
| `sha256` | text | 是 | 文件 SHA256 |
| `source` | text | 是 | `app` 或 `shortcut` |

- 超时：连接 5 秒，总请求 30 秒
- 成功：HTTP 200 且 `{"code":0,"msg":"ok"}`
- 失败：非 200 或 `code != 0`，记录 `msg` 作为错误信息

### 7.2 队列记录数据结构（`Codable`）

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | String(UUID) | 唯一标识 |
| `fileName` | String | 文件名 |
| `localPath` | String | 沙盒原图路径 |
| `thumbnailPath` | String | 缩略图路径 |
| `fileSize` | Int | 字节数 |
| `createTime` | Date | 入队时间 |
| `captureTime` | Date | 拍摄时间 |
| `source` | String | `app` / `shortcut` |
| `status` | String | `waiting` / `uploading` / `success` / `failed` |
| `retryCount` | Int | 已重试次数 |
| `sha256` | String | 哈希值 |
| `uploadedTime` | Date? | 上传成功时间 |
| `localDeleted` | Bool | 本地原图是否已删除 |
| `errorMessage` | String? | 失败原因 |

### 7.3 状态机与重试

```
waiting → uploading → success
                    ↘ failed（重试 3 次：2s / 5s / 10s 后仍失败）
failed  --手动重试--> uploading
```

- 队列持久化到 `Documents/queue.json`，任何状态变更立即落盘
- 队列上限 200 条，超限提示用户清理
- 断网 / Mac 不可达时任务停留 `waiting`，不消耗重试次数（用 `NWPathMonitor` 判断，并对连接失败单独计数）
- 后台：进入后台调用 `beginBackgroundTask` 争取约 30 秒继续传输；被系统挂起后未完成项保持原状态，回到前台自动续传

### 7.4 本地文件删除策略（核心规则，必须严格执行）

| 来源 | 上传成功后 | 是否可配置 |
|---|---|---|
| `shortcut`（快捷指令） | **立即删除沙盒原图**，仅保留缩略图 + 队列记录 | **固定行为，不提供开关** |
| `app`（App 内拍照） | 由设置项「上传成功删除本地」控制，默认关闭 | 可配 |

补充规则：

- 仅在 Mac 返回 `code == 0`（且 SHA256 校验通过）后才删除，失败一律保留原图
- 删除后把 `localDeleted = true`，队列记录**不删除**，仍留在传输 Tab
- 删除只作用于 App 沙盒 `Documents/Photos/` 内的副本，**绝不触碰系统相册原图**（快捷指令拍的原始照片仍在系统相册里，由用户自行管理）
- 缩略图永久保留（体积极小），保证传输 Tab 始终能显示图片
- 删除失败（文件被占用等）不影响 `success` 状态，只记日志，下次清理时重试
- 「清空已完成」时一并删除其缩略图与记录

### 7.5 传输页界面

- 顶部状态条：`已连接：192.168.1.10:8765` / `未连接`
- 列表每行：缩略图 + 文件名 + 拍摄时间 + **来源角标**（`App` 灰色 / `快捷指令` 蓝色）+ 状态标签 + 进度条
- `localDeleted == true` 的行右侧显示小云图标 + 文字「本地已清理」
- 整行左滑：`重试`（仅 failed 可用）、`删除`
- 底部按钮：「全部上传」「清空已完成」
- 空态：「暂无待传照片」

---

## 8 板块四：设置

分组列表：

1. **Mac 服务器**：IP 输入框、端口输入框（默认 8765）、「测试连接」按钮（发 `GET /ping`，成功提示「连接成功」）
2. **拍照**：同时保存到系统相册（默认关）
3. **上传**：拍完自动上传（默认开）、上传前压缩（默认开，长边 2048 / 质量 0.85）、上传成功删除本地副本（默认关，**仅对 App 内拍照生效**）
4. **扫码**：识别后自动复制（默认开）
5. **快捷指令**：说明文案 + 「打开快捷指令」按钮（`shortcuts://`）+ 配置步骤引导
   - 说明中明确写出：「快捷指令上传的照片，上传成功后会删除 App 内的本地副本，系统相册原图不受影响」
6. **关于**：版本号、「需 iPhone 与 Mac 连接同一 Wi-Fi」

---

## 9 快捷指令对接（App Intents）

### 9.1 Intent 定义

```swift
struct UploadPhotosIntent: AppIntent {
    static var title: LocalizedStringResource = "上传照片到 Mac"
    static var description = IntentDescription("把照片通过局域网上传到已配置的 Mac 文件夹")
    static var openAppWhenRun: Bool = false          // 后台执行，不弹开 App

    @Parameter(title: "照片", description: "要上传的照片，可多选",
               supportedTypeIdentifiers: ["public.image"])
    var photos: [IntentFile]

    @Parameter(title: "压缩后再上传", default: true)
    var compress: Bool?

    func perform() async throws -> some IntentResult & ProvidesDialog { ... }
}
```

```swift
struct AppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: UploadPhotosIntent(),
                    phrases: ["用\(.applicationName)上传照片到Mac"],
                    shortTitle: "上传到 Mac",
                    systemImageName: "arrow.up.circle.fill")
    }
}
```

> 注意：**不提供**「上传后删除本地」参数，删除行为对快捷指令来源是强制的（见 7.4），避免参数误配导致文件残留或误删。

### 9.2 perform() 执行顺序（严格按此实现）

1. 校验 `photos` 非空，否则抛 `IntentError.noPhotos`（提示「没有可上传的照片」）
2. 读取设置中的 Mac IP / 端口，未配置抛 `IntentError.notConfigured`（提示「请先打开 App，在设置中填写 Mac 地址」）
3. 逐张处理 `IntentFile`：
   - 优先读 `file.fileURL`；无 URL 时用 `file.data` 写入临时文件
   - 非图片类型跳过并计数
   - 生成标准文件名 `IMG_yyyyMMdd_HHmmss_SSS.jpg`（多张加 `_1`、`_2` 序号）
   - 复制进 `Documents/Photos/`，生成 200×200 缩略图
   - 按 `compress` 参数压缩（默认长边 2048 / 质量 0.85）
   - 计算 SHA256
4. **先写队列记录**（`source = shortcut`，状态 `waiting`）——保证即使上传超时，传输 Tab 也有记录
5. 立即尝试直传（不打开 App），POST 到 `/upload`，`source` 字段填 `shortcut`
6. 时间控制：`perform()` 有约 30 秒系统上限
   - **最多直传 10 张**，超出部分保持 `waiting` 交由 App 续传
   - 直传成功的：状态改 `success` → **立即删除沙盒原图** → `localDeleted = true`
   - 失败或未传完的：状态 `waiting` / `failed`，原图**保留**，等 App 启动后续传
7. 返回结果对话框：`已上传 5 张，排队 2 张，失败 1 张`
8. 跳过非图片、存储不足等情况在对话框里追加提示，不抛异常中断

### 9.3 用户侧配置步骤（写进设置页引导文案）

1. 打开「快捷指令」App → 新建快捷指令
2. 添加系统动作「拍照」（可连续拍多张）
3. 添加「上传照片到 Mac」动作（App 分组内），把上一步的照片作为输入
4. 保存命名为「拍完传 Mac」

运行时：快捷指令拍完照 → 本动作后台直传 → 弹结果提示，**全程不打开 App**。

### 9.4 快捷指令场景异常处理

| 场景 | 处理 |
|---|---|
| App 从未启动、未填 IP | 抛错并提示先完成设置 |
| Mac 未开机 / 不同 Wi-Fi | 对应照片标记 `failed`，结果提示失败数量，不崩溃 |
| 传入非图片文件 | 跳过并在结果里提示「N 个文件非图片已跳过」 |
| 一次传入超过 10 张 | 前 10 张直传，其余入队，提示「N 张已排队」 |
| 后台 30 秒被中断 | 未完成项保持 `waiting`，原图保留，App 下次启动续传 |
| 沙盒空间不足 | 该张标记 `failed` 并提示清理空间 |
| iOS 16 以下 | App Intents 不可用，App 本体功能不受影响 |

---

## 10 Mac 接收端（极简）

### 10.1 要求

- Python 3 单文件脚本 `mac_receiver.py`，**仅用标准库**，无需 pip 安装
- 监听 `0.0.0.0:8765`
- 保存目录写在脚本顶部常量，例如 `SAVE_DIR = os.path.expanduser("~/Pictures/iPhoneSync")`，注释标明可改

### 10.2 接口

| 方法 | 路径 | 说明 |
|---|---|---|
| POST | `/upload` | 接收照片 |
| GET | `/ping` | 健康检查，返回 `{"code":0,"msg":"pong"}` |

### 10.3 处理逻辑

1. 解析 `multipart/form-data`
2. 取出 `file`、`sha256`、`fileName`、`deviceName`、`source`
3. 计算收到数据的 SHA256 与上报值比对：
   - 不一致 → 不落盘，返回 `{"code":1,"msg":"checksum mismatch"}`
4. 目录不存在则自动创建
5. 同名文件追加时间戳后缀，不覆盖
6. 落盘后返回 `{"code":0,"msg":"ok","savedPath":"..."}`
7. 控制台打印：`[时间] 来源设备 | 来源(app/shortcut) | 文件名 | 大小 | 校验通过 | 保存路径`

### 10.4 明确不需要

Bonjour 广播、菜单栏 UI、开机自启、系统通知、图形界面、多设备管理。

---

## 11 权限与 Info.plist

```
NSCameraUsageDescription
  → 需要使用摄像头拍摄照片和扫描条形码

NSLocalNetworkUsageDescription
  → 需要访问本地网络，将照片同步到 Mac

NSPhotoLibraryAddUsageDescription
  → 需要访问相册以保存拍摄的照片（仅开启该功能时生效）
```

- 不使用 Bonjour 自动发现，**无需** `NSBonjourServices`
- App Intents 无需额外权限声明，编译进主 target 即被系统自动发现
- 权限被拒时：相机、本地网络、相册分别弹窗引导跳转系统设置

---

## 12 异常与边界

1. 模拟器无相机：界面正常、不崩溃，提示「当前设备不支持相机」
2. Mac 不可达：连接超时 5 秒，标记失败并提示「请确认 Mac 端接收脚本已运行」
3. 传输中断（切网、锁屏）：状态回退为 `waiting`，回到前台自动续传
4. 存储空间不足：拍照前检查并提示
5. 队列文件损坏：捕获解码异常，重建空队列，不崩溃
6. 缩略图缺失：列表用占位图兜底，不影响上传
7. 同名文件：Mac 端自动加后缀，不覆盖

---

## 13 明确不做

- 云同步、iCloud、SMB、FTP、WebDAV
- 视频录制、图片滤镜与编辑
- 商品查询、库存台账、批量扫码导出
- 账号、登录、订阅、广告
- Share Extension（本期不做，可留作 V3 之后的迭代）
- Mac 端 GUI、自动发现、通知、开机自启

---

## 14 交付物要求

1. 完整 iOS UIKit 工程代码，按第 3 章文件结构拆分，可直接粘进 Xcode 编译通过
2. `Constants.swift` 集中所有可调参数并加注释
3. Info.plist 全部键值逐条列出
4. Mac 端 `mac_receiver.py` 全文，保存路径修改处加显著注释
5. 说明文档：工程创建、真机签名、Mac 脚本启动、**快捷指令配置分步说明**、测试验证步骤
6. 第 15 章验收清单

---

## 15 验收清单

**基础**

- [ ] 4 个 Tab 切换正常，离开相机页自动停会话、关手电筒
- [ ] 扫码：框内识别、自动复制、震动、手电筒、相册识别、历史置顶去重全部正常
- [ ] 拍照：快门、闪光灯、前后切换、点击对焦、双指变焦全部正常

**上传链路**

- [ ] App 内拍照 → 队列 → 上传成功，Mac 端 SHA256 校验一致并落盘
- [ ] 传输页显示进度条，可单条重试、删除、全部上传、清空已完成
- [ ] 杀进程重启后队列不丢，未完成项自动续传
- [ ] App 设置「上传成功删除本地」开启后，App 内照片上传成功即删本地

**快捷指令**

- [ ] 快捷指令 App 中能搜到「上传照片到 Mac」，并出现在本 App 分组
- [ ] 「拍照 → 上传照片到 Mac」全流程跑通，App 不弹前台，Mac 收到多张照片
- [ ] **快捷指令上传成功的照片，在「传输」Tab 有记录，来源角标显示「快捷指令」**
- [ ] **这些记录在上传成功后显示「本地已清理」，沙盒原图已被删除，缩略图仍可正常显示**
- [ ] 上传失败的快捷指令照片，沙盒原图**保留**，可在传输 Tab 手动重试
- [ ] 一次传 12 张：前 10 张直传并清理，其余入队且原图保留
- [ ] 未填 Mac IP 时给出明确错误提示，App 不崩溃
- [ ] 快捷指令上传的照片，系统相册里的原始照片**未被删除**

---

## 16 一句话规格摘要（给 AI 的开场提示）

> 用 Swift + UIKit 写一个 iOS 16+ App，底部 4 个 Tab（扫码 / 拍照 / 传输 / 设置）。扫码用 AVFoundation 识别框内条码，成功后震动+自动复制+存本地历史（最多 20 条）；拍照存沙盒并生成缩略图入上传队列，队列 JSON 持久化、失败重试 3 次、状态含 waiting/uploading/success/failed；用 HTTP multipart POST 上传到 Mac `:8765/upload`（带 sha256 与 source 字段）；同时用 App Intents 暴露「上传照片到 Mac」动作给快捷指令，接收多张图片、后台直传最多 10 张、超出部分入队，**快捷指令来源的照片上传成功后立即删除沙盒副本并保留队列记录与缩略图，系统相册原图不受影响**；配套一个纯标准库的 Python 接收脚本，校验哈希后保存到指定文件夹并自动创建目录。所有可调参数集中在 Constants.swift。
