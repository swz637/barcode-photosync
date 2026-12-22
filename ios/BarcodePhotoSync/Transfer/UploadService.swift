import Foundation
import UIKit
import CryptoKit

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
        var data = Data()
    }

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = Constants.requestTimeout
        configuration.timeoutIntervalForResource = Constants.requestTimeout
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    private let lock = NSLock()
    private var pendings: [Int: Pending] = [:]

    // MARK: - 哈希

    static func sha256(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return sha256(of: data)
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

    /// 上传单张照片，成功时返回服务器 msg
    func upload(fileURL: URL,
                fileName: String,
                sha256: String,
                source: PhotoTask.Source,
                captureTime: Date,
                to baseURL: URL,
                progress: ((Double) -> Void)? = nil,
                completion: @escaping (Result<String, Error>) -> Void) {

        guard let fileData = try? Data(contentsOf: fileURL) else {
            completion(.failure(UploadError.fileMissing))
            return
        }
        guard let targetURL = URL(string: Constants.uploadPath, relativeTo: baseURL) else {
            completion(.failure(UploadError.invalidURL))
            return
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()

        func append(_ text: String) {
            body.append(Data(text.utf8))
        }

        func appendField(_ name: String, _ value: String) {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            append("\(value)\r\n")
        }

        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n")
        append("Content-Type: image/jpeg\r\n\r\n")
        body.append(fileData)
        append("\r\n")

        appendField("fileName", fileName)
        appendField("deviceName", UIDevice.current.name)
        appendField("captureTime", Self.iso8601String(from: captureTime))
        appendField("sha256", sha256)
        appendField("source", source.rawValue)

        append("--\(boundary)--\r\n")

        var request = URLRequest(url: targetURL)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let task = session.uploadTask(with: request, from: body)
        lock.lock()
        pendings[task.taskIdentifier] = Pending(completion: completion, progress: progress)
        lock.unlock()
        task.resume()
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
        pendings[task.taskIdentifier] = Pending(completion: completion, progress: nil)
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
