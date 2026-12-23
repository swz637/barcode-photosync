import AppKit
import Darwin
import Foundation

private let serviceLabel = "com.swz637.barcode-photosync.receiver"
private let servicePort = 8765
private let photoFolderConfigKey = "saveDir"

func photoSyncConfigURL() -> URL {
    if let override = ProcessInfo.processInfo.environment["PHOTOSYNC_CONFIG_PATH"],
       !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
            .standardizedFileURL
    }
    return FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/BarcodePhotoSync/config.json")
}

func defaultPhotoFolderURL() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Pictures/iPhoneSync", isDirectory: true)
        .standardizedFileURL
}

enum PhotoFolderError: LocalizedError {
    case notDirectory(String)
    case notWritable(String)

    var errorDescription: String? {
        switch self {
        case .notDirectory(let path):
            return "所选位置不是文件夹：\(path)"
        case .notWritable(let path):
            return "没有写入权限：\(path)"
        }
    }
}

enum PhotoFolderConfiguration {
    static var currentURL: URL {
        guard let data = try? Data(contentsOf: photoSyncConfigURL()),
              let object = try? JSONSerialization.jsonObject(with: data),
              let config = object as? [String: Any],
              let raw = config[photoFolderConfigKey] as? String else {
            return defaultPhotoFolderURL()
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultPhotoFolderURL() }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    }

    static func save(_ directory: URL) throws {
        let fileManager = FileManager.default
        let normalized = directory.standardizedFileURL

        if !fileManager.fileExists(atPath: normalized.path) {
            try fileManager.createDirectory(
                at: normalized,
                withIntermediateDirectories: true
            )
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: normalized.path,
            isDirectory: &isDirectory
        ), isDirectory.boolValue else {
            throw PhotoFolderError.notDirectory(normalized.path)
        }
        guard fileManager.isWritableFile(atPath: normalized.path) else {
            throw PhotoFolderError.notWritable(normalized.path)
        }

        let configURL = photoSyncConfigURL()
        try fileManager.createDirectory(
            at: configURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONSerialization.data(
            withJSONObject: [photoFolderConfigKey: normalized.path],
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: configURL, options: .atomic)
    }

    static func reset() throws {
        let configURL = photoSyncConfigURL()
        if FileManager.default.fileExists(atPath: configURL.path) {
            try FileManager.default.removeItem(at: configURL)
        }
    }
}

struct CommandResult {
    let exitCode: Int32
    let output: String
}

func runProcess(_ executable: String, _ arguments: [String]) -> CommandResult {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe

    do {
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(
            exitCode: process.terminationStatus,
            output: String(data: data, encoding: .utf8) ?? ""
        )
    } catch {
        return CommandResult(exitCode: 127, output: error.localizedDescription)
    }
}

enum ServiceState: Equatable {
    case running
    case starting
    case stopped

    var description: String {
        switch self {
        case .running: return "运行中"
        case .starting: return "正在启动"
        case .stopped: return "已停止"
        }
    }
}

final class ServiceManager {
    let uid: uid_t = getuid()
    let domain: String
    let target: String
    let plistPath: String

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        domain = "gui/\(uid)"
        target = "\(domain)/\(serviceLabel)"
        plistPath = home
            .appendingPathComponent("Library/LaunchAgents/\(serviceLabel).plist")
            .path
    }

    private func launchctl(_ arguments: [String]) -> CommandResult {
        runProcess("/bin/launchctl", arguments)
    }

    func isHealthy() -> Bool {
        let result = runProcess(
            "/usr/bin/curl",
            [
                "--noproxy", "*",
                "--fail", "--silent", "--max-time", "1",
                "http://127.0.0.1:\(servicePort)/ping",
            ]
        )
        return result.exitCode == 0 && result.output.contains("\"pong\"")
    }

    func probe() -> (state: ServiceState, loaded: Bool, raw: String) {
        let result = launchctl(["print", target])
        guard result.exitCode == 0 else {
            return (.stopped, false, result.output)
        }

        let lines = result.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let hasPID = lines.contains { line in
            guard line.hasPrefix("pid = ") else { return false }
            return Int(line.dropFirst("pid = ".count)) != nil
        }
        guard hasPID else {
            return (.starting, true, result.output)
        }
        return (isHealthy() ? .running : .starting, true, result.output)
    }

