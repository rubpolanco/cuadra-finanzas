import SwiftUI

/// The Cuadra mark drawn from the same geometry as assets/icon.svg: an open C, two accounting rules and an orange cursor.
struct CuadraMark: View {
    var size: CGFloat = 32
    var tile = false
    var forceDark = false
    /// Blinks the orange cursor like Claria's mark: on for 0.66 s, off for 0.54 s.
    var animated = true
    /// Draws the C in from nothing, then starts the blink. Used on the splash.
    var drawIn = false
    @State private var start = Date()
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion || !(animated || drawIn))) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            let raw = (drawIn && !reduceMotion) ? min(1, max(0, elapsed / 0.9)) : 1
            let progress = 1 - pow(1 - raw, 3)
            let blink = !animated || reduceMotion || elapsed.truncatingRemainder(dividingBy: 1.2) < 0.66
            canvas(progress: progress, cursor: raw >= 1 && blink)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Cuadra")
    }
    private func canvas(progress: Double, cursor: Bool) -> some View {
        Canvas { context, canvas in
            let k = canvas.width / 64
            let letter: Color = tile ? .white : ((theme.isDark || forceDark) ? .white : theme.accent)
            let rules: Color = tile ? Color(hex: 0x73B4F7) : ((theme.isDark || forceDark) ? Color(hex: 0x73B4F7) : Color(hex: 0x4F9CE9))
            if tile { context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.width), cornerRadius: 16 * k), with: .color(Color(hex: 0x0B2B5A))) }
            var arc = Path()
            let center = CGPoint(x: 29.6 * k, y: 32 * k), radius = 21 * k
            let start = -40.0 * .pi / 180, end = -320.0 * .pi / 180
            let steps = max(1, Int(120 * progress))
            for step in 0...steps {
                let angle = start + (end - start) * Double(step) / 120
                let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                if step == 0 { arc.move(to: point) } else { arc.addLine(to: point) }
            }
            context.stroke(arc, with: .color(letter), style: StrokeStyle(lineWidth: 10 * k, lineCap: .butt, lineJoin: .round))
            if progress >= 1 {
                var lines = Path()
                lines.move(to: CGPoint(x: 33 * k, y: 26.5 * k)); lines.addLine(to: CGPoint(x: 46 * k, y: 26.5 * k))
                lines.move(to: CGPoint(x: 33 * k, y: 37.5 * k)); lines.addLine(to: CGPoint(x: 46 * k, y: 37.5 * k))
                context.stroke(lines, with: .color(rules), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
            }
            if cursor {
                context.fill(Path(roundedRect: CGRect(x: 50 * k, y: 23 * k, width: 6 * k, height: 18 * k), cornerRadius: 3 * k), with: .color(Color(hex: 0xF47B20)))
            }
        }
    }
}

struct BrandLockup: View {
    var onDark = false
    var showTagline = true
    @Environment(\.cuadraTheme) private var theme
    var body: some View {
        HStack(spacing: 10) {
            CuadraMark(size: 34, tile: onDark)
            VStack(alignment: .leading, spacing: 0) {
                Text("cuadra").font(.ui(.title3, .semibold)).foregroundStyle(onDark ? .white : theme.ink)
                if showTagline { Text("by Tech Connect").font(.ui(.caption2)).foregroundStyle(onDark ? Color(hex: 0xA9BBD6) : theme.muted) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
