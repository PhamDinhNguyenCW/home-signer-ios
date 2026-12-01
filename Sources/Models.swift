import Foundation

struct ServerStatus: Decodable {
    var appleId: String?
    var teamId: String?
    var busy: Bool
    var message: String
    var lastError: String?
    var apps: [SignedApp]
    var devices: [Device]
    var clientIps: [String]
    var maxApps: Int
}

struct SignedApp: Decodable, Identifiable, Hashable {
    var id: String
    var name: String?
    var version: String?
    var bundleId: String?
    var expires: String?
    var signedAt: String?
    var error: String?
    var installed: Bool
    var installedVia: String?
    var installError: String?
    var installing: Bool
    var iconUrl: String?

    var displayName: String { name ?? bundleId ?? id }

    var expiryDate: Date? { expires.flatMap(ISO8601Flexible.parse) }

    /// Số giờ còn lại trước khi hết hạn (âm = đã hết hạn).
    var hoursLeft: Double? { expiryDate.map { $0.timeIntervalSinceNow / 3600 } }

    /// 0…1 cho thanh tiến trình (7 ngày = đầy).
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

    enum State { case unsigned, installing, installed, pending, failed }

    var state: State {
        if signedAt == nil { return error == nil ? .unsigned : .failed }
        if installing { return .installing }
        if installed { return .installed }
        if installError != nil || error != nil { return .failed }
        return .pending
    }
}

struct Device: Decodable, Identifiable, Hashable {
    var udid: String
    var name: String?
    var product: String?
    var version: String?
    var paired: Bool
    var id: String { udid }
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
