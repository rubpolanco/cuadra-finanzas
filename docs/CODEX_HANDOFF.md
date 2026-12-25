# Cuadra: handoff to Codex

Current session status: transfer and account batch plus the v2.0 release are complete. Five follow-up iterations are implemented on `main`. Bitrise Build #6 is green, but its Artifacts tab is empty. A replacement build is blocked by Bitrise's exhausted free allowance and its Pro trial gate. GitHub Actions and Codemagic are not release paths for this batch.

## Current session additions

- The final Bitrise workflow is `cuadra-native-unsigned` in `bitrise.yml`. Commit `fd9b00a` publishes the IPA from the fixed workspace path `/Users/vagrant/git/CuadraNative.ipa` after earlier paths were not retained by the artifact collector.
- Bitrise build `412485b6-efbc-46ec-881e-cdef47f3a9ae` (Build #6) completed all steps green, including packaging and publishing, but Bitrise reports no artifacts. Starting another build opens “Start your CI Pro trial” because the free allowance is exhausted. No subscription, card, trial or outward purchase was initiated. Once the owner enables build capacity, rerun the same workflow and verify the Artifacts tab before claiming an IPA.

- Commit `9709e5b` pins `CURRENT_PROJECT_VERSION="121"` in `codemagic.yaml`. The prior Codemagic build was labeled #13 but contained `CFBundleVersion=13`; that stale artifact is not v121. Build `6b2df2fb2ec2fb6a1d44a789` (#14) produced `CFBundleShortVersionString=1.1` and `CFBundleVersion=121`. The IPA is 6,673,857 bytes, SHA256 `6191B74F7DD8A083BBAAC6480723279BB565C74075F28A40EC9D0C13F49CBB76`, and is copied to `ipa-native/v121` and `ipa-native/latest`.

- Commits `0b24121`, `f23dab3`, `bae3353`, `d667330`, `3261c09`, `4c3e391` and `859994a` implement the five requested feature slices and their compile/test corrections. All are presentation-only except the existing recurring-income edit/delete path exposed from Paycheck Planner, with a confirmation before deletion.
- The five cards reuse existing models and integer-cent helpers. No new persistence format, migration, entitlement, feature flag, SDK, network call or SQL was added. No new user-data file was introduced; existing sign-out, Delete account and Erase local data cleanup remains unchanged.
- Manual audit passed: `git diff --check`, localization CRLF preservation and English key coverage, source secret scan, theme-token scan, private mode checks and Dynamic Type/ViewThatFits review. Impeccable `audit` was unavailable in the installed CLI, so no generated audit report is claimed.
- CI is the compile and test gate because no Swift toolchain is installed locally. Build and Test are green. Dynamic Type, VoiceOver, private mode, bilingual screenshots and physical-device behavior remain unverified on hardware.
- The owner rejected the paycheck placement control as confusing. The home card now has one fixed location at the bottom of the dashboard; the placement sheet, preference model, tests and unused localization entries were removed. The paycheck card's existing per-pay-date dismissal remains available.
- The visual and integrity pass found and fixed a duplicate paycheck render left by the placement cleanup. `Home.swift` now has one paycheck call at the bottom and uses the final stagger timing. Codemagic build `6b2deb432ec2fb6a1d44a544` completed successfully. The downloaded IPA is v120, 6,693,848 bytes, SHA256 `47897EE31BC2DBD0A6A31AEA7C7DFCFDE3620F6934B798D2FB82594CD40DD20E`.
- GitHub Build `51720660952` and Test `51720660871` for `ce986ec` remained queued without a runner during this session. The source integrity pass did confirm one paycheck call plus its view definition, `git diff --check`, CRLF localization preservation and no live secrets. Device screenshots, Dynamic Type, VoiceOver, private mode, Reduce Motion and final performance remain unverified on hardware.
- The transfer engine already existed as an integer-cent `Transfer` model and `Store.recordTransfer` path, but it was only discoverable from the Home action strip. This session adds a visible transfer button to the Accounts toolbar and a `Transferir entre cuentas` action to the Transactions add menu, both opening the existing `TransferSheet`. The sheet now makes the internal movement explicit, shows origin and destination balances, adds an account swap control, displays the exchange rate for cross-currency transfers and previews both balances after the move. No stored format, money math, migration, network call, SDK, flag or user-data file changed. Swift compilation was not available locally; `git diff --check` passed. CI and device verification remain pending.
- Build 1 transfer editing is now local: `Store.updateTransfer` reverses the original source and destination cents before applying edited cents, and `Store.deleteTransfer` reverses the original exact cents. The UI exposes edit on tap and delete with confirmation from recent transfer rows. Currency and account identities are fixed during editing. This is the first intentional money-balance mutation since the v121 handoff; the risk note and owner authorization are recorded in `HANDOFF_LOG.md`. No stored format or migration changed.
- The five-build transfer batch is complete locally. Build 2 adds `AccountDetailView` with account balance, quick actions, transfer history, recent transactions and an account health summary. Build 3 adds a dedicated `TransferHistoryView` from the Movimientos add menu. Build 4 adds status, review count, movement count and last activity to account detail. Build 5 caches account labels for transfer history, uses lazy stacks and marks private balance surfaces as combined accessibility elements. Commits are `0279116`, `d5f8c7e`, `26f5af2`, `e5bf624` and `c8f257a` after the earlier transfer entry commits.
- Full compile, screenshots and device verification are intentionally deferred until the owner authorizes the single Codemagic build after this five-build batch. No IPA was created in this batch.

## 2026-12-25, final visual and code audit before v122

- Final source review covered the changed transfer and account surfaces with Impeccable guidance: theme tokens, private mode, Dynamic Type-friendly sizing, VoiceOver labels, lazy rendering and compact mobile hierarchy. `git diff --check` passed and all new visible Spanish keys were confirmed in the English CRLF localization file. The installed Impeccable CLI has no `audit` command, so no generated audit report is claimed.
- Codemagic is pinned to `CURRENT_PROJECT_VERSION=122` in both `codemagic.yaml` and `ios-native/project.yml`; marketing version remains `1.1`. No money math, stored format, migration, entitlement, flag, SDK, network call, SQL or secret changed. No new user-data file was introduced; existing sign out, Delete account and Erase local data cleanup remains unchanged.
- CI and Codemagic build are pending after the final push. Device installation, screenshots, bilingual layout, Dynamic Type, VoiceOver, private mode, Reduce Motion, outbox behavior and physical performance remain unverified until the owner tests the IPA.

- Commits `8415171` and `7f53d08` complete the five requested feature slices. The first Codemagic attempt `6b2d86172ec2fb6a1d4481bc` failed on a missing return in `PaycheckStore.swift`; `7f53d08` corrected it and the successful retry is `6b2d872c2ec2fb6a1d448244`.
- IPA v118 is stored at `ipa-native/v118/CuadraNative.ipa` and `ipa-native/latest/CuadraNative.ipa`, unsigned, 6,593,667 bytes, SHA256 `537649BA899772C04980110D110E0F1CFE5F078E7D01B8950278393581ED8238`.
- No money math, stored formats, migrations, entitlements, flags, network calls, SDKs or SQL changed. No SQL was run or is pending. New UserDefaults preferences for Home-card placement and paycheck dismissal are user-scoped and are removed by the existing sign-out, Delete account and Erase local data cleanup paths.
- Dynamic Type, VoiceOver, private mode, screenshot rendering, bilingual visual layout and physical-device behavior remain unverified on hardware.

Written by Claude Code on 2026-12-21 and kept current by both assistants. The owner develops Cuadra with Claude Code and Codex and wants both to keep one shared picture of the project. Read it fully before touching code, then follow the "Sync protocol" at the end so the other assistant can pick up where you stop.

Update 2026-12-25: owner approved marketing version `2.0` for the next artifact. Build number remains `122`; both native targets now use `2.0`.

Codemagic build `6b2e8cce2ec2fb6a1d44e635` completed successfully from `main` after the owner asked to use Codemagic instead of GitHub. The run reached Build unsigned app, Package unsigned IPA, Publishing and Cleaning up successfully. The v2.0 IPA download was not copied locally in this session; use the Artifacts tab on the build page.

## Current visual cohesion pass

- `Theme.swift` now owns the hero start, hero end and secondary-on-hero tones. `Glass.swift` and `Home.swift` consume those tokens so the main money path does not drift between light, dark and AMOLED themes.
- `Brand.swift` uses Dynamic Type aware Sora/Inter typography for the Cuadra lockup. `Shell.swift` uses the native inset grouped list treatment with hidden scroll indicators for the Más destination.
- `git diff --check` passed. No Swift toolchain is installed locally, so CI/Codemagic remains the compile and test gate. No money math, stored data format, migration, entitlement, flag, SDK, network call or SQL changed. No new user-data files or flags were added; existing sign out, Delete account and Erase local data cleanup remains unchanged.
- Half done: screenshots, bilingual visual layout, Dynamic Type at XXL sizes, VoiceOver, private mode, Reduce Motion and physical-device behavior are not verified for this pass. No new Codemagic build was started.

## Five-iteration follow-up batch

- Iteration 1, commit `9f42313`: Cash Flow now labels unavailable exchange-rate inputs as `Faltante` in the confidence block, making the projection's limitation explicit.
- Iteration 2, commit `580ace8`: Goal Scenarios now provide quick presets for an extra contribution, an income drop and a debt increase. They only populate the existing temporary fields; they never mutate the goal or transactions.
- Iteration 3, commit `f3f2c4c`: Net Worth explanation rows now use semantic icons and 44-point rows for faster scanning and accessibility.
- Iteration 4, commit `810e88a`: Recurring review queue now has a bulk `Marcar todos como revisados` action using the existing user-scoped review preferences.
- Iteration 5, commit `c6b8332`: Receipt confidence remains visible inside the transaction form after the alert is dismissed, so low-confidence fields stay reviewable before save.
- These changes add no money math, stored formats, migrations, entitlements, flags, SDKs, network calls or SQL. New visible Spanish copy has English entries in the CRLF localization file. No new user-data files were added; existing sign out, Delete account and Erase local data cleanup remains unchanged.
- Final checks before Bitrise: `git diff --check`, localization key coverage, source secret scan and theme-token review. Local Swift compilation is unavailable. Bitrise is the only intended compile/package check for this batch.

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

## 4. Current state (app code 129e303, six-iteration batch complete locally, final audit in progress)

Built and on main, all CI green, none of it verified on a device:

- Core: local first `Store` with a Supabase outbox, local only mode, Backup v2 (JSON, optional fields so old files decode, 25 MB cap), App lock (own window), private mode, widgets with a quick log queue, notifications (prefixes `cuadra.`, `cuadra-alert.`, `cuadra-summary.`, `cuadra-review.`, `cuadra-loan.`, `cuadra-cash.`, `cuadra-unusual.`, `cuadra-pay.`).
- Settle up payments, lent and owed (loans and repayments), subscription tracking, Ask Cuadra (rules first, Foundation Models only on iOS 26+ with grounding), cash flow forecast, debt payoff planner and loan calculator, Patrimonio (net worth with manual assets, device local), report builder and year summary with CSV and PDF export, household scope labels and "Mi parte", share an expense to the household, household budgets, split editor, rule engine and rules screen, learning from corrections, bulk edit, "Por revisar" inbox, receipts (keep photo, search, viewer, storage screen, package export and import, document camera), unusual spending alerts, paycheck planner. Splits now count by part in category dimension everywhere (`55ddba9`).
- Feature flags, all now `true` because the owner ran the SQL: `SettleUpPayments.enabled`, `LentAndOwed.enabled`, `HouseholdBudgets.enabled`, `RuleConditions.enabled`.
- Supabase migrations the owner has run (copies in `supabase/migrations/`): `202612200001_settle_up_payments`, `202612200002_lent_and_owed`, `202612200003_security_fixes`, `202701010001_household_budgets`, `202701010002_rule_conditions`, `202702010001_household_budgets_keep_lines`, `202702010002_household_owner_leaves`. The owner did not paste success output for the last four, so treat them as applied but unverified. Verify queries exist in `docs/migrations/*-verify.sql`; the owner-leaves verify query (`2027-02-household-owner-leaves-verify.sql`) has not been run or confirmed.
- Docs: `docs/options/PRO_PLAN.md` (feature investigation and the build order), `docs/options/FEATURES.md`, `VISUAL.md`, `OTHER.md`, `DESIGN_REVIEW.md` (what was visually reviewed and what was not), `docs/archive/` (shelved ideas, including the dropped paid tier proposal).
- Screenshot hooks for Unusual spending and Paycheck planner are on main at `966f6ce`. Screenshot run `50807745100` completed green. Codex reviewed all targeted light, dark, XXL, private mode and iOS 18 fallback images. `1c49380` hides the editable paycheck amount in private mode and keeps the unassigned amount on one line at XXL sizes. The unsigned IPA from Build `50826989788` remains stored locally as v90; v91 now supplies `ipa-native/latest`.
- Receipt hardening is on main at `7984fc6`: a failed photo save is reported after the transaction is saved, destructive data confirmations mention receipts, and the camera permission has English localization. Build `50836795182` and Test `50836795079` are green on that commit. `69f8c56` also clears the device local goal pace log through the common session cleanup, with a regression test. Build `50840239874` and Test `50840239947` are green on that commit. Neither commit changed money math, stored formats, entitlements or migrations.
- `4841ed2` declares `com.techconnectdr.cuadra.receipts` as Cuadra's exported package type instead of relying on a dynamic extension type. `b21f8ca` schedules debts due on days 29 to 31 on the clamped month end for a rolling six months. `fd4cb34` serializes reminder replacement and clear operations so concurrent refreshes cannot interleave. Build `50856533868` and Test `50856534073` are green on that head. No package contents, money math, stored format, entitlement or migration changed.
- `07eca27` makes the Home cash flow metrics stack at large Dynamic Type sizes instead of shrinking monetary values and adds a directed XXL screenshot hook. Screenshot run `50900067150` is green and its light and dark captures show the amounts stacked, complete and legible. Those captures exposed a truncated metric title; `0cef46d` lets the title wrap. Build `50918267012` and Test `50918266997` are green on the final app head. The final one-line title wrap was not re-captured. The unsigned IPA from Build `50918267012` is stored locally as v91 and copied to `ipa-native/latest`; both files have SHA256 `73E5FFF7161494FE3A2F8710B9B6FB09B08D9A595205F6F98A23B18A4D05EB9A`.
- `452f696` is a visual consistency pass: forms with a pinned bottom action no longer repeat the same save action in the navigation bar, the More menu uses theme colors instead of per-row raw colors, Report builder is named `Reportes` in both languages, and Home plus Review Inbox transaction rows show household scope labels when present. The screenshots workflow now includes focused Spanish captures for Home, Transactions, More and Reports. Build `50934664535` and Test `50934664755` (attempt 2) are green. IPA v92 is stored in `ipa-native/v92` and `ipa-native/latest` with SHA256 `E1C6135497B142F0FD201FA6CAD98082F47F0028FF5C817EC60B7AB54A8F7514`. Screenshot run `50942059953` is in progress.
- `b9c403d` adds a dedicated Reconciliation center from Accounts. It summarizes pending account reviews, shows the recorded balance and associated transaction count, and opens the existing statement-balance reconciliation flow. Completion status is session-only; no new persisted field, migration, network call or money calculation was added. The original push-triggered Build `50944177314` and Test `50944175284` were cancelled by runner queue with no steps started.
- Build `50951798439` was run manually after the owner requested IPA only and completed green. IPA v93 is stored in `ipa-native/v93` and copied to `ipa-native/latest`; SHA256 `7937D51EBE8FB735577B570C120D103969D724BEE64EA4EF972C434B050281EC`. Test was not relaunched for this IPA by owner request.
- `6ba94c0` improves statement imports. The existing preview now clearly explains duplicate omission, and the import-complete alert can undo only the most recent imported rows without changing account balances. Undo state is in memory only and is cleared by common session cleanup; no stored format, migration, network call or money math changed. Build `50953333407` completed green. IPA v94 is stored in `ipa-native/v94` and copied to `ipa-native/latest`; SHA256 `68C1B1775F9656C6632F523DAB5EC0614085D8EC3722C9FAEF2F1742E80F2AF1`. Test was not used as a release gate by owner request.
- `907ccb8` adds feature #3, a Credit Card Center that summarizes current balance, minimum payment, statement balance when existing transactions can be matched, cycle timing and estimated interest using existing `Debt` and `CardCycle` data. It also adds feature #4, a Financial Calendar entry that combines recurring income, recurring bills and debt minimum payments and shows projected income, outflows and balance. No new stored fields, migrations, network calls, money math or user-data files were added. Build `50955714686` completed green. IPA v95 is stored in `ipa-native/v95` and copied to `ipa-native/latest`; SHA256 `D2DAF7A80B4044783390D6B04971A611C20C6FD2FDC327F40431A0C28F2953A5`. Test was not used as a release gate by owner request.
- `cd9b261` adds feature #5, forecast confidence labels that separate the current balance, scheduled events, estimated events and missing exchange rates. It adds feature #6, a temporary Goal Scenarios sheet for extra monthly contributions, income drops and debt payment increases. Scenarios use integer cents, change nothing stored and are not uploaded. Build `50958104062` completed green. IPA v96 is stored in `ipa-native/v96` and copied to `ipa-native/latest`; SHA256 `81BDC5C73D4FD096698CFC1ECD9F53DCBC9B4E56585A69ECCA5B969EDD8C289C`. Test was not used as a release gate by owner request.
- `df99d0c` adds feature #7, an explainable net worth card that decomposes the recorded monthly change into spending, debt payments, asset valuation changes and an exact residual for account and currency movement. It adds feature #8, a session-only recurring review queue for newly detected recurring charges, price increases, upcoming renewals and missing recurring income. No new stored fields, migrations, network calls or automatic data changes were added. Build `50960305439` completed green. IPA v97 is stored in `ipa-native/v97` and copied to `ipa-native/latest`; SHA256 `6F0A858C637C1256D76034FC69D22BBD0BF59322242CA5B9250F89D9AA4E5EA7`. Test was not used as a release gate by owner request.
- `c9fe929` and `49aa7a2` add feature #9, receipt extraction review. Vision parsing now hints currency and calculates confidence; scans below 80 percent require an explicit confirmation before the transaction can be saved, and all fields remain editable. They add feature #10, six local saved transaction views for PayPal, international accounts, subscriptions, debt payments, household entries and needs review, with a small manager to restore or remove views. No receipt format, transaction format, money math, migration, network call or new user data file changed. Build `50963568259` completed green. IPA v98 is stored in `ipa-native/v98` and copied to `ipa-native/latest`; SHA256 `E970CEE9FBA177D69D71ABBF2832FEEFBD7F45F89CA4AE70644683953DFDAEA1`. Test was not used as a release gate by owner request.

## Current session additions

- Impeccable doctor was run against the repo. With owner approval, `DESIGN.md` was compacted to a 130 byte map and the complete 3697 byte source moved to `.impeccable/design-full.md`; no product code or visual behavior changed.
- The budget screen now shows a session-only health card that flags categories over plan or without a plan but with recent spending. It derives from existing transactions and budgets, uses the existing integer-cent helper and adds no persistence or new source of truth.
- The first CI run for `c17728d` failed because the localization append script omitted semicolons in new `.strings` entries. The entries were corrected before this health-card push; the new head needs a fresh Build and Test result.
- The follow-up `c75e62b` build exposed a SwiftUI `Section("Vista del plan")` initializer ambiguity. It is now expressed with explicit header and footer closures; a new CI run is required.
- Local follow-up polish, not pushed by owner direction to skip three builds: each budget row now shows the recent three-month average alongside the current plan when history exists. It is display-only and uses the same existing recommendation helper.
- Another local, unpushed polish adds `Usar el plan anterior` to the budget editor. It copies the existing previous-month rows into the form only; nothing persists until the normal Save action.
- The budget editor now switches its plan and rollover controls to a vertical layout at accessibility Dynamic Type sizes, while retaining the compact row at normal sizes.
- The budget and budget editor lists now include any non-empty category names already present in current or previous saved budget rows, after the standard categories. This exposes existing custom lines without adding a new persistence format or category table.
- The budget editor now lets the user add a custom category name to the draft and save it through the existing budget row upsert. It validates a non-empty name and does not create a separate category store.
- A local, unpushed `BudgetReviewSheet` is now available from Presupuesto. It summarizes unreviewed transactions, over-plan categories and spending without a matching budget category. Counts are derived at presentation time and are not persisted.
- Working tree feature pass: the budget editor now offers display-only recommendations from the last three completed months, with per-category apply actions, plus a fixed versus flexible plan summary and rollover count. Recommendations use whole cents through `BudgetMath.averageCents`; no transaction, budget, migration or network format changed. A focused `BudgetMathTests` case covers the average helper.
- CI has not run yet because this session has no Swift toolchain; the latest green release remains Codemagic v115 (`6b2c67742ec2fb6a1d43fce5`). No IPA was requested in this pass. Localization entries were added for every new Spanish string. Physical-device, screenshot, Dynamic Type and VoiceOver review of this new sheet remain pending.

- Commit `4e39af7` briefly pinned Codemagic to Xcode 16.4 for a retry; that build failed because Cuadra uses Liquid Glass APIs unavailable in Xcode 16.4. Commit `0679865` restored `xcode: latest`, which selected Xcode 27.2 and supports those APIs.
- Commit `9218720` changes only the access level of the existing `saveCorrections()` helper so `BulkEdit.swift` can persist its already existing correction cleanup. Codemagic build `6b2c67742ec2fb6a1d43fce5` completed green and published `CuadraNative.ipa`.
- IPA v115 is stored in `ipa-native/v115/CuadraNative.ipa` and copied to `ipa-native/latest/CuadraNative.ipa`. SHA256: `1CF800AB4FFBF6ADCD7FAAE7D7F2A255032703A410E486B7E5E4A930DC892ABE`.
- No SQL was run or is pending, no flags changed, and no new files store user data. Existing sign out, Delete account and Erase local data cleanup is unchanged. Test and screenshot workflows were not used as release gates by owner direction. Physical-device installation and full screenshot review remain unverified.

- `8759e82` closes a receipt review bypass: low confidence extraction now requires confirmation even when the user chooses not to keep the receipt photo. Build `50966145378` completed green. IPA v99 is stored in `ipa-native/v99`; SHA256 `91D6C4951A25B7AE3C35FE8B33E2A2F32CD2D0741701A0386413278CBA606167`.
- `eb394da` restores the translucent material on the primary tab bar with the same system material path used by the settings sheet, allowing iOS 26 to render native Liquid Glass while keeping the iOS 18 fallback. Build `50966930383` completed green. IPA v100 is stored in `ipa-native/v100` and copied to `ipa-native/latest`; SHA256 `9CD81B74FA4740E5DA98FAA2077189F85E692BF71FEEC57777D79B46CBB8D3AD`.
- No money math, stored formats, entitlements, migrations, network calls or user-data files changed. Physical-device behavior, screenshots, Spanish layout, Dynamic Type, VoiceOver and private mode remain unverified for this pass.

## Current session additions

- `67a7b5b` launches Cuadra Plan as a cohesive decision surface over the existing cash flow forecast, paycheck planner, debt payoff planner and goals. It adds no second source of truth, no stored planning format, no migration and no network call. The More menu includes `Plan de dinero`, and the launch hook accepts `cuadra.sheet=plan`.
- Marketing version is now `1.1` for the app and widget. CI keeps the monotonic Apple build number from `github.run_number`; this IPA is locally labeled v101 and the embedded CI build is 291. Build `50970781335` completed green. IPA v101 is stored in `ipa-native/v101` and copied to `ipa-native/latest`; SHA256 `F6959535DC7AF059F3B5A93D762D46F60E27FD3BD6476B35F00D26C0B7ECBC04`.
- Face ID was already implemented. `Security.swift` now gives the lock screen a restrained breathing halo, dashed biometric ring and glass unlock control, while honoring Reduce Motion and keeping the existing LocalAuthentication flow.
- No money math, stored formats, entitlements, migrations, network calls or user-data files changed. Physical-device behavior, screenshots, Spanish layout, Dynamic Type, VoiceOver and private mode remain unverified for this pass.

## Latest audit additions

- Full visual, bug and security pass completed on the v1.1 slice. The only concrete defect found was an untranslated Face ID accessibility hint; it is now routed through `tr()` and has an English entry. Impeccable's native detector could not attach because it requires a running browser page, so the native review was performed from source, tokens and existing HIG patterns.
- Commit `8a78644` is the audited head. Build `50971953296` completed green. IPA v102 is stored in `ipa-native/v102` and copied to `ipa-native/latest`; SHA256 `CCEFC6C6379ABEEE75340816FD9D374674EB3841BDB411FDC2C822D4FC8275D6`.
- No secrets, SDKs, network calls, SQL, migrations, money math, stored formats, entitlements or new user-data files were introduced. Test was not used as a release gate by owner instruction.
- Physical device, screenshot artifacts, Spanish on-screen layout, Dynamic Type, VoiceOver and private mode remain unverified.

## Latest Home integration

- Commit `a816fb3` is the current app head. It adds a compact `MoneyPlanCard` to Inicio so the existing Cuadra Plan is discoverable without duplicating metrics or creating a second planning flow. The same Plan remains available from Más.
- Build `51038736359` completed green. IPA v103 is stored in `ipa-native/v103` and copied to `ipa-native/latest`; SHA256 `678E5BF78827E80E64F998CF13B6B7A748B16A0D7A24DD1451FBF5E98792059E`.
- No money math, stored formats, entitlements, migrations, secrets, network calls, SDKs or new user-data files changed. Test was not used as a release gate by owner instruction.
- Physical device, screenshots, Spanish on-screen layout, Dynamic Type, VoiceOver and private mode remain unverified for this Home entry point.

## Dynamic Type pass

- Commit `c9f3729` adapts Inicio quick actions, upcoming payment titles and the Cuadra Plan route metrics, actions, signals and event titles for accessibility Dynamic Type sizes. It restructures rows instead of shrinking financial values or clipping labels.
- Build `51041212629` is queued. IPA v103 remains the latest green artifact until this Build completes.
- No money math, stored formats, entitlements, migrations, secrets, network calls, SDKs or new user-data files changed.

## Dynamic Type transaction rows

- Commit `acc7b7a` lets transaction amounts use up to two lines at accessibility sizes instead of forcing a single horizontal line. Normal sizes remain compact; no money calculation or stored format changed.
- Build `51152377803` attempt 2 completed green. IPA v106 is stored in `ipa-native/v106` and copied to `ipa-native/latest`; SHA256 `02CD022A1D98DA5D6DC0619BD5071BCEA8B155D34879DD6FDE6871828D9027DE`.

## Expense button reliability

- Commit `7e1ad33` removes the nested interactive glass effect from Inicio's Gasto button. The icon glass remains visual only, the Button is the sole interactive surface, and the label has an explicit rectangular hit area to avoid intermittent taps on iOS 26.
- Build `51172199507` attempts 1 and 2 were cancelled by the runner after 15 minutes without compiling. Attempt 3 remains queued. Manual Build `51186508194` is also queued with no runner assigned. IPA v106 remains the latest green artifact.

## v107 visual card pass

- Commit `ae72368` strengthens the Home Unusual spending and Paycheck planner cards with semantic icon badges, a visible unusual finding count, and an accessibility-size fallback for the Unusual header. The Paycheck card keeps the existing data and actions. Build `51207138970` completed green. IPA v107 is stored in `ipa-native/v107` and copied to `ipa-native/latest/CuadraNative.ipa`; SHA256 `3BAA8B4CE63172D1E88DB617455E85ECB481B5F09D8F59DCE647C632D9257B00`.
- No money math, stored formats, entitlements, migrations, secrets, SDKs, network calls or user-data files changed. Test `51207139040` was cancelled by owner policy. Screenshot artifact review and physical-device review remain outstanding.

## v108 loan repayment date guard

- Commit `38aeff1` prevents a loan repayment from being dated before the loan itself. The date picker starts at the loan date, the save action is disabled with a localized explanation when invalid, and `Store.recordLoanRepayment` validates again before queuing or storing the row. Added a focused unit test; no money math, stored formats, migrations, network calls, SDKs, flags or user-data files changed.
- Build `51211042375` completed green. IPA v108 is stored in `ipa-native/v108` and copied to `ipa-native/latest/CuadraNative.ipa`; SHA256 `D5C553FE2BD13058B1163EBA2F9A2F869A0FE9E1E59260504E57DFA64E42EC4A`.
- Test `51211042221` was cancelled by owner policy. Screenshot artifact review, Dynamic Type and physical-device review remain outstanding. SQL run or pending: none. Existing sign out, Delete account and Erase local data cleanup is unchanged. No new user-data files were added.

## v109 completion pass

- Commit `dd6b3e4` fixes the restore safety-copy timestamp to use the Gregorian calendar while retaining the existing `yyyyMMdd-HHmmss` file format. This closes one smaller defect without changing money math, stored formats, migrations, network calls, SDKs, flags or user-data files.
- Build `51214732191` completed green. IPA v109 is stored in `ipa-native/v109` and copied to `ipa-native/latest/CuadraNative.ipa`; SHA256 `9938FF97283FBF274E38792C3B9644E8292D08AC2B252B998DAA9097BB925196`. Test `51214732244` was cancelled by owner policy.
- Screenshot run `51214057424` built the simulator successfully but was cancelled after nearly an hour in its capture loop, before artifact upload. Receipt package review found no source-level issue; existing tests cover package type, manifest, hash integrity, duplicate handling, traversal and symlink rejection, file protection and cleanup. Physical-device Files, AirDrop and import-picker behavior remain unverified. SQL run or pending: none. No new user-data files were added and existing cleanup on sign out, Delete account and Erase local data is unchanged.

## v110 release build

- No app code changed after `dd6b3e4`; the owner asked to finish the pass and compile v110. Manual Build `51223518582` completed green from the current head. IPA v110 is stored in `ipa-native/v110` and copied to `ipa-native/latest/CuadraNative.ipa`; SHA256 `EB34E973AFCBC5CD536A587AF30820E630DD9C9AE8C4B2EA1499C069A5715BEA`.
- The long screenshot run `51214057424` was cancelled after nearly an hour in `Capture screens` with no failure reported and no artifact uploaded. Local screenshots remain source-level evidence only. Test was not launched for this manual IPA by owner policy. No SQL, migrations, flags, SDKs, network calls or user-data files changed.

## v111 accessibility and concurrency pass

- Commit `01f69a0` serializes callers waiting on an in-flight Store load, preventing duplicate downloads when two sign-in callbacks resume together. Dynamic Type paths in Home, Paycheck and Unusual use wrapping and `ViewThatFits`; `privacy()` hides private values from VoiceOver as well as blurring them. The broad non Gregorian calendar issue remains unmodified because it touches many date paths and could change stored comparisons.
- Build `51234915493` completed green. IPA v111 is stored in `ipa-native/v111` and copied to `ipa-native/latest/CuadraNative.ipa`; SHA256 `3F165902D9B2F8B0C3D25E9BB364D88DE21F0DCD99DDCA8BB7730E311217C07D`. Test `51234915455` was cancelled by owner policy. Physical-device and full screenshot artifact review remain unverified.

## Dynamic Type compile follow-up

- Build `51041212629` failed at `Home.swift:407` because SwiftUI does not accept the combined optional width and maxWidth frame arguments. Commit `fb37370` replaces that with a type-safe conditional Group: accessibility sizes use a fixed 86 point action tile, other sizes retain the expanding row.
- Build `51044036670` completed green. IPA v104 is stored in `ipa-native/v104` and copied to `ipa-native/latest`; SHA256 `2CEEB8376BC7B495EA6FD7F07569A65BC45F9A387A519E1B7749A1D8266EADE6`.

## Dynamic Type card follow-up

- Commit `c17b655` adapts Home account cards and category spending rows for accessibility sizes. Account names can wrap and cards widen; category names and amounts stack instead of competing for one line.
- Build `51108808316` completed green. IPA v105 is stored in `ipa-native/v105` and copied to `ipa-native/latest`; SHA256 `1D85516D766339C9FA083281BF553BDDC831440F9F8E8088E0E06B1D07290B11`.
- No money math, stored formats, entitlements, migrations, secrets, network calls, SDKs or new user-data files changed.

## v112 grouped spending label fix

- Commit `471575b` renames only the display label for SpendingMix's rolled-up remainder from `Otros` to `Otros gastos agrupados`, with the English localization `Grouped other spending`. The saved category name `Otros`, amounts, stored formats, money math, migrations, network calls, SDKs, flags and user-data files are unchanged.
- Build `51240399209` and manual retry `51338946556` were cancelled after the macOS runner queue stalled. Manual Build `51339907331` completed green from `main`. IPA v112 is stored in `ipa-native/v112` and copied to `ipa-native/latest`; SHA256 `393B51B1ED6452231F41F2631F7B3B22614CC15BAC9F4B8A053EB869B8E94F1D`. Test `51240399161` was cancelled by owner policy. Physical-device behavior and screenshot artifact review remain unverified.

## v113 dashboard performance pass

- Commit `a947e7f` changes only the Home screen's eager `VStack` content stack to `LazyVStack`, deferring offscreen card construction while preserving the existing order, layout, actions and data. No money math, stored formats, migrations, network calls, SDKs, flags or user-data files changed.
- Build `51342034087` completed green. IPA v113 is stored in `ipa-native/v113` and copied to `ipa-native/latest`; SHA256 `53C421485213995E4B09FD2C8E49B8173B30F36944ACCAF1C8FEB8EFED69CD95`. Test `51342033857` was cancelled by owner policy. Physical-device behavior and screenshot artifact review remain unverified.

## v114 loans performance pass

- Commit `86e0740` changes only the outer loans list from `VStack` to `LazyVStack`, deferring offscreen person and loan cards while preserving the existing layout, actions and data. No money math, stored formats, migrations, network calls, SDKs, flags or user-data files changed.
- Builds `51438894236` was cancelled after the queue stalled; fresh manual Build `51439705159` is queued on the macOS runner. Test `51438894149` was cancelled by owner policy. No v114 IPA is available yet; v113 remains the latest delivered IPA. Physical-device behavior and screenshot artifact review remain unverified.

## v114 debt progress polish

- Commit `3e5624c` adds a native repayment progress bar to each loan row, using existing integer-cent repayment totals only for display. It adds no stored fields, migrations, network calls, SDKs, flags or new user-data files.
- Builds `51438894236`, `51439705159` and `51447440561` were cancelled or stalled before starting with no job logs. No v114 IPA is available yet. Physical-device behavior and screenshot artifact review remain unverified.

## v114 native runner fallback

- Commit `4e28505` changes only the native IPA workflow runner from `macos-15` to `macos-latest`. XcodeGen, the native Xcode build, unsigned packaging and artifact name are unchanged. The legacy Capacitor workflow was not used because it would not compile the current native app.
- Build `51448204488` is still queued on `macos-latest`, so this alternate runner confirms the current blocker is GitHub macOS capacity rather than an app compile error. No v114 IPA is available yet.

## v114 Codemagic fallback

- Commit `84fe308` adds root `codemagic.yaml` workflow `cuadra-native-unsigned`. It runs XcodeGen, the same native `xcodebuild` command, ad hoc entitlement signing and unsigned IPA packaging on a Codemagic macOS M2 machine. It adds no SDK, network call in the app, secret, entitlement or stored data.
- Owner must connect `rubpolanco/cuadra-finanzas` in Codemagic and start `cuadra-native-unsigned`. No Codemagic build has been run from this session, so no v114 IPA is available yet. Physical-device behavior and screenshot artifact review remain unverified.

## v116 Codemagic build

- Commit `3a16c1b` fixes the rollover toggle accessibility modifier in the budget editor. The first Codemagic attempt failed at `NativeExtra2.swift:320` because `labelsHidden` was passed a Boolean; the corrected call uses `.labelsHidden()` with an explicit VoiceOver label. Manual Codemagic build `6b2d4cad2ec2fb6a1d44665c` completed green and published the unsigned IPA. IPA v116 is stored in `ipa-native/v116` and copied to `ipa-native/latest`; SHA256 `9486E22F411E0B971FADFBA466BB010B6BA1710529BAEC8CEAA8DE2B30074947`. Physical-device, screenshot artifact, full bilingual visual and Dynamic Type review remain unverified.

## v115 bulk edit undo fix

- Commit `1f96612` clears only the new manual category markers created by a bulk category edit when the user taps Undo. Markers that existed before the edit remain, so future rule application still respects prior user choices. The fix adds a small regression test and changes no transaction format, money math, migration, network call, SDK, flag or user-data file.
- Test `51465914945` is in progress after checkout, project generation and simulator selection. Build `51465914961` is queued. No v115 IPA is available yet; physical-device and screenshot artifact review remain unverified.

## 5. Halfway or unverified work (finish these first)

Ordered by what I would do first.

1. Nothing has been seen on a physical device. The highest value step is the owner opening v91 and reporting. The receipts package is the first specific device check: `.cuadrareceipts` is a plain folder written with FileManager and shared through ShareLink. `4841ed2` declares its exported UTI as an Apple package and public content, but Files, AirDrop and the import picker behavior still need an iPhone check. The temp export file is cleaned on the next launch, not right after sharing. If a transaction exists only in the outbox and the app dies within about 1.5 seconds, the next launch sweep deletes its photo. Camera capture uses only the first scanned page. Package encode and decode roundtrip and type identity are covered by tests.
2. Unusual spending known limits after the completed design pass: "within 48 hours" is implemented as at most 1 calendar day apart because transactions have no time of day; the 500 cent excess floor is a base currency shortcut; prior samples are capped at 40 per merchant and 100 per category.
3. Paycheck planner known limits after the completed design pass: next pay date for a paycheck already received is predicted from cadence or recurring income, so a monthly paycheck received on the 28th for a "31st" payday predicts the 28th until the user sets a date; without recurring income the largest income in the last 3 days counts as the paycheck, so a big one off deposit triggers the card; goals only get a line if they have a deadline; `saveBudgets` rewrites every budget row so confirming queues one write per envelope; undo exists only for envelope only plans in the same month with no envelope edited since.
4. Household: the owner leaves migration is applied (unverified). Known limits: a leaver with no expense or settlement row vanishes from equal splits; debts involving a former member cannot be marked paid (the settle card hides "Registrar pago"), so a "dismiss balance" action is a sensible follow up; expenses of former members are read only for everyone; the member list refreshes on the next household load. `join_household_by_code` still has no attempt limit and invite codes are 6 characters from a 32 letter alphabet; the owner has not decided on longer codes plus an attempts table (needs SQL and an app change).
5. Open decisions that need the owner's OK before you change anything (do not apply on your own):
   - Report rounding: `ReportRunner.swift:204-208` and `YearSummary.swift:318` convert each foreign currency split part separately, while `Aggregates.splitParts` gives the rounding remainder to the first part, so a report total can differ by a cent depending on grouping (example: USD 10.00 split 3.33, 3.33, 3.34 at rate 60.5 gives 60501 by category and 60500 by merchant). Proposed fix: share `Aggregates.splitParts`. Changes numbers by cents.
   - Net worth file protection: `Persistence.load` returns nil when a file cannot be read (device locked under complete file protection), `reloadWealth` then sets an empty book and the next `recordNetWorth` can overwrite the real file. Same pattern for the snapshot. Proposed fix: skip saves until the first load succeeds. Cross cutting, and it is unconfirmed that the app can launch while locked.
   - Deleting an owner account when others are in the household is now handled (hand over to the oldest member).
6. Smaller known defects, not fixed: non Gregorian device calendars break "yyyy-MM-dd" string building app wide (about 60 `Calendar.current` uses; Ask Cuadra answers "sin movimientos" on a Buddhist calendar phone); `LoanCalculator.payment` with an absurdly small rate (about 1e-13 percent) clamps to 1e15 (use `expm1` and `log1p`, but it could flip a cent); `YearSummary` savings rate `(income - expense) * 100` can overflow only with absurd sums; a snapshot write issued just before sign out can land after it (milliseconds window; fixing needs `Persistence.write` sequence resets and would break tests with fixed sequences at `MoneyCharacterizationTests.swift:262`); undoing a bulk category change leaves ids marked as hand edited so retro apply skips them; "Mi parte" scales a split transaction's amount but not its splits so that row falls back to one category; the subscription detector next date drifts (a fix would change a test date from 2027-01-04 to 2027-01-05 and needs approval).
7. Visual items left from `DESIGN_REVIEW.md`: the Home hero keeps two blurred decorative glow circles; legacy light Home shot shows a pale Expense button (possibly a pressed state); dark XXL and dark legacy remain unreviewed outside the Unusual, Paycheck and Home ForecastCard flows; Spanish screenshots are running in `51214057424` on the v1.1 head. Existing local captures show the Home bottom bar material and XXL amount stacking correctly. The final ForecastCard title-wrap line in `0cef46d` compiled and tested green but was not re-captured after the `50900067150` screenshot exposed the truncation. v107 adds a source-level hierarchy pass to the Unusual and Paycheck Home cards, but the new large screenshot artifact is still running and physical-device review remains outstanding.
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
