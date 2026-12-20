# Cuadra: reliability, accessibility, performance, tests, localization, store, security, web

Read-only audit. No source file was changed. Effort: S (under a day), M (a few days), L (a week or more).
"NEEDS APPROVAL" marks anything that touches the data layer, a migration, a network call or an entitlement.
Paths are relative to `ios-native/Sources` unless they start with `ios-native/`, `docs/` or the repo root.

## 1. Reliability and data safety

### 1.1 Sign out drops unsynced writes with no warning (highest priority)
- What: `signOutAll()` deletes the snapshot, outbox and rejected files and empties the in-memory queue. The confirmation dialog never says that queued changes will be lost.
- Evidence: `Data.swift:627-636` (clears outbox, `Persistence.clear`); `Persistence.swift:114-116` removes `outbox-*` and `rejected-*`; dialog at `Profile.swift:152-155` and bare button at `App.swift:232` have no `pendingCount` check. `pendingCount` is only shown at `App.swift:155`.
- Fix: before clearing, run `flushOutbox()`. If `pendingCount > 0` or `rejected` is not empty, show a dialog with the count and offer "Export backup first". Same check in `deleteAccount` is not needed (account is removed anyway), but the sign-in-as-other-user path at `Data.swift:570` also empties the outbox.
- Effort S. Risk: low. NEEDS APPROVAL (data layer).

### 1.2 Outbox flush on background has no background task
- What: `flushOutbox()` is started from the scene-phase handler but without `beginBackgroundTask`, so iOS can suspend it mid-batch. Writes then wait for the next launch or the 20 s debounce.
- Evidence: `App.swift:78`; debounce `Data.swift:384-390`.
- Fix: wrap the flush in `UIApplication.shared.beginBackgroundTask`. Optional later: `BGAppRefreshTask` to drain the outbox.
- Effort S. Risk: low. NEEDS APPROVAL (network call, data layer).

### 1.3 Local-to-account upload deletes the local file before the outbox is confirmed durable
- What: `uploadLocalData()` queues rows, then calls `Persistence.clear(uid: "local")` regardless of `storageFailed`. If the outbox write failed (disk full), the only copy is gone.
- Evidence: `Data.swift:608-616`, `queue` sets `storageFailed` at `Data.swift:380`.
- Fix: keep the local file when `storageFailed` is true, or move it to `snapshot-local.uploaded` and delete after the first successful flush.
- Effort S. Risk: low. NEEDS APPROVAL (data layer).

### 1.4 Restore merges but never previews, and has no safety copy
- What: `restore(from:)` applies a file straight into live data. In local mode it unions by id; signed in it queues upserts for every row. No "this will add N rows" confirmation, no automatic pre-restore backup, and a wrong file from an older app version is accepted via the `Snapshot` fallback with empty base currency and rates.
- Evidence: `Data.swift:449-472`; `Backup.swift:44-49`; picker at `App.swift:246-251`.
- Fix: decode, show counts and base currency, confirm, write an automatic backup to the share sheet or Files first.
- Effort M. Risk: medium (data layer). NEEDS APPROVAL.

### 1.5 Backup file is left in the temp directory
- What: the export is written to `temporaryDirectory` and never removed. It is protected (`.completeFileProtection`) but contains the full finance record.
- Evidence: `Data.swift:442-446`.
- Fix: delete after the share sheet finishes, or on next launch. Effort S. Risk: low.

### 1.6 Silent `try?` on user-facing paths
- 72 `try?` sites in Sources. The ones that hide a failure the user should see:
  - Keychain writes ignore the `SecItemAdd` status, so a failed token save looks like success and the user is signed out on next launch: `Data.swift:13-21`. Delete-then-add is also not atomic. Use `SecItemUpdate` with add fallback and log the status.
  - Session refresh failures are swallowed twice (`Data.swift:108`, `:140`); the follow-up 401 is the only signal. After a failed refresh with a rejected refresh token the user should be sent to sign-in, not left with an "error de conexión" banner.
  - `load()` maps each failed fetch to `nil` and keeps old data, which is correct, but the household fetches at `Data.swift:533-534`, `:807-808` fall back to `[]` and can blank the members list on a transient error.
  - Receipt photo load: `Views.swift:336` gives a message, but `Views.swift:183` (CSV read) and `App.swift:251` (restore read) collapse every error into one generic text.
