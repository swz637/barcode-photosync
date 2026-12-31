import Foundation

/// 上传队列持久化：Documents/queue.json
/// 内存队列在 accessQueue 上同步更新（调用方立即读到最新状态）。
/// queue.json 原子写入与文件删除在后台串行执行，并对连续变更做合并：
/// 磁盘写得慢时只落最新快照，不积压过期写入，也不会出现旧快照覆盖新快照。
final class PhotoQueueStore {

    static let shared = PhotoQueueStore()
    /// 队列发生任何变化都会发出，主线程（短时间内的连续变更会合并为一次）
    static let didChangeNotification = Notification.Name("PhotoQueueStore.didChange")

    private let accessQueue = DispatchQueue(label: "photo.queue.store")
    private let ioQueue = DispatchQueue(label: "photo.queue.io", qos: .userInitiated)
    private var tasks: [PhotoTask] = []

    // 以下三个字段仅在 accessQueue 内读写
    private var notificationScheduled = false
    private var latestPendingSnapshot: [PhotoTask]?
    private var pendingFileDeletions: [String] = []
    private var persistLoopScheduled = false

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
        let added: Bool = accessQueue.sync {
            guard tasks.count < Constants.queueLimit else { return false }
            tasks.append(task)
            schedulePersistLocked()
            return true
        }
        if added { notifyChange() }
        return added
    }

    func update(id: String, mutate: (inout PhotoTask) -> Void) {
        let changed: Bool = accessQueue.sync {
            guard let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
            mutate(&tasks[index])
            schedulePersistLocked()
            return true
        }
        if changed { notifyChange() }
    }

    /// 删除记录，deleteFiles 为真时一并清理原图与缩略图（文件删除在后台按序执行）
    func remove(ids: [String], deleteFiles: Bool) {
        let idSet = Set(ids)
        accessQueue.sync {
            let removed = tasks.filter { idSet.contains($0.id) }
            tasks.removeAll { idSet.contains($0.id) }
            if deleteFiles {
                for task in removed {
                    pendingFileDeletions.append(task.localPath)
                    if let thumb = task.thumbnailPath {
                        pendingFileDeletions.append(thumb)
                    }
                }
            }
            schedulePersistLocked()
        }
        notifyChange()
    }

    /// 清空已完成记录，同时删除缩略图
    func clearCompleted() {
        accessQueue.sync {
            let removed = tasks.filter { $0.status == .success }
            tasks.removeAll { $0.status == .success }
            for task in removed {
                if let thumb = task.thumbnailPath {
                    pendingFileDeletions.append(thumb)
                }
            }
            schedulePersistLocked()
        }
        notifyChange()
    }

    /// App 启动时把残留的 uploading 复位为 waiting
    func resetStuckUploading() {
        let changed: Bool = accessQueue.sync {
            var didChange = false
            for index in tasks.indices where tasks[index].status == .uploading {
                tasks[index].status = .waiting
                didChange = true
            }
            if didChange {
                schedulePersistLocked()
            }
            return didChange
        }
        if changed { notifyChange() }
    }

    /// 因达到上限而被丢弃的旧记录清理（保留缩略图，不删原图）
    func trimOverflow() {
        let didTrim: Bool = accessQueue.sync {
            guard tasks.count > Constants.queueLimit else { return false }
            let sorted = tasks.sorted { $0.createTime < $1.createTime }
            let overflow = Array(sorted.prefix(tasks.count - Constants.queueLimit))
            let ids = Set(overflow.map { $0.id })
            tasks.removeAll { ids.contains($0.id) }
            for task in overflow {
                if let thumb = task.thumbnailPath {
                    pendingFileDeletions.append(thumb)
                }
            }
            schedulePersistLocked()
            return true
        }
        if didTrim { notifyChange() }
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

    /// 只能在 accessQueue.sync 内调用。只负责标记最新快照并保证最多一个 drain 循环在后台运行。
    private func schedulePersistLocked() {
        latestPendingSnapshot = tasks
        guard !persistLoopScheduled else { return }
        persistLoopScheduled = true
        ioQueue.async { [weak self] in
            self?.drainPersistenceLoop()
        }
    }

    /// 在串行 ioQueue 上运行。每一轮只在 accessQueue 内极短暂地取走「最新快照 + 待删路径」，
    /// 磁盘写入在锁外完成，不阻塞内存读写；连续变更会自动合并为一次实际写盘。
    private func drainPersistenceLoop() {
        while true {
            let batch: (snapshot: [PhotoTask]?, deletions: [String])? = accessQueue.sync {
                guard latestPendingSnapshot != nil || !pendingFileDeletions.isEmpty else {
                    persistLoopScheduled = false
                    return nil
                }
                let item = (latestPendingSnapshot, pendingFileDeletions)
                latestPendingSnapshot = nil
                pendingFileDeletions = []
                return item
            }
            guard let batch else { return }

            if let snapshot = batch.snapshot {
                writeSnapshot(snapshot)
            }
            if !batch.deletions.isEmpty {
                for path in batch.deletions where !path.isEmpty {
                    FileStorage.delete(relativePath: path)
                }
            }
        }
    }

    private func writeSnapshot(_ snapshot: [PhotoTask]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // 持久化失败不阻断主流程
            assertionFailure("队列持久化失败: \(error)")
        }
    }

    private func notifyChange() {
        let shouldSchedule: Bool = accessQueue.sync {
            if notificationScheduled { return false }
            notificationScheduled = true
            return true
        }
        guard shouldSchedule else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.accessQueue.sync { self.notificationScheduled = false }
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }
}
