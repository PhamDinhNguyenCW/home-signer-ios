import Foundation

struct ServerStatus: Decodable {
    var accounts: [Account]
    var apps: [SignedApp]
    var busy: Bool
    var message: String
    var maxAppsPerAccount: Int
    var devices: [Device]
    var clientIps: [String]
}

struct Device: Decodable, Identifiable, Hashable {
    var udid: String
    var name: String?
    var product: String?
    var paired: Bool
    var id: String { udid }
}

struct Account: Decodable, Identifiable, Hashable {
    var id: String
    var appleId: String?
    var teamId: String?
    var apps: Int
}

struct ServerProgress: Decodable, Hashable {
    var stage: String
    var percent: Double?
}

struct SignedApp: Decodable, Identifiable, Hashable {
    var id: String
    var accountId: String?
    var name: String?
    var version: String?
    var bundleId: String?
    var signedBundleId: String?
    var expires: String?
    var signedAt: String?
    var error: String?
    var size: Int?
    var iconUrl: String?
    var downloadUrl: String?
    var progress: ServerProgress?
    var installed: Bool
    var installing: Bool
    var installedVia: String?
    var installError: String?

    var displayName: String { name ?? bundleId ?? id }
    var isSelf: Bool { bundleId == "com.homesigner.app" }
    var expiryDate: Date? { expires.flatMap(ISO8601Flexible.parse) }
    var hoursLeft: Double? { expiryDate.map { $0.timeIntervalSinceNow / 3600 } }

    var lifeFraction: Double {
        guard let h = hoursLeft else { return 0 }
        return min(max(h / (7 * 24), 0), 1)
    }

    var expiryText: String {
        guard let h = hoursLeft else { return "Chưa ký" }
        if h <= 0 { return "Đã hết hạn" }
        let d = Int(h) / 24, hr = Int(h) % 24
        return d > 0 ? "Còn \(d) ngày \(hr) giờ" : "Còn \(hr) giờ"
    }
}

/// Một việc đang chạy trên máy (tải lên, chờ ký, tải về, cài, gỡ).
struct LocalTask: Identifiable, Equatable {
    var id: String          // appId, hoặc "upload-<tên>"
    var name: String
    var stage: String
    var fraction: Double?   // nil = không xác định
    var iconApp: SignedApp?
}

enum ISO8601Flexible {
    private static let withFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    static func parse(_ s: String) -> Date? { withFrac.date(from: s) ?? plain.date(from: s) }
}
