import BackgroundTasks
import Foundation
import SwiftUI
import UserNotifications

/// App chỉ điều khiển: Dell ở nhà ký và tự cài vào iPhone (Wi-Fi nhà hoặc cáp).
@MainActor
final class SignerStore: ObservableObject {
    @AppStorage("serverURL") var serverURL: String = "https://192.168.1.252:8443"
    @AppStorage("webPassword") var webPassword: String = ""
    @AppStorage("selectedAccount") var selectedAccount: String = ""

    @Published var status: ServerStatus?
    @Published var connectionError: String?
    @Published var tasks: [LocalTask] = []
    @Published var toast: String?

    private var pollTask: Task<Void, Never>?

    var api: APIClient { APIClient(baseURL: serverURL, password: webPassword, deviceUDID: "", deviceName: "iPhone") }

    var isConnected: Bool { status != nil && connectionError == nil }
    var accounts: [Account] { status?.accounts ?? [] }
    var apps: [SignedApp] { status?.apps ?? [] }
    var pairedDevice: Device? { status?.devices.first { $0.paired } }

    func account(_ id: String?) -> Account? { accounts.first { $0.id == id } }
    func absoluteURL(_ path: String?) -> URL? { path.flatMap { api.url($0) } }
    func isInstalled(_ app: SignedApp) -> Bool { app.installed }
    func needsInstall(_ app: SignedApp) -> Bool { app.signedAt != nil && !app.installed }

    // MARK: - Cập nhật

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let busy = self?.status?.busy == true || self?.tasks.isEmpty == false
                    || self?.apps.contains { $0.progress != nil || $0.installing } == true
                try? await Task.sleep(nanoseconds: (busy ? 2 : 15) * 1_000_000_000)
            }
        }
    }

    func stopPolling() { pollTask?.cancel() }

    func refresh() async {
        do {
            let s = try await api.status()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.9)) { status = s; connectionError = nil }
            if selectedAccount.isEmpty || !s.accounts.contains(where: { $0.id == selectedAccount }) {
                selectedAccount = s.accounts.first?.id ?? ""
            }
            scheduleExpiryReminders(s.apps)
        } catch {
            withAnimation { connectionError = error.localizedDescription }
        }
    }

    // MARK: - Tác vụ & thông báo

    private func setTask(_ t: LocalTask) {
        if let i = tasks.firstIndex(where: { $0.id == t.id }) { tasks[i] = t } else { tasks.append(t) }
    }

    private func endTask(_ id: String) { withAnimation { tasks.removeAll { $0.id == id } } }

    func show(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == text { withAnimation(.easeOut) { toast = nil } }
        }
    }

    private func send(_ path: String, method: String = "POST", ok: String) {
        Task {
            do { try await api.call(path, method: method); show(ok); await refresh() }
            catch { show("Lỗi: \(error.localizedDescription)") }
        }
    }

    // MARK: - Hành động

    func upload(_ url: URL, accountId: String) {
        let access = url.startAccessingSecurityScopedResource()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: tmp)
        do { try FileManager.default.copyItem(at: url, to: tmp) } catch {
            if access { url.stopAccessingSecurityScopedResource() }
            show("Không đọc được file: \(error.localizedDescription)")
            return
        }
        if access { url.stopAccessingSecurityScopedResource() }

        let name = url.deletingPathExtension().lastPathComponent
        let id = "upload-\(UUID().uuidString)"
        setTask(LocalTask(id: id, name: name, stage: "Đang tải lên", fraction: 0))
        Task {
            defer { try? FileManager.default.removeItem(at: tmp) }
            do {
                try await api.upload(ipa: tmp, accountId: accountId) { [weak self] p in
                    Task { @MainActor in self?.setTask(LocalTask(id: id, name: name, stage: "Đang tải lên", fraction: p)) }
                }
                endTask(id)
                show("Đã tải lên \(name) – Dell đang ký rồi tự cài")
                await refresh()
            } catch {
                endTask(id)
                show("Tải lên lỗi: \(error.localizedDescription)")
            }
        }
    }

    func install(_ app: SignedApp) { send("/api/apps/\(app.id)/install", ok: "Dell đang cài \(app.displayName)…") }
    func renew(_ app: SignedApp) { send("/api/apps/\(app.id)/renew", ok: "Đang ký lại \(app.displayName)…") }
    func renewAll() { send("/api/renew-all", ok: "Đang kiểm tra & gia hạn…") }
    func remove(_ app: SignedApp) { send("/api/apps/\(app.id)", method: "DELETE", ok: "Đã xoá \(app.displayName)") }
    func logout(_ acc: Account) { send("/api/accounts/\(acc.id)", method: "DELETE", ok: "Đã đăng xuất \(acc.appleId ?? "")") }

    // MARK: - Nhắc hạn (chỉ khi bản mới chưa được Dell cài)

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
            content.body = "Về Wi-Fi nhà để Dell tự cài bản đã gia hạn."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: "expiry-\(app.id)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    // MARK: - Chạy nền: chỉ làm mới để cập nhật lịch nhắc

    static let refreshTaskID = "com.homesigner.app.refresh"

    nonisolated static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 6 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        Self.scheduleBackgroundRefresh()
        let work = Task { await refresh(); task.setTaskCompleted(success: true) }
        task.expirationHandler = { work.cancel() }
    }
}
