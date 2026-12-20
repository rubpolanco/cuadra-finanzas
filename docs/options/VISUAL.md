# Visual enhancement options

Scope: native SwiftUI app in `ios-native/Sources`. Review basis: 20 screenshots in `compare/main36/native-screenshots` (inicio, movimientos, presupuesto, cuentas, metas, deudas, reportes, resumen, ajustes, hoja-meta, sobres, login, bienvenida, xxl-inicio, xxl-presupuesto, legado-inicio, legado-movimientos, plus dark pairs of inicio, presupuesto, metas). No source was edited. Charts use Swift Charts (`Insights.swift:69` line chart, `Views.swift:769` pie).

Effort: S under 1 day, M 1 to 3 days, L over 3 days. Options are ranked by impact, highest first.

## Ranked options

### 1. Home hero: replace three stacked stat tiles with one compact row
- Screen: Home. Files: `inicio-light.png`, `inicio-dark.png`, `xxl-inicio-light.png`.
- Today: the navy hero is about 1500 px tall at 1185 px width. In, Out and Month balance each get a full-width tile, so the card is mostly empty tile chrome. The "Last 7 transactions" bar chart has no axis or values, and one bar is blue while the rest are orange with no legend. The hero is pixel-identical in light and dark, so in dark it sits on a near-black page with only a hairline edge.
- Change: keep the balance line at 44 pt Sora Bold. Put In, Out, Balance in one three-column row with 13 pt Inter labels at 70% white and 17 pt Sora SemiBold values, divided by 1 px rules at 12% white. Drop the tile fills. Target hero height under 900 px so the quick actions and the first transaction group appear above the tab bar. Add a 1 px inner highlight at the top edge of the hero in dark (white at 14%) so it reads as raised.
- Effort: M. Risk: large text (three columns must fall back to a vertical list at accessibility sizes, see `xxl-inicio-light.png` where tiles already fill the screen), VoiceOver (read the row as one element "Income, expenses, balance"), iOS 18 fallback low.

### 2. Home sparkline: turn the 7 bars into a labeled spend trend
- Screen: Home hero. File: `inicio-light.png`.
- Today: bars of "last 7 transactions" with the odd blue bar and orange bars sized by single transaction amount. It looks like daily spend but is not.
- Change: show spend per day for the last 7 days as a 56 pt tall area sparkline, orange stroke 2 pt, 15% orange fill fading to clear, last point marked with a 6 pt dot and a value label. Caption "Last 7 days" in 12 pt. Today's bar or point uses blue only if it is the day marker, and a legend dot explains it.
- Effort: S. Risk: VoiceOver (add `accessibilityChartDescriptor` or a plain label with min, max and today), contrast of orange on navy is fine (about 5:1).

### 3. Budget envelopes: status color, remaining amount, and a calmer "Unassigned"
- Screen: Budget. Files: `presupuesto-light.png`, `presupuesto-dark.png`, `xxl-presupuesto-light.png`.
- Today: every envelope shows a 10 pt bar in its own category color with "Spent" left and "Plan" right, and the bold top-right number is the plan, not what the user needs (remaining). Housing at 0 spent shows a pale empty bar that looks disabled. "Unassigned -RD$86,500.00" is a 44 pt red number at the top of the screen, the loudest element, for what is a setup state.
- Change: top-right shows remaining ("RD$15,160 left") in 17 pt Sora SemiBold; spent and plan move to a 13 pt caption "2,840 of 18,000". Bar color stays per category until 85% of plan, then shifts to amber, and to the brand red past 100%, with a small text badge ("Over by 1,200") so color is not the only signal. Reduce Unassigned to a 28 pt value in a single combined card with Income (two columns), use red only on the number, not the card.
- Effort: M. Risk: light contrast (amber text on white needs `#8A5300` or darker, not the orange fill), VoiceOver (announce "78 percent used, 3,200 left"), large text (the Move money pill wraps to three lines in `xxl-presupuesto-light.png`; allow it to become a plain full-width row at accessibility sizes).

