import BackgroundTasks
import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class SignerStore: ObservableObject {
    @AppStorage("serverURL") var serverURL: String = "https://192.168.1.252:8443"
    @AppStorage("webPassword") var webPassword: String = ""
    @AppStorage("deviceUDID") var deviceUDID: String = ""
    @AppStorage("deviceName") var deviceName: String = "iPhone"
    @AppStorage("autoInstall") var autoInstall: Bool = true
    @AppStorage("selectedAccount") var selectedAccount: String = ""
    /// appId -> signedAt đã cài trên máy này
    @AppStorage("installedVersions") private var installedJSON: String = "{}"

    @Published var status: ServerStatus?
    @Published var connectionError: String?
    @Published var deviceReachable: Bool?
    @Published var tasks: [LocalTask] = []
    @Published var toast: String?

    private var pollTask: Task<Void, Never>?
    private var installing = false
    private let installer = DeviceInstaller.shared

    var api: APIClient {
        APIClient(baseURL: serverURL, password: webPassword, deviceUDID: deviceUDID, deviceName: deviceName)
    }

    var isConnected: Bool { status != nil && connectionError == nil }
    var accounts: [Account] { status?.accounts ?? [] }
    var apps: [SignedApp] { status?.apps ?? [] }

    func account(_ id: String?) -> Account? { accounts.first { $0.id == id } }

    func absoluteURL(_ path: String?) -> URL? { path.flatMap { api.url($0) } }

    // MARK: - Đã cài bản nào

    private var installed: [String: String] {
        get { (try? JSONDecoder().decode([String: String].self, from: Data(installedJSON.utf8))) ?? [:] }
        set { installedJSON = String(data: (try? JSONEncoder().encode(newValue)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}" }
    }

    func isInstalled(_ app: SignedApp) -> Bool { app.signedAt != nil && installed[app.id] == app.signedAt }

    func needsInstall(_ app: SignedApp) -> Bool { app.downloadUrl != nil && !isInstalled(app) }

    // MARK: - Vòng cập nhật

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            await self?.identifyDevice()
            while !Task.isCancelled {
                await self?.refresh()
                await self?.autoInstallIfNeeded()
                let busy = self?.status?.busy == true || self?.apps.contains { $0.progress != nil } == true
                    || self?.tasks.isEmpty == false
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

    /// Đọc UDID + tên máy qua lockdown (cần file ghép đôi + LocalDevVPN), báo cho server.
    func identifyDevice() async {
        guard DeviceInstaller.hasPairing else { deviceReachable = nil; return }
        if let udid = DeviceInstaller.pairingUDID, deviceUDID.isEmpty { deviceUDID = udid }
        do {
            let info = try await installer.deviceInfo()
            deviceUDID = info.udid
            deviceName = info.name
            deviceReachable = true
            _ = try? await api.call("/api/devices/register")
        } catch {
            deviceReachable = false
        }
    }

    func checkDevice() async {
        guard DeviceInstaller.hasPairing else { deviceReachable = nil; return }
        let ok = await installer.ping()
        deviceReachable = ok
        if ok { await identifyDevice() }
    }

    // MARK: - Tác vụ

    private func setTask(_ t: LocalTask) {
        if let i = tasks.firstIndex(where: { $0.id == t.id }) { tasks[i] = t } else { tasks.append(t) }
    }

    private func endTask(_ id: String) {
        withAnimation { tasks.removeAll { $0.id == id } }
    }

    func show(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == text { withAnimation(.easeOut) { toast = nil } }
        }
    }

    // MARK: - Tải lên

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
                show("Đã tải lên \(name) – server đang ký")
                await refresh()
            } catch {
                endTask(id)
                show("Tải lên lỗi: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Cài vào máy

    func install(_ app: SignedApp) {
        Task { await installNow(app) }
    }

    private func installNow(_ app: SignedApp) async {
        guard let dl = app.downloadUrl else { return }
        guard DeviceInstaller.hasPairing else { show("Chưa có file ghép đôi – nạp trong Cài đặt"); return }
        guard !installing else { return }
        installing = true
        defer { installing = false }
        setTask(LocalTask(id: app.id, name: app.displayName, stage: "Đang tải về", fraction: 0, iconApp: app))
        do {
            let file = try await api.download(dl) { [weak self] p in
                Task { @MainActor in
                    self?.setTask(LocalTask(id: app.id, name: app.displayName, stage: "Đang tải về", fraction: p, iconApp: app))
                }
            }
            defer { try? FileManager.default.removeItem(at: file) }
            if app.isSelf {
                // Cài chính Home Signer: iOS sẽ đóng app khi cài xong -> ghi nhận trước
                var m = installed; m[app.id] = app.signedAt; installed = m
            }
            try await installer.install(ipa: file) { [weak self] stage, p in
                Task { @MainActor in
                    self?.setTask(LocalTask(id: app.id, name: app.displayName, stage: stage, fraction: p, iconApp: app))
                }
            }
            var m = installed; m[app.id] = app.signedAt; installed = m
            endTask(app.id)
            show("Đã cài \(app.displayName)")
        } catch {
            if app.isSelf { var m = installed; m[app.id] = nil; installed = m }
            endTask(app.id)
            show("Cài \(app.displayName) lỗi: \(error.localizedDescription)")
        }
    }

    /// Tự cài các bản ký mới (Home Signer cài sau cùng vì iOS sẽ đóng app).
    func autoInstallIfNeeded() async {
        guard autoInstall, DeviceInstaller.hasPairing, !installing else { return }
        let pending = apps.filter { needsInstall($0) && $0.progress == nil }
            .sorted { ($0.isSelf ? 1 : 0) < ($1.isSelf ? 1 : 0) }
        guard let next = pending.first else { return }
        guard await installer.ping() else { deviceReachable = false; return }
        deviceReachable = true
        await installNow(next)
    }

    // MARK: - Ký lại / xoá

    func renew(_ app: SignedApp) {
        Task {
            do { try await api.call("/api/apps/\(app.id)/renew"); show("Đang ký lại \(app.displayName)…"); await refresh() }
            catch { show("Lỗi: \(error.localizedDescription)") }
        }
    }

    func renewAll() {
        Task {
            do { try await api.call("/api/renew-all"); show("Đang kiểm tra & gia hạn…"); await refresh() }
            catch { show("Lỗi: \(error.localizedDescription)") }
        }
    }

    /// Xoá trên server và gỡ luôn khỏi iPhone.
    func remove(_ app: SignedApp) {
        Task {
            do {
                try await api.call("/api/apps/\(app.id)", method: "DELETE")
                var m = installed; m[app.id] = nil; installed = m
                if let bid = app.signedBundleId, DeviceInstaller.hasPairing {
                    setTask(LocalTask(id: app.id, name: app.displayName, stage: "Đang gỡ khỏi máy", fraction: nil, iconApp: app))
                    do { try await installer.uninstall(bundleId: bid); show("Đã xoá \(app.displayName)") }
                    catch { show("Đã xoá trên server, gỡ khỏi máy lỗi: \(error.localizedDescription)") }
                    endTask(app.id)
                } else {
                    show("Đã xoá \(app.displayName) trên server")
                }
                await refresh()
            } catch {
                show("Lỗi: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Tài khoản

    func logout(_ acc: Account) {
        Task {
            do { try await api.call("/api/accounts/\(acc.id)", method: "DELETE"); show("Đã đăng xuất \(acc.appleId ?? "")"); await refresh() }
            catch { show("Lỗi: \(error.localizedDescription)") }
        }
    }

    // MARK: - Nhắc hạn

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
            content.body = "Mở Home Signer (bật LocalDevVPN) để cài bản đã gia hạn."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            center.add(UNNotificationRequest(identifier: "expiry-\(app.id)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    // MARK: - Chạy nền

    static let refreshTaskID = "com.homesigner.app.refresh"

    nonisolated static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        Self.scheduleBackgroundRefresh()
        let work = Task {
            await refresh()
            await autoInstallIfNeeded()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }
}
