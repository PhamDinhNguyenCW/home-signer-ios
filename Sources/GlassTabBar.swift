import SwiftUI
import UIKit

enum Tab: Int, CaseIterable, Identifiable {
    case home, apps, accounts, settings
    var id: Int { rawValue }

    var icon: String {
        switch self {
        case .home: return "house"
        case .apps: return "square.stack.3d.up"
        case .accounts: return "person.crop.circle"
        case .settings: return "gearshape"
        }
    }

    var title: String {
        switch self {
        case .home: return "Trang chủ"
        case .apps: return "Ứng dụng"
        case .accounts: return "Tài khoản"
        case .settings: return "Cài đặt"
        }
    }
}

/// Thanh menu dạng viên thuốc, nền kính mờ, nổi phía trên thanh vuốt (home indicator).
struct GlassTabBar: View {
    @Binding var selection: Tab
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Tab.allCases) { tab in
                let selected = tab == selection
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { selection = tab }
                } label: {
                    Image(systemName: selected ? tab.icon + ".fill" : tab.icon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.55))
                        .frame(width: 58, height: 42)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.18))
                                    .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.6))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .padding(6)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 8)
        }
    }
}

/// Khoảng cách từ đáy thanh menu tới đáy màn hình, sao cho:
///   (đáy menu → đỉnh thanh vuốt) == (đáy thanh vuốt → đáy màn hình).
/// Thanh vuốt của iPhone cao 5pt, nằm cách đáy màn hình 8pt  =>  menu cách đáy 8 + 5 + 8 = 21pt.
/// Máy có nút Home (không có thanh vuốt) thì chỉ chừa 12pt.
enum HomeIndicator {
    static let height: CGFloat = 5
    static let bottomGap: CGFloat = 8

    static func tabBarBottomPadding(safeAreaBottom: CGFloat) -> CGFloat {
        safeAreaBottom > 0 ? bottomGap + height + bottomGap : 12
    }

    static var windowSafeAreaBottom: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.bottom ?? 0
    }
}
