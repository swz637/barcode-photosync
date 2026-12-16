import Foundation

/// 上传队列持久化：Documents/queue.json
final class PhotoQueueStore {

    static let shared = PhotoQueueStore()
    /// 队列发生任何变化都会发出，主线程
    static let didChangeNotification = Notification.Name("PhotoQueueStore.didChange")

    private let accessQueue = DispatchQueue(label: "photo.queue.store")
    private var tasks: [PhotoTask] = []

    private var fileURL: URL {
        FileStorage.documentsURL.appendingPathComponent("queue.json")
    }

    private init() {
        load()
    }

    // MARK: - 读

    /// 按创建时间倒序
    func all() -> [PhotoTask] {
        accessQueue.sync { tasks.sorted { $0.createTime > $1.createTime } }
    }

    func task(id: String) -> PhotoTask? {
        accessQueue.sync { tasks.first { $0.id == id } }
    }

    func count() -> Int {
        accessQueue.sync { tasks.count }
    }

    func isFull() -> Bool {
        count() >= Constants.queueLimit
    }

    // MARK: - 写

    /// 入队，返回是否成功（超出上限返回 false）
    @discardableResult
    func add(_ task: PhotoTask) -> Bool {
        var added = false
        accessQueue.sync {
            guard tasks.count < Constants.queueLimit else { return }
            tasks.append(task)
            added = true
        }
        if added {
            persist()
            notifyChange()
        }
        return added
    }

    func update(id: String, mutate: (inout PhotoTask) -> Void) {
        var changed = false
        accessQueue.sync {
            guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
            mutate(&tasks[index])
            changed = true
        }
        if changed {
            persist()
            notifyChange()
        }
    }

    /// 删除记录，deleteFiles 为真时同步删除原图与缩略图
    func remove(ids: [String], deleteFiles: Bool) {
        var removed: [PhotoTask] = []
        accessQueue.sync {
            removed = tasks.filter { ids.contains($0.id) }
            tasks.removeAll { ids.contains($0.id) }
        }
        if deleteFiles {
            for task in removed {
                FileStorage.delete(relativePath: task.localPath)
                FileStorage.delete(relativePath: task.thumbnailPath)
            }
        }
        persist()
        notifyChange()
    }

    /// 清空已完成记录，同时删除缩略图
    func clearCompleted() {
        var removed: [PhotoTask] = []
        accessQueue.sync {
            removed = tasks.filter { $0.status == .success }
            tasks.removeAll { $0.status == .success }
        }
        for task in removed {
            FileStorage.delete(relativePath: task.thumbnailPath)
        }
        persist()
        notifyChange()
    }

    /// App 启动时把残留的 uploading 复位为 waiting
    func resetStuckUploading() {
        var changed = false
        accessQueue.sync {
            for index in tasks.indices where tasks[index].status == .uploading {
                tasks[index].status = .waiting
                changed = true
            }
        }
        if changed {
            persist()
            notifyChange()
        }
    }

    /// 因达到上限而被丢弃的旧记录清理（保留缩略图，不删原图）
    func trimOverflow() {
        var overflow: [PhotoTask] = []
        accessQueue.sync {
            guard tasks.count > Constants.queueLimit else { return }
            let sorted = tasks.sorted { $0.createTime < $1.createTime }
            let extra = sorted.prefix(tasks.count - Constants.queueLimit)
            overflow = Array(extra)
            let ids = Set(overflow.map { $0.id })
            tasks.removeAll { ids.contains($0.id) }
        }
        guard !overflow.isEmpty else { return }
        for task in overflow {
            FileStorage.delete(relativePath: task.thumbnailPath)
        }
        persist()
        notifyChange()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([PhotoTask].self, from: data) {
            tasks = decoded
        } else {
            // 文件损坏：备份后重建空队列，避免崩溃
            let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupted.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            tasks = []
        }
    }

    private func persist() {
        let snapshot = accessQueue.sync { tasks }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 持久化失败不阻断主流程
            assertionFailure("队列持久化失败: \(error)")
        }
    }

    private func notifyChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: PhotoQueueStore.didChangeNotification, object: nil)
        }
    }
}