- Effort S to M. Risk: low. Keychain item needs approval (data layer).

### 1.7 Rejected writes are only visible if the user opens the right screen
- What: a refused write (4xx) moves to `rejected` and disappears from the queue; `syncFailed` is set but nothing summarizes "3 changes were refused" on Home. Discard says changes "disappear on the next sync".
- Evidence: `Data.swift:416-422`, `:436-440`, `:513-514`.
- Fix: a persistent banner on Home with count and a Retry/Discard action. Effort S. Risk: low.

### 1.8 Local-only mode has no backup nudge
- What: local mode is the only copy of the data (no iCloud, no server). No periodic "export a backup" reminder, and `eraseLocal()` is one confirmation away.
- Evidence: `Data.swift:588-602`; snapshot excluded from nothing, so it is in the iCloud device backup only if the user has device backup on.
- Fix: reminder after N edits or 30 days without export; show last backup date in Settings. Effort S. Risk: low.

### 1.9 Full snapshot rewrite on every change
- What: any `@Published` change (including `loading`, `syncFailed`) fires `objectWillChange`, which after 1.5 s encodes the whole snapshot and republishes the widget. Safe because of atomic writes and a sequence guard, but it grows linearly with history.
- Evidence: `Data.swift:365`, `:474-478`; `Persistence.swift:69-92`.
- Fix: debounce only on data arrays, or write per-collection files. Effort M. Risk: medium (data layer). NEEDS APPROVAL.

## 2. Accessibility

### 2.1 Charts have no accessibility description
- What: three `Chart` views (flow bars, pace line, category donut) have no `accessibilityLabel`, `accessibilityChartDescriptor` or value summary. VoiceOver reads nothing useful.
- Evidence: `Insights.swift:69`; `Views.swift:740`, `:769`. Zero hits for `accessibilityChartDescriptor` in Sources.
- Fix: add a one-line spoken summary per chart (the pace chart already builds a sentence at `Views.swift:739`; reuse it) and `AXChartDescriptorRepresentable` for the bar chart.
- Effort M. Risk: low.

### 2.2 Few explicit labels for the number of icon controls
- What: only 26 `accessibilityLabel` calls against 33 `Image(systemName:)` uses and many icon-only buttons and tiles. Labelled: Home search and profile (`Home.swift:151-152`), toolbar plus buttons. Unlabelled candidates: chat send arrow (`ChatView.swift:85`), calendar month chevrons (`BillCalendar.swift:101`), coach tip icons (`CoachCard.swift:23`), Home quick-action tiles (`Home.swift:360`), the heat-map calendar cells (`Views.swift:811`).
- Fix: one pass over every `Button { Image }` and tile. Effort M. Risk: low.

### 2.3 Fixed font sizes do not scale with Dynamic Type
- What: 22 `.font(.system(size:))` and several `.sora(size:)` headline numbers (for example `Views.swift:544` at 36 pt, `NativeExtra2.swift:82`) ignore the text size setting. Icons in 44 pt frames are fine, but the hero figures and chat bubbles are not.
- Fix: switch hero numbers to `@ScaledMetric` or `.font(.sora(...))` backed by `relativeTo:`; keep `minimumScaleFactor`. Check `Fonts.swift` that `.ui(.body)` uses `relativeTo`. Test at AX3.
- Effort M. Risk: low.

### 2.4 Contrast not verified, especially the light theme
- What: muted text on glass rows (`theme.muted`), `Color(hex: 0xAABBD2)` on navy (`Views.swift:545`) and `0x7DB6F7` on the login header are hand-picked. Only `Glass.swift:34` reads `colorSchemeContrast`; nothing reads `accessibilityDifferentiateWithoutColor` (income green vs spend orange rely on colour plus a sign, which is fine, but the heat map at `Views.swift:824` relies on colour alone).
- Fix: script a WCAG ratio check over `Theme.swift` token pairs for both themes (another agent covers visual design; share the numbers).
- Effort S. Risk: low.

