import Foundation

/// 用户设置，UserDefaults 持久化
final class SettingsStore {

    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let macHost = "settings.macHost"
        static let macPort = "settings.macPort"
        static let saveToPhotoLibrary = "settings.saveToPhotoLibrary"
        static let autoUploadAfterCapture = "settings.autoUploadAfterCapture"
        static let compressBeforeUpload = "settings.compressBeforeUpload"
        static let deleteLocalAfterUpload = "settings.deleteLocalAfterUpload"
        static let autoCopyBarcode = "settings.autoCopyBarcode"
    }

    private init() {
        defaults.register(defaults: [
            Key.macPort: Constants.defaultMacPort,
            Key.saveToPhotoLibrary: false,
            Key.autoUploadAfterCapture: true,
            Key.compressBeforeUpload: true,
            Key.deleteLocalAfterUpload: false,
            Key.autoCopyBarcode: true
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

    // MARK: - 拍照与上传

    /// 拍照后同时存入系统相册
    var saveToPhotoLibrary: Bool {
        get { defaults.bool(forKey: Key.saveToPhotoLibrary) }
        set { defaults.set(newValue, forKey: Key.saveToPhotoLibrary) }
    }

    /// 拍完自动上传
    var autoUploadAfterCapture: Bool {
        get { defaults.bool(forKey: Key.autoUploadAfterCapture) }
        set { defaults.set(newValue, forKey: Key.autoUploadAfterCapture) }
    }

    /// 上传前压缩
    var compressBeforeUpload: Bool {
        get { defaults.bool(forKey: Key.compressBeforeUpload) }
        set { defaults.set(newValue, forKey: Key.compressBeforeUpload) }
    }

    /// 上传成功后删除本地副本（仅对 App 内拍照生效；快捷指令来源恒为删除）
    var deleteLocalAfterUpload: Bool {
        get { defaults.bool(forKey: Key.deleteLocalAfterUpload) }
        set { defaults.set(newValue, forKey: Key.deleteLocalAfterUpload) }
    }

    // MARK: - 扫码

    /// 识别后自动复制到剪贴板
    var autoCopyBarcode: Bool {
        get { defaults.bool(forKey: Key.autoCopyBarcode) }
        set { defaults.set(newValue, forKey: Key.autoCopyBarcode) }
    }
}
