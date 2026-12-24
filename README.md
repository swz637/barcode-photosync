# iOS 条码扫码 + 局域网照片同步

一个 iOS 原生 App 项目：扫码识别条形码，拍照（可切换镜头、开启闪光灯，可选按组上传），并通过局域网直传到 Mac 本地文件夹。

界面采用 Apple Music 浅色风格（白色背景、大号标题、红粉渐变卡片与圆角资料库列表）；应用带有渐变条码扫描图标。扫码使用后置超广角（0.5×）；拍照页使用固定 4:3 画幅，支持横竖屏自动旋转、超广角/广角/长焦/前置切换、闪光灯、连续自动对焦和系统自动微距，相机成片保留原始 JPEG 不压缩并按 `IMG_0001.jpg` 递增命名。

## 项目定位

对标 App Store「诺动条码」的扫码能力，聚焦扫码与拍摄上传：

1. **扫码** —— 相机实时识别条形码，结果自动复制、留本地历史
2. **拍照** —— 4:3 取景与成片，切换镜头和闪光灯；默认逐张直接上传，需要时在拍照页打开「分组」开关
3. **按组上传（可选）** —— 开启分组后一组拍完点「开始新组」才提交，同一组进入 Mac 的同一个文件夹；相册多选也会加入当前组

额外支持 iOS 快捷指令（App Intents）调用，把快捷指令拍的多张照片批量传入同一通道；相册导入和快捷指令默认保留原文件名和原格式直接上传。

## 技术约束

- iOS 16.0+ / Swift / UIKit
- 系统原生 API，不引入第三方扫码 SDK
- 局域网直连（HTTP multipart），不走云、不走中转服务器
- Mac 端：纯标准库 Python 脚本，只做接收、校验、落盘

## 目录结构

```
.
├── README.md
├── .gitignore
├── docs/
│   └── iOS扫码与局域网照片同步App-需求文档-V3.0.md   # 完整需求文档（开发依据）
├── ios/                                            # iOS 端源码（Swift + UIKit）
│   ├── README.md                                   # 建工程、签名、快捷指令配置
│   ├── project.yml                                 # XcodeGen 工程描述
│   └── BarcodePhotoSync/                           # 26 个 Swift 文件 + Info.plist
│       ├── Assets.xcassets/                        # AppIcon 应用图标
│       ├── App/                                    # 入口、全局配置、常量
│       ├── Tab/                                    # 底部 Tab 容器
│       ├── Scan/                                   # 条码扫描与历史
│       ├── Camera/                                 # 拍照、镜头/闪光灯、分组状态、预览
│       ├── Library/                                # 系统相册多选导入
│       ├── Transfer/                               # 队列、上传、重试、列表
│       ├── Settings/                               # 设置页
│       ├── Shortcuts/                              # App Intents（快捷指令）
│       └── Common/                                 # 文件、压缩、Toast
├── mac-receiver/                                   # Mac 端接收脚本
│   ├── mac_receiver.py                             # 纯标准库 Python，接收+校验+落盘
│   ├── controller/                                 # 菜单栏控制器源码（一键重启接收服务）
│   │   ├── main.swift
│   │   ├── Info.plist
│   │   ├── build.sh
│   │   └── launchd/                                # 接收服务与控制器 LaunchAgent 模板
│   └── README.md
└── scripts/
    └── create-and-push.sh                          # 一键创建 GitHub 仓库并推送
```

## 下载安装（普通用户）

