import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const root = new URL('../', import.meta.url);
const readApp = async () => { const [a, b] = await Promise.all([readFile(new URL('app.js', root), 'utf8'), readFile(new URL('app-demo-pages.js', root), 'utf8')]); return a + b; };
const readFeatures = async () => { const [a, b] = await Promise.all([readFile(new URL('finance-features.js', root), 'utf8'), readFile(new URL('finance-dialogs.js', root), 'utf8')]); return a + b; };

test('manifest contains installability essentials', async () => {
  const [manifest, html] = await Promise.all([
    readFile(new URL('manifest.webmanifest', root), 'utf8').then(JSON.parse),
    readFile(new URL('index.html', root), 'utf8'),
  ]);
  assert.equal(manifest.display, 'standalone');
  assert.equal(manifest.start_url, '/');
  assert.ok(manifest.icons.some(icon => icon.sizes === '192x192' && icon.type === 'image/png'));
  assert.ok(manifest.icons.some(icon => icon.sizes === '512x512' && icon.type === 'image/png'));
  assert.match(html, /apple-touch-icon[^>]+180x180[^>]+apple-touch-icon\.png/);
});

test('database migration isolates every transaction by authenticated user', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612160001_initial.sql', root), 'utf8');
  assert.match(sql, /enable row level security/i);
  assert.match(sql, /force row level security/i);
  assert.match(sql, /to authenticated/i);
  assert.match(sql, /auth\.uid\(\)\) = user_id/g);
  assert.doesNotMatch(sql, /service_role|auth\.uid\(\) is null/i);
});

test('service worker never caches cross-origin, API, or live-config responses', async () => {
  const worker = await readFile(new URL('service-worker.js', root), 'utf8');
  assert.match(worker, /url\.origin !== self\.location\.origin/);
  assert.match(worker, /url\.pathname === '\/config\.js'/);
  assert.doesNotMatch(worker, /'\/config\.js\?v=/);
  assert.match(worker, /response\.type === 'basic'/);
  assert.match(worker, /request\.headers\.has\('range'\)/);
});

test('language preference is explicit, persistent, and does not change financial data keys', async () => {
  const [html, app] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readApp(),
  ]);
  assert.match(app, /localStorage\.getItem\('cuadra-language'\)/);
  assert.match(app, /localStorage\.setItem\('cuadra-language'/);
  assert.match(app, /language==='en'\?'en-US':'es-DO'/);
  assert.match(html, /value="Alimentación">Alimentación/);
  assert.match(html, /value="Efectivo">Efectivo/);
});

test('accounts and debt data remain isolated per authenticated user', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612170001_accounts_debts.sql', root), 'utf8');
  for (const table of ['financial_accounts', 'debts', 'debt_payments']) {
    assert.match(sql, new RegExp(`alter table public\\.${table} force row level security`, 'i'));
  }
  assert.equal((sql.match(/auth\.uid\(\)/g) || []).length >= 7, true);
  assert.match(sql, /record_debt_payment/);
  assert.match(sql, /greatest\(0, current_balance_cents - p_amount_cents\)/);
});

test('international accounts and currencies are functional, not display-only', async () => {
  const [html, features, worker] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readFeatures(),
    readFile(new URL('service-worker.js', root), 'utf8'),
  ]);
  assert.match(html, /finance-features\.js/);
  assert.match(features, /paypal/);
  assert.match(features, /international_bank/);
  assert.match(features, /cuadra-base-currency/);
  assert.match(features, /recordDebtPayment/);
  assert.match(worker, /finance-features\.js/);
});

