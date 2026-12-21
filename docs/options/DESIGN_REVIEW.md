# Design and copy review

Base: origin/main ef39efc plus the commits listed under Fixed. Screenshot run 50709992872 (308 images) was downloaded. Only 9 of them were opened (listed below). The earlier VISUAL_REVIEW.md statement that no screenshot has been checked is superseded for these 9 only.

## Method
- Code and copy audit of the Swift sources and Sources/en.lproj/Localizable.strings for the screens in scope: Ask Cuadra, cash-flow forecast, debt payoff and loan calculator, Patrimonio, report builder and year summary, household scope chips, Mi parte, Presupuesto del hogar, split editor, rules, bulk edit bar, Por revisar, receipts, subscriptions, Home.
- Greps: dashes (em, en) in string literals, emoji, buzzwords, exclamation marks, fixed font sizes, deprecated APIs, hardcoded colors, glass usage, ViewThatFits, chart accessibility, Reduce Motion, missing English entries (script over Text, Label, Button, navigationTitle, tr, trf and similar).
- Not run: skills were applied as checklists by reading the code; no Xcode, no simulator on this machine.

## Reviewed in code
No em or en dashes, emoji, buzzwords or exclamation marks in visible copy. The minus sign (U+2212) in amounts and the arrows in deltas are intentional. All five charts (cash flow, debt plan, net worth, report, year summary, Home sparkline hidden from VoiceOver) have an accessibility label and value, and amounts are hidden in private mode. No foregroundColor, NavigationView, old onChange form or cornerRadius view modifier. Fixed font sizes are only on SF Symbol icons inside fixed 40 to 56 pt circles.

## Fixed
| Commit | File | Change |
|---|---|---|
| 93290ef | en.lproj/Localizable.strings | Added missing English for "Etiquetas" (bulk bar) and the Ask Cuadra "did not understand" answer |
| 93290ef | SplitSheet.swift, ShareToHouseholdSheet.swift | Error text uses theme.dangerText instead of system red (contrast on both themes) |
| 93290ef | Home.swift, YearSummaryView.swift | Hardcoded green 0x2F9E6E replaced by theme.incomeText; sparkline uses theme.orange instead of an off-brand orange |
| 93290ef | Home.swift | Available-balance count-up respects Reduce Motion |
| 93290ef | Home.swift | Account card gradient palette: violet and magenta pairs replaced by brand-compatible slate blue and teal |
| cbb0589 | Glass.swift, CashFlowView, DebtPlanView, LoanCalculatorView, NetWorthView | Static stat tiles and warning banners were glass on content; they now use a solid card (glassCard) and a new noticeCard (solid surface with orange wash and outline) |
| next | NativeExtra.swift | New rule form: removed the section header that repeated the screen title |

## Screenshots opened (9)
inicio-light, inicio-dark, xxl-inicio-light, legado-inicio-light, amoled-inicio-dark, suscripciones-light, xxl-suscripciones-dark, asistente-dark, hoja-regla-light.
- Home (light, dark, AMOLED, legacy, XXL): no clipping or overlap. At XXL the hero stacks cleanly.
- Subscriptions (light, XXL dark): rows wrap correctly at XXL, price-rise note is legible.
- Ask Cuadra (dark): fine, suggestion chips legible.
- New rule sheet (light): duplicated heading (fixed). The toolbar Save and the pinned Save are both shown; left as is, it is the shared pinned-action pattern.

## Left open
- The screenshots workflow has no shots for Cash flow, Debt plan, Loan calculator, Patrimonio, Report builder, Year summary, Mi parte, Presupuesto del hogar, split editor, rules list, bulk bar, Por revisar, receipts screens. Those were reviewed in code only. Add launch hooks to screenshots-native.yml to cover them.
- Home hero has two blurred decorative glow circles behind the navy gradient. They read as part of the brand hero in the screenshots, so they stay.
- "Reportes" (tab) and "Informe" (report builder) name related things differently. Renaming touches many keys and the English entries; not done.
- Duplicate Save in modal forms (toolbar and pinned button) is a pattern across the app.
- Home action buttons in the legacy light screenshot show a pale orange Expense button; it may be a press-state capture and was not investigated.

## Not reviewed
All other screenshots (299), receipts viewer and package export, household screens, split editor, bulk bar, Por revisar, rules list, loan and debt screens, net worth, report builder, year summary, in any mode. Hit-target sizes were checked only where code sets frames (chips and bulk bar use 44 pt minimum).

