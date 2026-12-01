import Foundation
import IDevice

/// Cài/gỡ app vào CHÍNH iPhone này qua lockdown, giống SideStore:
/// file ghép đôi (pairing file) + app LocalDevVPN (đưa 10.7.0.x về lại máy).
enum DeviceInstallerError: LocalizedError {
    case noPairing, ffi(String), file(String)
    var errorDescription: String? {
        switch self {
        case .noPairing: return "Chưa có file ghép đôi – nạp trong Cài đặt."
        case .ffi(let m): return m
        case .file(let m): return m
        }
    }
}

final class DeviceInstaller {
    static let shared = DeviceInstaller()

    /// IP mà LocalDevVPN dùng cho chính máy (thử lần lượt).
    static let candidateIPs = ["10.7.0.2", "10.7.0.1"]

    private let queue = DispatchQueue(label: "device-installer")
    private var lastGoodIP: String?

    init() {
        _ = idevice_init_logger(ErrorLevel, Disabled, nil)
    }

    // MARK: - File ghép đôi

    static var pairingURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("pairing.plist")
    }

    static var hasPairing: Bool { FileManager.default.fileExists(atPath: pairingURL.path) }

    static func importPairing(from url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        // Kiểm tra sơ bộ: phải là plist có chứng chỉ host
        guard let obj = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              obj["HostCertificate"] != nil, obj["HostPrivateKey"] != nil else {
            throw DeviceInstallerError.file("File ghép đôi không hợp lệ (thiếu HostCertificate/HostPrivateKey)")
        }
        try data.write(to: pairingURL, options: .atomic)
    }

    static func removePairing() { try? FileManager.default.removeItem(at: pairingURL) }

    /// UDID có sẵn trong file ghép đôi (nếu file có khoá UDID).
    static var pairingUDID: String? {
        guard let data = try? Data(contentsOf: pairingURL),
              let obj = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return obj["UDID"] as? String
    }

    // MARK: - Tiện ích FFI

    private func check(_ err: UnsafeMutablePointer<IdeviceFfiError>?) throws {
        guard let err else { return }
        let msg = err.pointee.message.map { String(cString: $0) } ?? "lỗi \(err.pointee.code)"
        idevice_error_free(err)
        throw DeviceInstallerError.ffi(Self.friendly(msg))
    }

    private static func friendly(_ msg: String) -> String {
        let m = msg.lowercased()
        if m.contains("connection refused") || m.contains("timed out") || m.contains("unreachable") || m.contains("no route") {
            return "Không kết nối được iPhone – hãy bật LocalDevVPN rồi thử lại."
        }
        if m.contains("invalidhostid") || m.contains("pairing") {
            return "File ghép đôi không khớp với iPhone này – tạo lại file ghép đôi."
        }
        return msg
    }

    private func readPairing() throws -> OpaquePointer {
        guard let data = try? Data(contentsOf: Self.pairingURL) else { throw DeviceInstallerError.noPairing }
        var pf: OpaquePointer?
        try data.withUnsafeBytes { raw in
            try check(idevice_pairing_file_from_bytes(raw.bindMemory(to: UInt8.self).baseAddress, UInt(data.count), &pf))
        }
        guard let pf else { throw DeviceInstallerError.noPairing }
        return pf
    }

    /// Tạo provider TCP tới máy (qua LocalDevVPN). Thử các IP ứng viên.
    private func makeProvider() throws -> OpaquePointer {
        var lastError: Error = DeviceInstallerError.ffi("Không kết nối được iPhone")
        let ips = ([lastGoodIP].compactMap { $0 } + Self.candidateIPs).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        for ip in ips {
            do {
                let pf = try readPairing()
                var addr = sockaddr_in()
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = in_port_t(UInt16(LOCKDOWN_PORT).bigEndian)
                inet_pton(AF_INET, ip, &addr.sin_addr)
                var provider: OpaquePointer?
                let err = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        idevice_tcp_provider_new($0, pf, "HomeSigner", &provider)
                    }
                }
                if err != nil { idevice_pairing_file_free(pf) }   // thành công thì provider đã giữ pairing file
                try check(err)
                guard let provider else { continue }
                // Thử mở lockdown để chắc IP này đúng là máy
                var ld: OpaquePointer?
                try check(lockdownd_connect(provider, &ld))
                lockdownd_client_free(ld)
                lastGoodIP = ip
                return provider
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func run<T>(_ body: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                do { cont.resume(returning: try body()) } catch { cont.resume(throwing: error) }
            }
        }
    }

    // MARK: - Thông tin máy

    struct DeviceInfo { var udid: String; var name: String }

    func deviceInfo() async throws -> DeviceInfo {
        try await run {
            let provider = try self.makeProvider()
            defer { idevice_provider_free(provider) }
            var ld: OpaquePointer?
            try self.check(lockdownd_connect(provider, &ld))
            defer { lockdownd_client_free(ld) }
            let pf = try self.readPairing()
            defer { idevice_pairing_file_free(pf) }
            try self.check(lockdownd_start_session(ld, pf))
            func value(_ key: String) -> String? {
                var node: plist_t?
                guard lockdownd_get_value(ld, key, nil, &node) == nil, let node else { return nil }
                defer { plist_free(node) }
                var cstr: UnsafeMutablePointer<CChar>?
                plist_get_string_val(node, &cstr)
                return cstr.map { String(cString: $0) }   // chuỗi nhỏ, không giải phóng để tránh lệch bộ cấp phát
            }
            guard let udid = value("UniqueDeviceID") ?? Self.pairingUDID else {
                throw DeviceInstallerError.ffi("Không đọc được UDID của máy")
            }
            return DeviceInfo(udid: udid, name: value("DeviceName") ?? "iPhone")
        }
    }

    /// Kiểm tra kết nối (LocalDevVPN đang bật + file ghép đôi đúng).
    func ping() async -> Bool {
        (try? await run { let p = try self.makeProvider(); idevice_provider_free(p); return true }) ?? false
    }

    // MARK: - Cài / gỡ

    /// progress(stage, 0...1)
    func install(ipa: URL, progress: @escaping (String, Double) -> Void) async throws {
        try await run {
            let provider = try self.makeProvider()
            defer { idevice_provider_free(provider) }

            // 1) Chép IPA vào /PublicStaging bằng AFC
            var afc: OpaquePointer?
            try self.check(afc_client_connect(provider, &afc))
            defer { afc_client_free(afc) }
            _ = afc_make_directory(afc, "/PublicStaging").map { idevice_error_free($0) }
            let remote = "/PublicStaging/hs-\(UUID().uuidString).ipa"
            var fh: OpaquePointer?
            try self.check(afc_file_open(afc, remote, AfcWrOnly, &fh))
            guard let input = try? FileHandle(forReadingFrom: ipa) else { throw DeviceInstallerError.file("Không đọc được file IPA") }
            defer { try? input.close() }
            let total = (try? FileManager.default.attributesOfItem(atPath: ipa.path)[.size] as? NSNumber)?.doubleValue ?? 1
            var sent = 0.0
            while true {
                let chunk = input.readData(ofLength: 2 * 1024 * 1024)
                if chunk.isEmpty { break }
                try chunk.withUnsafeBytes { raw in
                    try self.check(afc_file_write(fh, raw.bindMemory(to: UInt8.self).baseAddress, chunk.count))
                }
                sent += Double(chunk.count)
                progress("Đang chép vào máy", min(sent / total, 1))
            }
            try self.check(afc_file_close(fh))
            defer { _ = afc_remove_path(afc, remote).map { idevice_error_free($0) } }

            // 2) Ra lệnh cài, nhận % qua callback
            var ip: OpaquePointer?
            try self.check(installation_proxy_connect(provider, &ip))
            defer { installation_proxy_client_free(ip) }
            let box = ProgressBox { p in progress("Đang cài", p) }
            let ctx = Unmanaged.passRetained(box).toOpaque()
            defer { Unmanaged<ProgressBox>.fromOpaque(ctx).release() }
            progress("Đang cài", 0)
            try self.check(installation_proxy_install_with_callback(ip, remote, nil, { pct, ctx in
                guard let ctx else { return }
                Unmanaged<ProgressBox>.fromOpaque(ctx).takeUnretainedValue().report(Double(pct) / 100)
            }, ctx))
            progress("Đã cài", 1)
        }
    }

    func uninstall(bundleId: String) async throws {
        try await run {
            let provider = try self.makeProvider()
            defer { idevice_provider_free(provider) }
            var ip: OpaquePointer?
            try self.check(installation_proxy_connect(provider, &ip))
            defer { installation_proxy_client_free(ip) }
            try self.check(installation_proxy_uninstall(ip, bundleId, nil))
        }
    }
}

private final class ProgressBox {
    let report: (Double) -> Void
    init(_ r: @escaping (Double) -> Void) { report = r }
}