test('authenticated data never falls back to sample or shared local finance data', async () => {
  const [app, features, cloud, html] = await Promise.all([
    readApp(),
    readFeatures(),
    readFile(new URL('cloud.js', root), 'utf8'),
    readFile(new URL('index.html', root), 'utf8'),
  ]);
  assert.doesNotMatch(app, /importTransactions\(local\)/);
  assert.match(features, /if\(cloudUser&&!financeAccounts\.length&&!financeDebts\.length&&!transactions\.length\)return financeFirstRun/);
  assert.match(features, /if\(cloudUser\)return;localStorage\.setItem\('cuadra-local-accounts'/);
  assert.doesNotMatch(features, /localStorage\.setItem\('cuadra-accounts'/);
  assert.match(cloud, /signIn: async[\s\S]+await ready;/);
  assert.match(html, /assets\/supabase-2\.120\.1\.js/);
});

test('mobile quick capture supports a real double-tap gesture and explicit income mode', async () => {
  const [app, features, css] = await Promise.all([
    readApp(),
    readFeatures(),
    readFile(new URL('finance.css', root), 'utf8'),
  ]);
  assert.match(features, /data-double-tap="quick-add"/);
  assert.match(features, /pointerType!==['"]touch['"]/);
  assert.match(features, /now-lastHomeTap\.time<360/);
  assert.match(features, /data-entry-type="ingreso"/);
  assert.match(app, /actionControl\.dataset\.entryType/);
  assert.match(css, /touch-action:manipulation/);
});

test('money-moving RPCs are not executable by PUBLIC or anon', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612170003_harden_rpc.sql', root), 'utf8');
  assert.match(sql, /revoke execute on function public\.record_debt_payment[\s\S]+from public, anon/);
  assert.match(sql, /revoke execute on function public\.record_account_transfer[\s\S]+from public, anon/);
  assert.match(sql, /grant execute on function public\.record_debt_payment[\s\S]+to authenticated/);
  assert.match(sql, /grant execute on function public\.record_account_transfer[\s\S]+to authenticated/);
});

test('transport headers are same-origin only with no third-party script source', async () => {
  const headers = await readFile(new URL('_headers', root), 'utf8');
  assert.doesNotMatch(headers, /cdn\.jsdelivr\.net/);
  assert.match(headers, /script-src 'self';/);
  assert.match(headers, /worker-src 'self'/);
  assert.match(headers, /frame-ancestors 'none'/);
  assert.match(headers, /Cross-Origin-Opener-Policy: same-origin/);
  assert.match(headers, /interest-cohort=\(\)/);
});

test('user-controlled finance fields are escaped before reaching innerHTML sinks', async () => {
  const features = await readFeatures();
  assert.match(features, /const financeMark=item=>esc\(/);
  assert.match(features, /data-account-id="\$\{esc\(item\.id\)\}"/);
  assert.match(features, /source-\$\{esc\(item\.origin\)\}/);
  assert.match(features, /data-debt-id="\$\{esc\(debt\.id\)\}"/);
  assert.match(features, /data-recurring-id="\$\{esc\(item\.id\)\}"/);
  assert.match(features, /esc\(translateText\(item\.category\)\)/);
});

test('CSV export neutralizes spreadsheet formula injection', async () => {
  const features = await readFeatures();
  assert.match(features, /\^\[=\+\\-@\\t\\r\]/);
  assert.match(features, /const safe=\/\^\[=\+\\-@\\t\\r\]\/\.test\(text\)\?`'\$\{text\}`:text/);
});

test('cloud amounts reject non-finite values instead of sending NaN cents', async () => {
  const cloud = await readFile(new URL('cloud.js', root), 'utf8');
  assert.match(cloud, /const toCents = value => \{[\s\S]+Number\.isFinite\(cents\)/);
  assert.equal((cloud.match(/Math\.round\(Number\(/g) || []).length, 1);
});

test('offline page has no inline script handler and local server hides repo internals', async () => {
  const [offline, server, gitignore] = await Promise.all([
    readFile(new URL('offline.html', root), 'utf8'),
    readFile(new URL('scripts/serve.mjs', root), 'utf8'),
    readFile(new URL('.gitignore', root), 'utf8'),
  ]);
  assert.doesNotMatch(offline, /onclick=/);
  assert.match(offline, /<a href="\/">Volver a Cuadra<\/a>/);
  assert.match(server, /blockedSegments/);
  assert.match(server, /segment\.startsWith\('\.'\)/);
  assert.match(server, /Content-Security-Policy/);
  assert.match(gitignore, /^config\.js$/m);
  assert.match(gitignore, /^\.env\.\*$/m);
});

test('no hardcoded calendar date or personal name in the signed-out chrome', async () => {
  const [html, app] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readApp(),
  ]);
  assert.doesNotMatch(html, /value="2026-12-16"|>Ruben<|>RP</);
  assert.doesNotMatch(app, /cloudUser\?'Cuenta':'Perfil'|'Ruben'/);
  assert.match(app, /new Intl\.DateTimeFormat\(locale,\{weekday:'long'/);
});

test('iPhone install surface: splash images, standalone behavior, no input zoom', async () => {
  const [html, css] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readFile(new URL('finance.css', root), 'utf8'),
  ]);
  assert.match(html, /name="mobile-web-app-capable" content="yes"/);
  const splashLinks = [...html.matchAll(/apple-touch-startup-image[^>]+href="([^"]+)"/g)].map(m => m[1]);
  assert.ok(splashLinks.length >= 6, `expected >=6 splash links, got ${splashLinks.length}`);
  for (const href of splashLinks) {
    const bytes = await readFile(new URL(href, root));
    assert.ok(bytes.length > 1000, `${href} too small`);
    assert.equal(bytes[0], 0x89); // PNG magic
  }
  assert.match(css, /@media\(display-mode:standalone\)[\s\S]+install-button(?:,#install-button)?\{display:none!important;?\}/);
  assert.match(css, /@media\(pointer:coarse\)\{input,select,textarea\{font-size:16px;?\}\}/);
  assert.match(css, /body main#main:focus-visible\{outline:none;?\}/);
  assert.match(css, /env\(safe-area-inset-bottom\)/);
});

test('mobile quick actions use short labels with full accessible names', async () => {
  const features = await readFeatures();
  assert.match(features, /aria-label="\$\{translateText\('Gasto rápido'\)\}"/);
  assert.match(features, /<strong>\$\{translateText\('Gasto'\)\}<\/strong>/);
  assert.match(features, /100\*Math\.sqrt\(Math\.abs\(Number\(item\.amount\)\)\/flowMax\)/);
});

test('budgets and net-worth snapshots are private per authenticated user', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612170004_budgets_snapshots.sql', root), 'utf8');
  for (const table of ['budgets', 'networth_snapshots']) {
    assert.match(sql, new RegExp(`alter table public\\.${table} force row level security`, 'i'));
    assert.match(sql, new RegExp(`revoke all on table public\\.${table} from anon`, 'i'));
  }
  assert.match(sql, /unique \(user_id, month, category\)/);
  assert.match(sql, /unique \(user_id, snapshot_on\)/);
  const cloud = await readFile(new URL('cloud.js', root), 'utf8');
  assert.match(cloud, /listBudgets/);
  assert.match(cloud, /saveNetWorthSnapshot/);
  assert.match(cloud, /onConflict: 'user_id,snapshot_on'/);
});

test('YNAB-style budget assignment replaces the authenticated placeholder', async () => {
  const features = await readFeatures();
  assert.match(features, /function financeBudgetPage\(\)/);
  assert.match(features, /id="budget-form"/);
  assert.match(features, /pages\.presupuesto=\(\)=>cloudUser\?financeBudgetPage\(\)/);
  assert.match(features, /saveBudget\(\{month,category,planned,rollover\}\)/);
  assert.match(features, /unassigned=income-totalPlanned/);
});

test('Monarch net-worth trend and Mint-style upcoming bills are rendered', async () => {
  const features = await readFeatures();
  assert.match(features, /function netWorthPanel\(\)/);
  assert.match(features, /pages\.reportes=\(\)=>demoReportsPage\(\)\+cashForecastPanel\(\)\+netWorthPanel\(\)/);
  assert.match(features, /function upcomingSevenDays\(\)/);
  assert.match(features, /daysUntilDueDay/);
  assert.match(features, /Costo mensual estimado/);
  assert.match(features, /52\/12/);
});

test('movements account filter is wired and merchant history suggests a category', async () => {
  const app = await readApp();
  assert.match(app, /id="account-filter"/);
  assert.match(app, /filter\?\.addEventListener\('change',apply\)/);
  assert.match(app, /function suggestedCategoryFor\(merchant\)/);
  assert.match(app, /const suggested=category\|\|suggestedCategoryFor\(merchant\)/);
});

test('performance surface: fonts preloaded, scripts deferred, shell size budgeted', async () => {
  const [html, ...files] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    ...['styles.css', 'finance.css', 'app.js', 'finance-features.js', 'cloud.js', 'assets/supabase-2.120.1.js', 'assets/fonts/inter-latin.woff2', 'assets/fonts/sora-latin.woff2'].map(async f => (await readFile(new URL(f, root))).length),
  ]);
  assert.match(html, /rel="preload" href="assets\/fonts\/inter-latin\.woff2"/);
  assert.match(html, /<script defer src="app\.js/);
  const total = files.reduce((a, b) => a + b, 0);
  assert.ok(total < 640000, `shell budget exceeded: ${total}`);
});

test('dark mode: no-flash init, persisted choice, system sync, toggle surfaces', async () => {
  const [html, app, css, worker, init] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readApp(),
    readFile(new URL('finance.css', root), 'utf8'),
    readFile(new URL('service-worker.js', root), 'utf8'),
    readFile(new URL('theme-init.js', root), 'utf8'),
  ]);
  assert.ok(html.indexOf('theme-init.js') < html.indexOf('styles.css'), 'theme-init must load before stylesheets');
  assert.match(init, /localStorage\.getItem\('cuadra-theme'\)/);
  assert.match(init, /prefers-color-scheme: dark/);
  assert.match(app, /function applyTheme\(\)/);
  assert.match(app, /localStorage\.setItem\('cuadra-theme',themeChoice\)/);
  assert.match(app, /matchMedia\('\(prefers-color-scheme: dark\)'\)\.addEventListener/);
  assert.match(html, /id="theme-toggle"/);
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\)\{[\s\S]+color-scheme:dark/);
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\) \.bottom-nav\{/);
  assert.match(worker, /theme-init\.js/);
});

test('goals table is private and photo size is bounded', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612170005_goals.sql', root), 'utf8');
  assert.match(sql, /alter table public\.savings_goals force row level security/i);
  assert.match(sql, /revoke all on table public\.savings_goals from anon/i);
  assert.match(sql, /char_length\(photo_url\) <= 400000/);
  const cloud = await readFile(new URL('cloud.js', root), 'utf8');
  assert.match(cloud, /listGoals/);
  assert.match(cloud, /deleteGoal/);
});

test('shared households are member-scoped with definer-safe membership checks', async () => {
  const sql = await readFile(new URL('supabase/migrations/202612170006_households.sql', root), 'utf8');
  for (const table of ['households', 'household_members', 'shared_expenses']) {
    assert.match(sql, new RegExp(`alter table public\\.${table} force row level security`, 'i'));
  }
  assert.match(sql, /security definer/);
  assert.match(sql, /revoke execute on function public\.join_household_by_code\(text\) from public, anon/);
  assert.match(sql, /grant execute on function public\.is_household_member\(uuid\) to authenticated/);
  assert.match(sql, /is_household_member\(household_id\)/);
  const cloud = await readFile(new URL('cloud.js', root), 'utf8');
  assert.match(cloud, /join_household_by_code/);
  assert.match(cloud, /addSharedExpense/);
});

test('login is a full screen with mode switch and password visibility toggle', async () => {
  const [html, app] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readApp(),
  ]);
  assert.match(html, /class="auth-screen"/);
  assert.match(html, /data-auth-mode="signup"/);
  assert.match(html, /data-action="toggle-password"/);
  assert.doesNotMatch(html, /<dialog id="auth-dialog"/);
  assert.match(app, /function setAuthMode\(mode\)/);
  assert.match(app, /function closeAuth\(\)/);
  assert.doesNotMatch(app, /#auth-dialog/);
});

