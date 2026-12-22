# iOS 条码扫码 + 局域网照片同步

一个极简的 iOS 原生 App 项目：扫码识别条形码，并把照片通过局域网直传到 Mac 本地文件夹。

## 项目定位

对标 App Store「诺动条码」的扫码能力，砍掉所有无关功能，只保留两件事：

1. **扫码** —— 相机实时识别条形码，结果自动复制、留本地历史
2. **拍照同步** —— App 内拍照，通过同一 Wi-Fi 直传 Mac，不经过任何云服务

额外支持 iOS 快捷指令（App Intents）调用，把快捷指令拍的多张照片批量传入同一通道。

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
│   └── BarcodePhotoSync/                           # 22 个 Swift 文件 + Info.plist
│       ├── App/                                    # 入口、全局配置、常量
│       ├── Tab/                                    # 底部 Tab 容器
│       ├── Scan/                                   # 条码扫描与历史
│       ├── Camera/                                 # 拍照与预览
│       ├── Transfer/                               # 队列、上传、重试、列表
│       ├── Settings/                               # 设置页
│       ├── Shortcuts/                              # App Intents（快捷指令）
│       └── Common/                                 # 文件、压缩、Toast
├── mac-receiver/                                   # Mac 端接收脚本
│   ├── mac_receiver.py                             # 纯标准库 Python，接收+校验+落盘
│   └── README.md
└── scripts/
    └── create-and-push.sh                          # 一键创建 GitHub 仓库并推送
```

## 快速开始

**Mac 端**（先起服务，控制台会打印要填的 IP）

```bash
python3 mac-receiver/mac_receiver.py
```

**iOS 端**（需要 macOS + Xcode）

仓库已附带生成好的 `BarcodePhotoSync.xcodeproj`，直接用 Xcode 打开 `ios/BarcodePhotoSync.xcodeproj` 即可；如需重新生成工程：

```bash
brew install xcodegen
cd ios && xcodegen generate
```

在 Xcode 里选 Team 与真机运行，然后到 App 的「设置」填 Mac 的 IP 与端口，点「测试连接」。

## 首次推送（仅需一次）

```bash
export GITHUB_TOKEN=ghp_xxxxxxxx      # 需要 repo 权限的 classic token
bash scripts/create-and-push.sh
```

脚本会自动创建公开仓库 `barcode-photosync` 并推送 `main` 分支；若仓库已存在则直接推送。
可通过 `REPO_NAME` / `VISIBILITY=private` 环境变量覆盖默认值。

## 开发依据

所有功能、界面、协议、验收标准以 [`docs/iOS扫码与局域网照片同步App-需求文档-V3.0.md`](docs/iOS扫码与局域网照片同步App-需求文档-V3.0.md) 为准。

文档包含：

- 4 个 Tab 的架构与职责（扫码 / 拍照 / 传输 / 设置）
- 相机、条码识别、相册识别的实现要求
- 上传队列状态机、重试策略、本地文件删除策略
- 与 Mac 端的 HTTP 协议字段表（含 `sha256`、`source`）
- 快捷指令 App Intents 的接口定义与执行顺序
- Info.plist 权限清单、异常边界、明确不做的功能
- 勾选式验收清单

## 两个关键规则（易错点）

1. 快捷指令上传的照片**必须在「传输」Tab 留记录**，来源标记 `shortcut`
2. 快捷指令上传成功后**立即删除手机沙盒内的本地副本**，但保留缩略图与队列记录；**系统相册原图不受影响**

## 实现状态

- [x] 需求文档 V3.0
- [x] iOS 端源码（4 个 Tab、扫码、拍照、队列上传、App Intents）
- [x] Mac 端接收脚本（`/ping`、`/upload`、SHA256 校验、同名去重）
- [x] Xcode 编译通过（Xcode 27.3，模拟器 + 真机 SDK 均 BUILD SUCCEEDED，无报错无告警）
- [ ] 真机签名安装与扫码 / 拍照 / 传输全链路联调（需连接 iPhone）
