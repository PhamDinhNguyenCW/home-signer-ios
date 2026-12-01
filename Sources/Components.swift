import SwiftUI

/// Thẻ nền kính mờ dùng chung.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.7)
                    )
            )
    }
}

/// Nền gradient nhẹ phía sau để kính mờ có chiều sâu.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.05, green: 0.06, blue: 0.10) : Color(red: 0.95, green: 0.96, blue: 0.99))
            Circle().fill(Color.accentColor.opacity(scheme == .dark ? 0.35 : 0.22))
                .frame(width: 380).blur(radius: 120).offset(x: -140, y: -320)
            Circle().fill(Color.purple.opacity(scheme == .dark ? 0.25 : 0.15))
                .frame(width: 320).blur(radius: 120).offset(x: 160, y: 260)
        }
        .ignoresSafeArea()
    }
}

struct StatusChip: View {
    @EnvironmentObject var store: SignerStore
    let app: SignedApp

    var body: some View {
        let (text, color, icon): (String, Color, String) = {
            if let p = app.progress { return (p.stage, .blue, "gearshape.2") }
            if store.tasks.contains(where: { $0.id == app.id }) { return ("Đang cài", .blue, "arrow.down.circle") }
            if app.error != nil { return ("Lỗi", .red, "exclamationmark.triangle.fill") }
            if app.signedAt == nil { return ("Chờ ký", .orange, "clock") }
            if store.isInstalled(app) { return ("Đã cài", .green, "checkmark.circle.fill") }
            return ("Chờ cài", .orange, "arrow.down.app")
        }()
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// Icon tròn chữ cái đầu của app.
struct AppMonogram: View {
    let name: String
    var size: CGFloat = 48

    var body: some View {
        let letter = String(name.prefix(1)).uppercased()
        let hue = Double(abs(name.hashValue % 360)) / 360
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.95),
                                          Color(hue: hue, saturation: 0.75, brightness: 0.70)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(Text(letter).font(.system(size: size * 0.45, weight: .bold, design: .rounded)).foregroundStyle(.white))
    }
}

/// Icon thật của app (server lấy từ file IPA); chưa tải được thì hiện chữ cái đầu.
struct AppIconView: View {
    @EnvironmentObject var store: SignerStore
    let app: SignedApp
    var size: CGFloat = 48

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        AsyncImage(url: store.absoluteURL(app.iconUrl)) { phase in
            if let img = phase.image {
                img.resizable().interpolation(.high).scaledToFill()
                    .frame(width: size, height: size).clipShape(shape)
                    .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                AppMonogram(name: app.displayName, size: size)
            }
        }
        .frame(width: size, height: size)
    }
}

struct ExpiryBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(fraction > 2.0 / 7 ? Color.green : (fraction > 0 ? Color.orange : Color.red))
                    .frame(width: max(6, geo.size.width * fraction))
            }
        }
        .frame(height: 6)
    }
}

struct Toast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Capsule().fill(.ultraThinMaterial).shadow(color: .black.opacity(0.15), radius: 12, y: 6))
            .padding(.horizontal, 24)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.bold)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
    }
}
