import Foundation
import UIKit
import CryptoKit
import UniformTypeIdentifiers

/// 上传相关的错误
enum UploadError: LocalizedError {
    case fileMissing
    case invalidURL
    case badResponse
    case network(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .fileMissing:
            return "本地文件不存在"
        case .invalidURL:
            return "Mac 地址不合法"
        case .badResponse:
            return "服务器响应异常"
        case .network(let message):
            return message.isEmpty ? "网络请求失败" : message
        case .server(let message):
            return message
        }
    }
}

/// HTTP multipart 上传与健康检查（完整 URLSession 代理模式，可拿到上传进度）
final class UploadService: NSObject, URLSessionDataDelegate {

    static let shared = UploadService()

    private struct Pending {
        let completion: (Result<String, Error>) -> Void
        let progress: ((Double) -> Void)?
        let temporaryFile: URL?
        var data = Data()
    }

    private var session: URLSession!
    private let prepareQueue = DispatchQueue(label: "upload.multipart.prepare", qos: .userInitiated)

    private let lock = NSLock()
    private var pendings: [Int: Pending] = [:]

    override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = Constants.requestTimeout
        configuration.timeoutIntervalForResource = Constants.requestTimeout
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    // MARK: - 哈希

    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        do {
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
        } catch {
            return nil
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func iso8601String(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    // MARK: - 上传

    /// 上传照片或视频，成功时返回服务器 msg
    func upload(fileURL: URL,
                fileName: String,
                sha256: String,
                source: PhotoTask.Source,
                captureTime: Date,
                groupFolder: String? = nil,
                to baseURL: URL,
                progress: ((Double) -> Void)? = nil,
                completion: @escaping (Result<String, Error>) -> Void) {

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            completion(.failure(UploadError.fileMissing))
            return
        }
        guard let targetURL = URL(string: Constants.uploadPath, relativeTo: baseURL) else {
            completion(.failure(UploadError.invalidURL))
            return
        }

        // UIDevice.current 只能在主线程读取；后台组包前先在主线程取好设备名。
        let deviceName: String
        if Thread.isMainThread {
            deviceName = UIDevice.current.name
        } else {
            deviceName = DispatchQueue.main.sync { UIDevice.current.name }
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        let bodyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("photosync-upload-\(UUID().uuidString).multipart")

        // 组包需要把整张原图读出来再写一份 multipart 临时文件，放到后台串行队列执行，
        // 避免拍照后自动上传时在主线程读写几 MB 文件导致取景与快门卡顿。回调仍在主线程。
        prepareQueue.async {
            do {
                FileManager.default.createFile(atPath: bodyURL.path, contents: nil)
                let output = try FileHandle(forWritingTo: bodyURL)
                defer { try? output.close() }

                func append(_ text: String) throws {
                    try output.write(contentsOf: Data(text.utf8))
                }

                func appendField(_ name: String, _ value: String) throws {
                    try append("--\(boundary)\r\n")
                    try append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
                    try append("\(value)\r\n")
                }

                let pathExtension = (fileName as NSString).pathExtension.lowercased()
                let mimeType = UTType(filenameExtension: pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream"

                try append("--\(boundary)\r\n")
                try append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
                try append("Content-Type: \(mimeType)\r\n\r\n")

                let input = try FileHandle(forReadingFrom: fileURL)
                defer { try? input.close() }
                while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
                try append("\r\n")

                try appendField("fileName", fileName)
                try appendField("deviceName", deviceName)
                try appendField("captureTime", Self.iso8601String(from: captureTime))
                try appendField("sha256", sha256)
                try appendField("source", source.rawValue)
                if let groupFolder, !groupFolder.isEmpty {
                    try appendField("groupFolder", groupFolder)
                }
                try append("--\(boundary)--\r\n")
                try output.close()

                var request = URLRequest(url: targetURL)
                request.httpMethod = "POST"
                request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
                if let fileSize = try? bodyURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    request.setValue(String(fileSize), forHTTPHeaderField: "Content-Length")
                }

                let task = self.session.uploadTask(with: request, fromFile: bodyURL)
                self.lock.lock()
                self.pendings[task.taskIdentifier] = Pending(
                    completion: completion,
                    progress: progress,
                    temporaryFile: bodyURL
                )
                self.lock.unlock()
                task.resume()
            } catch {
                try? FileManager.default.removeItem(at: bodyURL)
                DispatchQueue.main.async {
                    completion(.failure(UploadError.network(error.localizedDescription)))
                }
            }
        }
    }

    // MARK: - 健康检查

    func ping(baseURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = URL(string: Constants.pingPath, relativeTo: baseURL) else {
            completion(.failure(UploadError.invalidURL))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Constants.pingTimeout

        let task = session.dataTask(with: request)
        lock.lock()
        pendings[task.taskIdentifier] = Pending(
            completion: completion,
            progress: nil,
            temporaryFile: nil
        )
        lock.unlock()
        task.resume()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        pendings[dataTask.taskIdentifier]?.data.append(data)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        let value = min(1.0, Double(totalBytesSent) / Double(totalBytesExpectedToSend))
        lock.lock()
        let handler = pendings[task.taskIdentifier]?.progress
        lock.unlock()
        guard let handler else { return }
        DispatchQueue.main.async { handler(value) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let pending = pendings.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let pending else { return }
        if let temporaryFile = pending.temporaryFile {
            try? FileManager.default.removeItem(at: temporaryFile)
        }

        let finish: (Result<String, Error>) -> Void = { result in
            DispatchQueue.main.async { pending.completion(result) }
        }

        if let error {
            finish(.failure(UploadError.network(error.localizedDescription)))
            return
        }
        guard let http = task.response as? HTTPURLResponse else {
            finish(.failure(UploadError.badResponse))
            return
        }

        let json = (try? JSONSerialization.jsonObject(with: pending.data)) as? [String: Any]
        let code = (json?["code"] as? NSNumber)?.intValue ?? -1
        let message = (json?["msg"] as? String) ?? (json?["message"] as? String) ?? ""

        if (200...299).contains(http.statusCode), code == 0 {
            finish(.success(message.isEmpty ? "ok" : message))
        } else if !message.isEmpty {
            finish(.failure(UploadError.server(message)))
        } else if (200...299).contains(http.statusCode) {
            // 部分实现可能不返回 JSON，只要 2xx 就视为成功
            finish(.success("ok"))
        } else {
            finish(.failure(UploadError.server("HTTP \(http.statusCode)")))
        }
    }
}