## Screenshot review, run 50738222259 (new screens)

Hooks: launch arguments in ShotSeed.swift, Shell.swift and the views feed synthetic data into every new screen. They do nothing without the arguments. The workflow adds 31 n-* shots per mode.

Images opened with the image viewer (all 1206x2622):
- Light and dark: n-flujo, n-plan-pago, n-calculadora, n-patrimonio, n-informe, n-anual, n-mi-parte, n-movimientos-etiquetas, n-hogar-presupuesto, n-dividir, n-reglas, n-reglas-previa, n-seleccion, n-por-revisar, n-recibo-visor, n-recibos, n-pregunta, n-agregar-recibo (36 images).
- XXL, light only: n-xxl-flujo, n-xxl-plan-pago, n-xxl-calculadora, n-xxl-patrimonio, n-xxl-informe, n-xxl-anual, n-xxl-movimientos-etiquetas, n-xxl-pregunta, n-xxl-agregar-recibo (9 images).
- Legacy UI (iOS 18 fallback), light only: n-legado-flujo, n-legado-plan-pago, n-legado-patrimonio, n-legado-informe (4 images).
Not opened: all dark XXL and dark legacy images.

### Fixed
- Cash flow, this month view: the lowest-balance dot sat at the far right and stretched the x axis to March. The dot is drawn only inside the plotted range (CashFlowView.swift).
- Patrimonio chart: the y axis started at zero and flattened the line; the last point was clipped. Axis no longer includes zero and the plot has padding (NetWorthView.swift).
- Year summary: dashed gridlines crossed the month labels; month rows had unlabeled amounts. Gridlines removed from the x axis, income uses the income color, expenses carry a minus sign (YearSummaryView.swift).
- Report builder and Year summary: result text showed through the CSV button. The export bar has a bar background (ReportBuilderView.swift).
- Movimientos: the scope chip row was centered and indented against the filter chips. Now aligned left (HouseholdScopeUI.swift).
- XXL: the Expense chip broke into "Expens e" (Views.swift), the payoff extra payment label broke one syllable per line (DebtPlanView.swift), the loan amount field truncated (LoanCalculatorView.swift).
- Screenshot data: the synthetic receipt total ran past the page edge (ShotSeed.swift).
These fixes compile in CI but were not re-photographed.

### Left open
- Pinned bottom buttons duplicate the toolbar action on Payoff plan, Loan calculator and Split editor, and cover content at XXL. This is the app-wide pinned action pattern; changing it alters behavior.
- Cash flow, this month view: the lowest-balance tile and summary sentence quote the 90 day lowest, which can fall outside the month. Fixing it needs forecast logic changes.
- Cash flow XXL: tile amounts wrap inside the currency figure and the x axis labels truncate.
- Loan calculator XXL: result tiles truncate amounts.
- Split editor amount fields show a bare number without a label.
- Rules preview shows 5 of 9 matches without a count of the rest.
- Movimientos rows: merchant wraps to two lines with free width; scope shows only as a chip, not on rows.
- Spanish copy was not checked visually; the simulator ran in English.
- Receipt screens were shot in local mode because demo mode has no active user.

## Open items follow-up (code only, not re-photographed)

| Item | Status | Commit |
|---|---|---|
| 1. Pinned buttons duplicate toolbar action | Fixed: Debt plan and Loan calculator keep only the toolbar Listo; Split editor keeps only the pinned Guardar division (toolbar Cancelar stays) | c5ea9f6 |
| 2. Month view lowest balance | Fixed: tile, summary and dot use the lowest inside the visible range via CashFlowForecast.lowest(in:from:through:), with tests. Engine, notification and CashFlowPlan unchanged | 1865959 |
| 3. Large text on Cash flow and Loan calculator | Fixed: ViewThatFits tile rows (AdaptiveTiles), non-breaking amounts, no line limit, fewer x axis labels at XXL | 0e3e8bb |
| 4. Split editor amount labels | Fixed: visible "Monto" label, currency suffix, VoiceOver "Monto de la parte N" | 29d69ab |
| 5. Rules preview remainder | Fixed: "y N más" line and "Ver los N" (cap 100) | c006daf |
| 6. Movimientos rows | Fixed: merchant one line (two at accessibility sizes), household label on the row when not Personal and the user has any label | a2ee1b1 |

Not verified on device or in screenshots. Commit hashes are pre-rebase local ids.
