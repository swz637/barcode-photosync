import AppIntents
import UIKit
import UniformTypeIdentifiers

/// 快捷指令动作可抛出的错误
enum PhotoUploadIntentError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case noPhotos
    case notConfigured
    case storageFull

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noPhotos:
            return "没有可上传的照片"
        case .notConfigured:
            return "请先打开 App，在「设置」中填写 Mac 地址与端口"
        case .storageFull:
            return "手机存储空间不足，无法写入待传照片"
        }
    }
}

/// 暴露给 iOS 快捷指令：上传照片到 Mac
struct UploadPhotosIntent: AppIntent {

    static var title: LocalizedStringResource = "上传照片到 Mac"
    static var description = IntentDescription("把照片通过局域网上传到已配置的 Mac 文件夹")
    /// 后台执行，不打开 App
    static var openAppWhenRun: Bool = false

    @Parameter(title: "照片", description: "要上传的照片，可多选")
    var photos: [IntentFile]

    @Parameter(title: "压缩后再上传", description: "默认关闭，保留原文件与原文件名；开启后转成 JPEG", default: false)
    var compress: Bool?

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard !photos.isEmpty else { throw PhotoUploadIntentError.noPhotos }

        let settings = SettingsStore.shared
        guard settings.isConfigured, let baseURL = settings.baseURL else {
            throw PhotoUploadIntentError.notConfigured
        }
        if let available = FileStorage.availableDiskSpace(), available < 100 * 1024 * 1024 {
            throw PhotoUploadIntentError.storageFull
        }

        let shouldCompress = compress ?? settings.compressBeforeUpload
        let prepared = prepareTasks(from: photos, compress: shouldCompress)
        let skippedCount = photos.count - prepared.count

        // 先写队列，保证传输 Tab 一定有记录
        var queuedTasks: [PhotoTask] = []
        for task in prepared {
            if PhotoQueueStore.shared.add(task) {
                queuedTasks.append(task)
            }
        }

        // 直接上传（不打开 App），受时间预算与张数限制
        let directTargets = Array(queuedTasks.prefix(Constants.intentMaxDirectUploadCount))
        let deadline = Date().addingTimeInterval(Constants.intentTimeBudget)
        var successCount = 0
        var failedCount = 0

        for task in directTargets {
            if Date() >= deadline { break }
            let success = await uploadDirect(task: task, baseURL: baseURL)
            if success {
                successCount += 1
            } else {
                failedCount += 1
            }
        }

        let pendingCount = queuedTasks.count - successCount - failedCount
        var message = "已上传 \(successCount) 张，排队 \(pendingCount) 张，失败 \(failedCount) 张"
        if skippedCount > 0 {
            message += "；\(skippedCount) 个文件非图片已跳过"
        }
        return .result(dialog: IntentDialog(stringLiteral: message))
    }

    // MARK: - 准备任务

    private func prepareTasks(from files: [IntentFile], compress: Bool) -> [PhotoTask] {
        var tasks: [PhotoTask] = []

        for file in files {
            guard let data = Self.readData(from: file),
                  let image = UIImage(data: data) else {
                continue
            }

            let fallbackExtension = (file.fileURL?.pathExtension).flatMap {
                $0.isEmpty ? nil : $0
            } ?? file.type?.preferredFilenameExtension ?? "jpg"
            let originalName = FileStorage.originalFileName(file.filename,
                                                             fallbackPrefix: "IMG",
                                                             fallbackExtension: fallbackExtension)
            let uploadData: Data
            let uploadName: String
            if compress {
                guard let jpeg = ImageCompressor.encodeJPEG(image, compress: true) else { continue }
                uploadData = jpeg
                uploadName = FileStorage.fileNameByReplacingExtension(originalName, with: "jpg")
            } else {
                // 默认直接使用快捷指令传入的原文件，原文件名、原格式上传。
                uploadData = data
                uploadName = originalName
            }

            guard let relativePath = try? FileStorage.saveFile(data: uploadData, fileName: uploadName) else {
                continue
            }
            let actualName = (relativePath as NSString).lastPathComponent
            let thumbnailPath = FileStorage.saveThumbnail(from: image, fileName: actualName)
            let fileURL = FileStorage.absoluteURL(for: relativePath)

            let task = PhotoTask(id: UUID().uuidString,
                                 fileName: uploadName,
                                 localPath: relativePath,
                                 thumbnailPath: thumbnailPath,
                                 fileSize: uploadData.count,
                                 createTime: Date(),
                                 captureTime: Date(),
                                 source: .shortcut,
                                 status: .waiting,
                                 retryCount: 0,
                                 sha256: UploadService.sha256(of: fileURL) ?? "",
                                 uploadedTime: nil,
                                 localDeleted: false,
                                 errorMessage: nil)
            tasks.append(task)
        }
        return tasks
    }

    private static func readData(from file: IntentFile) -> Data? {
        if let url = file.fileURL, let data = try? Data(contentsOf: url), !data.isEmpty {
            return data
        }
        let data = file.data
        return data.isEmpty ? nil : data
    }

    // MARK: - 直接上传

    private func uploadDirect(task: PhotoTask, baseURL: URL) async -> Bool {
        let success: Bool = await withCheckedContinuation { continuation in
            PhotoQueueStore.shared.update(id: task.id) { $0.status = .uploading }
            UploadService.shared.upload(fileURL: task.fileURL,
                                        fileName: task.fileName,
                                        sha256: task.sha256,
                                        source: .shortcut,
                                        captureTime: task.captureTime,
                                        to: baseURL,
                                        progress: nil,
                                        completion: { result in
                switch result {
                case .success:
                    PhotoQueueStore.shared.update(id: task.id) {
                        $0.status = .success
                        $0.uploadedTime = Date()
                        $0.errorMessage = nil
                    }
                    // 快捷指令来源：上传成功即删除沙盒内本地副本
                    if FileStorage.delete(relativePath: task.localPath) {
                        PhotoQueueStore.shared.update(id: task.id) { $0.localDeleted = true }
                    }
                    continuation.resume(returning: true)
                case .failure(let error):
                    PhotoQueueStore.shared.update(id: task.id) {
                        $0.status = .failed
                        $0.errorMessage = error.localizedDescription
                    }
                    continuation.resume(returning: false)
                }
            })
        }
        return success
    }
}
