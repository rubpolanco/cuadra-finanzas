import SwiftUI

/// Scales a control down while pressed and springs back.
struct Pressable: ButtonStyle {
    var scale: CGFloat = 0.94
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Fades and lifts a block in once, offset by its position in the screen.
struct StaggerIn: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

struct Shake: GeometryEffect {
    var travel: CGFloat = 8
    var shakes: CGFloat = 3
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(animatableData * .pi * shakes * 2), y: 0))
    }
}

extension View {
    func stagger(_ index: Int) -> some View { modifier(StaggerIn(index: index)) }
}

/// Matches the launch screen (flat navy): the C draws itself, the cursor starts to blink, then Tech Connect signs off.
struct SplashView: View {
    @State private var settled = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x06162F), Color(hex: 0x0B2B5A)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 20) {
                CuadraMark(size: 96, tile: false, forceDark: true, drawIn: true)
                VStack(spacing: 4) {
                    Text("cuadra").font(.sora(size: 36, .bold)).foregroundStyle(.white)
                    Text("Tu dinero, en orden").font(.ui(.subheadline, .medium)).foregroundStyle(Color(hex: 0xA9BBD6))
                }
                .opacity(settled ? 1 : 0).offset(y: settled ? 0 : 10)
            }
            VStack {
                Spacer()
                HStack(spacing: 8) {
                    Image("TechConnectMark").resizable().scaledToFit().frame(width: 22, height: 22)
                    Text("by Tech Connect").font(.ui(.footnote, .semibold)).foregroundStyle(Color(hex: 0xA9BBD6))
                }
                .padding(.bottom, 44).opacity(settled ? 1 : 0)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.6).delay(0.7)) { settled = true } }
        .accessibilityHidden(true)
    }
}
