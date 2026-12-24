import Foundation

/// 用户设置，UserDefaults 持久化
final class SettingsStore {

    static let shared = SettingsStore()
    static let captureGroupingDidChangeNotification = Notification.Name("SettingsStore.captureGroupingDidChange")

    private let defaults = UserDefaults.standard

    private enum Key {
        static let macHost = "settings.macHost"
        static let macPort = "settings.macPort"
        static let compressBeforeUpload = "settings.compressBeforeUpload"
        static let deleteLocalAfterUpload = "settings.deleteLocalAfterUpload"
        static let autoCopyBarcode = "settings.autoCopyBarcode"
        static let captureGroupingEnabled = "settings.captureGroupingEnabled"
    }

    private init() {
        defaults.register(defaults: [
            Key.macPort: Constants.defaultMacPort,
            Key.compressBeforeUpload: false,
            Key.deleteLocalAfterUpload: false,
            Key.autoCopyBarcode: true,
            Key.captureGroupingEnabled: false
        ])
    }

    // MARK: - Mac 服务器

    var macHost: String {
        get { (defaults.string(forKey: Key.macHost) ?? "").trimmingCharacters(in: .whitespaces) }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: Key.macHost) }
    }

    var macPort: Int {
        get {
            let value = defaults.integer(forKey: Key.macPort)
            return value > 0 ? value : Constants.defaultMacPort
        }
        set { defaults.set(newValue, forKey: Key.macPort) }
    }

    /// 是否已填写 Mac 地址
    var isConfigured: Bool { !macHost.isEmpty }

    /// 上传基地址，如 http://192.168.1.10:8765
    var baseURL: URL? {
        guard isConfigured else { return nil }
        var host = macHost
        if !host.lowercased().hasPrefix("http") {
            host = "http://" + host
        }
        guard var components = URLComponents(string: host) else { return nil }
        components.port = macPort
        return components.url
    }

    // MARK: - 上传

    /// 相册导入 / 快捷指令图片是否压缩；默认关闭并保留原文件，相机成片始终保留原始 JPEG。
    var compressBeforeUpload: Bool {
        get { defaults.bool(forKey: Key.compressBeforeUpload) }
        set { defaults.set(newValue, forKey: Key.compressBeforeUpload) }
    }

    /// 上传成功后删除 App 内本地副本（快捷指令来源始终删除）
    var deleteLocalAfterUpload: Bool {
        get { defaults.bool(forKey: Key.deleteLocalAfterUpload) }
        set { defaults.set(newValue, forKey: Key.deleteLocalAfterUpload) }
    }

    // MARK: - 拍照

    /// 分组拍照默认关闭：关闭时逐张直接上传，不发送 groupFolder。
    var captureGroupingEnabled: Bool {
        get { defaults.bool(forKey: Key.captureGroupingEnabled) }
        set {
            guard defaults.bool(forKey: Key.captureGroupingEnabled) != newValue else { return }
            defaults.set(newValue, forKey: Key.captureGroupingEnabled)
            NotificationCenter.default.post(name: Self.captureGroupingDidChangeNotification, object: nil)
        }
    }

    // MARK: - 扫码

    /// 识别后自动复制到剪贴板
    var autoCopyBarcode: Bool {
        get { defaults.bool(forKey: Key.autoCopyBarcode) }
        set { defaults.set(newValue, forKey: Key.autoCopyBarcode) }
    }
}
