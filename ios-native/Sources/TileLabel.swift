import SwiftUI

/// Settings-style row label: a white glyph on a colored rounded tile, like the More tab.
struct TileLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

extension LabelStyle where Self == TileLabelStyle {
    static func tile(_ color: UInt32) -> TileLabelStyle { TileLabelStyle(color: Color(hex: color)) }
    static func tile(_ color: Color) -> TileLabelStyle { TileLabelStyle(color: color) }
}
