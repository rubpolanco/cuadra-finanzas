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
