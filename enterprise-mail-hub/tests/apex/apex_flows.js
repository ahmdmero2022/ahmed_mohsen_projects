// End-to-end flows through the imported APEX application (ORDS + Chromium).
// Usage: node apex_flows.js [baseUrl] [appAlias]
const { chromium } = require('playwright');
const DEMO_PASSWORD = process.env.EMH_DEMO_PASSWORD;
if (!DEMO_PASSWORD) { console.error("Set EMH_DEMO_PASSWORD, the demo users' APEX password (see README, 'Test credentials')."); process.exit(2); }
const BASE = process.argv[2] || 'http://localhost:8181/ords';
const APP = process.argv[3] || 'emh200';
const SHOTS = __dirname + '/../../docs/screens/apex/';
const stamp = Date.now().toString().slice(-6);
const results = [];
function check(name, ok, detail) { results.push({ name, ok, detail }); console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ' - ' + detail : ''}`); }

async function login(browser, user) {
  const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const page = await ctx.newPage();
  page.on('pageerror', e => console.log('  JS error:', e.message));
  page.on('dialog', d => d.accept());
  await page.goto(`${BASE}/r/emh/${APP}/login`);
  await page.fill('#P9999_USERNAME', user);
  await page.fill('#P9999_PASSWORD', DEMO_PASSWORD);
  await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Sign In")')]);
  const session = new URL(page.url()).searchParams.get('session');
  page.go = async (p, extra = '') => { await page.goto(`${BASE}/f?p=${APP.toUpperCase()}:${p}:${session}${extra}`); await page.waitForLoadState('networkidle'); };
  return { ctx, page };
}
const success = page => page.locator('#t_Alert_Success, .t-Alert--success').first().innerText().catch(() => '');
const errors = page => page.locator('.t-Alert--danger, #t_Alert_Notification').first().innerText().catch(() => '');
async function popupLov(page, item, search) {
  await page.click(`#${item}_lov_btn`);
  const dlg = page.locator('.a-PopupLOV-dialog:visible, .ui-dialog:visible').last();
  await dlg.locator('input.a-PopupLOV-search').fill(search);
  await page.waitForTimeout(700);
  await dlg.locator('.a-IconList-item, .a-GV-row, li[role="option"]').first().click();
  await page.waitForTimeout(300);
}

