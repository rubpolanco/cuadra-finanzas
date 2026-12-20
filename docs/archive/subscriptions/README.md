# Subscriptions tracker (archived)

Removed from the app on 2026-12-20. Kept here for future use. The `.txt` extension keeps XcodeGen from compiling these files.

## What it was
- `SubscriptionDetector.swift.txt`: finds charges that repeat (weekly, monthly, yearly) and totals the monthly cost.
- `SubscriptionsView.swift.txt`: the "Suscripciones" sheet (opened from the More menu, launch arg `-cuadra.sheet suscripciones`).
- `SubscriptionDetectorTests.swift.txt`: its tests.
- `detectRecurringSuggestions.swift.txt` and `RecurringView-suggestionsSection.swift.txt`: the "Suscripciones detectadas" suggestions on the Recurring screen (formerly in `NativeExtra.swift`).
- `AskEngine-subscriptions.swift.txt`: the assistant answer. The intent also lived in `AskParser` (`query.stem("suscripc", "subscri")`), `AskSnapshot` (`subscriptionCount`, `subscriptionsMonthlyCents` in `AskMath.AskData`) and the suggested question "¿Cuánto pago en suscripciones?".
- Coach tip `Coach.Kind.subscriptions` ("cobros repetidos sin programar").
- Screenshot workflow shots `suscripciones`, `solido-suscripciones`, `xxl-suscripciones`.

Not removed: `RecurringItem` and the Recurring screen (the user's own saved bills), and the "Suscripciones" spending category in `Catalog.swift`.

## Last commit with it live
`0ef8146` (origin/main before the removal). The tracker was added in `53355ca`.

## Restore
- Easiest: `git revert <removal commit(s)>`.
- Or: `git show 0ef8146:ios-native/Sources/SubscriptionsView.swift` (same for the other files) to copy them back, then re-add the More menu entry, the `ShellSheet.subscriptions` case and `-cuadra.sheet suscripciones` mapping in `Shell.swift`, the Coach/Ask hooks above, and the English strings from that commit's `en.lproj/Localizable.strings`.
