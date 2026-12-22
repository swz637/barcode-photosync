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

`launchd/` 内的两个 plist 是当前 Mac 用户的 LaunchAgent 配置，内含绝对路径；换机器或换用户名时需要相应修改。菜单栏控制器的命令行入口也支持 `--restart`，与菜单中的「一键重启接收服务」执行相同动作。
