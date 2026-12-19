# AI in budgeting apps: research for Cuadra

Date: 2026-12-19. Scope: native SwiftUI iOS app, offline-first, local data, iOS 17 target.

Evidence labels: **[V]** verified from a fetched or searched page (URL given). **[U]** unverified: from general knowledge or a single low-quality source; confirm before relying on it. Many 2026 sources are affiliate-style comparison blogs; they are marked as such. Apple's documentation pages returned only titles to the fetch tool, so Apple API details marked [U] need a check in Xcode docs.

## 1. How leading apps implement AI

| App | Concrete AI features | On-device or cloud | Sources |
|---|---|---|---|
| Copilot Money | "Copilot Intelligence": per-user categorization model, enabled after the user reviews 30 transactions. Signals: merchant name, amount, weekday, card. Does not apply a category when confidence is low; shows top two guesses to recategorize. Also forecasting (per a third-party review). | Conflicting. App Store Q&A says on-device ML; Copilot's own page says a private model and data stays within Copilot systems; a 2026 review says servers. Treat as unresolved. | https://copilot.money/intelligence , https://help.copilot.money/en/articles/8182433-copilot-intelligence-for-spending , https://apps.apple.com/us/app/-/id1447330651 , https://personal-finance-tools.pages.dev/blog/copilot-money-ai-review-2026 |
| Monarch Money | Chat assistant ("Goldi"), AI Insights, Weekly Recap, transaction categorization (cannot be turned off). Assistant cannot move money or pay bills and asks before changing account data. De-identified conversations may be used to train Monarch's models. | Cloud (LLM over user data, with de-identified training use per help center). | https://help.monarch.com/hc/en-us/articles/37526856682260-AI-in-Monarch , https://help.monarch.com/hc/en-us/articles/16116906962452-About-the-Monarch-AI-Assistant |
| YNAB | Sources disagree on in-app AI. Official pages describe an opt-in MCP server so an external AI tool (Claude, ChatGPT) can read, or read and write, the user's plan. Auto-assign and forecasting are described by one review as rules-based. | Cloud (user's own AI tool via MCP). Launch date not confirmed. | https://www.ynab.com/llms.txt , https://www.ynab.com/release-notes , https://financeaidaily.com/blog/monarch-vs-ynab-vs-copilot-simplifi-2026/ |
| Rocket Money | AI assistant "Rowan" (Premium+ per one review, reachable by text message), subscription detection and cancellation, bill negotiation. | Cloud [U, third-party reviews]. | https://treasury.sh/learn/best-ai-budgeting-apps , https://www.bestmoney.com/financial-advisor/learn-more/best-ai-budgeting-apps |
| Cleo | LLM-native chat as the main interface; paid tiers add more; "Autopilot" (Feb 2026, per one review) adjusts savings automatically. | Cloud [U]. | https://www.bestmoney.com/financial-advisor/learn-more/best-ai-budgeting-apps , https://treasury.sh/learn/best-ai-budgeting-apps |
| Emma | One audit found no AI claims on its site; strength is multi-account aggregation, categorization, subscriptions, goals. | n/a | https://veramoney.com/blog/ai-budgeting-app |
| Revolut, Mint successors, Apple Wallet/Apple Intelligence | Not covered by the searches run (no results for Revolut). Mint was shut down and users were pointed to Credit Karma; not verified here. Apple Wallet has no budgeting assistant that I verified. | n/a | none |

Pattern across apps: (a) categorization that learns from user corrections is the most common and most praised AI feature; (b) chat over the user's own transactions is the headline feature of newer apps; (c) the "AI" in several apps is plain rules or statistics; (d) the YNAB direction (let the user bring their own AI via MCP) avoids hosting an LLM.

## 2. Non-AI features by how often they are praised