### 4. Goals: one progress language, quieter buttons
- Screen: Goals. Files: `metas-light.png`, `metas-dark.png`.
- Today: a 70 pt ring with percentage plus a full-width solid blue "Contribute" button on every card. With three or more goals the screen is a stack of identical blue slabs, and amounts wrap ("RD$184,000.00 / RD$300,000.00" over two lines). The ring track is pale blue on white at low contrast. The tab bar glass tints blue over the lower button and makes "Contribute" ghost through the bar.
- Change: card layout: left ring 56 pt (track at 12% of the stroke color), right column name (17 pt Sora SemiBold), "184,000 of 300,000" (14 pt, one line using abbreviated grouping when needed), and a one-line pace hint ("On pace for Aug 2027" in 13 pt muted). Replace the full-width button with a 36 pt tonal pill "Contribute" aligned right (blue at 12% fill, blue text). Keep one solid primary action only on the goal the user touched last.
- Effort: M. Risk: large text (pill must grow, not truncate), VoiceOver (ring needs one label "61 percent"), light contrast (tonal pill text `#0F55B8` on 12% blue is above 7:1).

### 5. Tab bar legibility over scrolling content
- Screen: all tabbed screens. Files: `inicio-light.png` (ghost text "RD$7,873.33 a day" under the bar), `metas-light.png`, `reportes-light.png`, `xxl-inicio-light.png`.
- Today: content scrolls under the floating bar with strong bleed-through, so large numerals appear as smudges inside the bar. Active tab is only a pale blue capsule.
- Change: add a bottom scroll-edge fade of 24 pt (page background to clear) and 12 pt more content inset. On iOS 26 use the system `scrollEdgeEffectStyle` soft edge; on iOS 18 apply a 0.92-opacity page-color material behind the bar. Active item: filled icon variant plus the label in brand blue 600 weight, capsule at 14% blue.
- Effort: S. Risk: iOS 18 fallback (needs the manual fade), light contrast (fade color must follow the gradient wallpaper, not a flat white, or a visible band appears at the top of the fade).

### 6. Transactions rows: stop truncating the merchant, simplify metadata
- Screen: Transactions. Files: `movimientos-light.png`, `legado-movimientos-light.png`.
- Today: "Supermercado C..." and "Transferencia r..." truncate while the amount column has free space. Metadata runs "Food · Visa · 7742 · Today" with a colored dot, wrapped to two lines, and an extra orange dot sits next to the title with no key. Day label already says Today, so the date repeats. The Utilities icon is a gray tile and the Transport tile is the same green as income, which blurs "category" with "income".
- Change: title on two lines max (allow wrap before truncating), metadata one line: category and account name only; drop the date inside grouped sections. Replace the orange dot with an "Review" 11 pt capsule badge (orange 14% fill, `#8A4B00` text). Give every category a distinct hue from a fixed 8-color set and reserve green for money in. Amount column 17 pt Sora SemiBold, income in green `#0E7A43` with a leading plus.
- Effort: M. Risk: light contrast (all tinted icon tiles must keep 3:1 glyph contrast, check yellow and gray), large text (wrapping already needed), VoiceOver (badge read as "needs review").

### 7. Summary chips on Transactions: one control, not two
- Screen: Transactions. File: `movimientos-light.png`.
- Today: three white tiles (In, Out, To review 3) then a filter row with "All" and "To review 3" repeating the same count. The "All" selected chip is a pale blue blob with weak edge, and unselected chips are white pills with a heavy shadow.
- Change: remove the "To review" tile and make the In and Out tiles one 64 pt card with two columns. Keep the filter chips, selected state solid navy fill with white text in light, solid white fill with navy text in dark, 1 px border on unselected at 12% navy, no shadow. Saves about 170 px of vertical space.
- Effort: S. Risk: low; check chip tap target stays 44 pt.

