import Foundation

/// 当前拍照分组：拍照时先进入 collecting 状态，点「开始新组」后整组才进入上传队列。
struct CaptureGroup: Codable, Equatable {
    let id: String
    let number: Int
    let folderName: String
    let createdAt: Date

    var displayName: String { "第 \(number) 组" }
}

final class CaptureGroupStore {

    static let shared = CaptureGroupStore()
    static let didChangeNotification = Notification.Name("CaptureGroupStore.didChange")

    private let defaults = UserDefaults.standard
    private let storageKey = "capture.activeGroup.v1"

    private(set) var currentGroup: CaptureGroup

    private init() {
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(CaptureGroup.self, from: data) {
            currentGroup = saved
        } else {
            currentGroup = Self.makeGroup(number: 1)
            save()
        }
    }

    /// 结束当前组并建立下一组；返回当前组给调用方用于上传。
    @discardableResult
    func startNewGroup() -> CaptureGroup {
        let previous = currentGroup
        currentGroup = Self.makeGroup(number: currentGroup.number + 1)
        save()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        return previous
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(currentGroup) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private static func makeGroup(number: Int, date: Date = Date()) -> CaptureGroup {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: date)
        let folderName = String(format: "Group_%03d_%@", number, stamp)
        return CaptureGroup(id: UUID().uuidString,
                            number: number,
                            folderName: folderName,
                            createdAt: date)
    }
}

/// 分组拍照开关切换时的清理动作。
enum CaptureGroupWorkflow {

    /// 分组拍照关闭后，把遗留的组内待完成照片提交上传并结束该组，
    /// 避免它们永远停在 collecting，也避免重新开启时混入旧组。
    @discardableResult
    static func reconcileIfGroupingDisabled() -> Int {
        guard !SettingsStore.shared.captureGroupingEnabled else { return 0 }

        let collectingTasks = PhotoQueueStore.shared.all().filter { $0.status == .collecting }
        guard !collectingTasks.isEmpty else { return 0 }

        let ids = collectingTasks
            .sorted { $0.createTime < $1.createTime }
            .map { $0.id }
        TransferManager.shared.uploadGroup(ids: ids)
        CaptureGroupStore.shared.startNewGroup()
        return ids.count
    }
}
