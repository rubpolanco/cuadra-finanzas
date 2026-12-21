# Cuadra: handoff to Codex

Written by Claude Code on 2026-12-21 and kept current by both assistants. The owner (Ruben) develops Cuadra with Claude Code and Codex and wants both to keep one shared picture of the project. This file reflects app code `fd4cb34` and IPA v90. Read it fully before touching code, then follow the "Sync protocol" at the end so the other assistant can pick up where you stop.

## 1. What Cuadra is

A personal finance app by Tech Connect, built for any country (it is not Dominican specific; do not add country specific assumptions). Three clients share one Supabase backend:

- Native iOS app: `ios-native/` (SwiftUI, XcodeGen via `project.yml`, deployment target iOS 18.0, Liquid Glass only on iOS 26+ with an iOS 18 fallback). This is where almost all work happens.
- Web PWA: deployed from `dist/` to Cloudflare Pages at https://cuadra.techconnectdr.com. Still leans toward the Dominican peso internally (es-DO locale, internal DOP units, demo data). The transactions table check only allows DOP and USD. Low priority, not touched recently except the offline write queue (`offline-queue.js`).
- Capacitor wrapper: `ios/App`. Legacy.

Repo: GitHub `rubpolanco/cuadra-finanzas`, branch `main`. Brand: navy, blue, orange; fonts Sora and Inter.

## 2. Ground rules from the owner (keep them)

- No paid tier, no paywall, no Plus scaffolding. Everything is unlocked. Subscription TRACKING (detecting recurring charges) is a normal feature and must stay. An earlier mistake removed it by misreading "no subscriptions"; it was restored in `8d5576f`.
- The owner is not publishing yet. Apple signing and TestFlight stay paused until the owner adds `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` and `APPLE_TEAM_ID` to GitHub secrets (only `SIM_TOKEN` exists). Never put the .p8 key, IDs or any secret in the repo or in chat. Never write `SIM_TOKEN` into the repo.
- Money is integer cents. Do not change money math, stored data formats, entitlements or migrations without a written risk note and the owner's OK. Keep the existing money tests unchanged. `Cents.clamped` caps values at 10^15 cents.
- The owner runs ALL Supabase SQL himself in the SQL editor. You write the script (with a rollback block and a read-only verify query), hand it over, and only after he says in chat that he ran it do you copy it to `supabase/migrations/` and flip any feature flag. Never run SQL against the server yourself.
- No new third party SDK or network call without asking first. The only approved extra network call is the open.er-api.com exchange rates call.
- Never show or imply a bank connection that does not exist. Bank sync was evaluated and skipped (needs an aggregator, a backend and a privacy label change).
- No deploys or other outward facing actions without asking. The privacy page is live and the owner said keep it as is.
- Synthetic data only in screenshots, tests and demo seeds.
- Visible copy: no em dashes or en dashes, no emoji, no buzzwords, normal confident SaaS tone, no moralizing or blame. Spanish string literals are localization keys, so every one needs an English entry in `ios-native/Sources/en.lproj/Localizable.strings` (a CRLF file; append with a script that skips keys already present, and re-append after rebase conflicts). Widget strings live in `ios-native/Widget/en.lproj/Localizable.strings`.
- Use theme tokens (`theme.orange`, `theme.dangerText`, `theme.incomeText`, ...), not raw hex. Glass only on controls, never on content cards (solid `glassCard` / `noticeCard` for content). Respect private mode (`privacy()` blur and hidden from VoiceOver), Dynamic Type (`ViewThatFits`, amounts never truncate), Reduce Motion.
- Preferred skills used so far: swiftui-pro, liquid-glass, swift-concurrency-pro, swift-testing-pro, apple-skills, ui-ux-pro-max, impeccable, unslop. Do not use "iOS Agent Skills". If you do not have these, follow the same standards by hand.
- Do not copy the app "Menudo".

## 3. How to build and verify