### 2.5 Privacy blur is handled well
- `privacy(_:)` hides blurred amounts from VoiceOver (`Theme.swift:84-86`). Good. Keep when adding labels (do not label an amount that is blurred).

## 3. Performance

### 3.1 Transactions list recomputes filter and grouping on each body pass
- What: `filtered` and `groups` are computed properties used in `body`. Each pass builds a lowercased concatenated string per transaction when searching, then groups. With thousands of rows and the 1.5 s snapshot republish, this runs often. Day header sums call `store.converted` per row.
- Evidence: `Views.swift:73-90`, `:92-99`.
- Fix: memoize on `(transactions.count, search, onlyPending)` in a small cache, or move to `.searchable` with a debounced `@State` result. Precompute a lowercased search key on `Tx` decode.
- Effort M. Risk: low.

### 3.2 Aggregates recomputed in several views
- What: `Aggregates.totals(store.transactions, monthPrefix:)` is invoked inline in `reviewBar` (`Views.swift:98-100`) and equivalents on Home and Insights, each scanning all transactions on every body evaluation.
- Fix: cache month totals in `Store`, invalidated on transaction changes. Effort M. Risk: medium (touches `Store`, no schema). NEEDS APPROVAL (data layer).

### 3.3 Formatters
- Money formatter is cached (`Theme.swift:61-76`), `Fmt.day` and `Fmt.month` are static. Remaining allocations per call: `ISO8601DateFormatter()` in `Data.swift:786`, `:850`, `Backup.swift:36`, `:62`, `Diagnostics.swift:93` (inside a per-event map, so 400 allocations per upload), and `DateFormatter()` at `Home.swift:10`. Low cost but easy: hoist to static lets.
- `moneyFormatters` is a global mutable dictionary without isolation (`Theme.swift:61`); safe only because all callers are on the main actor. Mark `@MainActor` or lock.
- Effort S. Risk: low.

### 3.4 Chart data work inside `body`
- `Views.swift:741-745` builds `Array(enumerated())` collections inside `ForEach` in `body`; `Insights.swift:60-62` builds `points` per pass. Fine at 6 months, wasteful at scale. Low priority. Effort S.

## 4. Test gaps

2,243 lines across 29 test files. Covered well: money math, budgets, goals, envelopes, receipts, bank import, backup, rates, reminders, settle-up.

No or thin test, ranked by risk:
1. Outbox flush and batching: `nextBatch`, `flushOutbox` retry/rejected paths, merge of PATCH bodies (`Data.swift:392-433`). Only `upsertPath` and the budget dedupe are tested (`Tests/BudgetUpsertTests.swift`). `RemoteSource` is already faked (`Data.swift:481`), so this is testable without network.
2. `Persistence`: unreadable-file move-aside, sequence guard in `write`, `clear` (`Persistence.swift:69-117`). Referenced only by a characterization test.
3. `Store.signIn`/`signOutAll`/`uploadLocalData`/`restore`/`apply` state transitions (`Data.swift:565-640`, `:449-472`), including finding 1.1 and 1.3.
4. `Store.load()` partial-failure `keep` logic and the `localEdits` race guard (`Data.swift:518-555`).
5. `SupabaseClient.send` status mapping (retry vs rejected) (`Data.swift:134-148`); needs a `URLProtocol` stub.
6. `Keychain` round trip (simulator keychain works in tests).
7. Views-level pure logic with zero coverage: `Insights.swift`, `Profile.swift` (number parsing at `Profile.swift:25`), `SubscriptionsView`, `ImportView`, `Voice`, `ChatAI`, `Diagnostics` (batching and drop rules at `Diagnostics.swift:79-111`).
8. Localization: a test that fails when a literal key is missing from `en.lproj` (see section 5) and that every `%lld` key has matching specifiers.
9. Web: only `tests/security-contract.test.mjs` exists; no test for `money()`, currency conversion or the cloud row mappers in `cloud.js`.

CI note: `.github/workflows/test-ios-native.yml` runs on every push under `ios-native/**`, good. It uses a python3 one-liner to pick a simulator and has no UI tests or snapshot tests.

Effort: items 1 to 4 are M together. Risk: none (tests only).

## 5. Localization gaps

