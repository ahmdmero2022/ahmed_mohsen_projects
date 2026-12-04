// Arabic interface (right to left) and light / dark theme in the imported APEX application.
// Usage: node apex_i18n.js [baseUrl] [appAlias]
// Leaves the demo users on English and the light theme when it finishes.
const { chromium } = require('playwright');
const DEMO_PASSWORD = process.env.EMH_DEMO_PASSWORD;
if (!DEMO_PASSWORD) { console.error("Set EMH_DEMO_PASSWORD, the demo users' APEX password (see README, 'Test credentials')."); process.exit(2); }
const fs = require('fs');
const BASE = process.argv[2] || 'http://localhost:8181/ords';
const APP = process.argv[3] || 'emh200';
const SHOTS = __dirname + '/../../docs/screens/apex/';
const results = [];
function check(name, ok, detail) { results.push({ name, ok, detail }); console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail && !ok ? ' - ' + detail : ''}`); }

const state = (page) => page.evaluate(() => ({
  dir: document.documentElement.getAttribute('dir') || 'ltr', lang: document.documentElement.lang,
  dark: document.body.classList.contains('emh-dark') || document.documentElement.classList.contains('emh-dark'),
  // a Text Message without a translation shows its key (EMH_...) instead of text
  keys: (document.body.innerText.match(/\bEMH_[A-Z0-9_]{3,}/g) || []).filter((k) => k !== 'EMH_ADMIN').slice(0, 5),
}));

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await ctx.newPage();
  const jsErrors = [];
  page.on('pageerror', (e) => jsErrors.push(e.message));
  let session;
  const go = async (p) => { await page.goto(`${BASE}/f?p=${APP.toUpperCase()}:${p}:${session}`); await page.waitForLoadState('networkidle'); };
  const signIn = async (user) => {
    await page.fill('#P9999_USERNAME', user); await page.fill('#P9999_PASSWORD', DEMO_PASSWORD);
    await Promise.all([page.waitForURL((u) => !/\/login/.test(u.pathname)), page.keyboard.press('Enter')]);
    await page.waitForLoadState('networkidle');
    session = new URL(page.url()).searchParams.get('session');
  };
  const signOut = async () => {
    await page.goto(`${BASE}/r/emh/${APP}/login`); await page.waitForLoadState('networkidle');   // new public session
  };

  // the theme switch saves the choice by Ajax and then reloads the page: wait until the page shows the
  // other theme (the reload can finish before or after a 'load' listener is attached)
  const themeSwitch = async (sel) => {
    const dark = (await state(page)).dark;
    // the switch flips the class at once, saves the choice, then reloads the page: wait for that reload
    await Promise.all([page.waitForNavigation({ timeout: 30000 }), page.click(sel)]);
    await page.waitForFunction((was) => {
      const now = document.body.classList.contains('emh-dark') || document.documentElement.classList.contains('emh-dark');
      return document.readyState === 'complete' && now !== was;
    }, dark, { timeout: 30000 });
    await page.waitForLoadState('networkidle');
  };

  // --- Arabic from the sign-in page
  await signOut();
  await page.click('.emh-lang-ar'); await page.waitForLoadState('networkidle');
  let s = await state(page);
  check('AR-01 sign-in page switches to Arabic, right to left', s.dir === 'rtl' && s.lang === 'ar' && /تسجيل الدخول/.test(await page.innerText('body')), JSON.stringify(s));
  await page.screenshot({ path: SHOTS + 'ar_login.png' });
  await signIn('RAMI.AZIZ');
  s = await state(page);
  const dash = await page.innerText('body');
  check('AR-02 Arabic is kept after sign-in (dashboard)', s.dir === 'rtl' && /غير مقروءة في الوارد/.test(dash) && /يوم سعيد/.test(dash), JSON.stringify(s));
  check('AR-03 no untranslated message keys on the dashboard', s.keys.length === 0, s.keys.join(','));
  await page.screenshot({ path: SHOTS + 'ar_dashboard.png', fullPage: true });

  await go(2);
  s = await state(page);
  const mbx = await page.innerText('body');
  check('AR-04 mailbox folders, filters and chips in Arabic', /الوارد/.test(mbx) && /المحذوفات/.test(mbx) && /داخلي|مقيَّد/.test(mbx) && /قبل \d+/.test(mbx), '');
  check('AR-05 no untranslated message keys on the mailbox', s.keys.length === 0, s.keys.join(','));
  const row = page.locator('.emh-mail-row').first();
  if (await row.count()) { await row.click(); await page.waitForTimeout(1200); }
  await page.screenshot({ path: SHOTS + 'ar_mailbox.png' });

  await go(4);
  check('AR-06 compose page labels and buttons in Arabic', /إرسال/.test(await page.innerText('body')) && /التصنيف/.test(await page.innerText('body')));
  await page.screenshot({ path: SHOTS + 'ar_compose.png' });

  await go(61);
  s = await state(page);
  const sla = await page.innerText('body');
  check('AR-07 interactive report toolbar, headings and status chips in Arabic', /الإجراءات/.test(sla) && /نتيجة المهلة/.test(sla) && /ضمن المهلة|تجاوز المهلة|مفتوحة/.test(sla) && s.keys.length === 0, s.keys.join(','));
  await page.screenshot({ path: SHOTS + 'ar_sla_report.png' });

  for (const p of [1, 3, 10, 20, 30, 40, 41, 50, 60, 62, 70]) {
    await go(p); const k = (await state(page)).keys;
    if (k.length) { check(`AR-08 page ${p} has no untranslated keys`, false, k.join(',')); }
  }
  if (!results.some((r) => r.name.startsWith('AR-08'))) check('AR-08 eleven more pages have no untranslated keys', true);

  // --- dark theme (start from light, in case an earlier run stopped half way)
  await go(1);
  if ((await state(page)).dark) await themeSwitch('.emh-nav-theme--light a');
  await themeSwitch('.emh-nav-theme--dark a');
  s = await state(page);
  const bg = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
  check('DK-01 theme switch turns the dark theme on', s.dark && /rgb\((\d{1,2}), (\d{1,2}), (\d{1,2})\)/.test(bg), bg);
  await page.screenshot({ path: SHOTS + 'ar_dark_dashboard.png', fullPage: true });
  await go(2); await page.screenshot({ path: SHOTS + 'ar_dark_mailbox.png' });

  // --- both choices are remembered for the next sign-in
  await signOut(); await signIn('RAMI.AZIZ');
  s = await state(page);
  check('DK-02 language and theme are remembered at the next sign-in', s.dir === 'rtl' && s.dark, JSON.stringify(s));

  // --- back to English and light
  // follow the link's address: the navigation bar can still be settling after sign-in, which makes a click wait
  await page.goto(new URL(await page.locator('.emh-nav-lang a').getAttribute('href'), page.url()).href); await page.waitForLoadState('networkidle');
  s = await state(page);
  check('AR-09 English link returns to left to right', s.dir === 'ltr' && /Unread in inbox/.test(await page.innerText('body')), JSON.stringify(s));
  await page.screenshot({ path: SHOTS + 'en_dark_dashboard.png', fullPage: true });
  await themeSwitch('.emh-nav-theme--light a');
  s = await state(page);
  check('DK-03 light theme switch', !s.dark, JSON.stringify(s));
  check('AR-10 no JavaScript errors', jsErrors.length === 0, jsErrors.join(' | '));

  fs.writeFileSync(__dirname + '/apex_i18n_results.json', JSON.stringify(results, null, 1));
  const failed = results.filter((r) => !r.ok).length;
  console.log(`\n${results.length - failed} passed, ${failed} failed`);
  await browser.close();
  process.exit(failed ? 1 : 0);
})();
