// Smoke test of the imported APEX application through ORDS.
// Usage: node apex_smoke.js [baseUrl] [appAlias]   (default http://localhost:8181/ords, emh200)
const { chromium } = require('playwright');
const DEMO_PASSWORD = process.env.EMH_DEMO_PASSWORD;
if (!DEMO_PASSWORD) { console.error("Set EMH_DEMO_PASSWORD, the demo users' APEX password (see README, 'Test credentials')."); process.exit(2); }
const BASE = process.argv[2] || 'http://localhost:8181/ords';
const APP = process.argv[3] || 'emh200';
const SHOTS = __dirname + '/../../docs/screens/apex/';
const PAGES = [1, 2, 4, 10, 15, 20, 30, 40, 41, 42, 43, 50, 60, 61, 62, 70, 72, 74, 76, 78, 79];
const USERS = { 'RAMI.AZIZ': PAGES.filter(p => p < 70), 'MAYA.SAID': [1, 2, 4, 10, 15, 20, 30, 60, 61, 62],
                'EMH_ADMIN': [70, 72, 74, 76, 78, 79] };
// pages a user must NOT be able to open (authorization schemes)
const DENIED = { 'MAYA.SAID': [40, 41, 42, 43, 50, 70, 74], 'RAMI.AZIZ': [70, 72, 74, 78, 79] };
const results = [];

async function problems(page) {
  return page.evaluate(() => {
    // ignore data cells: the audit trail legitimately contains logged error text
    const clone = document.body.cloneNode(true);
    clone.querySelectorAll('.a-IRR-table td, .t-Report-report td').forEach(td => td.remove());
    document.body.appendChild(clone); clone.style.display = 'block';
    const t = clone.innerText; clone.remove();
    const out = [];
    for (const re of [/ORA-\d{5}[^\n]*/g, /PLS-\d{5}[^\n]*/g, /Something went wrong[^\n]*/g, /Error processing[^\n]*/g, /report error:[^\n]*/gi, /error occurred[^\n]*/gi])
      (t.match(re) || []).forEach(m => out.push(m));
    document.querySelectorAll('.t-Alert--danger, .a-Notification--error, #t_Alert_Notification .htmldbUlErr').forEach(e => out.push('alert: ' + e.innerText.slice(0, 200)));
    return out;
  });
}

(async () => {
  const browser = await chromium.launch();
  for (const [user, pages] of Object.entries(USERS)) {
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
    const page = await ctx.newPage();
    const jsErrors = [];
    page.on('pageerror', e => jsErrors.push(e.message));
    await page.goto(`${BASE}/r/emh/${APP}/login`);
    await page.fill('#P9999_USERNAME', user);
    await page.fill('#P9999_PASSWORD', DEMO_PASSWORD);
    await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Sign In")')]);
    const session = new URL(page.url()).searchParams.get('session');
    if (!session) { console.log('FAIL login ' + user + ' -> ' + page.url()); results.push({ user, page: 9999, ok: false, probs: ['login failed'] }); await ctx.close(); continue; }
    for (const p of pages) {
      jsErrors.length = 0;
      await page.goto(`${BASE}/f?p=${APP.toUpperCase()}:${p}:${session}`);
      await page.waitForLoadState('networkidle');
      await page.waitForTimeout(400);
      const probs = await problems(page);
      if (await page.$('#P9999_USERNAME')) probs.push('landed on login page');
      const title = await page.title();
      const r = { user, page: p, title, ok: probs.length === 0 && jsErrors.length === 0, probs, jsErrors: [...jsErrors] };
      results.push(r);
      console.log(`${r.ok ? 'PASS' : 'FAIL'} ${user} p${p} "${title}" ${probs.concat(jsErrors).join(' | ').slice(0, 400)}`);
      if (user === 'RAMI.AZIZ' || !r.ok) await page.screenshot({ path: `${SHOTS}${user.split('.')[0].toLowerCase()}_p${p}.png`, fullPage: false });
    }
    for (const p of DENIED[user] || []) {
      await page.goto(`${BASE}/f?p=${APP.toUpperCase()}:${p}:${session}`);
      await page.waitForLoadState('networkidle');
      const txt = await page.evaluate(() => document.body.innerText);
      const ok = /don't have access|not authorized|access denied/i.test(txt) && !/Something went wrong/.test(txt);
      results.push({ user, page: p, title: 'access denied check', ok, probs: ok ? [] : ['page was not blocked: ' + txt.slice(0, 120)] });
      console.log(`${ok ? 'PASS' : 'FAIL'} ${user} p${p} blocked`);
    }
    await ctx.close();
  }
  await browser.close();
  const failed = results.filter(r => !r.ok).length;
  console.log(`\n${results.length - failed} passed, ${failed} failed`);
  require('fs').writeFileSync(__dirname + '/apex_smoke_results.json', JSON.stringify(results, null, 1));
  process.exit(failed ? 1 : 0);
})();