Method: node script extracting string literals passed to `Text`, `Label`, `Button`, `navigationTitle`, `tr`, `Section`, `Toggle`, `TextField`, `Picker`, `filterChip`, `Menu`, `LabeledContent`, `NavigationLink` and `SecureField` in every `Sources/*.swift`, compared with the 881 keys in `Sources/en.lproj/Localizable.strings`. Interpolated literals were normalized to `%@` and checked against the `%lld`/`%@` keys.

Result: the table is close to complete.
- Real missing keys: 1. `"Rollover"` at `NativeExtra2.swift:294` (a plain Spanish/English loan word; add `"Rollover" = "Rollover"` or a real translation such as "Carried over").
- Not real gaps: `Cuadra`, `by Tech Connect`, `PayPal`, `Wise`, `Revolut` (brand names, `Auth.swift:54-55,169`, `About.swift:16`, `Views.swift:972`), `OK` (system, `App.swift:262`).
- Interpolated literals: the 23 flagged forms all have `%lld` or `%@` counterparts (for example `Strings:311-318`, `:372-373`). Spot checks passed. The script cannot see Int vs String specifier mismatches; a wrong specifier silently falls back to Spanish.
- Hidden gap: strings built through a variable (`LocalizedStringKey(text)`, `tr(row.name)`, `Auth.swift:71`, `Views.swift:276`, `:262`) are not found by a literal scan. These need a runtime check: launch in English with a debug flag that logs `tr()` misses.
- Leftover single-country text in English values: `"Ahorrado (RD$)"` (`Strings:11`), `"Meta (RD$)"` (`:114`), `"Plan (RD$)"` (`:146`), `"%lld cuentas, convertido a RD$"` (`:309`). These are wrong for any user whose base currency is not DOP. Replace with a currency-neutral label and append `Money.base` in code.
- Widget has its own `Widget/en.lproj/Localizable.strings`; not scanned. Effort S for all of the above. Risk: low.

## 6. App Store readiness

Present: privacy manifest (`Sources/PrivacyInfo.xcprivacy`), `ITSAppUsesNonExemptEncryption: false`, Face ID, microphone and speech descriptions (`project.yml:34-36`), privacy and support pages (`privacidad/index.html`, `soporte/index.html`), listing text, age rating 4+ and review notes (`docs/APP_STORE_LISTING.md:52-72`), TestFlight release workflow, account deletion in app (`Data.swift:622`).

Gaps and risks:
1. Manifest does not declare Device ID, but `Diagnostics` sends a persistent random `device_id` with every event (`Diagnostics.swift:20-23`, `:93`). Add `NSPrivacyCollectedDataTypeDeviceID` (not linked, analytics) or stop sending it, and keep `docs/APP_STORE_LISTING.md:60` answers identical. Effort S. NEEDS APPROVAL if the field is removed (network payload).
2. The widget extension has no privacy manifest of its own, yet it reads the shared `UserDefaults(suiteName:)` (`Shared/WidgetSnapshot.swift:61`). Extensions need their own `PrivacyInfo.xcprivacy` with reason `CA92.1` (or `1C8F.1` for app-group defaults). `project.yml:62-87` lists only `Widget` and `Shared` as sources. Effort S. NEEDS APPROVAL (entitlement-adjacent, app group).
3. Photo access uses `PhotosPicker` (no permission string needed), but the manifest declares Photos or Videos as collected. Confirm this is only for the goal cover photo stored in Supabase; keep wording identical in the listing.
4. Third-party network calls not in the manifest or the privacy page text I checked: `open.er-api.com` rates (`Rates.swift:8`; the page does mention exchange data at `privacidad/index.html:87` area, confirm it names the host). No `NSPrivacyAccessedAPITypes` entry for file timestamp or disk space APIs was found in Sources, so none is needed today.
5. `project.yml` has no `UIRequiredDeviceCapabilities`, `UIUserInterfaceStyle` or `CFBundleVersion` automation beyond CI run number (`release-ios-native.yml`: `CURRENT_PROJECT_VERSION=${{ github.run_number }}`). `MARKETING_VERSION` is 1.0 and fixed in two places (`project.yml:46`, `:79`).
6. Config entitlements folder `ios-native/Config/` is empty; entitlements are generated by XcodeGen from `project.yml:15-19`. Verify the generated `Cuadra.entitlements` and `CuadraWidget.entitlements` in an Archive before submission. NEEDS APPROVAL for any change (entitlement).
7. Orientation is portrait only and iPhone only (`TARGETED_DEVICE_FAMILY: '1'`): fine, but iPad-compatible review sometimes flags it. No action unless the listing claims iPad.
8. Screenshots: workflow `screenshots-native.yml` exists; the listing asks for 6.9-inch shots. Confirm Spanish and English sets, and that no screenshot shows `RD$` if the English listing targets a global audience.
9. Review notes tell the reviewer to use demo mode and create an account; make sure demo mode covers every feature a reviewer might test (Face ID lock cannot be reviewed in demo).
10. A demo account for review must exist in App Store Connect only (as the listing says). Mark as an open task, not a code change.
- Effort: S each, M total. Risk: a rejection costs days, so items 1 and 2 are the highest value here.

