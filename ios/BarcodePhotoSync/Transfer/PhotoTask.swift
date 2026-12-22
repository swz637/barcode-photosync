import Foundation

/// 一条待传 / 已传记录
struct PhotoTask: Codable, Identifiable, Equatable {

    enum Source: String, Codable {
        case app
        case shortcut
        case library
        case monitor

        var displayName: String {
            switch self {
            case .app: return "相机"
            case .shortcut: return "快捷指令"
            case .library: return "相册"
            case .monitor: return "自动导入（旧版）"
            }
        }
    }

    enum MediaType: String, Codable {
        case photo
        case video

        var displayName: String {
            switch self {
            case .photo: return "照片"
            case .video: return "视频"
            }
        }
    }

    enum Status: String, Codable {
        case collecting
        case waiting
        case uploading
        case success
        case failed

        var displayName: String {
            switch self {
            case .collecting: return "组内待完成"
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
    var mediaType: MediaType? = nil
    /// 旧版相册监听去重字段；保留用于解码历史队列记录
    var assetIdentifier: String? = nil
    /// 同一组照片共用这个文件夹名，上传时 Mac 端按它建子目录
    var groupFolder: String? = nil

    var fileURL: URL { FileStorage.absoluteURL(for: localPath) }

    var isVideo: Bool {
        if let mediaType {
            return mediaType == .video
        }
        return ["mov", "mp4", "m4v"].contains((fileName as NSString).pathExtension.lowercased())
    }

    var thumbnailURL: URL? {
        guard let thumbnailPath, FileStorage.exists(thumbnailPath) else { return nil }
        return FileStorage.absoluteURL(for: thumbnailPath)
    }
}
