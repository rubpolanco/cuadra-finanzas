# Cuadra design system

## Direction

Cuadra is a financial daybook, not a gallery of disconnected metrics. The interface should always answer three questions in order: what is available, what happens next, and what action is useful now.

## Visual language

- Cuadra belongs to the Tech Connect product family: navy product chrome, cloud working surfaces, precise blue actions, and restrained orange signals.
- The blue forecast line is Cuadra's signature. Orange marks a financial event or moment requiring attention, never general decoration.
- Inter carries interface text. Sora carries headings and key numbers. Both are self-hosted from the shared family assets.
- Working surfaces use 1 px cool-gray borders, 6 to 12 px radii, and almost no shadow. Shadows are reserved for floating dialogs and command surfaces.
- The Cuadra mark keeps Claria's open C and orange cursor, with two precise blue accounting rules crossing the open counter. It ships as a full-bleed 180 px PNG for iOS and PNG manifest icons so the installed mark stays crisp and visually consistent with the Tech Connect family.
- The dashboard's memorable moment is a navy money path: one blue route, one orange financial event, and the amount available now. A horizontal account deck brings DOP, USD, local banks, and international wallets into the first viewport without turning the screen into a grid of metrics.

## Layout

Desktop uses a fixed 232 px rail, a compact 72 px header, and a continuous cloud work surface. The first region pairs safe-to-spend with a seven-day forecast. Dense detail follows in aligned ledgers.

Mobile is a task-first adaptation, not a scaled desktop. Its 60 px header contains only the brand and account avatar. The five-position bottom bar prioritizes Inicio, Movimientos, Agregar, Cuentas and Más; Presupuesto, Plan, Deudas, Reportes and Ajustes live in a thumb-reachable bottom sheet. Content uses one column, 12 px page gutters, horizontal account and debt decks, and progressive disclosure for secondary fields.

## Components

Primary buttons use family blue with white text. Navigation selection uses a quiet navy surface step. Transaction rows always show merchant, timing, account, and signed amount. Account rows show institution, personal account name, country, native currency, and manual origin. Debt cards show current balance, original balance, APR, minimum payment, due day, and a direct payment action. Progress bars are used only when a target, budget, or original debt balance supplies a real denominator.

## Interaction

One restrained entrance motion establishes page changes. Search opens a command surface. Quick entry uses a focused dialog because recording a financial event is a discrete, protected task. Natural-language and voice entry fill the structured fields but keep them visible for confirmation. Privacy mode blurs monetary values without changing layout.

Trust is expressed in plain language instead of status branding. Authentication explains that each user sees only their records, that Cuadra cannot move money, and that bank credentials are never stored. Manual financial origins are labeled as manual. Installation is offered as a compact utility, not a promotional banner.

Authenticated surfaces never fall back to illustrative balances. A new account opens on a focused first-run state with actions to add an account or record a movement; demo values exist only while signed out and are never imported automatically into a new cloud account.

## Accessibility

Maintain visible focus, semantic headings, keyboard navigation, 44 px mobile targets, strong text contrast, and reduced-motion behavior. Never encode financial state by color alone.
