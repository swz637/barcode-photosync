# Mac 菜单栏控制器

这个 AppKit 菜单栏应用负责管理 `mac_receiver.py` 的 launchd 服务，菜单中提供：

- **一键重启接收服务**：停止旧进程，重新读取 LaunchAgent 与脚本并启动
- 启动 / 停止接收服务
- 显示 iPhone 连接 IP 与端口，复制 IP
- 更改 / 打开照片保存文件夹
- 查看接收日志

## 构建

需要 macOS 与 Xcode Command Line Tools：

```bash
cd mac-receiver/controller
bash build.sh
```

生成文件在 `build/条码照片同步.app`。

## 发布版（自包含，供他人下载即用）

发布版把接收器打包进 App，安装者**无需安装 Python**，首次打开会自动生成
`~/Library/LaunchAgents/com.swz637.barcode-photosync.receiver.plist`
并启动服务（App 移动位置后也会自动更新路径）。构建步骤：

```bash
# 1. 用 PyInstaller 把接收脚本打成独立可执行（onedir）
cd mac-receiver
python3 -m pip install pyinstaller
pyinstaller --noconfirm --clean --onedir --name mac_receiver mac_receiver.py

# 2. 构建控制器并嵌入接收器
cd controller
RECEIVER_DIST="$PWD/../dist/mac_receiver" bash build.sh
```

GitHub Actions（`.github/workflows/release.yml`）在推送 `v*` 标签时自动执行
以上步骤并发布 Release，详见 `docs/下载与安装.md`。

> 若跳过第 1 步直接运行 `build.sh`，得到的是开发版控制器：不内嵌接收器，
> 沿用本机已有的 launchd 配置（即下文 `launchd/` 模板方式）。

`launchd/` 内的两个 plist 是开发机手动部署用的 LaunchAgent 模板，内含绝对路径；换机器或换用户名时需要相应修改。发布版 App 不再依赖这些模板。菜单栏控制器的命令行入口也支持 `--restart`，与菜单中的「一键重启接收服务」执行相同动作。
