# Device test checklist

Nothing below has been run on a real device. Run these on an iPhone, note pass or fail, and report failures with a screenshot. Use a test account or demo data.

## First launch
1. Delete the app, install the latest build, open it. The Welcome screen shows country, main currency and language.
2. Pick another country. The currency changes with it. Continue. Amounts use that currency and country format.
3. Settings, Currency and rates: the country can be changed later.

## Themes
1. Settings, Theme: System, Light, Dark, AMOLED. With the iPhone in dark mode, choose Light. Home, Settings and Profile sheets all show dark text on light surfaces.
2. Repeat with the iPhone in light mode and Dark chosen.

## Quick entry
1. Back Tap: Settings, Accessibility, Touch, Back Tap, Double Tap, shortcut "Cuadra: add". Double tap the back. The add sheet opens.
2. Apple Pay automation: follow Settings, Apple Pay payments. Pay with a test card or tap Wallet and check a movement is logged in your main currency.
3. Paste bank alert: copy a card alert text with an amount, open Add, tap Paste bank alert. Amount and merchant fill in.
4. Scan receipt: Add, Scan receipt, pick a receipt photo. Total, merchant and date fill in. Check them.

## Alerts and lock
1. Notifications: allow when asked. Set a budget to a low amount, add expenses past 80 percent and 100 percent. One notification each, once.
2. Face ID lock: turn on. Leave the app, return within the grace time (no prompt), return after it (prompt).

## Data
1. Import a CSV or OFX from your bank (Settings, Import). Preview shows dates and merchants. Import twice: the second time adds nothing.
2. Shared space with two accounts: add expenses, open "Cuentas claras" and check who pays whom.

## Surfaces
1. Add the widget on the Home Screen. It shows the same numbers as the app.
2. VoiceOver on: Home, Transactions, Add. Every button has a spoken label.
3. Settings, Display, Larger Text to the largest size. No text is cut off on Home, Add and Budget.

## iOS 18 (if you have an iOS 18 device)
1. The app installs. Surfaces use the material look, not Liquid Glass.
2. Apple Intelligence rows say they need iOS 26. Entry by text still works.
