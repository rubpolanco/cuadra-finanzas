import SwiftUI
import UIKit

extension UIFont {
    /// Inter and Sora ship as variable fonts, so weight is set through the wght axis.
    static func brand(_ family: String, size: CGFloat, weight: CGFloat) -> UIFont {
        let wght = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let descriptor = UIFontDescriptor(fontAttributes: [.family: family, wght: [2003265652: weight]])
        return UIFont(descriptor: descriptor, size: size)
    }
}

extension Font {
    private static func axis(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: return 200
        case .thin: return 100
        case .light: return 300
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        case .black: return 900
        default: return 400
        }
    }
    private static func metrics(_ style: Font.TextStyle) -> (UIFont.TextStyle, CGFloat) {
        switch style {
        case .largeTitle: return (.largeTitle, 34)
        case .title: return (.title1, 28)
        case .title2: return (.title2, 22)
        case .title3: return (.title3, 20)
        case .headline: return (.headline, 17)
        case .body: return (.body, 17)
        case .callout: return (.callout, 16)
        case .subheadline: return (.subheadline, 15)
        case .footnote: return (.footnote, 13)
        case .caption: return (.caption1, 12)
        case .caption2: return (.caption2, 11)
        @unknown default: return (.body, 17)
        }
    }
    /// Sora for titles, Inter for everything else; both follow Dynamic Type.
    static func ui(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        let (uiStyle, size) = metrics(style)
        let display: Set<Font.TextStyle> = [.largeTitle, .title, .title2, .title3]
        let family = display.contains(style) ? "Sora" : "Inter"
        let w = style == .headline && weight == .regular ? Font.Weight.semibold : weight
        return Font(UIFontMetrics(forTextStyle: uiStyle).scaledFont(for: .brand(family, size: size, weight: axis(w))))
    }
    /// Sora numerals for hero amounts.
    static func sora(size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        Font(UIFontMetrics(forTextStyle: .title1).scaledFont(for: .brand("Sora", size: size, weight: axis(weight))))
    }
}
