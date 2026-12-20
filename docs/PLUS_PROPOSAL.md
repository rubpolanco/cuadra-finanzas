# Cuadra Plus: proposal

Status: proposal only. Nothing in the app charges, gates or sells anything. `PlusAccess.enabled` is `false` and stays so until the approvals below.

## Free core (stays free)
Accounts, transactions, budgets, goals, debts and card cycle, recurring bills and calendar, week review and month summary, local-only mode, backup and restore, widgets, reminders, quick log, bank file import, manual entry, privacy mode and Face ID lock, English and Spanish.

## Paid candidates (Plus)
Chosen because they cost money to run or serve power users, not because they were free before.
- **AI assistant and coach** (chat, smart entry with AI): real per-request cost.
- **Receipt scan with suggestions** and **alert text reading**: convenience layer, can start as a trial of N uses.
- **Shared groups and settle-up** (households): more than one member, more support.
- **Advanced reports and exports** (CSV and PDF, custom ranges, year view).
- **Extra history and rules** (unlimited rules, goal pace projections across all goals).
- **Subscription tracker** (future candidate, removed from the app for now; the code is archived in `docs/archive/subscriptions`).

Everything in the free list above must keep working with Plus off. Moving a current free feature behind Plus is a separate decision, not part of this proposal.

## Price (proposal, to be approved)
- Show the price in the user's own storefront currency, taken from the store at runtime. Do not hard-code DOP. Reference price for planning: **USD 2.99 a month or USD 24.99 a year**, with a 7-day free trial.
- Where a store tier does not exist for a currency, show USD as the general reference.

## Comparison (all prices and features unverified, check before quoting)
| App | Positioning | Price (unverified) | Notes |
|---|---|---|---|
| YNAB | envelope budgeting, bank sync | about USD 15 a month or 109 a year, trial (unverified) | no Spanish-first product, bank sync in few regions (unverified) |
| Monarch | all-in-one, bank sync, households | about USD 15 a month or 100 a year (unverified) | US and Canada focus (unverified) |
| Copilot | iOS design-first, bank sync | about USD 13 a month or 95 a year (unverified) | Apple platforms only (unverified) |

Cuadra's angle: Spanish-first, works without bank connections and without an account, local-only mode, priced well below these.

## What must be approved before any StoreKit work
1. The free and paid split above, feature by feature.
2. Price points, trial length and currencies.
3. App Store Connect setup: subscription group, products, tax and banking agreements.
4. Terms, privacy text and the "restore purchases" and cancellation copy.
5. Paywall design and where it may appear (never on first launch, never over core flows).
6. How Plus status is stored (device receipt only, or account-linked) and what happens when a Plus user signs out or switches accounts.
7. Regional availability and support plan.

## Scaffold in the repo
`Sources/PlusAccess.swift`: `PlusFeature` (list of candidates) and `PlusAccess` with `static let enabled = false`. While the flag is off every feature is unlocked. No products, no purchase code, no paywall. Tests keep that guarantee.
