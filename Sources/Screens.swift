import SwiftUI
import UniformTypeIdentifiers

// MARK: - Trang chủ

struct HomeScreen: View {
    @EnvironmentObject var store: SignerStore

    var body: some View {
        VStack(spacing: 14) {
            Text("Home Signer").font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            connectionCard
            summaryCard
            // Tác vụ đang chạy: ngay dưới ô thứ 2
            ForEach(activeTasks) { TaskCard(task: $0) }
            if !store.apps.isEmpty {
                SectionTitle(text: "App đã ký")
                ForEach(store.apps) { app in AppSummaryRow(app: app) }
            }
        }
    }

    /// Việc trên máy (tải lên/tải về/cài) + việc trên server (đang ký).
    private var activeTasks: [LocalTask] {
        var list = store.tasks
        for app in store.apps {
            if let p = app.progress, !list.contains(where: { $0.id == app.id }) {
                list.append(LocalTask(id: app.id, name: app.displayName, stage: p.stage,
                                      fraction: p.percent.map { $0 / 100 }, iconApp: app))
            }
        }
        return list
    }

    private var connectionCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                statusLine(ok: store.isConnected,
                           title: store.isConnected ? "Đã kết nối server" : "Chưa kết nối được server",
                           detail: store.connectionError ?? store.serverURL)
                Divider().opacity(0.4)
                statusLine(ok: store.deviceReachable == true, title: deviceTitle, detail: deviceDetail)
            }
        }
    }

    private var deviceTitle: String {
        if !DeviceInstaller.hasPairing { return "Chưa có file ghép đôi" }
        switch store.deviceReachable {
        case .some(true): return "Sẵn sàng cài app"
        case .some(false): return "Chưa kết nối được máy"
        case .none: return "Đang kiểm tra máy…"
        }
    }

    private var deviceDetail: String {
        if !DeviceInstaller.hasPairing { return "Vào Cài đặt để nạp file ghép đôi" }
        if store.deviceReachable == false { return "Bật LocalDevVPN rồi kéo xuống để thử lại" }
        return store.deviceName
    }

    private func statusLine(ok: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 10, height: 10)
                .shadow(color: (ok ? Color.green : Color.orange).opacity(0.6), radius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
    }

    private var summaryCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    stat("\(store.accounts.count)", "Tài khoản", "person.crop.circle.fill")
                    stat("\(store.apps.count)", "App đã ký", "square.stack.3d.up.fill")
                    stat("\(store.apps.filter { store.isInstalled($0) }.count)", "Đã cài", "checkmark.seal.fill")
                }
                Button {
                    store.renewAll()
                } label: {
                    Label("Kiểm tra & gia hạn", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(store.status?.busy == true)
            }
        }
    }

    private func stat(_ value: String, _ label: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundStyle(Color.accentColor)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

/// Dòng gọn trên Trang chủ: icon, tên, tài khoản, thanh hạn.
struct AppSummaryRow: View {
    @EnvironmentObject var store: SignerStore
    let app: SignedApp

    var body: some View {
        GlassCard(padding: 12) {
            HStack(spacing: 12) {
                AppIconView(app: app, size: 44)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(app.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Spacer()
                        Text(app.expiryText).font(.caption).foregroundStyle(.secondary)
                    }
                    ExpiryBar(fraction: app.lifeFraction)
                    Text(store.account(app.accountId)?.appleId ?? "").font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
    }
}

/// Thẻ tiến trình (tải lên, ký, tải về, cài).
struct TaskCard: View {
    let task: LocalTask

    var body: some View {
        GlassCard(padding: 12) {
            HStack(spacing: 12) {
                if let app = task.iconApp {
                    AppIconView(app: app, size: 40)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.15))
                        Image(systemName: "arrow.up.circle.fill").foregroundStyle(Color.accentColor)
                    }
                    .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(task.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Spacer()
                        if let f = task.fraction {
                            Text("\(Int(f * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    if let f = task.fraction {
                        ProgressView(value: f)
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(task.stage).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

// MARK: - Ứng dụng (có nút + để thêm)

struct PlusButtonLabel: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color.accentColor).shadow(color: Color.accentColor.opacity(0.4), radius: 8, y: 4))
    }
}

struct AppsScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var picking = false
    @State private var uploadAccount = ""
    @State private var confirmDelete: SignedApp?

    private static let ipaType = UTType(filenameExtension: "ipa") ?? .data

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Ứng dụng").font(.largeTitle.weight(.bold))
                Spacer()
                addButton
            }
            .padding(.top, 8)

            ForEach(store.tasks.filter { $0.id.hasPrefix("upload-") }) { TaskCard(task: $0) }

            if store.apps.isEmpty {
                GlassCard {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox").font(.system(size: 36)).foregroundStyle(.secondary)
                        Text("Chưa có app nào").font(.headline)
                        Text(store.accounts.isEmpty ? "Đăng nhập tài khoản iCloud ở tab Tài khoản trước."
                                                    : "Bấm + để chọn file .ipa.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
                }
            }
            ForEach(store.apps) { row($0) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [Self.ipaType]) { result in
            if case .success(let url) = result { store.upload(url, accountId: uploadAccount) }
        }
        .confirmationDialog("Xoá \(confirmDelete?.displayName ?? "")?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Xoá trên server và gỡ khỏi máy", role: .destructive) { if let a = confirmDelete { store.remove(a) } }
        } message: {
            Text("App và dữ liệu của nó sẽ bị gỡ khỏi iPhone.")
        }
    }

    @ViewBuilder
    private var addButton: some View {
        if store.accounts.count > 1 {
            Menu {
                Section("Ký bằng tài khoản") {
                    ForEach(store.accounts) { acc in
                        Button(acc.appleId ?? acc.id) { uploadAccount = acc.id; picking = true }
                    }
                }
            } label: { PlusButtonLabel() }
        } else {
            Button {
                guard let acc = store.accounts.first else { store.show("Đăng nhập iCloud ở tab Tài khoản trước"); return }
                uploadAccount = acc.id
                picking = true
            } label: { PlusButtonLabel() }
        }
    }

    private func row(_ app: SignedApp) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AppIconView(app: app)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.displayName).font(.headline).lineLimit(1)
                        Text("v\(app.version ?? "?") · \(store.account(app.accountId)?.appleId ?? "")")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    StatusChip(app: app)
                }
                ExpiryBar(fraction: app.lifeFraction)
                Text(app.expiryText).font(.caption).foregroundStyle(.secondary)
                if let err = app.error {
                    Text(err).font(.caption).foregroundStyle(.red).lineLimit(3)
                }
                HStack(spacing: 8) {
                    actionButton("Cài", "arrow.down.app.fill", prominent: store.needsInstall(app)) { store.install(app) }
                        .disabled(app.downloadUrl == nil || store.tasks.contains { $0.id == app.id })
                    actionButton("Ký lại", "signature") { store.renew(app) }
                    Spacer()
                    Button(role: .destructive) { confirmDelete = app } label: {
                        Image(systemName: "trash").frame(width: 38, height: 38)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
        }
    }

    private func actionButton(_ title: String, _ icon: String, prominent: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Group {
            if prominent {
                Button(action: action) { Label(title, systemImage: icon).font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button(action: action) { Label(title, systemImage: icon).font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
    }
}

// MARK: - Tài khoản iCloud

struct AccountsScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var showLogin = false
    @State private var confirmLogout: Account?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Tài khoản").font(.largeTitle.weight(.bold))
                Spacer()
                Button { showLogin = true } label: { PlusButtonLabel() }
            }
            .padding(.top, 8)

            if store.accounts.isEmpty {
                GlassCard {
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 38)).foregroundStyle(.secondary)
                        Text("Chưa có tài khoản").font(.headline)
                        Text("Đăng nhập Apple ID (nên dùng ID phụ) để server ký app cho iPhone này.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Đăng nhập iCloud") { showLogin = true }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                }
            }
            ForEach(store.accounts) { acc in
                GlassCard {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill").font(.system(size: 34)).foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(acc.appleId ?? acc.id).font(.headline).lineLimit(1)
                            Text("Team \(acc.teamId ?? "?") · \(acc.apps)/\(store.status?.maxAppsPerAccount ?? 3) app")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Đăng xuất", role: .destructive) { confirmLogout = acc }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule).font(.subheadline)
                    }
                }
            }
        }
        .sheet(isPresented: $showLogin) { LoginSheet().environmentObject(store) }
        .confirmationDialog("Đăng xuất \(confirmLogout?.appleId ?? "")?", isPresented: Binding(
            get: { confirmLogout != nil }, set: { if !$0 { confirmLogout = nil } }), titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) { if let a = confirmLogout { store.logout(a) } }
        } message: {
            Text("Các app ký bằng tài khoản này sẽ không được gia hạn nữa.")
        }
    }
}

