import Foundation

/// 一条待传 / 已传记录
struct PhotoTask: Codable, Identifiable, Equatable {

    enum Source: String, Codable {
        case app
        case shortcut

        var displayName: String {
            switch self {
            case .app: return "App"
            case .shortcut: return "快捷指令"
            }
        }
    }

    enum Status: String, Codable {
        case waiting
        case uploading
        case success
        case failed

        var displayName: String {
            switch self {
            case .waiting: return "等待上传"
            case .uploading: return "上传中"
            case .success: return "已完成"
            case .failed: return "失败"
            }
        }
    }

    let id: String
    var fileName: String
    /// Documents 下的相对路径，如 Photos/IMG_xxx.jpg
    var localPath: String
    var thumbnailPath: String?
    var fileSize: Int
    var createTime: Date
    var captureTime: Date
    var source: Source
    var status: Status
    var retryCount: Int
    var sha256: String
    var uploadedTime: Date?
    var localDeleted: Bool
    var errorMessage: String?

    var fileURL: URL { FileStorage.absoluteURL(for: localPath) }

    var thumbnailURL: URL? {
        guard let thumbnailPath, FileStorage.exists(thumbnailPath) else { return nil }
        return FileStorage.absoluteURL(for: thumbnailPath)
    }
}
