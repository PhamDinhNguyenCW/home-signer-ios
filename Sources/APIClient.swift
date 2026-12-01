import Foundation

enum APIError: LocalizedError {
    case badURL, http(Int, String), noFile
    var errorDescription: String? {
        switch self {
        case .badURL: return "Địa chỉ server không hợp lệ"
        case .http(let code, let body): return "Server trả lỗi \(code): \(body.prefix(200))"
        case .noFile: return "Không đọc được file"
        }
    }
}

/// Gọi API của server Home Signer trên Dell.
final class APIClient: NSObject, URLSessionTaskDelegate {
    var baseURL: String
    var password: String

    init(baseURL: String, password: String) {
        self.baseURL = baseURL
        self.password = password
    }

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60 * 30
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    private var progressHandlers: [Int: (Double) -> Void] = [:]
    private let lock = NSLock()

    private func request(_ path: String, method: String = "GET") throws -> URLRequest {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + path) else { throw APIError.badURL }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("HomeSigner-iOS/1.0", forHTTPHeaderField: "User-Agent")
        if !password.isEmpty { r.setValue(password, forHTTPHeaderField: "X-HS-Password") }
        return r
    }

    private func check(_ data: Data, _ resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        if !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
    }

    func status() async throws -> ServerStatus {
        let (data, resp) = try await session.data(for: try request("/api/status"))
        try check(data, resp)
        return try JSONDecoder().decode(ServerStatus.self, from: data)
    }

    func post(_ path: String) async throws {
        let (data, resp) = try await session.data(for: try request(path, method: "POST"))
        try check(data, resp)
    }

    func delete(_ path: String) async throws {
        let (data, resp) = try await session.data(for: try request(path, method: "DELETE"))
        try check(data, resp)
    }

    /// Tải IPA lên bằng multipart, ghi body ra file tạm để không nạp cả file vào RAM.
    func upload(ipa: URL, progress: @escaping (Double) -> Void) async throws {
        let boundary = "HS-\(UUID().uuidString)"
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString).bin")
        FileManager.default.createFile(atPath: body.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: body) }

        guard let out = try? FileHandle(forWritingTo: body), let input = try? FileHandle(forReadingFrom: ipa) else {
            throw APIError.noFile
        }
        let name = ipa.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        out.write("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        while true {
            let chunk = input.readData(ofLength: 4 * 1024 * 1024)
            if chunk.isEmpty { break }
            out.write(chunk)
        }
        out.write("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        try? input.close()
        try? out.close()

        var r = try request("/api/apps", method: "POST")
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = 60 * 30

        let (data, resp): (Data, URLResponse) = try await withCheckedThrowingContinuation { cont in
            let task = session.uploadTask(with: r, fromFile: body) { data, resp, err in
                if let err { cont.resume(throwing: err) } else { cont.resume(returning: (data ?? Data(), resp!)) }
            }
            lock.lock(); progressHandlers[task.taskIdentifier] = progress; lock.unlock()
            task.resume()
        }
        try check(data, resp)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        lock.lock(); let h = progressHandlers[task.taskIdentifier]; lock.unlock()
        let p = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        DispatchQueue.main.async { h?(p) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock(); progressHandlers[task.taskIdentifier] = nil; lock.unlock()
    }
}