    func start() -> CommandResult {
        let install = ensureInstalled()
        if let error = install.error {
            return CommandResult(exitCode: 1, output: error)
        }

        let enabled = launchctl(["enable", target])
        guard enabled.exitCode == 0 else { return enabled }

        if probe().loaded {
            return launchctl(["kickstart", "-k", target])
        }

        let bootstrapped = launchctl(["bootstrap", domain, plistPath])
        if bootstrapped.exitCode != 0 && probe().loaded {
            return launchctl(["kickstart", "-k", target])
        }
        return bootstrapped
    }

    func stop() -> CommandResult {
        let disabled = launchctl(["disable", target])
        guard disabled.exitCode == 0 else { return disabled }

        guard probe().loaded else {
            return CommandResult(exitCode: 0, output: "")
        }
        return launchctl(["bootout", target])
    }

    func startAndWait(timeout: TimeInterval = 6) -> CommandResult {
        let result = start()
        if result.exitCode != 0 {
            if probe().state == .running {
                return CommandResult(exitCode: 0, output: result.output)
            }
            return result
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if probe().state == .running {
                return CommandResult(exitCode: 0, output: result.output)
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return CommandResult(
            exitCode: 2,
            output: "等待接收服务启动超时。\n\(result.output)"
        )
    }

    func stopAndWait(timeout: TimeInterval = 5) -> CommandResult {
        let result = stop()
        if result.exitCode != 0 && probe().loaded {
            return result
        }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !probe().loaded {
                return CommandResult(exitCode: 0, output: result.output)
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return CommandResult(
            exitCode: 2,
            output: "等待接收服务停止超时。\n\(result.output)"
        )
    }

    /// 完整 bootout + bootstrap，让 launchd 重新读取磁盘上的最新脚本路径。
    func restartAndWait(timeout: TimeInterval = 8) -> CommandResult {
        if probe().loaded {
            let stopped = stopAndWait()
            if stopped.exitCode != 0 {
                return stopped
            }
        }
        return startAndWait(timeout: timeout)
    }
}

// MARK: - 自包含安装：LaunchAgent 指向 App 内置的接收器

extension ServiceManager {
    /// App 包内打包的接收器可执行文件（PyInstaller onedir 产物）。
    var bundledReceiverURL: URL? {
        let candidate = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/mac-receiver/mac_receiver")
        guard FileManager.default.isExecutableFile(atPath: candidate.path) else {
            return nil
        }
        return candidate
    }

    var logsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/BarcodePhotoSync", isDirectory: true)
    }

    private func desiredPlist() -> [String: Any]? {
        guard let receiver = bundledReceiverURL else { return nil }
        return [
            "Label": serviceLabel,
            "ProgramArguments": [receiver.path],
            "WorkingDirectory": receiver.deletingLastPathComponent().path,
            "EnvironmentVariables": ["PYTHONUNBUFFERED": "1"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ProcessType": "Background",
            "ThrottleInterval": 10,
            "StandardOutPath": logsDirectory
                .appendingPathComponent("receiver.stdout.log").path,
            "StandardErrorPath": logsDirectory
                .appendingPathComponent("receiver.stderr.log").path,
        ]
    }

    /// 确保 ~/Library/LaunchAgents 中的 plist 指向本 App 内置接收器。
    /// 首次安装、App 被移动或路径过期时重写 plist（先 bootout 旧服务）。
    /// changed 表示 plist 是新写入或已更新，调用方可据此自动启动服务。
    @discardableResult
    func ensureInstalled() -> (changed: Bool, error: String?) {
        let plistURL = URL(fileURLWithPath: plistPath)

        guard let dict = desiredPlist() else {
            // 源码开发模式（未打包接收器）：沿用磁盘上已有的服务配置。
            if FileManager.default.fileExists(atPath: plistPath) {
                return (false, nil)
            }
            return (false, """
            App 内未找到打包的接收器，且本机没有已安装的服务配置。
            请使用 Releases 页面下载的完整安装包；\
            或按 mac-receiver/README.md 手动部署 Python 接收脚本。
            """)
        }

        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: dict, format: .xml, options: 0
            )
            if let existing = try? Data(contentsOf: plistURL), existing == data {
                return (false, nil)
            }
            if probe().loaded {
                _ = launchctl(["bootout", target])
            }
            try FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try FileManager.default.createDirectory(
                at: logsDirectory, withIntermediateDirectories: true
            )
            try data.write(to: plistURL, options: .atomic)
            return (true, nil)
        } catch {
            return (false, "写入服务配置失败：\(error.localizedDescription)")
        }
    }
}

func primaryIPv4Address() -> String? {
    var firstAddress: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&firstAddress) == 0, let first = firstAddress else {
        return nil
    }
    defer { freeifaddrs(firstAddress) }

