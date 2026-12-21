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
