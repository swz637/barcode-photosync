import Foundation
import Network
import UIKit

/// 上传调度中心：串行上传、失败重试、网络监听、后台续传
final class TransferManager {

    static let shared = TransferManager()
    /// 网络可用性变化
    static let connectionDidChangeNotification = Notification.Name("TransferManager.connectionDidChange")
    /// 单条任务进度变化，object 为 PhotoTask.id，userInfo["progress"] 为 0~1
    static let progressDidChangeNotification = Notification.Name("TransferManager.progressDidChange")

    private let store = PhotoQueueStore.shared
    private let uploader = UploadService.shared
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "network.monitor")

    private var isProcessing = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var started = false

    private(set) var isNetworkAvailable = true

    private init() {}

    // MARK: - 生命周期

    /// App 启动 / 回到前台调用
    func start() {
        guard !started else {
            resumePending()
            return
        }
        started = true

        store.resetStuckUploading()

        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let available = path.status == .satisfied
            DispatchQueue.main.async {
                let changed = self.isNetworkAvailable != available
                self.isNetworkAvailable = available
                if changed {
                    NotificationCenter.default.post(name: Self.connectionDidChangeNotification, object: nil)
                }
                if available {
                    self.processNext()
                }
            }
        }
        monitor.start(queue: monitorQueue)

        processNext()
    }

    /// 回到前台时继续未完成队列
    func resumePending() {
        store.resetStuckUploading()
        processNext()
    }

    // MARK: - 对外操作

    /// 全部上传：失败与等待的重新排队
    func uploadAll() {
        // 组内仍在 collecting 的照片必须等用户点「开始新组」后才能上传。
        let targets = store.all().filter { $0.status == .waiting || $0.status == .failed }
        for task in targets {
            store.update(id: task.id) {
                $0.status = .waiting
                $0.retryCount = 0
                $0.errorMessage = nil
            }
        }
        processNext()
    }

    /// 立刻重试指定任务
    func upload(id: String) {
        store.update(id: id) {
            $0.status = .waiting
            $0.retryCount = 0
            $0.errorMessage = nil
        }
        processNext()
    }

    /// 一组拍完并开始新组时，把这一整组从 collecting 转入上传队列。
    func uploadGroup(ids: [String]) {
        guard !ids.isEmpty else { return }
        for id in ids {
            store.update(id: id) {
                guard $0.status == .collecting || $0.status == .waiting || $0.status == .failed else { return }
                $0.status = .waiting
                $0.retryCount = 0
                $0.errorMessage = nil
            }
        }
        processNext()
    }

    // MARK: - 调度

    private func processNext() {
        // isProcessing 与后台任务句柄统一只在主线程读写，避免连拍后台保存回调并发调度。
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.processNext() }
            return
        }
        guard !isProcessing else { return }
        guard isNetworkAvailable else { return }
        guard SettingsStore.shared.isConfigured, let baseURL = SettingsStore.shared.baseURL else { return }
        guard let next = store.all().first(where: { $0.status == .waiting }) else {
            endBackgroundTaskIfNeeded()
            return
        }

        isProcessing = true
        beginBackgroundTaskIfNeeded()

        let snapshot = next
        store.update(id: snapshot.id) { $0.status = .uploading }

        uploader.upload(fileURL: snapshot.fileURL,
                        fileName: snapshot.fileName,
                        sha256: snapshot.sha256,
                        source: snapshot.source,
                        captureTime: snapshot.captureTime,
                        groupFolder: snapshot.groupFolder,
                        to: baseURL,
                        progress: { value in
            NotificationCenter.default.post(name: Self.progressDidChangeNotification,
                                            object: snapshot.id,
                                            userInfo: ["progress": value])
        }, completion: { [weak self] result in
            guard let self else { return }
            self.isProcessing = false
            switch result {
            case .success:
                self.handleSuccess(snapshot)
            case .failure(let error):
                self.handleFailure(snapshot, message: error.localizedDescription)
            }
            self.processNext()
        })
    }

    // MARK: - 结果处理

    private func handleSuccess(_ task: PhotoTask) {
        store.update(id: task.id) {
            $0.status = .success
            $0.uploadedTime = Date()
            $0.errorMessage = nil
        }

        // 删除策略：快捷指令来源强制删除；App 来源看设置
        let shouldDelete = task.source == .shortcut || SettingsStore.shared.deleteLocalAfterUpload
        if shouldDelete {
            let deleted = FileStorage.delete(relativePath: task.localPath)
            if deleted {
                store.update(id: task.id) { $0.localDeleted = true }
            }
        }
    }

    private func handleFailure(_ task: PhotoTask, message: String) {
        // 网络不可用不消耗重试次数，等网络恢复后再试
        if !isNetworkAvailable {
            store.update(id: task.id) {
                $0.status = .waiting
                $0.errorMessage = message
            }
            return
        }

        let retryCount = task.retryCount + 1
        if retryCount >= Constants.maxRetryCount {
            store.update(id: task.id) {
                $0.status = .failed
                $0.retryCount = retryCount
                $0.errorMessage = message
            }
            return
        }

        store.update(id: task.id) {
            $0.status = .waiting
            $0.retryCount = retryCount
            $0.errorMessage = message
        }

        let index = min(retryCount - 1, Constants.retryDelays.count - 1)
        let delay = Constants.retryDelays[max(0, index)]
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.processNext()
        }
    }

    // MARK: - 后台任务

    private func beginBackgroundTaskIfNeeded() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "PhotoUpload") { [weak self] in
            self?.endBackgroundTaskIfNeeded()
        }
    }

    private func endBackgroundTaskIfNeeded() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