    var addresses: [String: String] = [:]
    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let current = cursor {
        let interface = current.pointee
        cursor = interface.ifa_next

        guard let address = interface.ifa_addr,
              address.pointee.sa_family == UInt8(AF_INET) else {
            continue
        }
        let flags = Int32(interface.ifa_flags)
        guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else {
            continue
        }

        let name = String(cString: interface.ifa_name)
        if name.hasPrefix("utun") || name.hasPrefix("bridge") ||
            name.hasPrefix("awdl") || name.hasPrefix("llw") ||
            name.hasPrefix("anpi") {
            continue
        }

        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let error = getnameinfo(
            address,
            socklen_t(address.pointee.sa_len),
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST
        )
        if error == 0 {
            addresses[name] = String(cString: host)
        }
    }

    if let en0 = addresses["en0"] {
        return en0
    }
    return addresses.sorted { $0.key < $1.key }.first?.value
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let manager = ServiceManager()
    private let menu = NSMenu()
    private var statusItem: NSStatusItem!
    private var state: ServiceState = .stopped
    private var ipAddress: String?
    private var refreshTimer: Timer?
    private var pendingAction: PendingAction?
    private var transientMessage: String?
    private var isMenuOpen = false
    private var photoDirectory = PhotoFolderConfiguration.currentURL

    private enum PendingAction {
        case starting
        case stopping
        case restarting
    }