### 8. Accounts: distinct account marks and a flatter hero
- Screen: Accounts. File: `cuentas-light.png`.
- Today: every account uses the same navy gradient square with two initials (BU, BD, BU, PA), so two Banco Uno accounts are indistinguishable at a glance. The hero has a visible gray slab under it (a second rounded rectangle offset about 20 px, bottom of the card) that reads as a rendering glitch. Section titles ("Banks and cash") are mid-gray 24 pt on a blue-gray gradient, low contrast.
- Change: tint the mark by account type (checking blue, savings teal `#0F7B6C`, USD navy with a "US$" corner tag, wallet orange). Show last 4 digits as a 12 pt pill on the right under the balance for USD accounts. Remove the offset shadow slab or replace it with a single 0 8 24 shadow at 18% navy. Section titles 15 pt Inter SemiBold small caps tracking 0.4, color `#4A5A78` (contrast above 6:1 on the light gradient).
- Effort: S to M. Risk: light contrast (see section on light consistency), VoiceOver (type tag must be in the label).

### 9. Debts: show payoff progress and next due date up front
- Screen: Debts. File: `deudas-light.png`.
- Today: each debt card spends 560 px on a big balance, a thin 6 pt gray-track bar, then a three-column facts row with dense labels ("Minimum payment", "Due day", "Statement day"). The most urgent fact, days until due, is buried in a gray sentence ("Closes Dec 24 · best day to buy Dec 25 · 25 days to pay"). Three same-size pills (Log payment, Simulate, Edit) compete.
- Change: header row: debt name left, a "Due in 0 days" chip right (orange if 7 or fewer days, red if overdue, neutral otherwise). Progress bar 10 pt with the paid amount at the left end and remaining at the right. Collapse the facts into two lines. One primary pill (Log payment), Simulate and Edit move to a "..." menu or tertiary text buttons.
- Effort: M. Risk: large text (facts row needs a grid that stacks), VoiceOver (chip text must carry the number of days), light contrast (gray track `#E4E4E6` is nearly invisible, use `#D5DEEE`).

### 10. Sheets and forms: fill the empty canvas, fix brand-color drift
- Screens: Add goal, Move money, Settings sheets. Files: `hoja-meta-light.png`, `sobres-light.png`, `ajustes-light.png`.
- Today: forms occupy the top 60% and leave a blank gradient below. The big amount "RD$ 0" uses a pale gray zero that looks disabled. Disabled Save and Move are pale gray on pale peach with under 2:1 contrast. "Choose photo" and the settings slider use system blue `#007AFF`, while the rest of the app uses brand blue (about `#1565C0`).
- Change: pin the primary action as a full-width 52 pt bottom button above the keyboard (disabled state: navy at 25%, white text), keep the top buttons as Cancel only. Amount placeholder in 56 pt with `#9AA6BC`. Replace `.tint` defaults so Photo picker, slider, steppers and menus all use brand blue; set `.tint(Brand.blue)` at the sheet root. Add a short helper line under the amount ("You can add money later").
- Effort: M. Risk: iOS 18 fallback (bottom button bar must not rely on glass), large text, VoiceOver (disabled button needs a hint about what is missing).

### 11. Login and welcome: use the empty space and fix the dull primary button
- Screens: Login, Welcome. Files: `login-light.png`, `bienvenida-light.png`.
- Today: Welcome puts all content in the top 70% and leaves a flat dark gradient below. The Login primary button "Sign in" in its disabled state is a muted steel blue at about 2.3:1 against the navy panel and looks inactive even though it is the main action. Placeholder text in the fields is under 3:1. The login screen stays dark in Light theme, which is fine for brand but should be a stated rule.
- Change: Welcome: move the logo group down to the optical center and anchor Continue to the bottom safe area; add a 3-step progress pager (3 dots). Login: disabled button uses brand blue at 40% fill with white 80% text and enables to full `#1E73E8`; field placeholders `#8FA3C4`; field border 1.5 px blue when focused. Add a faint orange accent line under the wordmark to tie in the logo's orange bar.
- Effort: S. Risk: contrast (verify enabled and disabled both pass 4.5:1 for the label), large text (anchor button must scroll away with content, not overlap).

