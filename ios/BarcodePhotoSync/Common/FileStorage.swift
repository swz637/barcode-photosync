import UIKit
import ImageIO

/// 沙盒文件管理：照片原图、缩略图、路径换算与删除
enum FileStorage {

    // MARK: - 目录

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var photosURL: URL { ensure(documentsURL.appendingPathComponent("Photos", isDirectory: true)) }

    static var thumbnailsURL: URL { ensure(documentsURL.appendingPathComponent("Thumbnails", isDirectory: true)) }

    @discardableResult
    private static func ensure(_ url: URL) -> URL {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    // MARK: - 命名

    /// IMG_yyyyMMdd_HHmmss_SSS.jpg
    static func newFileName(date: Date = Date()) -> String {
        newFileName(prefix: "IMG", fileExtension: "jpg", date: date)
    }

    // MARK: - 相机序号

    private static let cameraCounterKey = "settings.cameraPhotoFileCounter"

    /// 按 iPhone 原相机规则生成：IMG_0001.jpg，序号每张 +1，到 9999 后回到 0001。
    /// 计数器持久化，删除照片不会让序号回退。
    static func nextCameraPhotoFileName() -> String {
        let defaults = UserDefaults.standard
        var next = defaults.integer(forKey: cameraCounterKey)
        if next < 1 || next > 9999 {
            next = 1
        }

        let directory = photosURL
        var attempts = 0
        var name = ""
        repeat {
            name = String(format: "IMG_%04d.jpg", next)
            next += 1
            if next > 9999 { next = 1 }
            attempts += 1
        } while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
                && attempts < 10000

        defaults.set(next, forKey: cameraCounterKey)
        return name
    }

    /// 可按前缀与扩展名生成，例如 VID_yyyyMMdd_HHmmss_SSS.mov
    static func newFileName(prefix: String, fileExtension: String, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return "\(prefix)_\(formatter.string(from: date)).\(fileExtension)"
    }

    /// 使用外部来源提供的原名上传：清理路径分隔符，空名或缺少扩展名时补默认值。
    static func originalFileName(_ candidate: String?,
                                 fallbackPrefix: String,
                                 fallbackExtension: String) -> String {
        let trimmed = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var name = (trimmed as NSString).lastPathComponent
        for char in ["/", "\\", "\0"] {
            name = name.replacingOccurrences(of: char, with: "_")
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "." || name == ".." {
            return newFileName(prefix: fallbackPrefix, fileExtension: fallbackExtension)
        }
        if (name as NSString).pathExtension.isEmpty {
            name += ".\(fallbackExtension)"
        }
        return name
    }

    /// 压缩为 JPEG 时仅替换不匹配的扩展名，保留原文件名的其余部分。
    static func fileNameByReplacingExtension(_ fileName: String, with newExtension: String) -> String {
        let currentExtension = (fileName as NSString).pathExtension.lowercased()
        if newExtension.lowercased() == "jpg", currentExtension == "jpg" || currentExtension == "jpeg" {
            return fileName
        }
        let base = (fileName as NSString).deletingPathExtension
        return "\(base.isEmpty ? "IMG" : base).\(newExtension)"
    }

    /// 同名文件追加序号，不覆盖
    private static func uniqueName(_ fileName: String, in directory: URL) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = fileName
        var index = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            candidate = "\(base)_\(index).\(ext)"
            index += 1
        }
        return candidate
    }

    // MARK: - 写入

    /// 写入照片原图，返回 Documents 下的相对路径（如 Photos/IMG_xxx.jpg）
    @discardableResult
    static func saveJPEG(_ data: Data, fileName: String) throws -> String {
        try saveFile(data: data, fileName: fileName)
    }

    /// 预分配一个不会覆盖已有文件的保存路径。
    static func reserveFileURL(fileName: String) -> (relativePath: String, url: URL) {
        let name = uniqueName(fileName, in: photosURL)
        return ("Photos/\(name)", photosURL.appendingPathComponent(name))
    }

    /// 保存二进制文件，返回 Documents 下的相对路径。
    @discardableResult
    static func saveFile(data: Data, fileName: String) throws -> String {
        let reserved = reserveFileURL(fileName: fileName)
        try data.write(to: reserved.url, options: .atomic)
        return reserved.relativePath
    }

    /// 复制一个外部文件到 App 沙盒，返回 Documents 下的相对路径。
    @discardableResult
    static func saveFile(copying sourceURL: URL, fileName: String) throws -> String {
        let reserved = reserveFileURL(fileName: fileName)
        try FileManager.default.copyItem(at: sourceURL, to: reserved.url)
        return reserved.relativePath
    }

    /// 生成并写入缩略图，返回相对路径
    static func saveThumbnail(from image: UIImage, fileName: String) -> String? {
        let thumbnail = makeThumbnail(image, size: Constants.thumbnailSize)
        guard let data = thumbnail.jpegData(compressionQuality: Constants.thumbnailQuality) else { return nil }
        let name = (fileName as NSString).deletingPathExtension + ".jpg"
        let url = thumbnailsURL.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            return "Thumbnails/\(name)"
        } catch {
            return nil
        }
    }

    /// 直接用 ImageIO 从 JPEG 数据下采样生成缩略图，避免先解码整张高像素原图位图。
    static func saveThumbnail(jpegData: Data, fileName: String) -> String? {
        guard let source = CGImageSourceCreateWithData(
            jpegData as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else {
            return nil
        }
        // 取目标尺寸的 2 倍做解码上限，后续居中裁成方形时无需放大，也只需处理很小的图。
        let maxPixelSize = max(Constants.thumbnailSize.width, Constants.thumbnailSize.height) * 2
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return saveThumbnail(from: UIImage(cgImage: cgImage), fileName: fileName)
    }

    /// 等比填充裁切生成缩略图
    static func makeThumbnail(_ image: UIImage, size: CGSize) -> UIImage {
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: (size.width - drawSize.width) / 2, y: (size.height - drawSize.height) / 2)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.black.setFill()
            UIBezierPath(rect: CGRect(origin: .zero, size: size)).fill()
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    // MARK: - 读取与删除

    static func absoluteURL(for relativePath: String) -> URL {
        documentsURL.appendingPathComponent(relativePath)
    }

    static func exists(_ relativePath: String?) -> Bool {
        guard let relativePath, !relativePath.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: absoluteURL(for: relativePath).path)
    }

    /// 删除文件，返回是否删除成功（文件本就不存在视为成功）
    @discardableResult
    static func delete(relativePath: String?) -> Bool {
        guard let relativePath, !relativePath.isEmpty else { return false }
        let url = absoluteURL(for: relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    /// 剩余可用空间（字节）
    static func availableDiskSpace() -> Int64? {
        guard let values = try? documentsURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return capacity
    }
}
