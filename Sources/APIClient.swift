import Foundation

enum APIError: LocalizedError {
    case badURL, http(Int, String), noFile, server(String)
    var errorDescription: String? {
        switch self {
        case .badURL: return "Địa chỉ server không hợp lệ"
        case .http(let code, let body): return "Server trả lỗi \(code): \(body.prefix(200))"
        case .noFile: return "Không đọc được file"
        case .server(let m): return m
        }
    }
}

/// Gọi API của server Home Signer (VPS/Dell).
final class APIClient: NSObject, URLSessionDownloadDelegate {
    var baseURL: String
    var password: String
    var deviceUDID: String
    var deviceName: String

    init(baseURL: String, password: String, deviceUDID: String, deviceName: String) {
        self.baseURL = baseURL
        self.password = password
        self.deviceUDID = deviceUDID
        self.deviceName = deviceName
    }

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 60 * 60
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    func url(_ path: String) -> URL? {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: base + path)
    }

    private func request(_ path: String, method: String = "GET", json: [String: Any]? = nil) throws -> URLRequest {
        guard let u = url(path) else { throw APIError.badURL }
        var r = URLRequest(url: u)
        r.httpMethod = method
        r.setValue("HomeSigner-iOS/2.0", forHTTPHeaderField: "User-Agent")
        let ips = LocalIPs.header
        if !ips.isEmpty { r.setValue(ips, forHTTPHeaderField: "X-HS-Local-IPs") }
        if !password.isEmpty { r.setValue(password, forHTTPHeaderField: "X-HS-Password") }
        if !deviceUDID.isEmpty { r.setValue(deviceUDID, forHTTPHeaderField: "X-HS-Device") }
        r.setValue(deviceName.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "iPhone",
                   forHTTPHeaderField: "X-HS-Device-Name")
        if let json {
            r.httpBody = try JSONSerialization.data(withJSONObject: json)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    private func send(_ r: URLRequest) async throws -> [String: Any] {
        let (data, resp) = try await session.data(for: r)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if let e = obj["error"] as? String { throw APIError.server(e) }
            throw APIError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        if obj["ok"] as? Bool == false, let e = obj["error"] as? String { throw APIError.server(e) }
        return obj
    }

    func status() async throws -> ServerStatus {
        let (data, resp) = try await session.data(for: try request("/api/status"))
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode, String(decoding: data, as: UTF8.self))
        }
        return try JSONDecoder().decode(ServerStatus.self, from: data)
    }

    @discardableResult
    func call(_ path: String, method: String = "POST", json: [String: Any]? = nil) async throws -> [String: Any] {
        try await send(try request(path, method: method, json: json))
    }

    // MARK: - Tải lên chia khúc (Cloudflare giới hạn 100 MB/request)

    func upload(ipa: URL, accountId: String, progress: @escaping (Double) -> Void) async throws {
        let total = (try FileManager.default.attributesOfItem(atPath: ipa.path)[.size] as? NSNumber)?.intValue ?? 0
        let initResp = try await call("/api/uploads", json: ["filename": ipa.lastPathComponent, "size": total,
                                                              "accountId": accountId])
        guard let upId = initResp["uploadId"] as? String else { throw APIError.server("Server không tạo được phiên tải lên") }
        let chunkSize = (initResp["chunkSize"] as? Int) ?? 50 * 1024 * 1024
        guard let fh = try? FileHandle(forReadingFrom: ipa) else { throw APIError.noFile }
        defer { try? fh.close() }
        var offset = 0
        while offset < total {
            let chunk = fh.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            var r = try request("/api/uploads/\(upId)?offset=\(offset)", method: "PUT")
            r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let base = offset
            _ = try await uploadChunk(r, data: chunk) { sent in
                progress(Double(base + sent) / Double(max(total, 1)))
            }
            offset += chunk.count
        }
        progress(1)
        try await call("/api/uploads/\(upId)/finish")
    }

    private var uploadHandlers: [Int: (Int) -> Void] = [:]
    private var downloadHandlers: [Int: (Double) -> Void] = [:]
    private var downloadConts: [Int: CheckedContinuation<URL, Error>] = [:]
    private let lock = NSLock()

    private func uploadChunk(_ r: URLRequest, data: Data, progress: @escaping (Int) -> Void) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            let task = session.uploadTask(with: r, from: data) { body, resp, err in
                if let err { cont.resume(throwing: err); return }
                if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    cont.resume(throwing: APIError.http(http.statusCode, String(decoding: body ?? Data(), as: UTF8.self)))
                    return
                }
                cont.resume(returning: body ?? Data())
            }
            lock.lock(); uploadHandlers[task.taskIdentifier] = progress; lock.unlock()
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.lock(); let h = uploadHandlers[task.taskIdentifier]; lock.unlock()
        h?(Int(totalBytesSent))
    }

    // MARK: - Tải bản đã ký về

    func download(_ path: String, progress: @escaping (Double) -> Void) async throws -> URL {
        let r = try request(path)
        return try await withCheckedThrowingContinuation { cont in
            let task = session.downloadTask(with: r)
            lock.lock()
            downloadHandlers[task.taskIdentifier] = progress
            downloadConts[task.taskIdentifier] = cont
            lock.unlock()
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        lock.lock(); let h = downloadHandlers[downloadTask.taskIdentifier]; lock.unlock()
        h?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        lock.lock(); let cont = downloadConts.removeValue(forKey: downloadTask.taskIdentifier); lock.unlock()
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            cont?.resume(throwing: APIError.http(http.statusCode, "Tải bản đã ký thất bại"))
            return
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString).ipa")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            cont?.resume(returning: dest)
        } catch {
            cont?.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        uploadHandlers[task.taskIdentifier] = nil
        downloadHandlers[task.taskIdentifier] = nil
        let cont = downloadConts.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        if let error { cont?.resume(throwing: error) }
    }
}