struct LoginSheet: View {
    @EnvironmentObject var store: SignerStore
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var code = ""
    @State private var sessionId: String?
    @State private var state = "idle"   // idle, working, need_code, done, error
    @State private var message = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "icloud.fill").font(.system(size: 46)).foregroundStyle(Color.accentColor).padding(.top, 20)
                Text(state == "need_code" ? "Nhập mã xác minh" : "Đăng nhập iCloud").font(.title2.weight(.bold))

                if state == "need_code" {
                    TextField("Mã 6 số", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .font(.title2.monospacedDigit()).multilineTextAlignment(.center)
                        .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.06)))
                    Button { Task { await sendCode() } } label: {
                        Text("Xác nhận").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(code.count < 6)
                } else {
                    Group {
                        TextField("Apple ID", text: $username).keyboardType(.emailAddress).textContentType(.username)
                        SecureField("Mật khẩu", text: $password).textContentType(.password)
                    }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color.primary.opacity(0.06)))
                    Button { Task { await start() } } label: {
                        Group {
                            if state == "working" { ProgressView().tint(.white) } else { Text("Đăng nhập").font(.headline) }
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    .disabled(username.isEmpty || password.isEmpty || state == "working")
                    Text("Mật khẩu được lưu trên server để tự gia hạn mỗi tuần. Nên dùng Apple ID phụ.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if !message.isEmpty {
                    Text(message).font(.subheadline).foregroundStyle(state == "error" ? Color.red : Color.secondary)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func start() async {
        state = "working"; message = ""
        do {
            let r = try await store.api.call("/api/accounts/login", json: ["username": username, "password": password])
            sessionId = r["sessionId"] as? String
            await poll()
        } catch {
            state = "error"; message = error.localizedDescription
        }
    }

    private func sendCode() async {
        guard let sid = sessionId else { return }
        state = "working"
        do {
            try await store.api.call("/api/accounts/login/\(sid)/code", json: ["code": code])
            await poll()
        } catch {
            state = "error"; message = error.localizedDescription
        }
    }

    private func poll() async {
        guard let sid = sessionId else { return }
        for _ in 0..<180 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let r = try? await store.api.call("/api/accounts/login/\(sid)", method: "GET") else { continue }
            let s = r["state"] as? String ?? ""
            if s == "need_code" { state = "need_code"; message = r["prompt"] as? String ?? ""; return }
            if s == "done" {
                state = "done"
                await store.refresh()
                store.show("Đã đăng nhập \(username)")
                dismiss()
                return
            }
            if s == "error" { state = "error"; message = r["message"] as? String ?? "Lỗi"; return }
        }
        state = "error"; message = "Quá thời gian chờ"
    }
}

// MARK: - Cài đặt

struct SettingsScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var url = ""
    @State private var pass = ""
    @State private var importing = false
    @State private var checking = false
    @State private var hasPairing = DeviceInstaller.hasPairing

    var body: some View {
        VStack(spacing: 14) {
            Text("Cài đặt").font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Server").font(.headline)
                    field("Địa chỉ", text: $url, placeholder: "https://sign.tenmien.com", keyboard: .URL)
                    field("Mật khẩu web (khi dùng Cloudflare)", text: $pass, placeholder: "Để trống trong mạng nhà", secure: true)
                    Button {
                        store.serverURL = url
                        store.webPassword = pass
                        store.show("Đã lưu")
                        Task { await store.refresh() }
                    } label: {
                        Text("Lưu & kiểm tra").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Cài app trên máy").font(.headline)
                    HStack {
                        Image(systemName: hasPairing ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(hasPairing ? Color.green : Color.orange)
                        Text(hasPairing ? "Đã có file ghép đôi" : "Chưa có file ghép đôi")
                        Spacer()
                        Button(hasPairing ? "Thay" : "Nạp file") { importing = true }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                    if !store.deviceUDID.isEmpty {
                        Text("\(store.deviceName) · \(store.deviceUDID)").font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    HStack {
                        Circle().fill(store.deviceReachable == true ? Color.green : Color.orange).frame(width: 9, height: 9)
                        Text(store.deviceReachable == true ? "Kết nối máy OK" : "Cần bật LocalDevVPN")
                            .font(.subheadline)
                        Spacer()
                        Button {
                            checking = true
                            Task { await store.checkDevice(); checking = false }
                        } label: {
                            if checking { ProgressView() } else { Text("Kiểm tra") }
                        }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                    Toggle("Tự cài bản gia hạn", isOn: $store.autoInstall)
                }
            }

            GlassCard {
                HStack {
                    Text("Phiên bản")
                    Spacer()
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { url = store.serverURL; pass = store.webPassword; hasPairing = DeviceInstaller.hasPairing }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList, .data, .item]) { result in
            guard case .success(let u) = result else { return }
            do {
                try DeviceInstaller.importPairing(from: u)
                hasPairing = true
                store.show("Đã nạp file ghép đôi")
                Task { await store.identifyDevice(); await store.refresh() }
            } catch {
                store.show(error.localizedDescription)
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, placeholder: String,
                       keyboard: UIKeyboardType = .default, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Group {
                if secure { SecureField(placeholder, text: text) } else { TextField(placeholder, text: text) }
            }
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }
}