    private var abbreviatedPhotoDirectory: String {
        (photoDirectory.path as NSString).abbreviatingWithTildeInPath
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        menu.autoenablesItems = false
        menu.delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = menu
        refreshState()

        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            self?.refreshState()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer

        // 首次启动（或 App 位置变化）时安装服务配置并自动拉起接收服务。
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let install = self.manager.ensureInstalled()
            guard install.error == nil, install.changed else { return }
            let result = self.manager.startAndWait()
            DispatchQueue.main.async {
                self.refreshState()
                if result.exitCode != 0 {
                    self.showError(title: "无法自动启动接收服务", detail: result.output)
                } else {
                    self.flash("接收服务已就绪")
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
    }

    private func refreshState() {
        guard pendingAction == nil, !isMenuOpen else { return }
        state = manager.probe().state
        ipAddress = primaryIPv4Address()
        photoDirectory = PhotoFolderConfiguration.currentURL
        updateStatusButton()
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }

        let symbol: String
        let tint: NSColor
        if pendingAction != nil {
            symbol = "…"
            tint = .systemOrange
        } else {
            switch state {
            case .running:
                symbol = "●"
                tint = .systemGreen
            case .stopped:
                symbol = "○"
                tint = .secondaryLabelColor
            case .starting:
                symbol = "…"
                tint = .systemOrange
            }
        }

        let title = NSMutableAttributedString(
            string: "照片同步 ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor,
            ]
        )
        title.append(NSAttributedString(
            string: symbol,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: tint,
            ]
        ))
        if transientMessage != nil {
            title.append(NSAttributedString(
                string: " ✓",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                    .foregroundColor: NSColor.systemGreen,
                ]
            ))
        }
        button.attributedTitle = title
        button.image = NSImage(
            systemSymbolName: "photo.on.rectangle",
            accessibilityDescription: "照片同步接收服务"
        )
        button.imagePosition = .imageLeading
        button.image?.isTemplate = true

        if let transientMessage {
            button.toolTip = transientMessage
            button.setAccessibilityLabel(transientMessage)
        } else {
            button.toolTip = "照片接收服务：\(state.description)"
            button.setAccessibilityLabel("照片接收服务：\(state.description)")
        }
    }

    private func flash(_ message: String) {
        transientMessage = message
        updateStatusButton()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.transientMessage = nil
            self?.updateStatusButton()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if pendingAction == nil {
            state = manager.probe().state
            ipAddress = primaryIPv4Address()
        }
        photoDirectory = PhotoFolderConfiguration.currentURL
        updateStatusButton()
        rebuild(menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        refreshState()
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle: String
        switch pendingAction {
        case .starting: statusTitle = "接收服务：正在启动…"
        case .stopping: statusTitle = "接收服务：正在停止…"
        case .restarting: statusTitle = "接收服务：正在重启…"
        case nil: statusTitle = "接收服务：\(state.description)"
        }
        menu.addItem(headerItem(statusTitle))

        if let ipAddress {
            menu.addItem(headerItem("iPhone 连接：\(ipAddress)    端口：\(servicePort)"))
        } else {
            menu.addItem(headerItem("未检测到局域网 IPv4 地址"))
        }
        menu.addItem(headerItem("照片保存：\(abbreviatedPhotoDirectory)"))
        menu.addItem(.separator())

        if pendingAction != nil {
            let title: String
            switch pendingAction {
            case .starting: title = "正在启动…"
            case .stopping: title = "正在停止…"
            case .restarting: title = "正在重启…"
            case nil: title = ""
            }
            let item = actionItem(title: title, action: nil, symbol: "hourglass")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            menu.addItem(actionItem(
                title: "一键重启接收服务",
                action: #selector(restartService),
                symbol: "arrow.clockwise.circle.fill"
            ))

            if state == .running || state == .starting {
                menu.addItem(actionItem(
                    title: "停止接收服务",
                    action: #selector(stopService),
                    symbol: "stop.circle.fill"
                ))
            } else {
                menu.addItem(actionItem(
                    title: "启动接收服务",
                    action: #selector(startService),
                    symbol: "play.circle.fill"
                ))
            }
        }

        let copyItem = actionItem(
            title: ipAddress.map { "复制 IP 地址（\($0)）" } ?? "复制 IP 地址",
            action: #selector(copyIPAddress),
            symbol: "doc.on.doc"
        )
        copyItem.isEnabled = ipAddress != nil
        menu.addItem(copyItem)

        menu.addItem(.separator())
        menu.addItem(actionItem(
            title: "更改照片文件夹…",
            action: #selector(choosePhotoFolder),
            symbol: "folder.badge.gearshape"
        ))
        let resetFolder = actionItem(
            title: "恢复默认照片文件夹",
            action: #selector(resetPhotoFolder),
            symbol: "arrow.uturn.backward"
        )
        resetFolder.isEnabled = photoDirectory.path != defaultPhotoFolderURL().path
        menu.addItem(resetFolder)
        menu.addItem(actionItem(
            title: "打开照片文件夹",
            action: #selector(openPhotoFolder),
            symbol: "folder"
        ))
        menu.addItem(.separator())
        menu.addItem(actionItem(
            title: "查看接收日志",
            action: #selector(openLog),
            symbol: "doc.text"
        ))
        menu.addItem(actionItem(
            title: "刷新状态",
            action: #selector(manualRefresh),
            symbol: "arrow.clockwise"
        ))
        menu.addItem(.separator())
        menu.addItem(actionItem(
            title: "退出控制器（不改变服务状态）",
            action: #selector(quitController),
            symbol: "power"
        ))
    }

    private func headerItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem()
        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.menuFont(ofSize: 13),
                .foregroundColor: NSColor.labelColor,
            ]
        )
        item.isEnabled = true
        return item
    }

    private func actionItem(
        title: String,
        action: Selector?,
        symbol: String
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: nil
        )
        return item
    }

    @objc private func startService() {
        guard pendingAction == nil else { return }
        pendingAction = .starting
        updateStatusButton()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.manager.startAndWait()
            DispatchQueue.main.async {
                self.pendingAction = nil
                self.refreshState()
                if result.exitCode != 0 {
                    self.showError(title: "无法启动接收服务", detail: result.output)
                } else {
                    self.flash("已启动")
                }
            }
        }
    }

    @objc private func stopService() {
        guard pendingAction == nil else { return }
        pendingAction = .stopping
        updateStatusButton()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.manager.stopAndWait()
            DispatchQueue.main.async {
                self.pendingAction = nil
                self.refreshState()
                if result.exitCode != 0 {
                    self.showError(title: "无法停止接收服务", detail: result.output)
                } else {
                    self.flash("已停止")
                }
            }
        }
    }

    @objc private func restartService() {
        guard pendingAction == nil else { return }
        pendingAction = .restarting
        updateStatusButton()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.manager.restartAndWait()
            DispatchQueue.main.async {
                self.pendingAction = nil
                self.refreshState()
                if result.exitCode != 0 {
                    self.showError(title: "无法重启接收服务", detail: result.output)
                } else {
                    self.flash("已重启")
                }
            }
        }
    }

    @objc private func copyIPAddress() {
        guard let ipAddress else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(ipAddress, forType: .string)
        flash("已复制 \(ipAddress)")
    }

    @objc private func openPhotoFolder() {
        let folder = photoDirectory
        try? FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(folder)
    }

    @objc private func choosePhotoFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "选择照片保存文件夹"
        panel.message = "选择接收照片的保存位置。已保存的照片不会被移动。"
        panel.prompt = "选择此文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = photoDirectory

        guard panel.runModal() == .OK, let selected = panel.url else { return }
        applyPhotoFolder(selected, successMessage: "照片文件夹已更新")
    }

    @objc private func resetPhotoFolder() {
        applyPhotoFolder(defaultPhotoFolderURL(), successMessage: "已恢复默认文件夹")
    }

    private func applyPhotoFolder(_ url: URL, successMessage: String) {
        do {
            try PhotoFolderConfiguration.save(url)
            photoDirectory = PhotoFolderConfiguration.currentURL
            updateStatusButton()
            flash(successMessage)
        } catch {
            showError(title: "无法保存照片文件夹设置", detail: error.localizedDescription)
        }
    }

    @objc private func openLog() {
        let log = URL(
            fileURLWithPath: NSHomeDirectory()
        ).appendingPathComponent("Library/Logs/BarcodePhotoSync/receiver.stdout.log")
        if FileManager.default.fileExists(atPath: log.path) {
            NSWorkspace.shared.open(log)
        } else {
            NSWorkspace.shared.open(log.deletingLastPathComponent())
        }
    }

    @objc private func manualRefresh() {
        guard pendingAction == nil else { return }
        state = manager.probe().state
        ipAddress = primaryIPv4Address()
        photoDirectory = PhotoFolderConfiguration.currentURL
        updateStatusButton()
        flash("状态已刷新")
    }

    @objc private func quitController() {
        NSApp.terminate(nil)
    }

    private func showError(title: String, detail: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        alert.addButton(withTitle: "好")
        alert.runModal()
    }
}

