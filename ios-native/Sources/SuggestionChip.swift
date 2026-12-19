import SwiftUI

/// Glass capsule that shows a category with its tile. With an action it is a button (accept a suggestion);
/// without one it only reports what was understood.
struct SuggestionChip: View {
    let category: String
    let caption: String
    let detail: String
    /// An exact match in the user's own history is shown stronger than a vote from shared words.
    var strong = false
    var hint: String?
    var action: (() -> Void)?
    @Environment(\.cuadraTheme) private var theme
    @State private var taps = 0

    var body: some View {
        if let action {
            Button { taps += 1; action() } label: { content }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: taps)
                .accessibilityLabel(caption + ": " + detail)
                .accessibilityHint(hint ?? "")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            CategoryTile(category: category, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(caption).font(.ui(.caption2, .semibold))
                Text(detail).font(.ui(.subheadline, .semibold)).lineLimit(2)
            }
            .foregroundStyle(.primary)
            if action != nil { Image(systemName: "plus.circle.fill").foregroundStyle(theme.orange).accessibilityHidden(true) }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .frame(minHeight: 44)
        .glass(Capsule(), tint: strong ? theme.orange.opacity(0.28) : nil, interactive: action != nil)
        .contentShape(Capsule())
    }
}