test('goals page and CSV import are functional surfaces', async () => {
  const features = await readFeatures();
  assert.match(features, /function financePlanPage\(\)/);
  assert.match(features, /pages\.plan=\(\)=>financePlanPage\(\)/);
  assert.match(features, /function resizeGoalPhoto\(file\)/);
  assert.match(features, /id="goal-add-form"|class="goal-add-form"/);
  assert.match(features, /function parseCsvText\(text\)/);
  assert.match(features, /function normalizeImportedRows\(rows\)/);
  assert.match(features, /action==='import-csv'/);
  assert.match(features, /function financeSharedSection\(\)/);
});

test('AMOLED theme is a first-class persisted choice with true-black surfaces', async () => {
  const [app, css, init, features] = await Promise.all([
    readApp(),
    readFile(new URL('finance.css', root), 'utf8'),
    readFile(new URL('theme-init.js', root), 'utf8'),
    readFeatures(),
  ]);
  assert.match(init, /choice === 'amoled'/);
  assert.match(app, /'light','dark','amoled'/);
  assert.match(app, /current==='dark'\?'amoled'/);
  assert.match(features, /value="amoled"/);
  assert.match(css, /:root\[data-theme="amoled"\]\{[\s\S]+--paper:#000/);
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\) \.report-summary article/);
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\) \.smart-control/);
});