### 12. Reports line chart: simplify grid, direct labels, readable comparison
- Screen: Reports. File: `reportes-light.png`.
- Today: dashed vertical gridlines at 0, 10, 20 plus horizontal lines plus a dashed gray last-month line, with the y axis on the right. Legend is a hollow circle for "Last month" while the line is dashed, so the key does not match the mark. The orange "228% vs last month" in the hero is a warning color for what is just a comparison.
- Change: remove vertical grid, keep 3 horizontal rules at 8% navy, y axis labels left with "k" suffix (5k, 10k, 15k). Draw the current month in orange 2.5 pt with a final-point dot and a callout "11,818". Last month in blue-gray `#7C8BA6` solid 1.5 pt (not dashed) with an endpoint label "1,098 at day 20". Replace the legend with these direct labels. Hero comparison uses orange only when spending is above the month's budget pace, otherwise neutral white.
- Effort: M. Risk: VoiceOver (chart needs an audio graph descriptor and a text summary, which the copy already has), light contrast (gray line 3:1 minimum), large text (axis labels should drop to 3 ticks).

### 13. Month summary: color the category bars and localize labels
- Screen: Month summary. File: `resumen-light.png`.
- Today: "Where it went" bars are all brand blue regardless of category, so they do not match the category colors in Budget and Transactions. "Ocio" is Spanish inside an English UI. "You overspent" in 52 pt red above In and Out rows makes a simple summary feel like an error. The page has about 400 px of empty space at the bottom.
- Change: reuse category colors and icons from Budget on each bar (tile icon left, 8 pt bar). Show a 3-segment stacked bar of the month (essentials, flexible, savings) at the top. Overspent amount in 34 pt with a neutral card, red only for the value. Fill the bottom with a "Compare with last month" row listing the top 2 movers (Health up 2,500).
- Effort: M. Risk: light contrast of category hues on white, VoiceOver (each bar reads name, amount, percent).

### 14. Quick-action circles on Home: label weight and dark fills
- Screen: Home. Files: `inicio-light.png`, `inicio-dark.png`.
- Today: five 80 pt circles; only Expense is filled orange, the other four are white (light) or near-invisible dark fill (dark) with blue glyphs. Labels are 20 pt Inter Regular, larger than the metadata elsewhere. "Account" and "Debt" suggest creation but sit next to Income, which is a different kind of action.
- Change: circles 56 pt with 12% blue fill and 1 px border in dark (white at 14%), labels 13 pt Inter Medium. Keep Expense as the single orange. Reorder to Expense, Income, Transfer, then a "More" circle that opens Account and Debt creation. Saves about 80 px of height.
- Effort: S. Risk: large text (5 items must wrap to a 2 row grid or scroll horizontally at accessibility sizes), VoiceOver (circle needs a label, not only a glyph).

### 15. Empty and loading states
- Screens: Transactions, Goals, Debts, Reports (no empty screenshots exist in `main36`, so this is a gap to capture first).
- Today: no empty-state captures in the set, and the demo data hides them. New users on the "Use without an account" path will see lists with nothing.
- Change: each empty screen gets a 96 pt line illustration built from the logo's vocabulary (blue bars, one orange bar), a 20 pt Sora title, one sentence, and one primary button. Loading: skeleton rows with a 1.2 s shimmer, disabled when Reduce Motion is on.
- Effort: M. Risk: VoiceOver (illustration hidden, title and button read), iOS 18 fallback low.

## Light theme consistency

Known weak spot. Sheets and hero surfaces were fixed recently; the remaining issues in `compare/main36/native-screenshots`:

