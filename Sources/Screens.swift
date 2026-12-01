import SwiftUI
import UniformTypeIdentifiers

// MARK: - Trang chủ

struct HomeScreen: View {
    @EnvironmentObject var store: SignerStore

    var body: some View {
        VStack(spacing: 14) {
            header
            connectionCard
            if let s = store.status {
                summaryCard(s)
                if s.busy || !s.message.isEmpty { activityCard(s) }
                if let err = s.lastError { errorCard(err) }
                nextExpiry(s)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Home Signer").font(.largeTitle.weight(.bold))
            Text("Ký & cài app qua server Dell").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private var connectionCard: some View {
        GlassCard {
            HStack(spacing: 12) {
                Circle()
                    .fill(store.isConnected ? Color.green : Color.red)
                    .frame(width: 10, height: 10)
                    .shadow(color: (store.isConnected ? Color.green : Color.red).opacity(0.6), radius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.isConnected ? "Đã kết nối server" : "Chưa kết nối được server").font(.headline)
                    Text(store.connectionError ?? store.serverURL)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if let ip = store.status?.clientIps.first {
                    Text(ip).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func summaryCard(_ s: ServerStatus) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(s.appleId ?? "Chưa đăng nhập Apple ID", systemImage: "person.crop.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(s.appleId == nil ? Color.red : Color.primary)
                        .lineLimit(1)
                    Spacer()
                }
                HStack(spacing: 12) {
                    stat("\(s.apps.count)/\(s.maxApps)", "App đã ký", "square.stack.3d.up.fill")
                    stat("\(s.apps.filter { $0.installed }.count)", "Đã cài", "checkmark.seal.fill")
                    stat("\(s.devices.filter { $0.paired }.count)", "iPhone ghép đôi", "iphone")
                }
                Button {
                    store.renewAll()
                } label: {
                    Label("Kiểm tra & gia hạn", systemImage: "arrow.triangle.2.circlepath")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(s.busy)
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

    private func activityCard(_ s: ServerStatus) -> some View {
        GlassCard {
            HStack(spacing: 12) {
                if s.busy { ProgressView() } else { Image(systemName: "info.circle.fill").foregroundStyle(Color.accentColor) }
                Text(s.message).font(.subheadline)
            }
        }
    }

    private func errorCard(_ err: String) -> some View {
        GlassCard {
            Label(err, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.red)
        }
    }

    @ViewBuilder
    private func nextExpiry(_ s: ServerStatus) -> some View {
        if let next = s.apps.filter({ $0.expiryDate != nil }).min(by: { $0.expiryDate! < $1.expiryDate! }) {
            GlassCard {
                HStack(spacing: 14) {
                    AppMonogram(name: next.displayName, size: 44)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sắp hết hạn nhất").font(.caption).foregroundStyle(.secondary)
                        Text(next.displayName).font(.headline)
                        ExpiryBar(fraction: next.lifeFraction)
                        Text(next.expiryText).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - Danh sách app

struct AppsScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var confirmDelete: SignedApp?

    var body: some View {
        VStack(spacing: 12) {
            Text("Ứng dụng").font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            if let apps = store.status?.apps, !apps.isEmpty {
                ForEach(apps) { app in row(app) }
            } else {
                GlassCard {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox").font(.system(size: 36)).foregroundStyle(.secondary)
                        Text("Chưa có app nào").font(.headline)
                        Text("Vào tab Thêm app hoặc mở file .ipa bằng Home Signer.").font(.subheadline)
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
                }
            }
        }
        .confirmationDialog("Xoá \(confirmDelete?.displayName ?? "")?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Xoá khỏi server", role: .destructive) { if let a = confirmDelete { store.remove(a) } }
        } message: {
            Text("App đã cài trên iPhone vẫn còn, nhưng sẽ không được gia hạn nữa.")
        }
    }

    private func row(_ app: SignedApp) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AppMonogram(name: app.displayName)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.displayName).font(.headline).lineLimit(1)
                        Text("v\(app.version ?? "?")").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusChip(app: app)
                }
                ExpiryBar(fraction: app.lifeFraction)
                HStack {
                    Text(app.expiryText).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let via = app.installedVia, app.installed {
                        Text("qua \(via)").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                if let err = app.installError ?? app.error {
                    Text(err).font(.caption).foregroundStyle(.red).lineLimit(3)
                }
                HStack(spacing: 8) {
                    actionButton("Cài", "arrow.down.app.fill", prominent: !app.installed) { store.install(app) }
                        .disabled(app.signedAt == nil || app.installing)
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

// MARK: - Thêm app

struct AddScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var picking = false

    private static let ipaType = UTType(filenameExtension: "ipa") ?? .data

    var body: some View {
        VStack(spacing: 14) {
            Text("Thêm app").font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)

            Button { picking = true } label: {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 84, height: 84)
                        Image(systemName: "square.and.arrow.down.on.square.fill")
                            .font(.system(size: 34, weight: .semibold)).foregroundStyle(Color.accentColor)
                    }
                    Text("Chọn file .ipa").font(.title3.weight(.bold))
                    Text("Server sẽ ký bằng Apple ID của anh rồi tự cài vào iPhone.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 34).padding(.horizontal, 20)
                .background(
                    RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.regularMaterial)
                        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])))
                )
            }
            .buttonStyle(.plain)
            .disabled(store.uploadProgress != nil)

            if let p = store.uploadProgress {
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Đang tải lên \(store.uploadName ?? "")").font(.headline).lineLimit(1)
                        ProgressView(value: p)
                        Text("\(Int(p * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Mẹo", systemImage: "lightbulb.fill").font(.headline).foregroundStyle(.orange)
                    Text("Trong Tệp, Zalo, Telegram…: bấm vào file .ipa → Chia sẻ → **Home Signer**.")
                    Text("Apple ID miễn phí cài tối đa \(store.status?.maxApps ?? 3) app, tính cả Home Signer.")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [Self.ipaType]) { result in
            if case .success(let url) = result { store.upload(url) }
        }
    }
}

// MARK: - Cài đặt

struct SettingsScreen: View {
    @EnvironmentObject var store: SignerStore
    @State private var url = ""
    @State private var pass = ""

    var body: some View {
        VStack(spacing: 14) {
            Text("Cài đặt").font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Server").font(.headline)
                    field("Địa chỉ", text: $url, placeholder: "https://192.168.1.252:8443", keyboard: .URL)
                    field("Mật khẩu web (chỉ khi dùng Cloudflare)", text: $pass, placeholder: "Để trống trong mạng nhà",
                          secure: true)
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
                VStack(alignment: .leading, spacing: 8) {
                    Text("iPhone").font(.headline)
                    ForEach(store.status?.devices ?? []) { d in
                        HStack {
                            Image(systemName: "iphone")
                            VStack(alignment: .leading) {
                                Text(d.name ?? "iPhone")
                                Text(d.product ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(d.paired ? "Đã ghép đôi" : "Chưa ghép đôi")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(d.paired ? Color.green : Color.orange)
                        }
                    }
                    Text("Dell cài app qua Wi-Fi nhà hoặc WireGuard. Khi ở ngoài, bật WireGuard để được tự gia hạn.")
                        .font(.caption).foregroundStyle(.secondary)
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
        .onAppear { url = store.serverURL; pass = store.webPassword }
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