test('reports render a categorical donut with a shared color system', async () => {
  const app = await readApp();
  assert.match(app, /const CATEGORY_COLORS=/);
  assert.match(app, /const categoryColor=name=>/);
  assert.match(app, /stroke-dasharray=/);
  assert.match(app, /class="donut-legend-row"/);
  assert.match(app, /background:\$\{categoryColor\(name\)\}/);
});

test('closing day, insights, subscription detection, converter, and custom categories are wired', async () => {
  const [sql007, cloud, features, app] = await Promise.all([
    readFile(new URL('supabase/migrations/202612170007_closing_tags.sql', root), 'utf8'),
    readFile(new URL('cloud.js', root), 'utf8'),
    readFeatures(),
    readApp(),
  ]);
  assert.match(sql007, /closing_day/);
  assert.match(sql007, /tags text\[\]/);
  assert.match(cloud, /closing_day: Number\(debt\.closingDay\)/);
  assert.match(features, /function closingInfo\(debt\)/);
  assert.match(features, /closingDay:24/);
  assert.match(features, /function insightsPanel\(\)/);
  assert.match(features, /Top comercios/);
  assert.match(features, /function detectRecurringSuggestions\(\)/);
  assert.match(features, /accept-recurring-suggestion/);
  assert.match(features, /id="converter-form"/);
  assert.match(features, /id="category-form"/);
  assert.match(features, /cuadra-custom-categories/);
  assert.match(app, /review-one-placeholder/);
});