func printToStderr(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

func runCommandLine() -> Int32 {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first else {
        printToStderr("用法：BarcodePhotoSyncControl [--status|--start|--stop|--restart|--photo-folder|--set-photo-folder PATH|--reset-photo-folder]")
        return 64
    }

    let manager = ServiceManager()
    switch command {
    case "--status":
        let state = manager.probe().state
        print("接收服务：\(state.description)")
        print("端口：\(servicePort)")
        print("IP：\(primaryIPv4Address() ?? "未检测到")")
        print("照片文件夹：\(PhotoFolderConfiguration.currentURL.path)")
        return state == .running ? 0 : 1

    case "--photo-folder":
        print(PhotoFolderConfiguration.currentURL.path)
        return 0

    case "--set-photo-folder":
        guard args.count >= 2, !args[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            printToStderr("用法：BarcodePhotoSyncControl --set-photo-folder <文件夹路径>")
            return 64
        }
        let rawPath = (args[1] as NSString).expandingTildeInPath
        let folder = URL(fileURLWithPath: rawPath, isDirectory: true).standardizedFileURL
        do {
            try PhotoFolderConfiguration.save(folder)
            print("照片文件夹已设置为：\(PhotoFolderConfiguration.currentURL.path)")
            return 0
        } catch {
            printToStderr(error.localizedDescription)
            return 1
        }

    case "--reset-photo-folder":
        do {
            try PhotoFolderConfiguration.reset()
            print("已恢复默认照片文件夹：\(PhotoFolderConfiguration.currentURL.path)")
            return 0
        } catch {
            printToStderr(error.localizedDescription)
            return 1
        }

    case "--start":
        let result = manager.startAndWait()
        if result.exitCode == 0 {
            print("接收服务已启动")
            return 0
        }
        printToStderr(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        return 1

    case "--stop":
        let result = manager.stopAndWait()
        if result.exitCode == 0 {
            print("接收服务已停止")
            return 0
        }
        printToStderr(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        return 1

    case "--restart":
        let result = manager.restartAndWait()
        if result.exitCode == 0 {
            print("接收服务已重启")
            return 0
        }
        printToStderr(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        return 1

    case "--help", "-h":
        print("BarcodePhotoSyncControl：条码照片同步接收服务的菜单栏控制器")
        print("  --status              查看状态（运行中退出码为 0）")
        print("  --start               启动接收服务")
        print("  --stop                停止接收服务，并阻止登录时自动启动")
        print("  --restart             一键重启接收服务")
        print("  --photo-folder        显示当前照片保存文件夹")
        print("  --set-photo-folder P  设置照片保存文件夹")
        print("  --reset-photo-folder  恢复默认照片保存文件夹")
        return 0

    default:
        printToStderr("未知参数：\(command)")
        return 64
    }
}

if CommandLine.arguments.count > 1 {
    exit(runCommandLine())
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
