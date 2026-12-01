import BackgroundTasks
import SwiftUI

@main
struct HomeSignerApp: App {
    @StateObject private var store = SignerStore()
    @Environment(\.scenePhase) private var phase

    init() {
        // Chạy nền định kỳ: kiểm tra bản gia hạn và tự cài (nếu LocalDevVPN đang bật)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: SignerStore.refreshTaskID, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            Task { @MainActor in AppDelegateBridge.store?.handleBackgroundRefresh(task) }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                // "Mở bằng Home Signer" một file .ipa từ app khác
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    let ext = url.pathExtension.lowercased()
                    if ext == "ipa", let acc = store.accounts.first(where: { $0.id == store.selectedAccount }) ?? store.accounts.first {
                        store.upload(url, accountId: acc.id)
                    } else if ext == "plist" || ext == "mobiledevicepairing" {
                        if (try? DeviceInstaller.importPairing(from: url)) != nil {
                            store.show("Đã nạp file ghép đôi")
                            Task { await store.identifyDevice() }
                        }
                    }
                }
                .onAppear { store.requestNotifications(); AppDelegateBridge.store = store }
        }
        .onChange(of: phase) { p in
            if p == .active { store.startPolling() } else { store.stopPolling(); SignerStore.scheduleBackgroundRefresh() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: SignerStore
    @State private var tab: Tab = .home

    var body: some View {
        GeometryReader { geo in
            let safeBottom = geo.safeAreaInsets.bottom
            let barBottom = HomeIndicator.tabBarBottomPadding(safeAreaBottom: safeBottom)
            ZStack(alignment: .bottom) {
                AppBackground()

                ScrollView {
                    Group {
                        switch tab {
                        case .home: HomeScreen()
                        case .apps: AppsScreen()
                        case .accounts: AccountsScreen()
                        case .settings: SettingsScreen()
                        }
                    }
                    .padding(.horizontal, 16)
                    // chừa chỗ cho thanh menu nổi
                    .padding(.bottom, 54 + barBottom + 24)
                    .transition(.opacity)
                    .id(tab)
                }
                .refreshable { await store.refresh() }
                .scrollDismissesKeyboard(.interactively)

                if let t = store.toast {
                    Toast(text: t)
                        .padding(.bottom, 54 + barBottom + 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                GlassTabBar(selection: $tab)
                    .padding(.bottom, barBottom)
            }
            // Đặt thanh menu theo đáy màn hình thật, không theo vùng an toàn
            .ignoresSafeArea(.container, edges: .bottom)
            .ignoresSafeArea(.keyboard)
            .animation(.easeInOut(duration: 0.2), value: tab)
        }
    }
}

@MainActor
enum AppDelegateBridge {
    static weak var store: SignerStore?
}