test('split files, heatmap, count-up, and net-worth range are wired', async () => {
  const [html, app, features, worker] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readApp(),
    readFeatures(),
    readFile(new URL('service-worker.js', root), 'utf8'),
  ]);
  assert.match(html, /finance-dialogs\.js/);
  assert.ok(html.indexOf('finance-dialogs.js') < html.indexOf('finance-features.js'));
  assert.match(worker, /finance-dialogs\.js/);
  assert.match(features, /function animateCounts\(\)/);
  assert.match(features, /data-count=/);
  assert.match(features, /Mapa de gasto/);
  assert.match(features, /heat-cell/);
  assert.match(features, /data-action="nw-range"/);
  assert.match(app, /baseTransactions\[0\]\.date=demoDay\(0\)/);
  assert.doesNotMatch(app, /menudoFeatures/);
});

test('app demo pages and dialogs are split into their own cacheable scripts', async () => {
  const [html, demoPages, worker] = await Promise.all([
    readFile(new URL('index.html', root), 'utf8'),
    readFile(new URL('app-demo-pages.js', root), 'utf8'),
    readFile(new URL('service-worker.js', root), 'utf8'),
  ]);
  assert.match(demoPages, /function overview\(\)/);
  assert.match(demoPages, /function movements\(\)/);
  assert.ok(html.indexOf('app-demo-pages.js') < html.indexOf('src="app.js'));
  assert.match(worker, /app-demo-pages\.js/);
});

test('Codex workflow toggles stay visible in dark and AMOLED themes', async () => {
  const css = await readFile(new URL('finance.css', root), 'utf8');
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\) \.strategy-switch button\.active/);
  assert.match(css, /:is\(:root\[data-theme="dark"\],:root\[data-theme="amoled"\]\) \.recurring-filters/);
});

test('auth screen traps keyboard focus and heatmap titles are localized', async () => {
  const [app, features, css] = await Promise.all([readApp(), readFeatures(), readFile(new URL('finance.css', root), 'utf8')]);
  assert.match(app, /e\.key==='Tab'&&!document\.querySelector\('#auth-screen'\)/);
  assert.match(features, /Mapa de gasto.*month:'long',year:'numeric'/);
  assert.match(css, /@media\(min-width:761px\)\{\.recurring-summary\{grid-template-columns:repeat\(3,1fr\)\}\}/);
});