1. Page wallpaper: the light gradient runs blue at top-left to peach at top-right to pale blue at the bottom (`metas-light.png`, `deudas-light.png`). Cards are near white, so card edges rely on shadow alone. Add a 1 px border at navy 6% on cards, and cap the gradient chroma so the peach corner does not tint the "Edit" and "Done" glass buttons (`presupuesto-light.png` shows the Edit pill with a pink cast).
2. Secondary text: section titles (`ajustes-light.png` "Language", "Theme", `cuentas-light.png` "Banks and cash") are about `#8A8FA0` on a blue-gray gradient, close to 3:1. Use `#4A5A78` or darker for 15 pt and above semibold, `#55627C` for body secondary.
3. Disabled controls: Save and Move (`hoja-meta-light.png`, `sobres-light.png`) are under 2:1. Disabled does not need to pass, but the user must still read the label; use 45% navy text on a 8% navy fill.
4. Tints: tonal chips (`movimientos-light.png` "All" selected, `reportes-light.png` "This month") are light blue on near-white with about 1.3:1 between fill and card. Use a solid navy selected fill, as in option 7.
5. Brand blue drift: system blue appears in the settings slider and "Choose photo" (`ajustes-light.png`, `hoja-meta-light.png`). Pin one tint at the app root.
6. Shadows: hero shadows differ per screen (`cuentas-light.png` has a visible slab, `inicio-light.png` has none). Define two elevation tokens: card (0 2 8 at 8% navy) and hero (0 12 28 at 22% navy) and use only those.
7. Semantic colors: reds on white (`#B3261E`, seen in `presupuesto-light.png`) pass; amber and green text must be re-checked: use `#8A5300` and `#0E7A43` for text, keep the bright orange and green for fills only.
8. Glass over wallpaper: tab bar (`metas-light.png`) picks up blue tint from what scrolls under it; see option 5.
9. Verification: add a screenshot checklist run in Light, Dark, AMOLED, and the legacy look for each of Home, Transactions, Budget, Accounts, Goals, Debts, Reports, Settings, at default and at accessibility XXL. The `xxl-*` captures exist only for 12 screens.

## Charts and data visualization

Current: one cumulative line chart (`Insights.swift:69`, shown in `reportes-light.png`), one pie (`Views.swift:769`, partially visible at the bottom of `reportes-light.png`), progress bars on Budget, Debts and Summary, rings on Goals, and the Home bars.

1. One palette for categories, used everywhere: fixed 8 hues, each with a light-theme and dark-theme value, each tested for 3:1 against the card color. Today Budget, Transactions and Summary disagree.
2. Replace the pie with a horizontal ranked bar list (top 5 plus "Other"), each row with the category icon, amount and share. Pies lose to bars once there are more than four slices and small slices are unreadable at large text. If the donut stays, put the total in the center and limit to 5 slices.
3. Always pair color with a second cue: a text badge for over-budget, a pattern or end-cap for the comparison line. Roughly 8% of men have a color vision deficiency, and red and green are used in Transactions.
4. Direct labels instead of legends (option 12), with the last value of each series.
5. Selection: let the user drag across the line chart to see a rule line and a value tooltip (`chartXSelection`, iOS 17+, so it is available on the iOS 18 floor). Haptic tick per day.
6. Motion: animate stroke trim from 0 to 1 over 600 ms ease-out on first appear, bars grow from the baseline over 350 ms with 30 ms stagger, rings sweep 500 ms. Skip all of it when Reduce Motion is on and on re-render after edits.
7. Accessibility: every chart exposes a `AXChartDescriptor` or a single combined label ("Spending this month 11,818, last month at this date 1,098, 228 percent higher").
8. Number format: abbreviate axes (5k) but never abbreviate values in rows; keep tabular figures (`.monospacedDigit()`) so columns of amounts align, which `movimientos-light.png` already needs.
9. Large text: charts keep a fixed 160 to 200 pt height and drop to 3 axis ticks; summary text above the chart carries the meaning.

## Suggested order

Options 1, 3, 5, 6 give the largest visible change on the screens opened most often. Options 2, 7, 11, 14 are small and can ship in the same build. Options 4, 8, 9, 12, 13 are the second wave. Option 15 needs captures first.
