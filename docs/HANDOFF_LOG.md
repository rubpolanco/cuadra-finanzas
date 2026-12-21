# Handoff log

Append only. One dated entry per work session, newest at the bottom. Format is described in docs/CODEX_HANDOFF.md section 7.

## 2026-12-21, Claude Code

- Head: app code 2577ea8 (IPA v89, Build and Test green), docs and SQL copies up to ba5e7f0.
- Built since v77: Ask Cuadra, cash flow forecast, debt payoff planner, Patrimonio, reports and export, household labels and budgets, split editor, rules engine, bulk edit, receipts, unusual spending, paycheck planner, owner leaves handover.
- Owner ran SQL: security fixes, household budgets, rule conditions, budgets keep lines, owner leaves (success output not shown). Pending: none written. Verify query for owner leaves not run.
- Flags now true: SettleUpPayments, LentAndOwed, HouseholdBudgets, RuleConditions.
- Half done: see docs/CODEX_HANDOFF.md section 5. Nothing verified on a device.
- Owner decisions waiting: report rounding fix, net worth file protection, invite code length and rate limit.

## 2026-12-21, Codex

- Commit: `966f6ce`, screenshot hooks and the first UI pass for Unusual spending and Paycheck planner. Build `50806270549` and Test `50806270630` are green on that head.
- Built: synthetic in-memory screenshot data and routes for both Home cards, both full screens, both settings screens, private mode, XXL, iOS 18 fallback and the confirmed paycheck note in Cash flow. The Unusual sheet now stays open after dismissing the last finding, its Settings tile uses a semantic theme token, and the Paycheck Ask format keys are covered by the localization test.
- Half done: screenshot run `50807745100` was still in Capture screens after more than one hour. Its artifact and all `n-inusuales*` and `n-pago*` images remain unreviewed.
- Owner decision in chat: "si" authorized pushing `966f6ce`, running Build and Test, and launching screenshots. No deploy or new IPA was requested.
- SQL run or pending: none. Flags: none. New user-data files: none. Screenshot seeds are demo-only and in memory, so sign out, Delete account and Erase local data behavior is unchanged.
- Not verified on a device: all changes in `966f6ce`, the receipts package, and the existing v89 app.

## 2026-12-21, Codex continued

- Commit: `1c49380`, privacy and Dynamic Type fixes found by reviewing the completed screenshot run `50807745100`. Build `50826989788` and Test `50826989755` are green on that head.
- Built: the editable paycheck amount now uses the existing private mode blur and is hidden from VoiceOver while private mode is on. The unassigned amount stays on one line and scales down instead of splitting the decimal cents at XXL sizes. No money calculation, stored format, entitlement, migration or existing money test changed.
- Visual review: inspected the targeted Unusual spending and Paycheck planner Home cards, full screens, settings, Cash flow note, light, dark, XXL, private mode and iOS 18 fallback captures. Private mode correctly hides other amounts; layouts retain contrast and remain scrollable. Screenshot UI ran in English, so Spanish remains unverified on screen.
- IPA: owner asked to "genere el ipa cuando termines". Downloaded the `Cuadra-native-unsigned-ipa` artifact from Build `50826989788` to `ipa-native/v90/CuadraNative.ipa` and copied the same file to `ipa-native/latest/CuadraNative.ipa`; SHA256 hashes match. It is unsigned and was not uploaded to TestFlight.
- Half done: receipts package share and import remains the next physical device check. The known Unusual spending and Paycheck planner product limits remain documented in section 5.
- SQL run or pending: none. Flags: none. New user-data files: none. Sign out, Delete account and Erase local data behavior is unchanged.
- Not verified on a physical device: v90, the private paycheck blur, the XXL amount behavior and receipts package handling.
