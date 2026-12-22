import SwiftUI

/// Where recurring items and debt due dates fall in a month. Pure: no store, so dates can be tested.
enum BillCalendar {
    struct Event: Identifiable, Equatable {
        let id: String
        let day: Int
        let title: String
        let amount: Double
        let isIncome: Bool
    }

    /// Everything due in the month that contains `month`, in the base currency.
    /// Recurring items are projected forward from their next date; earlier dates are not guessed.
    static func events(month: Date, recurring: [RecurringItem], debts: [Debt], calendar: Calendar = .current, convert: Aggregates.Convert) -> [Event] {
        guard let interval = calendar.dateInterval(of: .month, for: month), let length = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        var out: [Event] = []
        for item in recurring where item.active {
            guard let anchor = Fmt.day.date(from: item.nextOn) else { continue }
            for step in 0..<400 {
                let date: Date?
                switch item.frequency {
                case "weekly": date = calendar.date(byAdding: .day, value: 7 * step, to: anchor)
                case "yearly": date = calendar.date(byAdding: .year, value: step, to: anchor)
                default: date = calendar.date(byAdding: .month, value: step, to: anchor)
                }
                guard let date, date < interval.end else { break }
                if date >= interval.start {
                    out.append(Event(id: "rec-\(item.id ?? item.name)-\(step)", day: calendar.component(.day, from: date), title: item.name, amount: convert(item.amount, item.currency), isIncome: item.type == "income"))
                }
            }
        }
        for debt in debts where debt.currentCents > 0 {
            guard let due = debt.dueDay else { continue }
            out.append(Event(id: "debt-\(debt.id ?? debt.name)", day: min(max(due, 1), length), title: debt.name, amount: convert(debt.minimum, debt.currency), isIncome: false))
        }
        return out.sorted { $0.day != $1.day ? $0.day < $1.day : $0.title < $1.title }
    }

    static func totals(_ events: [Event]) -> (out: Double, income: Double) {
        (events.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }, events.filter(\.isIncome).reduce(0) { $0 + $1.amount })
    }
}

struct BillCalendarView: View {
    @EnvironmentObject var store: Store
    @Environment(\.cuadraTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var offset = 0
    @State private var selected: Int?

    private var calendar: Calendar { Calendar.current }
    private var month: Date { calendar.date(byAdding: .month, value: offset, to: Date()) ?? Date() }
    private var events: [BillCalendar.Event] {
        BillCalendar.events(month: month, recurring: store.recurringItems, debts: store.debts) { store.converted($0, from: $1) }
    }
    private var daysInMonth: Int { calendar.range(of: .day, in: .month, for: month)?.count ?? 30 }
    /// Empty cells before day 1 so the first day lands under its weekday.
    private var leading: Int {
        guard let first = calendar.dateInterval(of: .month, for: month)?.start else { return 0 }
        return (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
    }
    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[(calendar.firstWeekday - 1 + $0) % 7] }
    }
    private var shown: [BillCalendar.Event] { selected.map { day in events.filter { $0.day == day } } ?? events }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    grid
                    summary
                    list
                }.padding(16)
            }
            .background(AuroraBackground())
            .navigationTitle("Calendario financiero")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    private var header: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year().locale(AppLanguage.current.locale)).capitalized).font(.sora(size: 22)).foregroundStyle(theme.ink)
            Spacer()
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    step("chevron.left", label: "Mes anterior") { offset -= 1; selected = nil }
                    step("chevron.right", label: "Mes siguiente") { offset += 1; selected = nil }
                }
            }
        }
    }

    private func step(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary).frame(width: 44, height: 44)
                .glass(Circle(), interactive: true)
        }.buttonStyle(.plain).accessibilityLabel(LocalizedStringKey(label))
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        return VStack(spacing: 8) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, symbol in Text(symbol).font(.ui(.caption2, .semibold)).foregroundStyle(theme.muted) }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<leading, id: \.self) { _ in Color.clear.frame(height: 48) }
                ForEach(1...daysInMonth, id: \.self) { day in cell(day) }
            }
        }
        .padding(12).glassCard(16)
    }

    private func cell(_ day: Int) -> some View {
        let dayEvents = events.filter { $0.day == day }
        let isToday = offset == 0 && calendar.component(.day, from: Date()) == day
        let isSelected = selected == day
        return Button { selected = isSelected ? nil : day } label: {
            VStack(spacing: 4) {
                Text("\(day)").font(.ui(.subheadline, isToday ? .bold : .regular)).foregroundStyle(isSelected ? Color.white : theme.ink)
                HStack(spacing: 3) {
                    ForEach(Array(dayEvents.prefix(3).enumerated()), id: \.offset) { _, event in
                        Circle().fill(event.isIncome ? Color(hex: 0x2F9E6E) : theme.orange).frame(width: 5, height: 5)
                    }
                }.frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(isSelected ? theme.accent : (isToday ? theme.accent.opacity(0.14) : Color.clear), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayEvents.isEmpty ? "\(day)" : "\(day), " + dayEvents.map(\.title).joined(separator: ", "))
    }

    private var summary: some View {
        let totals = BillCalendar.totals(events)
        let net = totals.income - totals.out
        return HStack(spacing: 12) {
            tile("Salidas previstas", "−" + moneyText(totals.out))
            tile("Entradas previstas", "+" + moneyText(totals.income))
            tile("Balance previsto", (net >= 0 ? "+" : "−") + moneyText(abs(net)), warn: net < 0)
        }
    }

    private func tile(_ title: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.ui(.caption)).foregroundStyle(theme.muted)
            Text(value).font(.ui(.subheadline, .bold)).monospacedDigit().foregroundStyle(warn ? theme.warnText : theme.ink).lineLimit(1).minimumScaleFactor(0.6)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading).glassCard(14)
    }

    @ViewBuilder private var list: some View {
        if shown.isEmpty {
            Text("Sin pagos previstos").font(.ui(.subheadline)).foregroundStyle(theme.muted).frame(maxWidth: .infinity).padding(.vertical, 12)
        } else {
            VStack(spacing: 0) {
                ForEach(shown) { event in
                    HStack(spacing: 12) {
                        Text("\(event.day)").font(.ui(.subheadline, .bold)).foregroundStyle(theme.ink).frame(width: 28)
                        Text(event.title).font(.ui(.subheadline, .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                        Spacer()
                        Text((event.isIncome ? "+" : "−") + moneyText(event.amount)).font(.ui(.subheadline, .semibold)).monospacedDigit().foregroundStyle(event.isIncome ? theme.incomeText : theme.ink)
                    }.padding(14)
                    if event.id != shown.last?.id { Divider().overlay(theme.line) }
                }
            }.glassCard(16)
        }
    }
}
