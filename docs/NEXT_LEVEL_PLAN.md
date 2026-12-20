# Cuadra: next level plan

Scope decision (2026-12-19): Cuadra is a standard, global budgeting app. The earlier brief aimed at the Dominican Republic (DOP base, Dominican banks, NCF and ITBIS, DGII tax rules, fiao). That focus is dropped. Country-specific work becomes optional region packs, built only after the core works for everyone. Publishing stays paused.

Done in this step: first-launch country, currency and language setup. Number, date and amount formats follow the chosen country and the app language. Existing installs keep their current currency and formats. Demo data follows the chosen currency.

## Rules
Integer cents for money. iOS 18 stays supported (Liquid Glass and Apple Intelligence only where the system has them). One commit per item. After each item: what CI verified, what a device verified, what nothing verified. No new third party SDK or network call without asking first. No bank connection claims.

## Phase 1: trust and data safety
1. **Local only mode.** Real data with no account, complete file protection. Signing in later uploads the local data once, after a preview. Until built, store text must not say data lives on the phone first. Risk note: touches Store, Persistence and the outbox. Needs your OK.
2. **Complete backups.** JSON export and import for everything: accounts, transactions, splits, budgets including last month, transfers, recurring items, rules, goals with photos, debts, payments, shared spaces. Round trip test. Optional iCloud Drive auto backup (needs the iCloud capability, so an entitlement change and your OK). Risk note: new file format and an import path that writes every table. Needs your OK.
3. **docs/DEVICE_TEST.md.** Step by step device checks. No risk.

## Phase 2: less typing
4. **Alert capture, generic.** Paste or share a bank or card alert text; Cuadra finds amount, currency, merchant, last four digits and date, and you confirm. Pattern based parser that works across languages and formats, tested on sample texts you provide with personal data removed. No mail access, no credentials. Bank-specific templates are later region packs.
5. **Smarter categories.** Top two guesses when unsure, learn from corrections, show whether a category came from a rule or learning. Touches the learner only.
6. **Receipts.** Keep the compressed picture on the transaction, on device. Read tax lines generically (VAT, IVA, tax, ITBIS).

## Phase 3: money mechanics
7. **Exchange rates.** Daily reference rates for any base currency from a documented free source, cached, with manual override and the date shown. Warn on Home for currencies with no rate. Needs your OK on the source and the network call.
8. **Credit card cycles.** Per card: statement balance against current balance, days to cutoff, due date, interest avoided by paying the full statement from the card's APR. Risk note: new fields on debts, so a Supabase migration. Needs your OK.
9. **Money lent and owed** between people, with reminders. Risk note: new table. Needs your OK.
10. **Tax helper.** Dropped from the core. Tax rules differ per country; revisit as a region pack.

## Phase 4: habits and polish
11. **Onboarding in about 60 seconds.** Country and currency are done. Next: accounts with opening balances, one budget, notifications asked with context.
12. **Safe to spend** on Home, formula explained on tap.
13. **Weekly review** notification and two minute screen.
14. **iOS surfaces.** Control Center and Lock Screen quick add, Live Activity for a budget near its limit, interactive widgets, Siri phrases (Spanish and English). Watch app later.
15. **Settle up payments** in shared spaces. Risk note: new table or column, migration. Needs your OK.
16. **Accessibility pass.** VoiceOver on charts and icons, contrast check of hard coded colors in light, dark and AMOLED.

## Phase 5: business (write only)
17. One page proposal: free core plus a paid tier, priced per region, compared with YNAB, Monarch and Copilot. No StoreKit code until you approve.

## Migrations and data changes awaiting your OK
Items 1, 2 (iCloud entitlement), 7 (network), 8, 9 and 15.
