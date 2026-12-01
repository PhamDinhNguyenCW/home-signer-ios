import SwiftUI

@main
struct HomeSignerApp: App {
    @StateObject private var store = SignerStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                // "Mở bằng Home Signer" một file .ipa từ app khác
                .onOpenURL { url in
                    if url.isFileURL, url.pathExtension.lowercased() == "ipa" { store.upload(url) }
                }
                .onAppear { store.requestNotifications() }
        }
        .onChange(of: phase) { p in
            if p == .active { store.startPolling() } else { store.stopPolling() }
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
                        case .add: AddScreen()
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
