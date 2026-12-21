import SwiftUI

/// Liquid Glass on iOS 26 and later. Older systems get a frosted material with the same layout.
/// How much glass the app shows: 0 solid, 1 frosted, 2 standard, 3 clear. Bars follow the system setting.
enum GlassLevel {
    static let key = "cuadra.glassLevel"
    static let standard = 2
    static func name(_ level: Int) -> String { ["Sólido", "Esmerilado", "Estándar", "Transparente"][min(max(level, 0), 3)] }
}

/// True where Liquid Glass can render. `cuadra.legacyUI` forces the older look so it can be checked on an iOS 26 simulator.
enum GlassSupport {
    static var enabled: Bool {
        if #available(iOS 26.0, *) { return !UserDefaults.standard.bool(forKey: "cuadra.legacyUI") }
        return false
    }
}

@available(iOS 26.0, *)
private func makeGlass(_ tint: Color?, _ interactive: Bool, level: Int, frost: Color) -> Glass {
    var glass = level >= 3 ? Glass.clear : Glass.regular
    let tint = tint ?? (level == 1 ? frost.opacity(0.6) : nil)
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}

private struct GlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    let solid: Color?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.cuadraTheme) private var theme
    @AppStorage(GlassLevel.key) private var level = GlassLevel.standard
    func body(content: Content) -> some View {
        if reduceTransparency || level <= 0 {
            content
                .background(shape.fill(tint ?? solid ?? theme.surface))
                .overlay(shape.stroke(theme.ink.opacity(contrast == .increased ? 0.45 : 0.15), lineWidth: contrast == .increased ? 1.5 : 1))
        } else {
            glassy(content)
        }
    }
    @ViewBuilder private func glassy(_ content: Content) -> some View {
        if #available(iOS 26.0, *), GlassSupport.enabled {
            content.glassEffect(makeGlass(tint, interactive, level: level, frost: theme.surface), in: shape)
        } else {
            content
                .background { if let solid { shape.fill(solid) } else { shape.fill(.regularMaterial); if let tint { shape.fill(tint.opacity(0.5)) } } }
                .overlay(shape.stroke(theme.ink.opacity(contrast == .increased ? 0.45 : 0.12), lineWidth: contrast == .increased ? 1.5 : 1))
        }
    }
}

extension View {
    /// Liquid Glass where available. With Reduce Transparency on it becomes a solid surface with an outline.
    /// `solid` is the fill used when glass is off, for surfaces whose text is light and sits on a dark backdrop.
    func glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, solid: Color? = nil) -> some View {
        modifier(GlassModifier(shape: shape, tint: tint, interactive: interactive, solid: solid))
    }
    /// Glass button style on iOS 26, the standard bordered style before it.
    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *), GlassSupport.enabled {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
    /// Collapses the tab bar while scrolling on iOS 26. Earlier systems keep it fixed.
    @ViewBuilder func minimizeTabBarOnScroll() -> some View {
        if #available(iOS 26.0, *) { tabBarMinimizeBehavior(.onScrollDown) } else { self }
    }
    func glassCard(_ radius: CGFloat = 18) -> some View { modifier(GlassCard(radius: radius)) }
    /// Warning banner on the content layer: a solid surface with an orange wash, not glass.
    func noticeCard(_ radius: CGFloat = 14) -> some View { modifier(NoticeCard(radius: radius)) }
}

/// Fades the last stretch of a scroll view above the tab bar so large numbers do not smear behind it.
/// Apply before the page background so only the content fades, not the backdrop.
private struct BottomFade: ViewModifier {
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    Rectangle().fill(.black)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    Rectangle().fill(.clear).frame(height: geo.safeAreaInsets.bottom)
                }.ignoresSafeArea()
            }
        }
    }
}
extension View { func bottomFade() -> some View { modifier(BottomFade()) } }

/// Lets nearby glass shapes blend on iOS 26. A plain pass-through elsewhere.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content
    init(spacing: CGFloat, @ViewBuilder content: () -> Content) { self.spacing = spacing; self.content = content() }
    var body: some View {
        if #available(iOS 26.0, *), GlassSupport.enabled { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

struct GlassCard: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    let radius: CGFloat
    func body(content: Content) -> some View {
        // Content layer: a solid surface. Glass stays on controls floating above it.
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(theme.surface))
            .overlay(shape.stroke(theme.line.opacity(theme.isDark ? 0.9 : 1), lineWidth: theme.isDark ? 0.75 : 1))
            .elevation(.card)
    }
}

/// Shared shadow tokens so cards and hero surfaces lift the same way on every page.
enum Elevation { case card, hero }

private struct ElevationShadow: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    let level: Elevation
    func body(content: Content) -> some View {
        switch level {
        case .card: content.shadow(color: .black.opacity(theme.isDark ? 0.30 : 0.08), radius: 6, y: 2)
        case .hero: content.shadow(color: Color(hex: 0x0B2B5A).opacity(0.22), radius: 18, y: 10)
        }
    }
}

extension View {
    func elevation(_ level: Elevation) -> some View { modifier(ElevationShadow(level: level)) }
}

/// Soft blue and orange light behind the page so the glass has something to bend.
struct AuroraBackground: View {
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        // AMOLED keeps the page black, so the glow is only a hint.
        let k: Double = theme.paper == .black ? 0.3 : 1
        ZStack {
            theme.paper
            RadialGradient(colors: [theme.accent.opacity((theme.isDark ? 0.34 : 0.20) * k), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [theme.orange.opacity((theme.isDark ? 0.16 : 0.07) * k), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
            RadialGradient(colors: [theme.accent.opacity((theme.isDark ? 0.18 : 0.10) * k), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 360)
        }
        .ignoresSafeArea()
    }
}

struct RowGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.cuadraTheme) private var theme
    @AppStorage(GlassLevel.key) private var level = GlassLevel.standard
    var body: some View {
        if reduceTransparency || level <= 0 { Rectangle().fill(theme.surface) }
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
    func heroSurface(_ radius: CGFloat = 24, shadow: Bool = true) -> some View {
        background { HeroBackground() }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
            .modifier(OptionalHeroShadow(on: shadow))
    }
}

/// A list row clips its own shadow into a grey slab, so rows can opt out.
private struct OptionalHeroShadow: ViewModifier {
    let on: Bool
    @ViewBuilder func body(content: Content) -> some View { if on { content.elevation(.hero) } else { content } }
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
            Text("\(Int(min(max(progress, 0), 1) * 100))%").font(.ui(.caption, .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, lineWidth)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Progreso"))
        .accessibilityValue("\(Int(min(max(progress, 0), 1) * 100))%")
        .animation(.easeOut(duration: 0.8), value: progress)
    }
}

struct NoticeCard: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    let radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(theme.surface))
            .background(shape.fill(theme.orange.opacity(theme.isDark ? 0.18 : 0.12)))
            .overlay(shape.stroke(theme.orange.opacity(0.45), lineWidth: 1))
    }
}
