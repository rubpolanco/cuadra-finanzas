import SwiftUI

/// Liquid Glass on iOS 26 (needs the Xcode 26 SDK), frosted material below it.
#if compiler(>=6.2)
@available(iOS 26.0, *)
private func makeGlass(_ tint: Color?, _ interactive: Bool) -> Glass {
    var glass = Glass.regular
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}
#endif

private extension View {
    func materialFallback<S: Shape>(_ shape: S, _ tint: Color?) -> some View {
        background {
            shape.fill(.ultraThinMaterial)
            if let tint { shape.fill(tint.opacity(0.35)) }
        }
        .overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: 0.8))
    }
}

extension View {
    @ViewBuilder func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(makeGlass(tint, interactive), in: shape)
        } else {
            materialFallback(shape, tint)
        }
        #else
        materialFallback(shape, tint)
        #endif
    }
    func glassCard(_ radius: CGFloat = 18) -> some View { modifier(GlassCard(radius: radius)) }
}

struct GlassCard: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    let radius: CGFloat
    func body(content: Content) -> some View {
        content
            .glass(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: .black.opacity(theme.isDark ? 0.28 : 0.07), radius: 12, y: 5)
    }
}

/// Soft blue and orange light behind the page so the glass has something to bend.
struct AuroraBackground: View {
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        ZStack {
            theme.paper
            RadialGradient(colors: [theme.accent.opacity(theme.isDark ? 0.34 : 0.20), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [theme.orange.opacity(theme.isDark ? 0.16 : 0.12), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
            RadialGradient(colors: [theme.accent.opacity(theme.isDark ? 0.18 : 0.10), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 360)
        }
        .ignoresSafeArea()
    }
}

struct RowGlass: View {
    var body: some View { Rectangle().fill(.regularMaterial) }
}

/// Tech Connect mark with the product line, used wherever the app signs off.
struct TechConnectFooter: View {
    @Environment(\.cuadraTheme) private var theme
    var onDark = false
    var showVersion = true
    var body: some View {
        HStack(spacing: 8) {
            Image("TechConnectMark").resizable().scaledToFit().frame(width: 20, height: 20)
            Text(showVersion ? "Cuadra by Tech Connect · v\(AppInfo.version) (\(AppInfo.build))" : "Cuadra by Tech Connect")
                .font(.ui(.caption)).foregroundStyle(onDark ? Color(hex: 0xA9BBD6) : theme.muted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