- Claude Code worked on Windows with NO Swift compiler. CI is the only compile and test check. Workflows: "Build iOS IPA (native)" and "Test iOS (native)" run on every push to main (docs only commits do not trigger them). The Test workflow prints failing test names.
- Read a failure: `gh run view <id> --log-failed | grep error:`.
- Screenshots: `gh workflow run screenshots-native.yml --ref main` takes about 60 minutes now (308+ images). Launch args drive it: `cuadra.demo`, `cuadra.page`, `cuadra.sheet`, `cuadra.scroll`, `cuadra.theme`, `cuadra.glassLevel`, `cuadra.legacyUI`, `cuadra.empty`, `cuadra.selectSlice`, `cuadra.setupDone`, plus per feature hooks in `ShotSeed.swift` and `Shell.swift`.
- IPA after a slice: `gh run download <buildRunId> -n Cuadra-native-unsigned-ipa -D ipa-native/vN`, copy to `ipa-native/latest/CuadraNative.ipa`. The IPA is unsigned; the owner installs from that folder. Tell the owner when a new IPA is ready; do not resend old ones.
- Push hygiene: `git fetch` and rebase before each push, never force push, retry a hung push with `timeout 60 git push`. Two files with the same name break XcodeGen. Large SwiftUI bodies can time out the type checker, so split them. `Store` is `@MainActor`.
- CI green BEFORE the next push, per slice. Past agents sometimes pushed ahead; that left `40b4bce` red in history.

## 4. Current state (IPA v90, app code at fd4cb34)

Built and on main, all CI green, none of it verified on a device:

- Core: local first `Store` with a Supabase outbox, local only mode, Backup v2 (JSON, optional fields so old files decode, 25 MB cap), App lock (own window), private mode, widgets with a quick log queue, notifications (prefixes `cuadra.`, `cuadra-alert.`, `cuadra-summary.`, `cuadra-review.`, `cuadra-loan.`, `cuadra-cash.`, `cuadra-unusual.`, `cuadra-pay.`).
- Settle up payments, lent and owed (loans and repayments), subscription tracking, Ask Cuadra (rules first, Foundation Models only on iOS 26+ with grounding), cash flow forecast, debt payoff planner and loan calculator, Patrimonio (net worth with manual assets, device local), report builder and year summary with CSV and PDF export, household scope labels and "Mi parte", share an expense to the household, household budgets, split editor, rule engine and rules screen, learning from corrections, bulk edit, "Por revisar" inbox, receipts (keep photo, search, viewer, storage screen, package export and import, document camera), unusual spending alerts, paycheck planner. Splits now count by part in category dimension everywhere (`55ddba9`).
- Feature flags, all now `true` because the owner ran the SQL: `SettleUpPayments.enabled`, `LentAndOwed.enabled`, `HouseholdBudgets.enabled`, `RuleConditions.enabled`.
- Supabase migrations the owner has run (copies in `supabase/migrations/`): `202612200001_settle_up_payments`, `202612200002_lent_and_owed`, `202612200003_security_fixes`, `202701010001_household_budgets`, `202701010002_rule_conditions`, `202702010001_household_budgets_keep_lines`, `202702010002_household_owner_leaves`. The owner did not paste success output for the last four, so treat them as applied but unverified. Verify queries exist in `docs/migrations/*-verify.sql`; the owner-leaves verify query (`2027-02-household-owner-leaves-verify.sql`) has not been run or confirmed.
- Docs: `docs/options/PRO_PLAN.md` (feature investigation and the build order), `docs/options/FEATURES.md`, `VISUAL.md`, `OTHER.md`, `DESIGN_REVIEW.md` (what was visually reviewed and what was not), `docs/archive/` (shelved ideas, including the dropped paid tier proposal).
- Screenshot hooks for Unusual spending and Paycheck planner are on main at `966f6ce`. Screenshot run `50807745100` completed green. Codex reviewed all targeted light, dark, XXL, private mode and iOS 18 fallback images. `1c49380` hides the editable paycheck amount in private mode and keeps the unassigned amount on one line at XXL sizes. The unsigned IPA from Build `50826989788` is stored locally as v90 and copied to `ipa-native/latest`.
- Receipt hardening is on main at `7984fc6`: a failed photo save is reported after the transaction is saved, destructive data confirmations mention receipts, and the camera permission has English localization. Build `50836795182` and Test `50836795079` are green on that commit. `69f8c56` also clears the device local goal pace log through the common session cleanup, with a regression test. Build `50840239874` and Test `50840239947` are green on that commit. Neither commit changed money math, stored formats, entitlements or migrations.
- `4841ed2` declares `com.techconnectdr.cuadra.receipts` as Cuadra's exported package type instead of relying on a dynamic extension type. `b21f8ca` schedules debts due on days 29 to 31 on the clamped month end for a rolling six months. `fd4cb34` serializes reminder replacement and clear operations so concurrent refreshes cannot interleave. Build `50856533868` and Test `50856534073` are green on the current app head. No package contents, money math, stored format, entitlement or migration changed.

