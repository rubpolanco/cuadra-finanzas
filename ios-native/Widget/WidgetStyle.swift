import WidgetKit
import SwiftUI

let navy = Color(red: 0.027, green: 0.094, blue: 0.19)
let blue = Color(red: 0.12, green: 0.4, blue: 0.82)
let orange = Color(red: 0.94, green: 0.49, blue: 0.12)
let alertRed = Color(red: 0.88, green: 0.32, blue: 0.38)
let mutedText = Color(red: 0.66, green: 0.73, blue: 0.84)

extension WidgetFamily {
    var isAccessory: Bool {
        switch self {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner: true
        default: false
        }
    }
}

func widgetMoney(_ value: Double, _ code: String) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = code
    formatter.locale = Locale(identifier: "es_DO")
    formatter.maximumFractionDigits = 0
    return formatter.string(from: NSNumber(value: value)) ?? ""
}

/// Spent share of a budget: blue, then orange near the limit, red past it.
func budgetColor(_ fraction: Double) -> Color { fraction > 1 ? alertRed : (fraction >= 0.85 ? orange : blue) }

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

/// Reads what the app last saved. The gallery and placeholders show synthetic data. Refreshes every 30 minutes
/// and just after midnight, when the per-day figures change.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: .now, snapshot: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? .sample : WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime) ?? now.addingTimeInterval(1_800)
        let refresh = min(now.addingTimeInterval(1_800), midnight)
        completion(Timeline(entries: [SnapshotEntry(date: now, snapshot: WidgetSnapshot.load())], policy: .after(refresh)))
    }
}

/// Navy card on the home screen, the system background on the lock screen.
struct Themed<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: Content
    var body: some View {
        content.containerBackground(for: .widget) { family.isAccessory ? Color.clear : navy }
    }
}

struct Ring: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 9
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct BarRow: View {
    let title: String
    let value: String
    let fraction: Double
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(verbatim: title).font(.caption).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: value).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.22))
                    Capsule().fill(color).frame(width: max(4, geo.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 5)
        }
    }
}

/// Shown by every widget while private mode or the Face ID lock is on: no amounts, no percentages.
struct PrivateView: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "lock.fill").font(.title3)
            Text("Privado").font(.caption.weight(.semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct NoDataView: View {
    let message: LocalizedStringKey
    let icon: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(orange)
            Text(message).font(.footnote.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
