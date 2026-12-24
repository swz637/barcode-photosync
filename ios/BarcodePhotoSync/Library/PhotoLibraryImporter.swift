import UIKit
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

enum PhotoLibraryImportError: LocalizedError {
    case unsupportedMedia
    case imageUnavailable
    case encodingFailed
    case saveFailed
    case videoUnavailable
    case videoWriteFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedMedia:
            return "暂不支持这种相册内容"
        case .imageUnavailable:
            return "无法读取照片，可能仍在 iCloud 中"
        case .encodingFailed:
            return "照片编码失败"
        case .saveFailed:
            return "照片保存到 App 失败"
        case .videoUnavailable:
            return "视频不可用或尚未从 iCloud 下载"
        case .videoWriteFailed(let message):
            return "视频读取失败：\(message)"
        }
    }
}

/// 将相册里选中的照片/视频复制成上传任务；分组开启时归入当前组，关闭时直接上传。
/// 默认原字节、原文件名上传；只有开启压缩时才把图片转成 JPEG。视频始终保留原文件。
enum PhotoLibraryImporter {

    static func makeTask(from pickerResult: PHPickerResult,
                         groupFolder: String?,
                         completion: @escaping (Result<PhotoTask, Error>) -> Void) {
        makeTask(from: pickerResult.itemProvider,
                 assetIdentifier: pickerResult.assetIdentifier,
                 groupFolder: groupFolder,
                 completion: completion)
    }

    private static func makeTask(from provider: NSItemProvider,
                                 assetIdentifier: String?,
                                 groupFolder: String?,
                                 completion: @escaping (Result<PhotoTask, Error>) -> Void) {

        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { url, _ in
                guard let url else {
                    deliverFailure(PhotoLibraryImportError.videoUnavailable, to: completion)
                    return
                }
                let pathExtension = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
                let fileName = FileStorage.originalFileName(provider.suggestedName ?? url.lastPathComponent,
                                                           fallbackPrefix: "VID",
                                                           fallbackExtension: pathExtension)
                do {
                    let relativePath = try FileStorage.saveFile(copying: url, fileName: fileName)
                    let actualName = (relativePath as NSString).lastPathComponent
                    buildVideoTask(relativePath: relativePath,
                                   actualName: actualName,
                                   uploadName: fileName,
                                   source: .library,
                                   assetIdentifier: assetIdentifier,
                                   groupFolder: groupFolder,
                                   completion: completion)
                } catch {
                    deliverFailure(PhotoLibraryImportError.videoWriteFailed(error.localizedDescription),
                                   to: completion)
                }
            }
            return
        }

        if let imageType = provider.registeredTypeIdentifiers.first(where: {
            UTType($0)?.conforms(to: .image) == true
        }) {
            provider.loadDataRepresentation(forTypeIdentifier: imageType) { data, _ in
                guard let data, let image = UIImage(data: data) else {
                    deliverFailure(PhotoLibraryImportError.imageUnavailable, to: completion)
                    return
                }
                buildPhotoTask(image: image,
                               originalData: data,
                               originalFileName: originalImageFileName(from: provider, typeIdentifier: imageType),
                               source: .library,
                               assetIdentifier: assetIdentifier,
                               groupFolder: groupFolder,
                               completion: completion)
            }
            return
        }

