# Cuadra

A private, installable personal-finance web app designed for a user in the Dominican Republic. It combines unified account visibility, flexible budgeting, recurring obligations, goals, debt, and net worth in one responsive experience.

## Live app

- Production: https://cuadra.techconnectdr.com
- Cloudflare fallback: https://cuadra-finanzas-3l2.pages.dev
- Data project: Supabase `Cuadra Finanzas` (`ukcxorhnarortizfqvcj`)

## Run locally

No build or install is required.

## Install on iPhone

Open the app in Safari, tap **Share → Add to Home Screen**. Cuadra then launches full-screen (standalone) with the navy splash screen, safe-area-aware chrome, and a raised **Agregar** button in the bottom bar. Inputs use 16px text on touch devices so iOS does not zoom on focus, and the service worker keeps the shell available offline (Supabase traffic is never cached).

```powershell
cd G:\Projects\cuadra-finanzas
python -m http.server 4173
```

Open `http://127.0.0.1:4173`.

## Included

- Decision-first dashboard with safe-to-spend and seven-day cash forecast
- DOP base currency with illustrative USD account support
- Unified, searchable transactions with fast manual and natural-language capture
- Budget categories, auto-assign concept, and plan coaching
- Savings goals, credit cards, loans, accounts, and net worth
- Quick transaction entry stored in local browser storage
- Natural-language and optional voice entry, with duplicate-submit protection
- Recurring-charge timeline with monthly-cost and next-30-days totals, card cutoff reminders, and a shared household space (invite code, shared expenses, per-person split balances)
- Savings goals with optional cover photo, quick contributions, and deadline countdowns
- CSV bank import with column detection (single signed amount or debit/credit columns), preview, and duplicate skipping
- Full-screen login experience with sign-in/create-account modes and password visibility toggle; dark mode follows the system, a stored choice, or the sidebar toggle
- Live category reports calculated from recorded movements
- Privacy controls, installation and sync settings, command search, thumb-first mobile navigation, and accessible focus states

## Security and data

- Signed-out screens remain an explicitly labeled demonstration with illustrative values.
- Signed-in transactions are stored in a dedicated Supabase Postgres project.
- Postgres row-level security is forced on the transaction table; authenticated users can only read and change rows carrying their own user ID.
- Anonymous access to the transaction table is revoked. The browser receives only Supabase's publishable key—never a service or administrative key.
- Cloudflare serves HTTPS, CSP, HSTS, frame protection, a restrictive permissions policy, and the installable PWA shell.
- Local transactions entered before sign-in are uploaded after authentication and removed locally only after the cloud import succeeds.
- Money-moving RPCs (`record_debt_payment`, `record_account_transfer`) execute for authenticated users only; PUBLIC/anon EXECUTE is revoked in `202612170003_harden_rpc.sql`.
- User-entered text is escaped before it reaches innerHTML sinks, CSV exports neutralize spreadsheet formula prefixes, and the local dev server only exposes the public app shell.

Cuadra does not yet connect directly to a bank, transmit money, or provide financial advice. All signed-out financial values are illustrative. Bank connections must use documented providers, explicit consent, and an additional security review before release.

## Verify and deploy

```powershell
npm test
npm run check
npx supabase db push --remote --yes
npx supabase config push --remote=ukcxorhnarortizfqvcj --yes
npx wrangler pages deploy dist --project-name cuadra-finanzas --branch main --commit-dirty=true
```

## Research translated into the product

- Monarch: unified accounts, recurring obligations, goals, searchable transactions, and customizable financial visibility
- YNAB: assigning available money to real priorities and reconcilable categories
- Quicken Simplifi: a live spending plan and projected cash flow
- Copilot Money: transaction review, smart categorization patterns, and privacy-forward presentation
- Mobills: card visibility, budgets, goals, and practical mobile capture
- Menudo: low-friction natural-language and voice capture, device-first saving, duplicate protection, recurring reminders, and optional shared budgets
- Dominican context: DOP and USD balances, cash, credit-card cutoff and due dates, local bank imports, and the existing Pagos al Instante ecosystem

The prototype deliberately does not claim that Dominican bank aggregation is available. CSV/manual import is the honest first step while bank-specific access and consent requirements are investigated.