到 [Releases](https://github.com/swz637/barcode-photosync/releases/latest) 下载：

- **Mac 端**：`BarcodePhotoSync-Mac-arm64.zip`（Apple Silicon，macOS 12+）——解压拖入「应用程序」，去除隔离标记后打开即可，内置接收服务，无需安装 Python；
- **iOS 端**：`BarcodePhotoSync-iOS-unsigned.ipa`（iOS 16+）——未签名 IPA，用 Sideloadly / AltStore 以自己的 Apple ID 自签安装（免费账号 7 天有效，到期重签）。

详细图文步骤见 **[`docs/下载与安装.md`](docs/下载与安装.md)**。安装包由 GitHub Actions
（`.github/workflows/release.yml`）在推送 `v*` 标签时自动构建发布。

## 快速开始（从源码运行）

**Mac 端**（先起服务，控制台会打印要填的 IP）

```bash
python3 mac-receiver/mac_receiver.py
```

安装了菜单栏「条码照片同步」控制器后，可从菜单栏直接点「一键重启接收服务」，无需再手动杀进程、cd 目录或输入命令。
控制器源码在 `mac-receiver/controller/`，用 `bash mac-receiver/controller/build.sh` 可重新构建。

**iOS 端**（需要 macOS + Xcode）

仓库已附带生成好的 `BarcodePhotoSync.xcodeproj`，直接用 Xcode 打开 `ios/BarcodePhotoSync.xcodeproj` 即可；如需重新生成工程：

```bash
brew install xcodegen
cd ios && xcodegen generate
```

在 Xcode 里选 Team 与真机运行，然后到 App 的「设置」填 Mac 的 IP 与端口，点「测试连接」。默认拍照逐张上传；需要在「拍照」页打开「分组」开关（也可到「设置 → 相机 → 分组拍照」），拍完一组后点「开始新组」，整组照片会上传到 Mac 的同一个组文件夹。

## 首次推送（仅需一次）

```bash
export GITHUB_TOKEN=ghp_xxxxxxxx      # 需要 repo 权限的 classic token
bash scripts/create-and-push.sh
```

脚本会自动创建公开仓库 `barcode-photosync` 并推送 `main` 分支；若仓库已存在则直接推送。
可通过 `REPO_NAME` / `VISIBILITY=private` 环境变量覆盖默认值。

## 开发依据

[`docs/iOS扫码与局域网照片同步App-需求文档-V3.0.md`](docs/iOS扫码与局域网照片同步App-需求文档-V3.0.md) 是最初的相机拍照版需求文档；当前实现已按后续要求恢复拍照、增加按组上传，并移除相册监听与自动补查，以 `ios/README.md` 与代码为准。

文档包含：

- 4 个 Tab 的架构与职责（旧版：扫码 / 拍照 / 传输 / 设置）
- 相机、条码识别、相册识别的实现要求
- 上传队列状态机、重试策略、本地文件删除策略
- 与 Mac 端的 HTTP 协议字段表（含 `sha256`、`source`）
- 快捷指令 App Intents 的接口定义与执行顺序
- Info.plist 权限清单、异常边界、明确不做的功能
- 勾选式验收清单

## 关键规则（易错点）

1. 快捷指令上传的照片**必须在「传输」Tab 留记录**，来源标记 `shortcut`
2. 快捷指令上传成功后**立即删除手机沙盒内的本地副本**，但保留缩略图与队列记录；**系统相册原图不受影响**
3. 分组拍照开关默认关闭：关闭时每张照片直接生成 `waiting` 任务、没有 `groupFolder`，逐张上传；开启后照片先处于 `collecting`（组内待完成），点「开始新组」才提交；关闭开关时若还有未完成组，会先提交它
4. 分组开启时同组照片共享 `groupFolder` 分组键；Mac 端自动创建短目录 `YYYYMMDD_NN`（如 `20261222_01`），保存为 `照片保存目录/<短目录>/<文件名>`，一组一个文件夹，后续同组复用该目录

## 实现状态

- [x] 需求文档 V3.0
- [x] iOS 端源码（4 个 Tab、扫码、4:3 拍照、镜头/闪光灯、可选分组拍照、按组上传、相册多选、App Intents）
- [x] Mac 端接收脚本（`/ping`、`/upload`、SHA256 校验、同名去重、`groupFolder` 分组目录、短目录自动命名与映射持久化）
- [x] Xcode 编译通过（Xcode 27.3，模拟器 + 真机 SDK 均 BUILD SUCCEEDED，无报错无告警）
- [x] 真机安装与四个 Tab 浅色界面、App 图标、扫码超广角预览验证
- [x] 真机验证 4:3 拍照、0.5×/1×/长焦/前置切换、闪光灯开启、按组文件夹上传与 SHA256 一致
- [x] 真机验证虚拟多摄的 0.5×/1×/长焦切换点、自动微距主摄切换开关、连续自动对焦恢复与闪光灯兼容
- [x] 真机验证左右横屏自动旋转、横屏 4:3 布局与拍照方向、转回竖屏恢复布局；确认其他 Tab 保持竖屏
- [ ] 真机扫码识别 / 多选面板选择流程 / 视频全链路联调