## 5. Halfway or unverified work (finish these first)

Ordered by what I would do first.

1. Nothing has been seen on a physical device. The highest value step is the owner opening v90 and reporting. The receipts package is the first specific device check: `.cuadrareceipts` is a plain folder written with FileManager and shared through ShareLink. `4841ed2` declares its exported UTI as an Apple package and public content, but Files, AirDrop and the import picker behavior still need an iPhone check. The temp export file is cleaned on the next launch, not right after sharing. If a transaction exists only in the outbox and the app dies within about 1.5 seconds, the next launch sweep deletes its photo. Camera capture uses only the first scanned page. Package encode and decode roundtrip and type identity are covered by tests.
2. Unusual spending known limits after the completed design pass: "within 48 hours" is implemented as at most 1 calendar day apart because transactions have no time of day; the 500 cent excess floor is a base currency shortcut; prior samples are capped at 40 per merchant and 100 per category.
3. Paycheck planner known limits after the completed design pass: next pay date for a paycheck already received is predicted from cadence or recurring income, so a monthly paycheck received on the 28th for a "31st" payday predicts the 28th until the user sets a date; without recurring income the largest income in the last 3 days counts as the paycheck, so a big one off deposit triggers the card; goals only get a line if they have a deadline; `saveBudgets` rewrites every budget row so confirming queues one write per envelope; undo exists only for envelope only plans in the same month with no envelope edited since.
4. Household: the owner leaves migration is applied (unverified). Known limits: a leaver with no expense or settlement row vanishes from equal splits; debts involving a former member cannot be marked paid (the settle card hides "Registrar pago"), so a "dismiss balance" action is a sensible follow up; expenses of former members are read only for everyone; the member list refreshes on the next household load. `join_household_by_code` still has no attempt limit and invite codes are 6 characters from a 32 letter alphabet; the owner has not decided on longer codes plus an attempts table (needs SQL and an app change).
5. Open decisions that need the owner's OK before you change anything (do not apply on your own):
   - Report rounding: `ReportRunner.swift:204-208` and `YearSummary.swift:318` convert each foreign currency split part separately, while `Aggregates.splitParts` gives the rounding remainder to the first part, so a report total can differ by a cent depending on grouping (example: USD 10.00 split 3.33, 3.33, 3.34 at rate 60.5 gives 60501 by category and 60500 by merchant). Proposed fix: share `Aggregates.splitParts`. Changes numbers by cents.
   - Net worth file protection: `Persistence.load` returns nil when a file cannot be read (device locked under complete file protection), `reloadWealth` then sets an empty book and the next `recordNetWorth` can overwrite the real file. Same pattern for the snapshot. Proposed fix: skip saves until the first load succeeds. Cross cutting, and it is unconfirmed that the app can launch while locked.
   - Deleting an owner account when others are in the household is now handled (hand over to the oldest member).
