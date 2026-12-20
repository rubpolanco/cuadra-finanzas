# Visual review status

Screenshot run 50661663923 (head c665620) was cancelled before it finished. No screenshot from it was downloaded or reviewed, so no page below has been checked visually after the new work.

## Reviewed
| Page | Variants seen | Result |
|---|---|---|
| (none in this pass) | | |

Earlier, in a previous pass, about 16 of 360 screenshots in compare/main36 were opened. That pass is not repeated here.

## Not reviewed (all variants: light, dark, AMOLED, legado, xxl, solid glass)
Welcome step 1 and step 2, Home (incl. Safe to spend card and detail), Transactions, Budget (Por asignar card, Move between envelopes pill), Accounts, Goals, Debts (primary pill, card cycles card), Reports (month mix bar, top movers, donut selection), Month summary (mix and movers), Settings, Currency rates, Profile and local-only mode, local-data offer sheet, Week review, Prestado y debido (list, empty, new loan), Shared space and settle-up (list, empty, record payment), all form sheets with the new pinned Save (add transaction, edit transaction, account, debt, goal, recurring, transfer, reconcile, rule, budget, currency, password).

## Shots ready to run later
`.github/workflows/screenshots-native.yml` already has the new shots and launch hooks (`-cuadra.scroll end|donut|mix|safe`, `-cuadra.selectSlice N`, `-cuadra.setupStep 1`, `-cuadra.sharedDemo 1`, `-cuadra.forceLoans 1`, `-cuadra.local 1`, new `-cuadra.sheet` names). Run `gh workflow run screenshots-native.yml --ref main`, download into a new folder under compare/, and fill the table above.