(async () => {
  const browser = await chromium.launch();

  // 1. Maya reads a message in the mailbox reading pane
  let { ctx, page } = await login(browser, 'MAYA.SAID');
  await page.go(2);
  const rows = await page.locator('.emh-mail-row').count();
  check('Mailbox lists messages', rows > 0, `${rows} rows`);
  await page.locator('.emh-mail-row').first().click();
  await page.waitForSelector('#reading .emh-stamp', { timeout: 10000 }).catch(() => {});
  check('Reading pane shows the message', await page.locator('#reading .emh-stamp__ref').count() > 0);
  await page.screenshot({ path: SHOTS + 'flow_mailbox_reading.png' });

  // 2. Open message page and reply
  await Promise.all([page.waitForLoadState('networkidle'), page.click('#reading a:has-text("Open and reply")')]);
  check('Message page opens', /Message/.test(await page.title()), await page.title());
  await page.screenshot({ path: SHOTS + 'flow_message.png' });
  const replyBtn = page.getByRole('button', { name: 'Reply', exact: true });
  if (await replyBtn.count()) {
    await Promise.all([page.waitForLoadState('networkidle'), replyBtn.click()]);
    check('Reply opens compose with subject', /^RE:/i.test(await page.inputValue('#P4_SUBJECT')), await page.inputValue('#P4_SUBJECT'));
    await page.fill('#P4_BODY', 'Thanks - noted, I will follow up with the supplier this week. (' + stamp + ')');
    await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Send")')]);
    const msg = await success(page);
    check('Reply is sent with a reference number', /Sent as EMH-/.test(msg), msg || await errors(page));
  } else check('Reply button present', false);

  // 3. Maya sends a Confidential message: routed to her manager for approval
  await page.go(2); await Promise.all([page.waitForLoadState('networkidle'), page.click('.emh-compose-btn')]);
  if (!(await page.locator('#P4_TO_lov_btn').count())) console.log('  compose page text:', (await page.locator('body').innerText()).slice(0, 300));
  await popupLov(page, 'P4_TO', 'Rami');
  await page.fill('#P4_SUBJECT', 'Confidential: supplier contract renewal ' + stamp);
  await page.selectOption('#P4_CLASS_CODE', 'CONFIDENTIAL');
  await page.fill('#P4_BODY', 'Draft terms for the renewal are attached for your review.');
  await page.screenshot({ path: SHOTS + 'flow_compose.png' });
  await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Send")')]);
  let msg = await success(page);
  check('Confidential message goes to approval', /Sent for approval/.test(msg), msg || await errors(page));
  const banner = page.locator('.emh-class-banner--CONFIDENTIAL');
  check('Confidential banner shown on the message page', await banner.count() === 1, await banner.innerText().catch(() => 'none'));
  await page.screenshot({ path: SHOTS + 'flow_confidential_banner.png' });

  // 4. Policy hint while typing (DLP preview)
  await page.go(2); await Promise.all([page.waitForLoadState('networkidle'), page.click('.emh-compose-btn')]);
  await page.fill('#P4_SUBJECT', 'Payroll question');
  await page.fill('#P4_BODY', 'The bonus amount for Q3 is ready');
  await page.locator('#P4_BODY').press('End');
  await page.waitForTimeout(2500);
  const hint = await page.locator('#P4_POLICY_HINT_DISPLAY, span#P4_POLICY_HINT').first().innerText().catch(() => '');
  check('Policy hint warns while typing', hint.length > 0, hint.slice(0, 120));

  // 5. Create a task from a message and update it in the modal
  await page.go(2);
  await page.locator('.emh-mail-row').first().click();
  await page.waitForSelector('#reading .emh-stamp', { timeout: 10000 }).catch(() => {});
  await Promise.all([page.waitForLoadState('networkidle'), page.click('#reading a:has-text("Open and reply")')]);
  await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Create task")')]);
  msg = await success(page);
  check('Task created from message', /Task created/.test(msg), msg || await errors(page));
  await page.locator('a[href*="P21_TASK_ID"], a:has(.fa-edit)').first().click();
  const frame = await (await page.waitForSelector('iframe[src*="21"], .ui-dialog iframe', { timeout: 10000 })).contentFrame();
  await frame.waitForSelector('#P21_STATUS');
  await frame.selectOption('#P21_STATUS', 'IN_PROGRESS');
  await page.screenshot({ path: SHOTS + 'flow_task_dialog.png' });
  await frame.click('button:has-text("Update status")');
  await page.waitForTimeout(2000);
  check('Task status updated in modal', await page.locator('.ui-dialog:visible').count() === 0);
  // 5b. Notifications: badge, dialog, open one, mark all as read
  const badge = async () => (await page.locator('.emh-nav-notif .t-Button-badge').innerText().catch(() => '')).trim();
  await page.go(1);
  const before = parseInt(await badge() || '0', 10);
  check('Notification badge shows unread count', before > 0, String(before));
  await page.click('.emh-nav-notif a');
  let nf = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
  await nf.waitForSelector('.emh-notif, .emh-empty');
  const items = await nf.locator('.emh-notif').count();
  check('Notifications dialog lists notifications', items > 0, `${items} items`);
  await page.waitForTimeout(600);
  await page.screenshot({ path: SHOTS + 'flow_notifications.png' });
  await nf.waitForLoadState('load');
  const startUrl = page.url();
  await nf.locator('.emh-notif.is-unread a').first().click();
  await page.waitForURL(u => u.toString() !== startUrl, { timeout: 15000 }).catch(() => {});
  await page.waitForLoadState('networkidle');
  const after = parseInt(await badge() || '0', 10);
  check('Opening a notification goes to its item and marks it read', after === before - 1 && !/page=5|:5:/.test(page.url()),
        `badge ${before} -> ${after}, now on "${await page.title()}"`);
  await page.click('.emh-nav-notif a');
  nf = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
  await nf.waitForSelector('.emh-notif, .emh-empty');
  if (await nf.locator('button:has-text("Mark all as read")').count()) {
    await Promise.all([nf.waitForNavigation(), nf.click('button:has-text("Mark all as read")')]);
    await nf.waitForSelector('.emh-notif, .emh-empty');
  }
  check('Mark all as read clears unread', await nf.locator('.emh-notif.is-unread').count() === 0);
  await page.go(1);
  check('Badge disappears when nothing is unread', (await badge()) === '', await badge());
  await ctx.close();

  // 6. Youssef (Maya's manager) approves the confidential message
  ({ ctx, page } = await login(browser, 'YOUSSEF.NABIL'));
  await page.go(30);
  await page.screenshot({ path: SHOTS + 'flow_approvals.png' });
  const review = page.locator(`tr:has-text("${stamp}") a`).first();
  check('Approval request visible to manager', await review.count() > 0);
  if (await review.count()) {
    await review.click();
    const f = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
    await f.waitForSelector('button:has-text("Approve and deliver")');
    await page.waitForTimeout(800); await page.screenshot({ path: SHOTS + 'flow_approval_review.png' });
    await f.click('button:has-text("Approve and deliver")');
    await page.waitForTimeout(2500);
    const remaining = await page.locator(`tr:has-text("${stamp}")`).count();
    await page.go(30);
    check('Approved message leaves the queue', await page.locator(`.a-IRR-table tr:has-text("${stamp}")`).count() <= 1, `${remaining} rows before reload`);
  }
  await ctx.close();

  // 7. Governance officer: DLP rule form rejects an invalid pattern
  ({ ctx, page } = await login(browser, 'RAMI.AZIZ'));
  await page.go(41);
  await page.click('button:has-text("Create")');
  const df = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
  await df.waitForSelector('#P45_RULE_NAME');
  await df.fill('#P45_RULE_NAME', 'Test rule ' + stamp);
  await df.fill('#P45_MATCH_PATTERN', '([a-z');
  await df.click('button:has-text("Create")');
  await page.waitForTimeout(1500);
  const verr = await df.locator('body').innerText();
  check('Invalid DLP pattern is rejected', /cannot compile/i.test(verr));
  await page.screenshot({ path: SHOTS + 'flow_dlp_validation.png' });
  await ctx.close();

  // 8. Dashboard scope toggle: managers switch Me / Organisation, employees don't get the toggle
  ({ ctx, page } = await login(browser, 'YOUSSEF.NABIL'));
  await page.go(1);
  const projRows = async () => page.locator('.t-Region:has-text("Project communication health") table.t-Report-report tbody tr').count();
  check('Manager sees the scope toggle', await page.locator('input[name="P1_SCOPE"]').count() === 2);
  const meRows = await projRows();
  const jsErrors = [];
  page.on('pageerror', e => jsErrors.push(e.message));
  await page.click('#emh-scope label:has-text("Organisation")');
  await page.waitForTimeout(2500);
  const orgRows = await projRows();
  check('Organisation scope widens the project list', orgRows > meRows, `${meRows} -> ${orgRows} projects`);
  check('Scope note follows the toggle', /across the organisation/.test(await page.locator('#emh-scope-note').innerText()));
  check('Scope switch raises no JS errors', jsErrors.length === 0, jsErrors.join('; '));
  await page.screenshot({ path: SHOTS + 'flow_dashboard_scope_org.png' });
  await page.click('#emh-scope label:has-text("Me")');
  await page.waitForTimeout(2500);
  check('Me scope restores the personal view', await projRows() === meRows);
  await ctx.close();
  ({ ctx, page } = await login(browser, 'MAYA.SAID'));
  await page.go(1);
  check('Employee does not see the scope toggle', await page.locator('input[name="P1_SCOPE"]').count() === 0);
  await ctx.close();

  // 9. Main document + additional attachments, sign on send, the attachment viewer, verification
  const os = require('os'), fs = require('fs'), path = require('path');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'emh-att-'));
  const pdfFile = path.join(tmp, 'Decision-record-' + stamp + '.pdf');
  fs.writeFileSync(pdfFile, '%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n');
  const csvFile = path.join(tmp, 'Decision-costs-' + stamp + '.csv');
  fs.writeFileSync(csvFile, 'item,amount_aed\nLicences,42000\nTraining,8500\n');
  ({ ctx, page } = await login(browser, 'MAYA.SAID'));
  await page.go(2); await Promise.all([page.waitForLoadState('networkidle'), page.click('.emh-compose-btn')]);
  await popupLov(page, 'P4_TO', 'Youssef');
  await page.fill('#P4_SUBJECT', 'Decision: move the test environment to the new cluster ' + stamp);
  await page.selectOption('#P4_CATEGORY_CODE', 'DECISION');
  await page.fill('#P4_BODY', 'Decision record attached; costs in the spreadsheet.');
  await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Send")')]);
  await page.getByText('This category needs a main document').first().waitFor({ timeout: 10000 }).catch(() => {});
  check('Decision without a main document is not sent', /needs a main document/i.test(await page.locator('body').innerText()));
  await page.setInputFiles('input[type="file"][name="P4_MAIN_ATTACHMENT"], #P4_MAIN_ATTACHMENT input[type="file"], input#P4_MAIN_ATTACHMENT', pdfFile);
  await page.setInputFiles('input[type="file"][name="P4_ATTACHMENTS"], #P4_ATTACHMENTS input[type="file"], input#P4_ATTACHMENTS', csvFile);
  await page.locator('#P4_SIGN_ON_SEND').check({ force: true });
  await page.screenshot({ path: SHOTS + 'flow_compose_attachments.png' });
  await Promise.all([page.waitForLoadState('networkidle'), page.click('button:has-text("Send")')]);
  msg = await success(page);
  check('Decision with a main document is sent', /Sent as EMH-/.test(msg), msg || await errors(page));
  check('Message page shows the main document', (await page.locator('.emh-maindoc__name').innerText().catch(() => '')).startsWith('Decision-record-'));
  check('Additional attachment listed under it', await page.locator('.emh-attlist__name', { hasText: 'Decision-costs-' }).count() === 1);
  const sigText = await page.locator('.emh-signature').first().innerText().catch(() => '');
  check('Sign when sent adds the sender signature', /Signed as the sender/.test(sigText) && /Valid/.test(sigText), sigText.replace(/\n/g, ' '));
  check('Files show as signed', await page.locator('#attachments .emh-sig--valid').count() === 2);
  await page.screenshot({ path: SHOTS + 'flow_message_attachments.png', fullPage: true });
  await page.click('.emh-maindoc a.emh-preview');
  const vf = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
  await vf.waitForSelector('.emh-viewer__name');
  check('Viewer opens the main document', /Decision-record-/.test(await vf.locator('.emh-viewer__name').innerText()));
  const pdfSrc = await vf.locator('iframe.emh-viewer__frame').getAttribute('src');
  const inline = await vf.evaluate(async u => { const r = await fetch(u); return [r.headers.get('content-type'), r.headers.get('content-disposition')]; }, pdfSrc);
  check('PDF is served inline for the viewer', /application\/pdf/.test(inline[0]) && /^inline/.test(inline[1]), inline.join(' | '));
  await Promise.all([vf.waitForNavigation(), vf.click('a.emh-viewer__nav[rel="next"]')]);
  await vf.waitForSelector('.emh-viewer__name');
  check('Next shows the CSV as a table', /Decision-costs-/.test(await vf.locator('.emh-viewer__name').innerText()) && await vf.locator('.emh-viewer__table tr').count() === 3);
  await page.screenshot({ path: SHOTS + 'flow_viewer.png' });
  await page.locator('.ui-dialog .ui-dialog-titlebar-close').first().click(); await page.waitForTimeout(600);
  await Promise.all([page.waitForLoadState('networkidle'), page.locator('#signatures button:has-text("Verify")').click()]);
  await page.getByText('All signatures are valid').first().waitFor({ timeout: 10000 }).catch(() => {});
  check('Verification reports all signatures valid', /All signatures are valid/.test(await page.locator('body').innerText()));
  await ctx.close();
  ({ ctx, page } = await login(browser, 'RAMI.AZIZ'));
  await page.go(47);
  check('Mail categories admin shows the main document rule', /Main document required/i.test(await page.locator('body').innerText()));
  await ctx.close();

  // 10. Tasks without a message: from a project, from an operation and from My tasks
  const MON = ['JAN','FEB','MAR','APR','MAY','JUN','JUL','AUG','SEP','OCT','NOV','DEC'];
  const inDays = n => { const d = new Date(Date.now() + n * 864e5); return `${String(d.getDate()).padStart(2, '0')}-${MON[d.getMonth()]}-${d.getFullYear()}`; };
  const pickOption = async (frame, item, text) => {
    const v = await frame.locator(`#${item} option`).evaluateAll((os, t) => (os.find(o => o.textContent.includes(t)) || {}).value, text);
    await frame.selectOption(`#${item}`, v || '');
    return !!v;
  };
  const openTaskDialog = async (page, button) => {
    await page.locator(`button:visible:has-text("${button}")`).first().click();
    const frame = await (await page.waitForSelector('.ui-dialog iframe', { timeout: 10000 })).contentFrame();
    await frame.waitForSelector('#P22_TITLE');
    return frame;
  };
  // The display selector restores its remembered tab shortly after the page loads, which can undo an early
  // click: choose Tasks until it stays chosen.
  const showTasksTab = async page => {
    await page.waitForSelector('.apex-rds li.apex-rds-selected');
    for (let i = 0; i < 5; i++) {
      await page.locator('.apex-rds a.a-RDS-link:has-text("Tasks")').first().click();
      await page.waitForTimeout(1200);
      if (await page.locator('.apex-rds li.apex-rds-selected:has-text("Tasks")').count()) return;
    }
  };
  const openProject = async (page, code) => {
    await page.go(10);
    await Promise.all([page.waitForLoadState('networkidle'), page.locator('.a-CardView', { hasText: code }).locator('.a-CardView-fullLink').first().click()]);
    await showTasksTab(page);
  };
  const taskTitle = 'Book the cut-over weekend ' + stamp;
  ({ ctx, page } = await login(browser, 'MAYA.SAID'));
  await openProject(page, 'DCR-26');
  let tf = await openTaskDialog(page, 'Add task');
  check('Add task opens with the project chosen', /DCR-26/.test(await tf.locator('#P22_PROJECT_ID option:checked').innerText()));
  const people = await tf.locator('#P22_ASSIGNEE_ID option').allInnerTexts();
  check('Only people who work on the project can be chosen', people.some(t => /Youssef/.test(t)) && !people.some(t => /Tarek/.test(t)), people.filter(t => !/Select/.test(t)).length + ' people');
  await tf.fill('#P22_TITLE', taskTitle);
  await tf.fill('#P22_DESCRIPTION', 'List each step of the cut-over weekend with its owner.');
  await pickOption(tf, 'P22_ASSIGNEE_ID', 'Youssef');
  await tf.selectOption('#P22_PRIORITY', 'HIGH');
  await tf.fill('#P22_DUE_DATE_input', inDays(7)).catch(async () => tf.fill('#P22_DUE_DATE', inDays(7)));
  await tf.click('#P22_TITLE');   // closes the date picker
  await page.screenshot({ path: SHOTS + 'flow_add_task.png' });
  await tf.locator('button:has-text("Add task")').click();
  await page.waitForSelector('.ui-dialog iframe', { state: 'detached', timeout: 10000 }).catch(() => {});
  await page.waitForTimeout(1500);
  check('Task appears in the project without a message', await page.locator('td', { hasText: taskTitle }).count() > 0);
  await showTasksTab(page);
  tf = await openTaskDialog(page, 'Add task');
  await tf.locator('button:has-text("Cancel")').click();
  await page.waitForSelector('.ui-dialog iframe', { state: 'detached', timeout: 5000 }).then(() => true, () => false)
    .then(closed => check('Cancel closes the dialog', closed));
  await page.go(20);
  tf = await openTaskDialog(page, 'New task');
  await tf.fill('#P22_TITLE', 'Floating task ' + stamp);
  await tf.locator('button:has-text("Add task")').click();
  await tf.waitForSelector('.t-Alert--danger, .a-Notification, .t-Form-error', { timeout: 10000 }).catch(() => {});
  check('A task needs a project or an operation', /Choose the project or the operation/.test(await tf.locator('body').innerText()));
  await page.keyboard.press('Escape');
  await ctx.close();
  ({ ctx, page } = await login(browser, 'YOUSSEF.NABIL'));
  await page.go(20);
  check('The assignee sees the new task in My tasks', await page.locator('td', { hasText: taskTitle }).count() > 0);
  await ctx.close();
  ({ ctx, page } = await login(browser, 'RAMI.AZIZ'));
  await openProject(page, 'HSE-27');
  check('A stakeholder gets no Add task button', await page.locator('button:has-text("Add task")').count() === 0);
  await ctx.close();
  ({ ctx, page } = await login(browser, 'YOUSSEF.NABIL'));
  await page.go(15);
  await Promise.all([page.waitForLoadState('networkidle'), page.locator('.a-CardView', { hasText: 'OP-DATAMIG' }).locator('.a-CardView-fullLink').first().click()]);
  tf = await openTaskDialog(page, 'Add task');
  check('Add task opens with the operation chosen', /OP-DATAMIG/.test(await tf.locator('#P22_OPERATION_ID option:checked').innerText()));
  await tf.fill('#P22_TITLE', 'Reconcile migrated vendors ' + stamp);
  await pickOption(tf, 'P22_ASSIGNEE_ID', 'Maya');
  await tf.locator('button:has-text("Add task")').click();
  await page.waitForSelector('.ui-dialog iframe', { state: 'detached', timeout: 10000 }).catch(() => {});
  await page.waitForTimeout(1500);
  check('Task appears in the operation', await page.locator('td', { hasText: 'Reconcile migrated vendors ' + stamp }).count() > 0);
  await page.screenshot({ path: SHOTS + 'flow_operation_tasks.png' });
  await ctx.close();

  // 11. Automations (scheduled work), administrator only
  ({ ctx, page } = await login(browser, 'EMH_ADMIN'));
  await page.go(70);
  // the side menu draws child entries when their parent is expanded
  // sub-entries are drawn only when their parent is expanded; expand the whole menu tree
  await page.evaluate(() => apex.jQuery('#t_TreeNav').treeView('expandAll')).catch(() => {});
  await page.waitForTimeout(400);
  check('Administration menu links to Automations', await page.locator('#t_TreeNav a:has-text("Automations")').count() > 0);
  await page.go(79);
  const autoText = await page.locator('body').innerText();
  check('Automations page lists the three automations',
    ['Response deadline escalation', 'Retention purge', 'Dashboard volume refresh'].every(n => autoText.includes(n)));
  check('Automations are active after the import', (autoText.match(/\bActive\b/g) || []).length >= 3);
  await pickOption(page, 'P79_AUTOMATION', 'Dashboard volume refresh');
  await Promise.all([page.waitForNavigation(), page.locator('button:has-text("Run now")').click()]);
  check('Run now runs the automation', /The automation ran/.test(await page.locator('body').innerText()));
  const runs = await page.locator('.t-Region', { hasText: 'Recent runs' }).innerText();
  check('Recent runs shows a successful run', /Dashboard volume refresh[\s\S]*Successful/.test(runs));
  await pickOption(page, 'P79_AUTOMATION', 'Retention purge');
  await Promise.all([page.waitForNavigation(), page.locator('button:has-text("Pause")').click()]);
  const paused = await page.locator('.t-Region', { hasText: 'Schedule' }).first().innerText();
  check('Pause stops an automation', /The automation is paused/.test(await page.locator('body').innerText()) && /Retention purge[^\n]*Disabled/.test(paused));
  await page.screenshot({ path: SHOTS + 'flow_automations.png' });
  await pickOption(page, 'P79_AUTOMATION', 'Retention purge');
  await Promise.all([page.waitForNavigation(), page.locator('button:has-text("Resume")').click()]);
  check('Resume makes it active again', /The automation is active again/.test(await page.locator('body').innerText())
    && !/Retention purge[^\n]*Disabled/.test(await page.locator('body').innerText()));
  await ctx.close();

  await browser.close();
  const failed = results.filter(r => !r.ok).length;
  console.log(`\n${results.length - failed} passed, ${failed} failed`);
  require('fs').writeFileSync(__dirname + '/apex_flows_results.json', JSON.stringify(results, null, 1));
  process.exit(failed ? 1 : 0);
})();