test('native iOS scaffold: capacitor project, icons, splash, and CI builds an IPA', async () => {
  const [config, workflow, plist, syncScript] = await Promise.all([
    readFile(new URL('capacitor.config.ts', root), 'utf8'),
    readFile(new URL('.github/workflows/build-ios.yml', root), 'utf8'),
    readFile(new URL('ios/App/App/Info.plist', root), 'utf8'),
    readFile(new URL('scripts/sync-ios.mjs', root), 'utf8'),
  ]);
  assert.match(config, /appId: 'com\.techconnectdr\.cuadra'/);
  assert.match(config, /appName: 'Cuadra'/);
  assert.match(config, /SplashScreen/);
  assert.match(plist, /<key>CFBundleDisplayName<\/key>\s*<string>Cuadra<\/string>/);
  assert.match(workflow, /runs-on: macos-latest/);
  assert.match(workflow, /CODE_SIGNING_ALLOWED=NO/);
  assert.match(workflow, /Cuadra\.ipa/);
  assert.match(syncScript, /cap copy ios/);
  const iconBytes = await readFile(new URL('resources/icon.png', root));
  assert.equal(iconBytes[0], 0x89);
});

test('native bridge wires splash, status bar, haptics, resume sync, reminders, and share', async () => {
  const [bridge, app, features, html, worker] = await Promise.all([
    readFile(new URL('native-bridge.js', root), 'utf8'),
    readApp(),
    readFeatures(),
    readFile(new URL('index.html', root), 'utf8'),
    readFile(new URL('service-worker.js', root), 'utf8'),
  ]);
  assert.match(bridge, /isNativePlatform/);
  assert.match(bridge, /SplashScreen/);
  assert.match(bridge, /cuadra:resume/);
  assert.match(bridge, /scheduleReminders/);
  assert.match(bridge, /shareFile/);
  assert.match(app, /cuadraNative\?\.syncStatusBar/);
  assert.match(app, /cuadraNative\?\.haptic/);
  assert.match(features, /enable-reminders/);
  assert.match(features, /cuadra:resume/);
  assert.match(html, /native-bridge\.js/);
  assert.match(worker, /native-bridge\.js/);
});

