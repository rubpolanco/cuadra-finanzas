# Cuadra for iPhone (native app)

Cuadra's primary iOS app is now **native SwiftUI** in `ios-native/` (XcodeGenproject, bundle `com.techconnectdr.cuadra`), built by the *Build iOS IPA (native)* workflow into `CuadraNative.ipa`. It talks to the same Supabase backend as the web app (Auth + PostgREST) and includes login/demo mode, dashboard, transactions (add/search), budgets, goals, debts with payments, reports (native Charts donut + spending heatmap), and light/dark/AMOLED themes.

The Capacitor project in `ios/` (WKWebView shell, `Cuadra.ipa`) is kept as a legacy fallback with full web feature parity; the native app is the future.

## Native feature parity backlog

Not yet in the SwiftUI app: transfers, recurring items CRUD + detection, shared household spaces, CSV import/export, transaction splits/rules/reconciliation, goal photos, natural-language/voice entry, command palette. These port incrementally against the same backend tables.

## Get an .ipa (GitHub Actions — recommended)

You cannot build/sign iOS apps on Windows; Apple requires macOS + Xcode.
This repo includes a workflow that builds an unsigned `.ipa` on a Mac runner:

1. Push this project to a GitHub repository (include `package-lock.json`, `www/`, `ios/`, `capacitor.config.ts`, `.github/`).
2. Repo → **Actions** → **Build iOS IPA** → **Run workflow** (it also runs on pushes to `main` that touch the app).
3. When it finishes, download the **Cuadra-unsigned-ipa** artifact and unzip it to get `Cuadra.ipa`.

## Install the unsigned IPA on your iPhone

Unsigned IPAs must be re-signed with your own Apple ID before installation:

- **AltStore / AltServer** (free Apple ID, or paid dev account): easiest path; AltStore can refresh the signing from the phone itself. Note: free-personal-team signing expires after 7 days — AltStore refreshes it automatically on your Wi-Fi.
- **Sideloadly** (Windows/macOS): drag the `.ipa` in, sign with your Apple ID, install over USB/Wi-Fi. Same 7-day limit for free signing.
- **Apple Developer Program ($99/yr)**: sign with a real distribution/development certificate for TestFlight or App Store builds (no 7-day expiry).

## Build locally on a Mac

```sh
npm ci
npm run sync:ios        # copies dist/ -> www/ -> ios/App/App/public
npx cap sync ios        # CocoaPods + plugin sync (macOS only)
open ios/App/App.xcodeproj   # or: npx cap open ios
```

Then select your team in Xcode → Signing & Capabilities and run on your iPhone
(USB + Developer Mode enabled: Settings → Privacy & Security → Developer Mode).

## Updating the app

1. Make web changes, deploy the site (`wrangler pages deploy dist ...`).
2. Run `npm run sync:ios` and commit the refreshed `www/` + `ios/App/App/public/`.
3. Re-run the **Build iOS IPA** workflow and reinstall the new `.ipa`.

## Notes

- `config.js` contains only Supabase's *publishable* key and is committed under `www/` for the native build; the root `config.js` stays gitignored.
- The service worker is only registered over http(s), so the PWA offline shell still works in Safari but never interferes inside the native shell.
- Safe areas are handled by the web CSS (`viewport-fit=cover` + `env()` insets); Capacitor's content inset is disabled so the webview does not double-pad.