        if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else {
                    deliverFailure(PhotoLibraryImportError.imageUnavailable, to: completion)
                    return
                }
                buildPhotoTask(image: image,
                               originalData: nil,
                               originalFileName: originalImageFileName(from: provider, typeIdentifier: nil),
                               source: .library,
                               assetIdentifier: assetIdentifier,
                               groupFolder: groupFolder,
                               completion: completion)
            }
            return
        }

        deliverFailure(PhotoLibraryImportError.unsupportedMedia, to: completion)
    }

    private static func originalImageFileName(from provider: NSItemProvider, typeIdentifier: String?) -> String {
        let pathExtension = typeIdentifier.flatMap { UTType($0)?.preferredFilenameExtension } ?? "jpg"
        return FileStorage.originalFileName(provider.suggestedName,
                                            fallbackPrefix: "IMG",
                                            fallbackExtension: pathExtension)
    }

    // MARK: - 生成任务

    private static func buildPhotoTask(image: UIImage,
                                       originalData: Data?,
                                       originalFileName: String,
                                       source: PhotoTask.Source,
                                       assetIdentifier: String?,
                                       groupFolder: String?,
                                       completion: @escaping (Result<PhotoTask, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let compress = SettingsStore.shared.compressBeforeUpload
            let data: Data
            let uploadName: String
            if !compress, let originalData {
                // 默认不压缩：原字节、原文件名、原格式直接上传。
                data = originalData
                uploadName = originalFileName
            } else {
                guard let jpeg = ImageCompressor.encodeJPEG(image, compress: compress) else {
                    deliverFailure(PhotoLibraryImportError.encodingFailed, to: completion)
                    return
                }
                data = jpeg
                uploadName = FileStorage.fileNameByReplacingExtension(originalFileName, with: "jpg")
            }

            guard let relativePath = try? FileStorage.saveFile(data: data, fileName: uploadName) else {
                deliverFailure(PhotoLibraryImportError.saveFailed, to: completion)
                return
            }
            let actualName = (relativePath as NSString).lastPathComponent
            let thumbnailPath = FileStorage.saveThumbnail(from: image, fileName: actualName)
            let fileURL = FileStorage.absoluteURL(for: relativePath)
            let now = Date()

            let task = PhotoTask(id: UUID().uuidString,
                                 fileName: uploadName,
                                 localPath: relativePath,
                                 thumbnailPath: thumbnailPath,
                                 fileSize: data.count,
                                 createTime: now,
                                 captureTime: now,
                                 source: source,
                                 status: groupFolder == nil ? .waiting : .collecting,
                                 retryCount: 0,
                                 sha256: UploadService.sha256(of: fileURL) ?? "",
                                 uploadedTime: nil,
                                 localDeleted: false,
                                 errorMessage: nil,
                                 mediaType: .photo,
                                 assetIdentifier: assetIdentifier,
                                 groupFolder: groupFolder)
            DispatchQueue.main.async { completion(.success(task)) }
        }
    }

    private static func buildVideoTask(relativePath: String,
                                       actualName: String,
                                       uploadName: String,
                                       source: PhotoTask.Source,
                                       assetIdentifier: String?,
                                       groupFolder: String?,
                                       completion: @escaping (Result<PhotoTask, Error>) -> Void) {
        let fileURL = FileStorage.absoluteURL(for: relativePath)
        DispatchQueue.global(qos: .userInitiated).async {
            let thumbnailImage = makeVideoThumbnail(for: fileURL)
            let thumbnailPath = thumbnailImage.flatMap {
                FileStorage.saveThumbnail(from: $0, fileName: actualName)
            }
            let fileSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let digest = UploadService.sha256(of: fileURL) ?? ""
            let now = Date()

            let task = PhotoTask(id: UUID().uuidString,
                                 fileName: uploadName,
                                 localPath: relativePath,
                                 thumbnailPath: thumbnailPath,
                                 fileSize: fileSize,
                                 createTime: now,
                                 captureTime: now,
                                 source: source,
                                 status: groupFolder == nil ? .waiting : .collecting,
                                 retryCount: 0,
                                 sha256: digest,
                                 uploadedTime: nil,
                                 localDeleted: false,
                                 errorMessage: nil,
                                 mediaType: .video,
                                 assetIdentifier: assetIdentifier,
                                 groupFolder: groupFolder)
            DispatchQueue.main.async { completion(.success(task)) }
        }
    }

    private static func makeVideoThumbnail(for url: URL) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 600, height: 600)

        let requestedTime = CMTime(seconds: 0.1, preferredTimescale: 600)
        let semaphore = DispatchSemaphore(value: 0)
        var thumbnail: UIImage?

        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: requestedTime)]) {
            _, image, _, result, _ in
            if result == .succeeded, let image {
                thumbnail = UIImage(cgImage: image)
            }
            semaphore.signal()
        }

        if semaphore.wait(timeout: .now() + 8) == .timedOut {
            generator.cancelAllCGImageGeneration()
            return nil
        }
        return thumbnail
    }

    private static func deliverFailure(_ error: Error,
                                       to completion: @escaping (Result<PhotoTask, Error>) -> Void) {
        DispatchQueue.main.async { completion(.failure(error)) }
    }
}