6. Smaller known defects, not fixed: non Gregorian device calendars break "yyyy-MM-dd" string building app wide (about 60 `Calendar.current` uses; Ask Cuadra answers "sin movimientos" on a Buddhist calendar phone); `LoanCalculator.payment` with an absurdly small rate (about 1e-13 percent) clamps to 1e15 (use `expm1` and `log1p`, but it could flip a cent); `YearSummary` savings rate `(income - expense) * 100` can overflow only with absurd sums; a snapshot write issued just before sign out can land after it (milliseconds window; fixing needs `Persistence.write` sequence resets and would break tests with fixed sequences at `MoneyCharacterizationTests.swift:262`); undoing a bulk category change leaves ids marked as hand edited so retro apply skips them; "Mi parte" scales a split transaction's amount but not its splits so that row falls back to one category; two `load(waitForRunning:)` waiters can both run; a custom category named "Otros" clashes with the SpendingMix "Otros"; loan repayment date is not checked against the loan date; `RestoreSafety` uses a user calendar DateFormatter; the subscription detector next date drifts (a fix would change a test date from 2027-01-04 to 2027-01-05 and needs approval).
7. Visual items left from `DESIGN_REVIEW.md`: "Reportes" (tab) versus "Informe" (builder) naming; many older modal forms still show both a toolbar Save and a pinned Save (fixed only on Debt plan, Loan calculator and Split editor); the Home hero keeps two blurred decorative glow circles; legacy light Home shot shows a pale Expense button (possibly a pressed state); Home ForecastCard stats still shrink text instead of stacking; BulkUI and Home rows do not show the household label; dark XXL and dark legacy remain unreviewed outside the Unusual and Paycheck flows; Spanish copy was never viewed on screen (the simulator ran in English).
8. Housekeeping: scratch branches on GitHub that can be deleted: `receipts-a`, `receipts-a2`, `receipts-b2`, `receipts-c2`, `receipts-e2`, `unusual-spending`, `unusual-spending-2`, `unusual-spending-3`, `subs-tracker`, `live-url` (check `live-url` and `subs-tracker` before deleting, they pre-date this handoff). Two migration doc headers still say "NOT APPLIED": `docs/migrations/2027-01-household-budgets.sql` and `docs/migrations/2026-12-security-fixes.sql` (the `supabase/migrations` copies say applied). Untracked locally on purpose: `www/privacidad`, `www/soporte`, `compare/`, `ipa-native/`.

## 6. Not planned or intentionally skipped

- Bank sync via an aggregator (decision memo in `PRO_PLAN.md`, feature 1).
- Any paid tier.
- Live Activity, Apple Watch, uneven (non equal) shared expense splits (needs a `split_bps` migration and changes settle up math), trip mode. These were offered as next ideas; the owner picked unusual spending and the paycheck planner instead.
- Level 2 of net worth sync (assets table) is not requested; net worth is device local.

## 7. Sync protocol between Claude Code and Codex

So both assistants stay aligned:

1. Before starting, read this file, `git log origin/main --oneline -30`, and `docs/HANDOFF_LOG.md` if it exists.
2. Keep an append only log at `docs/HANDOFF_LOG.md`. At the end of each work session add a dated entry with: commits (hashes), CI status of the head, what is built, what is half done and why, decisions the owner made in chat (quote the decision, not the whole chat), SQL the owner ran and when, SQL pending, new flags, new files that store user data (and confirmation they are removed on sign out, delete account and Erase local data), and what is not verified on a device.
3. Update the sections of this file that changed (state, halfway work, open decisions) instead of leaving stale text. If you finish an item from section 5, remove it there and log it.
4. When the owner asks you to prepare a prompt for the other assistant, regenerate this file the same way: state, halfway work, rules, decisions, protocol.
5. Never record secrets, tokens, the Apple key or personal data in any doc.
6. Commit docs only changes alone with a clear message; they do not trigger CI.