## 7. Security and privacy

### 7.1 Keychain
- Tokens and user id are stored with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (`Data.swift:19`). Good: not in backups, not migrated to a new device. Gaps: no `kSecAttrSynchronizable false` explicit (default is false, fine), no access group needed. Failure status is ignored (see 1.6).

### 7.2 File protection
- Snapshot, outbox, rejected and backup use `.completeFileProtection` (`Persistence.swift:45,59,76`; `Data.swift:446`). Good. Not protected: `diagnostics.json` (`Diagnostics.swift:79`, `:110`, written with `.atomic` only) and the app-group widget defaults (`Shared/WidgetSnapshot.swift`), which hold balances for the lock screen by design. Make the widget privacy-mode aware (it already follows `cuadra.private` at `Home.swift:134`). Diagnostics file: add `.completeFileProtectionUnlessOpen` since it is written in the background. Effort S.
- Snapshot files sit in Application Support, so they enter the iCloud device backup. That is probably desired; document it in the privacy page or exclude with `isExcludedFromBackup` if not. NEEDS APPROVAL (policy and data layer).

### 7.3 App lock
- The lock overlay covers the UI, but the app switcher snapshot is covered only when `lock.enabled && phase != .active` (`App.swift:73`); good. If no device passcode exists, the lock silently opens (`Security.swift:31-33`), which is documented in a comment; consider telling the user in Settings that the lock is inactive. Effort S.

