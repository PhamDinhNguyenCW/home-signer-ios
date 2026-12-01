import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class SignerStore: ObservableObject {
    @AppStorage("serverURL") var serverURL: String = "https://192.168.1.252:8443"
    @AppStorage("webPassword") var webPassword: String = ""

    @Published var status: ServerStatus?
    @Published var connectionError: String?
    @Published var uploadProgress: Double?
    @Published var uploadName: String?
    @Published var toast: String?

    private var api: APIClient { APIClient(baseURL: serverURL, password: webPassword) }
    private var pollTask: Task<Void, Never>?

    func absoluteURL(_ path: String?) -> URL? {
        guard let path else { return nil }
        let base = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: base + path)
    }

    var isConnected: Bool { status != nil && connectionError == nil }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let busy = self?.status?.busy == true || self?.status?.apps.contains(where: { $0.installing }) == true
                try? await Task.sleep(nanoseconds: (busy ? 2 : 15) * 1_000_000_000)
            }
        }
    }

    func stopPolling() { pollTask?.cancel() }

    func refresh() async {
        do {
            let s = try await api.status()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { status = s; connectionError = nil }
            scheduleExpiryReminders(s.apps)
        } catch {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { connectionError = error.localizedDescription }
        }
    }

    private func run(_ okText: String, _ op: @escaping (APIClient) async throws -> Void) {
        Task {
            do {
                try await op(api)
                show(okText)
                await refresh()
            } catch {
                show("Lỗi: \(error.localizedDescription)")
            }
        }
    }

    func renew(_ app: SignedApp) { run("Đang ký lại \(app.displayName)…") { try await $0.post("/api/apps/\(app.id)/renew") } }
    func install(_ app: SignedApp) { run("Đang cài \(app.displayName)…") { try await $0.post("/api/apps/\(app.id)/install") } }
    func remove(_ app: SignedApp) { run("Đã xoá \(app.displayName)") { try await $0.delete("/api/apps/\(app.id)") } }
    func renewAll() { run("Đang kiểm tra & gia hạn…") { try await $0.post("/api/renew-all") } }

    /// Tải IPA lên server. Server sẽ ký rồi tự cài vào iPhone.
    func upload(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        // Chép sang thư mục tạm vì file từ app khác có thể bị thu hồi quyền đọc
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: tmp)
        do {
            try FileManager.default.copyItem(at: url, to: tmp)
        } catch {
            if access { url.stopAccessingSecurityScopedResource() }
            show("Không đọc được file: \(error.localizedDescription)")
            return
        }
        if access { url.stopAccessingSecurityScopedResource() }

        uploadName = url.deletingPathExtension().lastPathComponent
        uploadProgress = 0
        Task {
            defer { try? FileManager.default.removeItem(at: tmp) }
            do {
                try await api.upload(ipa: tmp) { [weak self] p in self?.uploadProgress = p }
                uploadProgress = nil
                show("Đã gửi \(uploadName ?? "app") – đang ký và cài…")
                await refresh()
            } catch {
                uploadProgress = nil
                show("Tải lên lỗi: \(error.localizedDescription)")
            }
        }
    }

    func show(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == text { withAnimation(.easeOut) { toast = nil } }
        }
    }

    // MARK: - Nhắc khi app sắp hết hạn mà chưa được cài bản mới

    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func scheduleExpiryReminders(_ apps: [SignedApp]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for app in apps {
            guard let exp = app.expiryDate else { continue }
            let fire = exp.addingTimeInterval(-24 * 3600)
            guard fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(app.displayName) sắp hết hạn"
            content.body = "Còn 1 ngày. Bật WireGuard hoặc về Wi-Fi nhà để Dell tự ký và cài lại."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            center.add(UNNotificationRequest(identifier: "expiry-\(app.id)", content: content, trigger: trigger))
        }
    }
}