test('native app uses the real brand mark, Keychain sessions, and native menus', async () => {
  const [app, views, data] = await Promise.all([
    readFile(new URL('ios-native/Sources/App.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Views.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Data.swift', root), 'utf8'),
  ]);
  assert.match(app, /Image\("BrandMark"\)/);
  assert.match(views, /struct GoalContributeSheet/);
  assert.match(views, /struct AddGoalSheet/);
  assert.match(views, /swipeActions/);
  assert.match(views, /contextMenu/);
  assert.match(views, /UIPasteboard/);
  assert.match(app, /ShareLink/);
  assert.match(data, /Keychain\.set\(accessToken/);
  assert.match(data, /refreshSession/);
  assert.match(data, /grant_type=refresh_token/);
});

test('native parity: transfers, recurring, shared spaces, csv import, splits, photos', async () => {
  const [views, extra, data, app] = await Promise.all([
    readFile(new URL('ios-native/Sources/Views.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/NativeExtra.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Data.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/App.swift', root), 'utf8'),
  ]);
  assert.match(data, /recordTransfer/);
  assert.match(data, /fetchRecurring/);
  assert.match(data, /join_household_by_code/);
  assert.match(data, /splits:/);
  assert.match(extra, /struct RecurringView/);
  assert.match(extra, /struct SharedView/);
  assert.match(extra, /struct TransferSheet/);
  assert.match(extra, /detectRecurringSuggestions/);
  assert.match(extra, /parseCsvText/);
  assert.match(views, /Dividir en dos categorías/);
  assert.match(views, /Importar CSV/);
  assert.match(views, /PhotosPicker/);
  assert.match(views, /struct GoalContributeSheet/);
  assert.match(app, /ShareLink/);
  assert.match(app, /RecurringView\(\)\.tabItem/);
});

test('native theme resolves in RootView with es_DO locale and first-run onboarding', async () => {
  const [app, views, data] = await Promise.all([
    readFile(new URL('ios-native/Sources/App.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Views.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Data.swift', root), 'utf8'),
  ]);
  assert.match(app, /struct RootView[\s\S]+@Environment\(\\\.colorScheme\)/);
  assert.match(app, /Locale\(identifier: "es_DO"\)/);
  assert.match(app, /preferredColorScheme\(resolved\.isDark/);
  assert.match(data, /func addAccount/);
  assert.match(data, /var greetingName/);
  assert.match(views, /struct AddAccountSheet/);
  assert.match(views, /Comencemos con tu primera cuenta/);
});

test('native parity round 2: accounts, budgets edit, debt CRUD, tx edit, privacy, rates, forecast', async () => {
  const [views, extra, data, app] = await Promise.all([
    readFile(new URL('ios-native/Sources/Views.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/NativeExtra2.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/Data.swift', root), 'utf8'),
    readFile(new URL('ios-native/Sources/App.swift', root), 'utf8'),
  ]);
  assert.match(extra, /struct AccountsView/);
  assert.match(extra, /struct DebtSheet/);
  assert.match(extra, /struct EditTransactionSheet/);
  assert.match(extra, /struct BudgetEditSheet/);
  assert.match(extra, /func forecastSummary/);
  assert.match(data, /func fetchUserEmail/);
  assert.match(data, /func saveBudgets/);
  assert.match(data, /func saveDebt/);
  assert.match(data, /cuadra\.rates/);
  assert.match(app, /Guardar tasas/);
  assert.match(views, /cuadra\.private/);
  assert.match(views, /arrow\.right\.arrow\.left/);
  assert.match(views, /es_DO/);
});

test('transfers and recurring items are private and functional', async () => {
  const [sql, cloud, features] = await Promise.all([
    readFile(new URL('supabase/migrations/202612170002_transfers_recurring.sql', root), 'utf8'),
    readFile(new URL('cloud.js', root), 'utf8'),
    readFeatures(),
  ]);
  for (const table of ['account_transfers', 'recurring_items']) {
    assert.match(sql, new RegExp(`alter table public\.${table} force row level security`, 'i'));
  }
  assert.match(sql, /record_account_transfer/);
  assert.match(sql, /user_id = auth\.uid\(\)/g);
  assert.match(cloud, /recordAccountTransfer/);
  assert.match(cloud, /saveRecurring/);
  assert.match(features, /id="transfer-form"/);
  assert.match(features, /id="recurring-form"/);
  assert.match(features, /exportTransactionsCsv/);
});

test('forecast, recurring filters, and debt strategies are wired', async () => {
  const features = await readFeatures();
  assert.match(features, /function cashForecastPanel\(/);
  assert.match(features, /data-insight-action="recurring-filter"/);
  assert.match(features, /data-insight-action="debt-strategy"/);
  assert.match(features, /strategy==='snowball'/);
  assert.match(features, /demoReportsPage\(\)\+cashForecastPanel\(\)\+netWorthPanel\(\)/);
});

test('review queue, rules, splits, reconciliation, and rollover are private and functional', async () => {
  const [sql, app, cloud, features, html] = await Promise.all([
    readFile(new URL('supabase/migrations/202612170008_budget_workflow.sql', root), 'utf8'),
    readApp(),
    readFile(new URL('cloud.js', root), 'utf8'),
    readFeatures(),
    readFile(new URL('index.html', root), 'utf8'),
  ]);
  assert.match(sql, /alter table public\.transactions[\s\S]+splits jsonb/);
  assert.match(sql, /alter table public\.financial_accounts[\s\S]+last_reconciled_at/);
  assert.match(sql, /alter table public\.budgets[\s\S]+rollover boolean/);
  assert.match(sql, /alter table public\.transaction_rules force row level security/);
  assert.match(sql, /auth\.uid\(\)/);
  assert.match(app, /data-action="review-one"/);
  assert.match(app, /transactionReviewFilter/);
  assert.match(html, /id="split-fields"/);
  assert.match(app, /splits\.reduce/);
  assert.match(cloud, /markReviewed/);
  assert.match(cloud, /listTransactionRules/);
  assert.match(features, /matchingRule/);
  assert.match(features, /id="reconcile-form"/);
  assert.match(features, /rollover:/);
});
