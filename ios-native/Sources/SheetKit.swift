import SwiftUI

/// Amount typed in a sheet. Accepts a comma as the decimal mark.
func amountValue(_ text: String) -> Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

/// The typed number, or nil when the field is empty, not a number, or not finite ("inf", "nan"). Zero and negatives are returned as typed.
func typedAmount(_ text: String) -> Double? {
    Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
}

/// A day of the month typed in a field: nil when empty or outside 1...31.
func dayOfMonth(_ text: String) -> Int? { Int(text.trimmingCharacters(in: .whitespaces)).flatMap { (1...31).contains($0) ? $0 : nil } }

/// Keeps a second tap on Save from starting a second save while the first is still running.
@MainActor final class SaveGate {
    private(set) var busy = false
    func run(_ work: @escaping @MainActor () async -> Void) {
        guard !busy else { return }
        busy = true
        Task { await work(); busy = false }
    }
}

func currencySymbol(_ code: String) -> String {
    if code == Money.base { return Money.symbol }
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    formatter.locale = AppLocale.current
    return formatter.currencySymbol ?? code
}

/// Suggested amounts for the quick chips. Pure, so tests cover it.
enum QuickAmounts {
    /// Whole amounts print without decimals, the rest with two.
    static func text(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
    }
    /// Fixed steps below what the goal still needs, then the exact remainder.
    static func goal(remaining: Double) -> [Double] {
        let steps: [Double] = [500, 1000, 5000]
        guard remaining > 0 else { return steps }
        return steps.filter { $0 < remaining } + [remaining]
    }
    /// Minimum, half and full balance, without repeats and never above what is owed.
    static func debt(minimum: Double, balance: Double) -> [Double] {
        guard balance > 0 else { return [] }
        let floor = Swift.min(minimum, balance)
        var out: [Double] = []
        if floor > 0 { out.append(floor) }
        let half = (balance / 2).rounded()
        if half > floor { out.append(half) }
        if balance > floor { out.append(balance) }
        return out
    }
}

/// Big amount entry for money sheets. A solid card, because glass inside a Form row draws a grey band.
struct AmountHero: View {
    let title: String
    @Binding var text: String
    var currency: String = Money.base
    var note: String? = nil
    var noteColor: Color? = nil
    var hideAmount = false
    @Environment(\.cuadraTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title)).font(.ui(.caption, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(currencySymbol(currency)).font(.sora(size: 26, .semibold)).foregroundStyle(theme.muted).accessibilityHidden(true)
                TextField("0", text: $text, prompt: Text("0").foregroundStyle(theme.muted.opacity(0.65))).keyboardType(.decimalPad).font(.sora(size: 38)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel(LocalizedStringKey(title)).accessibilityValue(text.isEmpty ? "" : "\(text) \(currency)")
            }
            .privacy(hideAmount)
            if let note { Text(note).font(.ui(.footnote)).foregroundStyle(noteColor ?? theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(20)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
    }
}

struct QuickAmount: Hashable {
    let label: String
    let value: Double
}

/// Glass chips that fill the amount. Pin with `quickAmounts`, outside the Form.
struct QuickAmountBar: View {
    let options: [QuickAmount]
    @Binding var text: String
    @Environment(\.cuadraTheme) private var theme
    @State private var taps = 0

    var body: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let picked = abs(amountValue(text) - option.value) < 0.005
                    Button { text = QuickAmounts.text(option.value); taps += 1 } label: {
                        Text(option.label).font(.ui(.subheadline, .semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .glass(Capsule(), tint: picked ? theme.accent.opacity(0.35) : nil, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .sensoryFeedback(.selection, trigger: taps)
    }
}

extension View {
    /// Pins quick-amount chips above a Form.
    func quickAmounts(_ options: [QuickAmount], text: Binding<String>) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { if !options.isEmpty { QuickAmountBar(options: options, text: text) } }
    }
}

extension View {
    /// Aurora behind a form sheet so the translucent rows and the solid amount card have light to sit on.
    func sheetBackdrop() -> some View {
        modifier(SheetTint()).scrollContentBackground(.hidden).background(AuroraBackground())
    }
}

/// Pickers, sliders and links in sheets follow the brand blue instead of the system blue.
private struct SheetTint: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    func body(content: Content) -> some View { content.tint(theme.accent).foregroundStyle(theme.ink) }
}

/// Full-width primary action pinned above the keyboard. The disabled look stays readable in every theme.
private struct PinnedAction: ViewModifier {
    @Environment(\.cuadraTheme) private var theme
    let title: String
    let enabled: Bool
    let action: () -> Void
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: action) {
                Text(LocalizedStringKey(title)).font(.ui(.headline)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(enabled ? (theme.isDark ? Color(hex: 0x06162F) : Color.white) : theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(enabled ? theme.accent : theme.muted.opacity(0.16)))
            }
            .buttonStyle(.plain).disabled(!enabled)
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }
}

extension View {
    /// Pins the sheet's main action above the keyboard and keeps the navigation bar for dismissal only.
    func pinnedAction(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        modifier(PinnedAction(title: title, enabled: enabled, action: action))
    }
}
