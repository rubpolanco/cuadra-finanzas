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

private struct GlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.cuadraTheme) private var theme
    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(shape.fill(tint ?? theme.surface))
                .overlay(shape.stroke(theme.ink.opacity(contrast == .increased ? 0.45 : 0.15), lineWidth: contrast == .increased ? 1.5 : 1))
        } else {
            glassy(content)
        }
    }
    @ViewBuilder private func glassy(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(makeGlass(tint, interactive), in: shape)
        } else {
            content.materialFallback(shape, tint)
        }
        #else
        content.materialFallback(shape, tint)
        #endif
    }
}

extension View {
    /// Liquid Glass where available. With Reduce Transparency on it becomes a solid surface with an outline.
    func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassModifier(shape: shape, tint: tint, interactive: interactive))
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        if reduceTransparency { Rectangle().fill(theme.surface) }
        else if theme.isDark { Rectangle().fill(theme.surface.opacity(0.85)) }
        else { Rectangle().fill(theme.surface.opacity(0.78)) }
    }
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

struct HeroBackground: View {
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0E3A7A), Color(hex: 0x06162F)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(hex: 0x2F7DE1).opacity(0.40)).frame(width: 220, height: 220).blur(radius: 55).offset(x: 120, y: -90)
            Circle().fill(theme.orange.opacity(0.20)).frame(width: 150, height: 150).blur(radius: 50).offset(x: -140, y: 120)
        }
    }
}

extension View {
    /// The navy summary card used at the top of each page.
    func heroSurface(_ radius: CGFloat = 24) -> some View {
        background { HeroBackground() }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: Color(hex: 0x0B2B5A).opacity(0.30), radius: 16, y: 8)
    }
}

struct ProgressRing: View {
    let progress: Double
    var color: Color
    var size: CGFloat = 64
    var lineWidth: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(max(progress, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(Int(min(max(progress, 0), 1) * 100))%").font(.ui(.caption, .bold)).monospacedDigit().foregroundStyle(color)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Progreso"))
        .accessibilityValue("\(Int(min(max(progress, 0), 1) * 100))%")
        .animation(.easeOut(duration: 0.8), value: progress)
    }
}
