import Foundation

/// 扫码历史（UserDefaults，最多 Constants.historyLimit 条）
final class ScanHistoryStore {

    static let shared = ScanHistoryStore()
    static let didChangeNotification = Notification.Name("ScanHistoryStore.didChange")

    private let key = "scan.history"
    private let defaults = UserDefaults.standard

    private init() {}

    func all() -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    /// 新记录置顶；已存在的条码前移不重复
    func add(_ code: String) {
        var list = all()
        list.removeAll { $0 == code }
        list.insert(code, at: 0)
        if list.count > Constants.historyLimit {
            list = Array(list.prefix(Constants.historyLimit))
        }
        defaults.set(list, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func clear() {
        defaults.removeObject(forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