### 7.4 Diagnostics and logs
- Opt-out, default on (`Diagnostics.swift:24`, `Settings` toggle `App.swift:96`). The privacy page says no amounts, merchants or user id are included. Check:
  - The uncaught-exception handler records `exception.reason` up to 300 chars and 25 stack lines (`Diagnostics.swift:35-37`). Exception reasons from Foundation can echo keys or values. Safer: record only the name and the stack.
  - `write_rejected` records the path without query (`Data.swift:421`), good.
  - Crash payloads upload up to 12,000 characters of call stack tree (`Diagnostics.swift:67-68`) as event props. Fine technically, large for a per-row JSON property.
  - The `app_events` endpoint is called with only the publishable key and `return=minimal`: anyone can write junk or flood it. Needs rate limiting or a table check in Supabase (outside this repo's iOS code). NEEDS APPROVAL (network, backend).
- No `print`, `NSLog`, `os_log` or `Logger` calls were found in Sources, so nothing leaks to the device console.
- The Supabase URL and publishable key are in source (`Data.swift:56-57`). That is normal for a publishable key if Row Level Security is correct. Verify RLS on every table in `supabase/` before launch.

### 7.5 Password handling
- Minimum 12 characters enforced client side (`Auth.swift:219`); server policy should match. `cuadra.lastEmail` stored in UserDefaults (`Auth.swift:229`), low risk.

### 7.6 Receipt and speech data
- Receipt OCR uses Vision on device (`ReceiptParser.swift`), the AI helpers use Apple on-device models per the privacy page. Good; keep the page accurate if a server model is added (`docs` mentions an NVIDIA/Gemini switch in the owner's notes, so re-check the privacy text before that ships).

## 8. Web PWA parity and single-country leftovers

### 8.1 Hard-coded DOP and Dominican wording in the web app
- Currency default `DOP` and static rates `{DOP:1,USD:60.5,EUR:64.2,GBP:77.1,CAD:43.1}` (`app.js:94-97`), symbol map with `RD$`, formatting locale `es-DO` (`app.js:101`, `finance-features.js:33`, `:102-104`, `cloud.js:47`). 25 `DOP` hits in `finance-features.js`, 7 in `app.js`, 1 in `cloud.js`.
- `index.html:109` shows an `RD$` label on the quick-add amount field; `index.html:8` and `:132` and `manifest.webmanifest:5` market the app for "República Dominicana"; manifest `lang` is `es-DO`.
- `app.js:21` has the string "Cuadra usa pesos dominicanos, español y la zona horaria de República Dominicana." and its English version, which contradicts the iOS regional setup (`Region.swift`, `RegionSetupView.swift`).
- Static rates mean the web never refreshes exchange rates, while iOS does (`Rates.swift`).
- iOS leftovers: `Data.swift:485` fallback rates keyed to DOP at 60.5 USD, `accountsTotalDOP`, `debtsTotalDOP`, `netWorthDOP` names (`Data.swift:494-496`, used at `Home.swift:88`, `Insights.swift:35-37`, `Views.swift:544`, `WidgetSync.swift:46`) although they convert to the base currency; default recurring currency `"DOP"` (`NativeExtra.swift:257`, `:276`); base default `"DOP"` (`Profile.swift:23`, `:106`, `:210`); `RD$` stripping in the amount parser (`NativeExtra.swift:31`) is harmless but undocumented; "Day first, Dominican and Spanish convention" comment (`NativeExtra.swift:62`).
- Fix: rename the DOP total properties to `...Base`, derive the web symbol and locale from the stored base currency and browser locale, and neutralize marketing text. Effort M. Risk: low for text, medium for the rename (many call sites, compile-checked). The rename is a code change only, no data change.

### 8.2 Web has no offline write queue
- `cloud.js` calls Supabase directly for every save and throws on error (`cloud.js:68-106`). The service worker caches the shell only (`service-worker.js:1-40`), so the PWA opens offline but cannot save. iOS has the outbox. Parity option: a small IndexedDB queue replaying failed writes. Effort L. Risk: medium. NEEDS APPROVAL (data layer, network).

### 8.3 Feature parity gaps visible from the code
- Web has no restore, no local-only mode, no budget rollover or envelope views that iOS has (iOS files: `Envelope.swift`, `Backup.swift`, `SettleUp.swift`). Confirm against the parity audit in `docs/` before building; this is a product decision, not a fix.

### 8.4 Smaller web items
- Service worker cache name and query strings are bumped by hand (`service-worker.js:1-6`, `cuadra-finance-32`): easy to forget on release. Generate the version from a build step. Effort S.
- Manifest theme and background colors (`#06162f`, `#f4f7fb`) do not follow the light/dark switch; add a second `theme-color` meta pair. Effort S.
- Web aria labels exist on some buttons (for example `app.js:107`); an automated axe pass is not wired into `tests/`. Effort S.

## The 8 most valuable fixes, in order

1. Warn about and flush unsynced writes before sign out and account switch (1.1). Real data loss today. S. NEEDS APPROVAL.
2. Keep the local snapshot until the outbox is durable after "upload local data" (1.3), and check the Keychain write status (1.6). S. NEEDS APPROVAL.
3. Add `beginBackgroundTask` around the background flush (1.2). S. NEEDS APPROVAL.
4. Fix the privacy manifest: declare Device ID, add a manifest to the widget extension (6.1, 6.2). Avoids a review rejection. S. NEEDS APPROVAL.
5. Write tests for outbox batching, flush outcomes, persistence move-aside and the sign-out/restore state machine (section 4, items 1 to 4). M.
6. Chart accessibility descriptions and an icon-button label pass (2.1, 2.2), then Dynamic Type for hero numbers (2.3). M.
7. Replace `RD$` in English strings, rename the `...DOP` totals, and make the web currency, symbol and locale follow the base currency (5, 8.1). M.
8. Restore preview with confirmation and automatic pre-restore backup, plus a Home banner for refused writes (1.4, 1.7). M. NEEDS APPROVAL.
