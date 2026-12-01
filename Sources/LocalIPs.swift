import Foundation

/// IP của chính iPhone: Wi-Fi (en0) và đường hầm VPN như WireGuard (utun*).
/// Gửi cho Dell để Dell biết gọi ngược vào iPhone ở địa chỉ nào khi cài app.
enum LocalIPs {
    struct Entry { let interface: String; let ip: String }

    static func current() -> [Entry] {
        var result: [Entry] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(ifa.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("utun") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: host)
                if !ip.hasPrefix("169.254.") { result.append(Entry(interface: name, ip: ip)) }
            }
        }
        // VPN (utun) trước, Wi-Fi sau
        return result.sorted { ($0.interface.hasPrefix("utun") ? 0 : 1) < ($1.interface.hasPrefix("utun") ? 0 : 1) }
    }

    /// Chuỗi gửi lên server, ví dụ "utun4=10.8.0.3,en0=192.168.1.127"
    static var header: String { current().map { "\($0.interface)=\($0.ip)" }.joined(separator: ",") }
}