Ranking is an editorial synthesis of the comparison sources above (https://era.app/articles/era-vs-monarch-vs-copilot-vs-ynab/ , https://www.engadget.com/apps/best-budgeting-apps-120036303.html , https://www.qredo.com/blog/comparing-ynab-monarch-and-copilot-money-pricing-and-features-in-2026 , https://financeaidaily.com/blog/monarch-vs-ynab-vs-copilot-simplifi-2026/). No source counts praise frequency, so the order is a judgment call [U].

1. Envelope / zero-based budgeting (YNAB, "give every dollar a job"; https://www.ynab.com/llms.txt)
2. Subscription tracking and cancellation (Rocket Money)
3. Automatic categorization with rules (Copilot, Monarch)
4. Net worth and accounts overview (Monarch)
5. Goals and savings targets (Monarch, Cleo, Emma)
6. Cash-flow forecast / upcoming bills calendar (YNAB, Monarch, Copilot)
7. Reports and trends (YNAB reports incl. Age of Money; https://www.ynab.com/category/features)
8. Shared budgets with a partner (Monarch, YNAB)

Best three for a local-first app:
- **Envelope / zero-based budgeting:** pure local arithmetic, no bank link needed, core of a manual-entry app.
- **Subscription and recurring-bill tracking with a bill calendar:** detect recurrence from local history; no aggregator needed.
- **Rules and learned categorization:** local rules plus a per-user classifier; matches Copilot's model of learning from corrections.

Cash-flow forecast is a close fourth and falls out of the recurring-bill data for free. Shared budgets and net worth via bank aggregation conflict with local-first (need sync or aggregator).

## 3. On-device AI on iOS

| Option | Minimum OS / hardware | Notes |
|---|---|---|
| Foundation Models framework | iOS 26 and later; Apple Intelligence-capable device with Apple Intelligence enabled and a supported language [V for device list and languages; framework OS is [U], from https://developer.apple.com/documentation/foundationmodels and secondary sources] | Device list per Apple: iPhone 15 Pro/Pro Max (A17 Pro) and newer, iPhone 16 family, 16e, 17 family, Air. Not supported: iPhone 15, 15 Plus and all older. Source: https://www.apple.com/apple-intelligence/ . Availability must be checked at runtime via `SystemLanguageModel.default.availability` (unavailable reasons: device not eligible, Apple Intelligence off, model not ready) [U]. |
| Guided generation | Same | `@Generable` / `@Guide` produce typed Swift structs via constrained decoding, so structure is valid by construction. Source: https://developer.apple.com/videos/play/wwdc2025/286/ , https://developer.apple.com/videos/play/wwdc2025/301/ . |
| Tool calling | Same | Built on guided generation; model cannot emit invalid tool names or arguments; a specific tool cannot be forced; tools need an exit condition or the model may loop. Sources: WWDC25 301, https://www.conor.fyi/agents/foundation-models-reference . |
| Context window | Same | About 4,096 tokens shared by instructions, prompt and output [U, recalled, not in fetched text]. Design prompts to pass aggregates, not raw transaction lists. |
| Core ML / Create ML text classifier (`MLTextClassifier`, `NLModel`) | `NLModel` with a bundled .mlmodel works on iOS 17 (NaturalLanguage framework since iOS 12) [U]. | Train offline on public merchant data or on-device with user corrections via a simple frequency/Naive Bayes table; no network. Works on all devices. |
| NaturalLanguage framework | iOS 12+ [U] | Tokenization, language ID, embeddings (`NLEmbedding`) for similarity matching of merchant names. |
| Speech framework | `SFSpeechRecognizer` with `requiresOnDeviceRecognition = true` on iOS 13+, language support varies per device [U; the search did not return Apple docs for this]. | Needed for "spent 12 at the bakery" voice entry. A forum thread reports an iOS 18.0 partial-results bug: https://developer.apple.com/forums/thread/762952 . |
| Vision text recognition | `VNRecognizeTextRequest` works on iOS 17. New `RecognizeTextRequest` (Swift native, async) needs iOS 18. Apple states Vision APIs run fully on-device. Source: https://developer.apple.com/documentation/vision/recognizetextrequest.md | Known reports: more than two parallel requests can hang on iOS 18 (https://developer.apple.com/forums/thread/784672); a single report of dropped lines on iOS 27 (https://developer.apple.com/forums/thread/845452). Run requests serially. |
| VisionKit `DataScannerViewController` | A12 Bionic or later; check `isSupported` and `isAvailable`. iOS 16+ [U for OS]. Source: https://developer.apple.com/documentation/visionkit/scanning-data-with-the-camera.md | Live camera scan; also `VNDocumentCameraViewController` for document capture [U]. |

iOS 17 works: NaturalLanguage, Core ML classifiers, Speech (on-device mode), `VNRecognizeTextRequest`, VisionKit scanning, plain regex/grammar parsing.
Needs iOS 26 plus Apple Intelligence hardware: Foundation Models (natural-language parsing into typed structs, chat with tool calling, insight text).
Needs iOS 18: the new Swift `RecognizeTextRequest` (optional; the older request is enough).

Note: the target is iOS 17, so every Foundation Models call must be behind `#available(iOS 26, *)` plus a runtime availability check.

## 4. Privacy and App Store

- Guideline 5.1.2(i) was updated on November 13, 2025 to require that apps clearly disclose where personal data is shared with third parties, including third-party AI, and obtain explicit permission first. Source: https://developer.apple.com/news/?id=ey6d8onl . Secondary guides say consent should be a dedicated prompt before the first remote call, not bundled with other permissions, and that routing through your own backend to a third-party model likely still counts (https://qawerk.com/blog/apple-app-store-ai-data-sharing-guidelines/ , https://ptkd.com/journal/rejection-guideline-5-1-2-ai-data-sharing). These are interpretations, not Apple text.
- Common rejection patterns per those guides: provider not named in the privacy policy, no or pre-checked consent, App Privacy label saying "no third-party sharing" while the binary calls an LLM API.
- On-device processing (Foundation Models, Core ML, Vision, on-device Speech) that never leaves the device is not third-party sharing, per the same secondary sources. Foundation Models may escalate to Private Cloud Compute for larger requests according to one source (https://onebuffer.com/guides/apple-foundation-models-iphone-apps.html) [U]; verify in Apple docs before claiming "never leaves the device".
- Privacy manifest (`PrivacyInfo.xcprivacy`) [U, Apple page returned title only]: keys `NSPrivacyTracking`, `NSPrivacyTrackingDomains`, `NSPrivacyCollectedDataTypes`, `NSPrivacyAccessedAPITypes`. A local-first app with no tracking and no collection declares tracking false and an empty collected-data array, and must still declare reasons for required-reason APIs it uses (for example `UserDefaults` with reason `CA92.1`, file timestamp APIs, disk space). Adding a cloud LLM means adding the collected data types (financial info, other user content) with purpose App Functionality and updating the App Privacy label to match.
- Design consequence: Cuadra can keep "Data Not Collected" in its App Privacy label only if no cloud call exists. A cloud LLM is a separate, opt-in feature with its own consent screen, or should be left out of v1.
- Monarch's help center shows the reverse trade-off: cloud assistants may use de-identified conversations for training (https://help.monarch.com/hc/en-us/articles/37526856682260-AI-in-Monarch). Avoid that for a local-first positioning.

## 5. Recommendation

Smallest set worth building first, ranked:

1. **Learned auto-categorization.** Approach: normalized merchant string, local rule table first (exact merchant to category), then an on-device classifier (Core ML `NLModel` or a count-based model trained from the user's own corrections), with a confidence threshold. Below threshold, show top two guesses (Copilot pattern). Works on iOS 17, all devices. No fallback needed.
2. **Fast natural-language entry** ("coffee 4.50 yesterday"). Approach on iOS 26 with Apple Intelligence: Foundation Models with a `@Generable` struct (amount, currency, category, date, note), category list passed in the prompt. Fallback: deterministic parser (regex for amount, `NSDataDetector` for dates, category from feature 1). The same parser result feeds the same confirmation sheet, so UI is identical. Add voice via on-device `SFSpeechRecognizer` as an input to either path; it fits the "double tap to record" flow.
3. **Recurring and subscription detection plus bill calendar and forecast.** Approach: statistics only (same merchant, similar amount, regular interval) on local history. No LLM. Works on iOS 17. This also covers non-AI features 2 and 6 from section 2.
4. **Receipt scan to prefilled transaction.** Approach: VisionKit scanner or document camera, Vision text recognition, regex for total, date and merchant; optional Foundation Models pass on iOS 26 to tidy fields. Fallback: regex only plus manual edit. Run recognition requests serially.
5. **Insights and chat ("why did dining go up?").** Approach on iOS 26: Foundation Models with tool calling; tools such as `spendingByCategory(month)`, `compareMonths`, `listRecurring` query local SwiftData and return small aggregates (context window is small). Fallback on other devices: a fixed set of generated insight cards computed by code (top category change, month-over-month delta, upcoming bills), no free chat. Do not add a cloud LLM in v1.

Fallback rule for devices without Apple Intelligence (iPhone 15 and older, iOS 17 to 25, language unsupported, feature disabled): hide the chat entry point, show deterministic insight cards, use the rule-based parser. Check `SystemLanguageModel.default.availability` at runtime, never assume from OS version alone. Do not show an upsell or error; the features simply use the non-LLM path.

Optional later: a YNAB-style opt-in export or MCP-like read-only interface for the user's own AI tool, which keeps data custody with the user (https://www.ynab.com/llms.txt) [not required].

## Summary table

| Feature | Source app | Local-first fit | Effort |
|---|---|---|---|
| Envelope / zero-based budgeting | YNAB | High | M |
| Recurring and subscription detection, bill calendar | Rocket Money, Monarch | High | M |
| Rules plus learned categorization | Copilot, Monarch | High | M |
| Natural-language and voice entry | Cleo-style chat entry, Apple Foundation Models | High (on-device) | M |
| Receipt scanning to transaction | common across apps [U] | High (Vision on-device) | M |
| Insight cards (deterministic) | Monarch Insights, Weekly Recap | High | S |
| On-device chat assistant with tool calling | Monarch Goldi, Cleo | High on iOS 26 devices only | L |
| Cash-flow forecast | YNAB, Copilot | High | M |
| Goals | Monarch, Cleo, Emma | High | S |
| Net worth | Monarch | Medium (manual balances only, no aggregator) | S |
| Shared budgets | Monarch, YNAB | Low (needs sync) | L |
| Cloud LLM assistant | Monarch, Cleo | Low (consent, privacy label, 5.1.2(i)) | L |

## Gaps

- Revolut, Mint successors and Apple Wallet were not covered by the searches.
- Copilot's on-device vs cloud claim is contradictory across sources.
- YNAB's in-app AI status and MCP launch date are unconfirmed.
- Apple's own docs pages (Foundation Models, privacy manifest, Speech, Core ML) returned only titles; items marked [U] should be checked in Xcode documentation.
- A Foundation Models limit of roughly 4,096 tokens and Private Cloud Compute escalation need a primary-source check.
