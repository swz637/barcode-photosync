import UIKit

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

    /// 可按前缀与扩展名生成，例如 VID_yyyyMMdd_HHmmss_SSS.mov
    static func newFileName(prefix: String, fileExtension: String, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return "\(prefix)_\(formatter.string(from: date)).\(fileExtension)"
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
