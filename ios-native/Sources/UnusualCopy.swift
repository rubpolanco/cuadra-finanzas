import Foundation

/// Turns a finding's data into text. Spanish source strings are localization keys; amounts are formatted here, never glued into untranslated text.
enum UnusualCopy {
    static func money(_ cents: Int) -> String { moneyText(Double(cents) / 100) }

    static func kindTitle(_ kind: UnusualSpending.Kind) -> String {
        switch kind {
        case .merchantSpike: return tr("Cargo mayor a lo habitual")
        case .categorySpike: return tr("Gasto alto en la categoría")
        case .duplicate: return tr("Posible cargo duplicado")
        case .priceIncrease: return tr("Subió el precio")
        case .firstLarge: return tr("Primer cargo alto en un comercio")
        }
    }

    /// Short name of a kind, for the settings toggles.
    static func kindName(_ kind: UnusualSpending.Kind) -> String {
        switch kind {
        case .merchantSpike: return tr("Cargo mayor a lo habitual en un comercio")
        case .categorySpike: return tr("Gasto alto en una categoría")
        case .duplicate: return tr("Posibles cargos duplicados")
        case .priceIncrease: return tr("Subidas de precio en cobros recurrentes")
        case .firstLarge: return tr("Primer cargo alto en un comercio nuevo")
        }
    }

    static func icon(_ kind: UnusualSpending.Kind) -> String {
        switch kind {
        case .merchantSpike, .categorySpike: return "chart.line.uptrend.xyaxis"
        case .duplicate: return "doc.on.doc.fill"
        case .priceIncrease: return "arrow.up.right.circle.fill"
        case .firstLarge: return "sparkle.magnifyingglass"
        }
    }

    /// Text next to the icon, so priority never rests on color alone.
    static func severityLabel(_ severity: UnusualSpending.Severity) -> String {
        switch severity {
        case .high: return tr("Prioridad alta")
        case .medium: return tr("Prioridad media")
        case .low: return tr("Prioridad baja")
        }
    }

    /// One plain sentence saying why the charge was flagged.
    static func sentence(_ f: UnusualSpending.Finding) -> String {
        let r = f.reason
        switch f.kind {
        case .merchantSpike: return trf("Este gasto de %@ es mucho mayor que lo habitual en %@ (%@).", money(r.amountCents), f.merchant, money(r.typicalCents))
        case .categorySpike: return trf("Este gasto de %@ es mucho mayor que lo habitual en %@ (%@).", money(r.amountCents), tr(f.category), money(r.typicalCents))
        case .duplicate:
            return r.gapDays == 0 ? trf("Dos cargos iguales de %@ en %@ el mismo día.", money(r.amountCents), f.merchant)
                                  : trf("Dos cargos iguales de %@ en %@ con un día de diferencia.", money(r.amountCents), f.merchant)
        case .priceIncrease: return trf("%@ subió de %@ a %@.", f.merchant, money(r.typicalCents), money(r.amountCents))
        case .firstLarge: return trf("Primer cargo en %@ por %@, más alto que casi todos tus gastos.", f.merchant, money(r.amountCents))
        }
    }

    static func dateText(_ day: String) -> String {
        guard let date = Fmt.day.date(from: day) else { return day }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(AppLanguage.current.locale))
    }

    static func summaryLine(_ f: UnusualSpending.Finding) -> String { trf("%@: %@ (%@)", f.merchant, money(f.reason.amountCents), kindTitle(f.kind)) }
}
