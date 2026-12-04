// End-to-end UI test of the prototype (Playwright + pre-installed Chromium).
// Usage: node tests/e2e_prototype.js [baseUrl] [screenshotDir]
const { chromium } = require('playwright');
const BASE = process.argv[2] || 'http://localhost:8765/index.html';
const OUT = process.argv[3] || 'docs/screens';
let pass = 0, fail = 0;
const ok = (name, cond, info = '') => { cond ? pass++ : fail++; console.log(`${cond ? 'PASS' : 'FAIL'}  ${name}${cond ? '' : '  -> ' + info}`); };

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 });
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  const nav = async (h) => { await page.evaluate(x => { location.hash = x; }, h); await page.waitForTimeout(150); };
  const shot = (n) => page.screenshot({ path: `${OUT}/${n}.png` });
  const toast = async () => { const t = await page.$$eval('.emh-toast', els => els.map(e => e.textContent)); return t[t.length - 1] || ''; };
  const login = async (user) => {
    if (await page.$('#logout')) { await page.click('#logout'); await page.waitForTimeout(100); }
    const val = await page.$eval('#u', (sel, u) => [...sel.options].find(o => o.text.startsWith(u + ' ')).value, user);
    await page.selectOption('#u', val);
    await page.click('#signin'); await page.waitForTimeout(150);
  };
  const pick = async (sel, re) => {
    const val = await page.$eval(sel, (s, src) => [...s.options].find(o => new RegExp(src).test(o.text)).value, re);
    await page.selectOption(sel, val); await page.waitForTimeout(60);
  };

  await page.goto(BASE);
  ok('UI-01 login page renders', await page.isVisible('#loginform'));
  await shot('01_login');

  // --- Employee: Maya Said
  await login('MAYA.SAID');
  ok('UI-02 dashboard after sign-in', (await page.textContent('h1')).includes('Maya'));
  const unread = await page.textContent('.emh-strip__item--lead .emh-strip__value');
  ok('UI-03 unread KPI shows a number', /^\d+$/.test(unread.trim()), unread);
  await shot('02_dashboard');

  await nav('#mail/INBOX');
  const rows = await page.$$('.emh-mail-row');
  ok('UI-04 inbox lists messages', rows.length > 10, rows.length);
  await rows[0].click(); await page.waitForTimeout(150);
  ok('UI-05 reading pane shows registry stamp', await page.isVisible('.emh-stamp__ref'));
  ok('UI-06 opened message marked read', !(await page.getAttribute('.emh-mail-row.is-selected', 'class')).includes('is-unread'));
  await shot('03_mailbox_reading');

  const before = (await page.$$('.emh-mail-row')).length;
  await page.click('.mbx__facets input[name="proj"]:not([value=""])'); await page.waitForTimeout(150);
  const after = (await page.$$('.emh-mail-row')).length;
  ok('UI-07 project facet narrows the list', after > 0 && after < before, `${before} -> ${after}`);

  // compose + DLP block
  await page.click('.ut-nav .compose'); await page.waitForTimeout(150);
  ok('UI-08 compose dialog opens', await page.isVisible('#composeform'));
  await pick('#to select', 'Youssef Nabil');
  await page.fill('#subj', 'Staging credentials');
  await page.fill('#body', 'Use password: Winter2026 for now');
  await page.waitForTimeout(100);
  ok('UI-09 live policy warning shown while typing', (await page.textContent('#policy')).includes('Password disclosure'));
  await shot('04_compose_policy_warning');
  await page.click('#sendbtn'); await page.waitForTimeout(150);
  ok('UI-10 DLP blocks the send', (await toast()).startsWith('Not sent'), await toast());

  // compose confidential -> pending approval
  await page.click('.ut-nav .compose'); await page.waitForTimeout(150);
  await pick('#to select', 'Karim Adel');
  await page.fill('#subj', 'DCR-26 hosting contract renewal terms');
  await page.selectOption('#cls', 'CONFIDENTIAL');
  await pick('#proj', 'DCR-26');
  await page.fill('#body', 'Draft renewal terms for the colocation contract, for your review before Thursday.');
  await page.waitForTimeout(80);
  await shot('05_compose_confidential');
  await page.click('#sendbtn'); await page.waitForTimeout(200);
  ok('UI-11 confidential mail goes to approval', (await toast()).includes('Sent for approval to Youssef Nabil'), await toast());
  ok('UI-12 sender sees "waiting for approval" banner', (await page.textContent('.emh-reading')).includes('Waiting for approval'));
  await shot('06_sent_pending_approval');

  // normal internal send with response required
  await page.click('.ut-nav .compose'); await page.waitForTimeout(150);
  await pick('#to select', 'Lina Mansour');
  await page.fill('#subj', 'ESS-26 go-live checklist');
  await page.selectOption('#resp', 'Y');
  await page.selectOption('#cat', 'REQUEST');
  await pick('#proj', 'ESS-26');
  await page.fill('#body', 'Please confirm the go-live checklist owners by Friday.');
  await page.click('#sendbtn'); await page.waitForTimeout(200);
  ok('UI-13 internal mail sent with reference number', /Sent as EMH-\d{4}-\d{6}/.test(await toast()), await toast());

  // create task from message
  await nav('#mail/INBOX');
  await (await page.$$('.emh-mail-row'))[0].click(); await page.waitForTimeout(150);
  await page.click('[data-act="task"]'); await page.waitForTimeout(100);
  await shot('07_create_task');
  await page.click('#tsave'); await page.waitForTimeout(150);
  ok('UI-14 task created from message', (await toast()).startsWith('Task created'), await toast());

  await nav('#tasks');
  ok('UI-15 task board shows 4 columns', (await page.$$('.emh-board__col')).length === 4);
  await shot('08_tasks_board');

  await nav('#projects');
  ok('UI-16 projects shown as tiles', (await page.$$('.emh-tile')).length === 5);
  await shot('09_projects');
  await page.click('.emh-tile >> nth=1'); await page.waitForTimeout(150);
  ok('UI-17 project workspace opens', await page.isVisible('.tabs'));
  await shot('10_project_workspace');
  await nav('#operations'); await shot('11_operations');
  ok('UI-18 governance menu hidden from employee', (await page.$('.ut-nav a[href="#governance"]')) === null);
  await nav('#governance');
  ok('UI-19 direct URL to governance is refused', (await page.textContent('#main')).includes("don't have access"));

  // --- Approver: Youssef approves Maya's confidential mail
  await login('YOUSSEF.NABIL');
  await nav('#approvals');
  ok('UI-20 approver sees the request', (await page.textContent('#main')).includes('DCR-26 hosting contract renewal terms'));
  await shot('12_approvals');
  const btns = await page.$$('[data-approve]');
  for (const b of btns) {
    const rowText = await b.evaluate(el => el.closest('tr').textContent);
    if (rowText.includes('hosting contract')) { await b.click(); break; }
  }
  await page.waitForTimeout(150);
  ok('UI-21 approval delivers the mail', /Approved\. EMH-/.test(await toast()), await toast());

  // --- Karim (recipient) now has it in inbox
  await login('KARIM.ADEL');
  await nav('#mail/INBOX');
  const subj = await page.textContent('.emh-mail-row .emh-mail-row__subject');
  ok('UI-22 recipient receives approved confidential mail', subj.includes('hosting contract'), subj);
  await page.click('.emh-mail-row'); await page.waitForTimeout(150);
  ok('UI-23 confidential stamp styled by class', (await page.getAttribute('.emh-stamp', 'data-class')) === 'CONFIDENTIAL');
  await shot('13_confidential_received');
  await page.click('#bell'); await page.waitForTimeout(100);
  ok('UI-24 notification bell lists new mail', (await page.textContent('.notif-pop')).includes('hosting contract'));
  await shot('14_notifications');
  await page.click('#bell'); await page.waitForTimeout(100);

  // --- Lina: respond to request (reply closes pending response)
  await login('LINA.MANSOUR');
  await nav('#mail/AWAITING');
  const awaiting = await page.$$('.emh-mail-row');
  ok('UI-25 awaiting-response folder has the request', awaiting.length >= 1);
  await awaiting[0].click(); await page.waitForTimeout(150);
  await page.click('[data-act="reply"]'); await page.waitForTimeout(150);
  await page.fill('#body', 'Owners confirmed - see the updated checklist.');
  await page.click('#sendbtn'); await page.waitForTimeout(200);
  await nav('#mail/AWAITING');
  ok('UI-26 reply removes it from awaiting', (await page.$$('.emh-mail-row')).length === awaiting.length - 1);

  // --- Governance officer
  await login('RAMI.AZIZ');
  await nav('#governance');
  ok('UI-27 governance finds the blocked password mail', (await page.textContent('#main')).includes('Password disclosure'));
  await shot('15_governance_findings');
  await page.click('[data-tab="rules"]'); await page.waitForTimeout(100); await shot('16_governance_dlp_rules');
  await page.click('[data-tab="cls"]'); await page.waitForTimeout(100); await shot('17_governance_classifications');
  await nav('#audit');
  ok('UI-28 audit trail records approvals', (await page.textContent('#main')).includes('Approval approved'));
  await shot('18_audit_trail');
  await nav('#reports'); await shot('19_reports');

  // --- Admin
  await login('EMH_ADMIN');
  await nav('#admin');
  ok('UI-29 admin sees employee directory', (await page.$$('#main tbody tr')).length === 14);
  await shot('20_admin_employees');

  // --- Screens page (APEX screenshots), from the sign-in page and from the navigation
  await page.click('#logout'); await page.waitForTimeout(100);
  await page.click('a[href="#screens"]'); await page.waitForTimeout(200);
  ok('UI-32 screens page opens without signing in', (await page.$$('.scr-thumb')).length === 11 && await page.isVisible('#scr-back'));
  await shot('22_screens');
  await page.click('.scr-thumb[data-i="0"]'); await page.waitForTimeout(150);
  const seen = [];
  for (let i = 0; i < 11; i++) {
    await page.waitForFunction(() => { const im = document.querySelector('.scr-box img'); return im && im.complete; });
    seen.push(await page.$eval('.scr-box', b => +b.dataset.i + ':' + (b.querySelector('img').naturalWidth > 0)));
    await page.click('#scr-next'); await page.waitForTimeout(60);
  }
  ok('UI-33 every screenshot loads in the viewer', seen.every(x => x.endsWith(':true')) && new Set(seen).size === 11, seen.join(' '));
  ok('UI-34 Next wraps to the first screen', await page.$eval('.scr-box', b => b.dataset.i) === '0');
  await page.keyboard.press('ArrowRight'); await page.waitForTimeout(60);
  const afterRight = await page.$eval('.scr-box', b => b.dataset.i);
  await page.keyboard.press('ArrowLeft'); await page.waitForTimeout(60);
  ok('UI-35 arrow keys move between screens', afterRight === '1' && await page.$eval('.scr-box', b => b.dataset.i) === '0');
  await shot('23_screens_viewer');
  await page.keyboard.press('Escape'); await page.waitForTimeout(60);
  ok('UI-36 Escape closes the viewer', !(await page.$('.scr-box')));
  await page.click('#scr-back'); await page.waitForTimeout(150);
  ok('UI-37 Back to sign in returns to the sign-in page', await page.isVisible('#loginform'));
  await login('MAYA.SAID');
  await page.click('.ut-nav a[href="#screens"]'); await page.waitForTimeout(150);
  ok('UI-38 signed-in users reach screens from the navigation', (await page.$$('#main .scr-thumb')).length === 11 && await page.$eval('.ut-nav a[href="#screens"]', a => a.classList.contains('is-active')));

  // --- Design document (online copy)
  ok('UI-40 navigation links to the design document', !!(await page.$('.ut-nav a[href="docs/design.html"]')));
  await page.click('.ut-nav a[href="docs/design.html"]');
  await page.waitForLoadState('load');
  const docInfo = await page.evaluate(() => ({
    title: document.querySelector('h1.title')?.textContent || '',
    text: document.body.innerText,
    imgs: [...document.images].length,
    broken: [...document.images].filter((i) => !i.complete || i.naturalWidth === 0).map((i) => i.getAttribute('src')),
  }));
  ok('UI-41 design document opens with all images', /Design Document/.test(docInfo.title) && docInfo.imgs >= 40 && docInfo.broken.length === 0, docInfo.broken.join(', '));
  ok('UI-42 online copy has no internal package names', !/pkg_security|\bAUTH\.|12345678|Authenticate_User_/i.test(docInfo.text));
  await page.screenshot({ path: `${OUT}/25_design_document.png` });
  await page.click('.webbar a');
  await page.waitForSelector('.login, .ut-nav', { timeout: 5000 });
  ok('UI-43 design document links back to the prototype', !!(await page.$('.login, .ut-nav')));

  // --- Arabic interface (right to left) and dark theme
  await login('MAYA.SAID');
  await page.click('#langbtn'); await page.waitForTimeout(150);
  const rtl = await page.evaluate(() => ({ dir: document.documentElement.dir, lang: document.documentElement.lang,
    nav: document.querySelector('.ut-nav a[href="#mail/INBOX"]').textContent.trim(), navLeft: document.querySelector('.ut-nav').getBoundingClientRect().left }));
  ok('UI-44 Arabic switch turns the interface right to left', rtl.dir === 'rtl' && rtl.lang === 'ar' && /البريد/.test(rtl.nav) && rtl.navLeft > 1000, JSON.stringify(rtl));
  await shot('26_ar_dashboard');
  await nav('#mail/INBOX'); await page.click('.emh-mail-row'); await page.waitForTimeout(150);
  await shot('27_ar_mailbox');
  ok('UI-45 Arabic labels on the mailbox and reading pane', /الوارد/.test(await page.textContent('#main')) && /رد على الكل/.test(await page.textContent('.emh-reading__actions')));
  await nav('#compose'); await page.click('#sendbtn'); await page.waitForTimeout(100);
  ok('UI-46 messages and validation appear in Arabic', /أدخل الموضوع|أضف مستلماً/.test(await toast()), await toast());
  await page.keyboard.press('Escape');
  await page.click('#themebtn'); await page.waitForTimeout(150);
  const dark = await page.evaluate(() => ({ cls: document.documentElement.classList.contains('emh-dark'),
    surface: getComputedStyle(document.documentElement).getPropertyValue('--emh-surface').trim() }));
  ok('UI-47 dark theme switch', dark.cls && dark.surface === '#151d33', JSON.stringify(dark));
  await nav('#dashboard'); await shot('28_ar_dark_dashboard');
  await page.reload(); await page.waitForTimeout(150);
  ok('UI-48 language and theme are remembered', await page.evaluate(() => document.documentElement.dir === 'rtl' && document.documentElement.classList.contains('emh-dark')));
  await shot('29_ar_dark_login');
  await page.click('#langbtn'); await page.waitForTimeout(100); await page.click('#themebtn'); await page.waitForTimeout(100);
  ok('UI-49 back to English and the light theme', await page.evaluate(() => document.documentElement.dir === 'ltr' && !document.documentElement.classList.contains('emh-dark')) &&
     /Sign in/.test(await page.textContent('#loginform')));

  // --- Attachments (main document + additional files), signatures and the viewer
  await login('MAYA.SAID'); await nav('#mail/INBOX');
  const signedMid = await page.evaluate(() => { const D = EMH_PROTO.data, me = EMH_PROTO.state.me.emp_id;
    return D.signatures.map(g => g.message_id).find(id => D.recipients.some(r => r.message_id === id && r.emp_id === me && r.folder === 'INBOX')); });
  ok('UI-50 mailbox row shows the main document and Signed chips',
     await page.$eval(`.emh-mail-row[data-mid="${signedMid}"]`, e => !!e.querySelector('.emh-chip--doc') && !!e.querySelector('.emh-chip--signed')));
  await page.click(`.emh-mail-row[data-mid="${signedMid}"]`); await page.waitForTimeout(150);
  ok('UI-51 message shows the main document card, the additional files and a valid seal',
     await page.isVisible('#attachments .emh-maindoc') && (await page.$$('#attachments .emh-attlist__item')).length >= 1 &&
     (await page.textContent('#signatures .emh-signature__status')).trim() === 'Valid' && (await page.$$('#attachments .emh-sig--valid')).length >= 2);
  await page.$eval('#attachments', e => e.scrollIntoView()); await shot('30_message_attachments');
  await page.click('#attachments .emh-maindoc [data-view]'); await page.waitForTimeout(200);
  const pdfText = await page.$eval('.emh-viewer__pdf svg', s => s.textContent).catch(() => '');
  ok('UI-52 viewer opens the main document (PDF page drawn, 1 of n)', /Enterprise Mail Hub - demo document/.test(pdfText) && /^1 of \d+$/.test((await page.textContent('.emh-viewer__pos')).trim()), pdfText);
  await page.keyboard.press('ArrowRight'); await page.waitForTimeout(150);
  ok('UI-53 right arrow moves to the next file; CSV shown as a table', (await page.$$('.emh-viewer__table tr')).length > 1 && /^2 of/.test((await page.textContent('.emh-viewer__pos')).trim()));
  await shot('31_viewer');
  await page.keyboard.press('ArrowLeft'); await page.waitForTimeout(150);
  ok('UI-54 left arrow goes back', /^1 of/.test((await page.textContent('.emh-viewer__pos')).trim()));
  await page.keyboard.press('Escape');

  // compose: a Decision record needs a main document; sign when sent
  await page.click('.ut-nav .compose'); await page.waitForTimeout(150);
  await pick('#to select', 'Youssef Nabil');
  await page.fill('#subj', 'Decision: vendor shortlist for the DCR-26 storage refresh');
  await page.selectOption('#cat', 'DECISION');
  await page.fill('#body', 'The shortlist is attached as the main document.');
  await page.click('#sendbtn'); await page.waitForTimeout(100);
  ok('UI-55 Decision without a main document is not sent', /needs a main document/.test(await toast()) && await page.isVisible('#composeform'), await toast());
  const pdf = await page.evaluate(() => EMH_PROTO.data.attachments.find(a => a.file_name.endsWith('.pdf')).content_b64);
  await page.setInputFiles('#maindoc', { name: 'Vendor-shortlist.pdf', mimeType: 'application/pdf', buffer: Buffer.from(pdf, 'base64') });
  await page.setInputFiles('#addfiles', [{ name: 'Scoring.csv', mimeType: 'text/csv', buffer: Buffer.from('vendor,score\nNorthwind,82\nContoso,77\n') }]);
  await page.waitForTimeout(300);
  ok('UI-56 chosen files listed with their role', (await page.$$('#attbox .emh-attlist__item')).length === 2 && /Main document/.test(await page.textContent('#attbox .is-main')));
  await page.setInputFiles('#addfiles', [{ name: 'tool.exe', mimeType: 'application/octet-stream', buffer: Buffer.from('MZ') }]); await page.waitForTimeout(200);
  ok('UI-57 a file type outside the allow-list is refused', /\.exe is not allowed/.test(await toast()) && (await page.$$('#attbox .emh-attlist__item')).length === 2, await toast());
  await page.check('#signsend');
  await shot('32_compose_attachments');
  await page.click('#sendbtn'); await page.waitForTimeout(400);
  ok('UI-58 sent with the main document and sealed by the sender', /^Sent as EMH-/.test(await toast()) &&
     /Signed as the sender/.test(await page.textContent('#signatures')) && (await page.$$('#attachments .emh-sig--valid')).length === 2, await toast());
  const newMid = await page.evaluate(() => EMH_PROTO.state.selected);

  // recipient signs a receipt
  await login('YOUSSEF.NABIL'); await nav('#mail/INBOX');
  await page.click(`.emh-mail-row[data-mid="${newMid}"]`); await page.waitForTimeout(150);
  await page.click('[data-sign]'); await page.waitForTimeout(100); await page.click('#cfok'); await page.waitForTimeout(300);
  ok('UI-59 recipient signs a receipt; the Sign button goes away', (await page.$$('#signatures .emh-signature')).length === 2 && !(await page.$('[data-sign]')) &&
     /Signed as a recipient/.test(await page.textContent('#signatures')));
  await page.click('[data-verify]'); await page.waitForTimeout(150);
  ok('UI-60 Verify: all signatures valid', /All signatures are valid/.test(await toast()), await toast());
  await page.evaluate((mid) => { const a = EMH_PROTO.data.attachments.find(x => x.message_id === mid && x.attachment_role === 'ADDITIONAL'); a.sha256_hash = '0'.repeat(64); EMH_PROTO.render(); }, newMid);
  await page.click('[data-verify]'); await page.waitForTimeout(150);
  ok('UI-61 a changed file breaks the signatures and is named', /changed after signing/.test(await toast()) &&
     /file changed: Scoring\.csv/.test(await page.textContent('#signatures')) && !!(await page.$('#attachments .emh-sig--changed')));
  await shot('33_signature_changed');

  // governance: which categories need a main document
  await login('RAMI.AZIZ'); await nav('#governance'); await page.click('[data-tab="cat"]'); await page.waitForTimeout(100);
  ok('UI-62 governance lists mail categories and the main-document rule', await page.isChecked('[data-mdr="DECISION"]') && !(await page.isChecked('[data-mdr="INFO"]')));
  await page.check('[data-mdr="RISK"]'); await page.waitForTimeout(100);
  ok('UI-63 governance officer makes a main document required', /a main document is now required/.test(await toast()) && await page.isChecked('[data-mdr="RISK"]'));

  // Arabic viewer: labels translated, file names and contents left as they are
  await login('MAYA.SAID'); await page.click('#langbtn'); await page.waitForTimeout(150);
  await nav('#mail/INBOX'); await page.click(`.emh-mail-row[data-mid="${signedMid}"]`); await page.waitForTimeout(150);
  await page.click('#attachments .emh-maindoc [data-view]'); await page.waitForTimeout(150);
  await page.keyboard.press('ArrowLeft'); await page.waitForTimeout(150);   // right to left: left arrow = next
  ok('UI-64 Arabic viewer: labels translated, file name kept, arrows follow the reading direction',
     /المستند الرئيسي|مرفق إضافي/.test(await page.textContent('.emh-viewer__meta')) && /\.csv$/.test((await page.textContent('.emh-viewer__name')).trim()) &&
     /^2 من/.test((await page.textContent('.emh-viewer__pos')).trim()) && /step|Freeze/i.test(await page.textContent('.emh-viewer__table')));
  await shot('34_ar_viewer');
  await page.keyboard.press('Escape'); await page.click('#langbtn'); await page.waitForTimeout(150);

  // Tasks without a message, in a project or an operation
  const pid = (code) => page.evaluate((c) => EMH_PROTO.data.projects.find(p => p.project_code === c).project_id, code);
  const oid = (code) => page.evaluate((c) => EMH_PROTO.data.operations.find(o => o.operation_code === c).operation_id, code);
  await login('MAYA.SAID'); await nav('#project/' + await pid('DCR-26')); await page.click('[data-tab="tasks"]'); await page.waitForTimeout(100);
  ok('UI-65 project lead sees Add task on the project', !!(await page.$('#wstask')));
  await page.click('#wstask'); await page.waitForTimeout(100);
  const people = await page.$$eval('#na option', os => os.map(o => o.text));
  ok('UI-66 dialog opens on the project and offers only people who work on it',
     /DCR-26/.test(await page.$eval('#np', s => s.options[s.selectedIndex].text)) && people.some(t => /Youssef/.test(t)) && !people.some(t => /Tarek/.test(t)), people.join(' | '));
  await page.fill('#nt', 'Book the cut-over weekend with the data centre');
  await page.fill('#nd', 'Confirm the dates with facilities and the vendor.');
  await pick('#na', 'Youssef'); await page.selectOption('#npr', 'HIGH');
  await page.fill('#ndue', new Date(Date.now() + 7 * 864e5).toISOString().slice(0, 10));
  await shot('35_add_task');
  await page.click('#nsave'); await page.waitForTimeout(150);
  ok('UI-67 task added to the project without a message', /Task added for Youssef Nabil/.test(await toast()) &&
     /Book the cut-over weekend/.test(await page.textContent('.emh-table')) &&
     await page.evaluate(() => { const t = EMH_PROTO.data.tasks[0]; return t.source_message_id === null && t.project_code === 'DCR-26' && t.priority === 'HIGH'; }));
  await nav('#tasks'); await page.click('#newtask'); await page.waitForTimeout(100);
  await page.fill('#nt', 'Floating task'); await page.click('#nsave'); await page.waitForTimeout(100);
  ok('UI-68 a task needs a project or an operation', /Choose the project or the operation/.test(await toast()) && !!(await page.$('#nsave')));
  await page.click('[data-close]'); await page.waitForTimeout(80);
  await login('YOUSSEF.NABIL'); await nav('#tasks');
  ok('UI-69 the assignee sees it in My tasks', /Book the cut-over weekend/.test(await page.textContent('main')));
  await nav('#operation/' + await oid('OP-DATAMIG')); await page.click('[data-tab="tasks"]'); await page.waitForTimeout(100);
  await page.click('#wstask'); await page.waitForTimeout(100);
  await page.fill('#nt', 'Reconcile the migrated vendor records'); await pick('#na', 'Maya'); await page.click('#nsave'); await page.waitForTimeout(150);
  ok('UI-70 department colleague adds an operation task; it joins the operation\'s project',
     /Reconcile the migrated vendor/.test(await page.textContent('.emh-table')) &&
     await page.evaluate(() => { const t = EMH_PROTO.data.tasks[0]; return t.operation_code === 'OP-DATAMIG' && t.project_code === 'ERP-26'; }));
  await shot('36_operation_tasks');
  await login('RAMI.AZIZ'); await nav('#project/' + await pid('HSE-27')); await page.click('[data-tab="tasks"]'); await page.waitForTimeout(100);
  ok('UI-71 a stakeholder gets no Add task button', !(await page.$('#wstask')));
  await login('MAYA.SAID'); await page.click('#langbtn'); await page.waitForTimeout(150);
  await nav('#tasks'); await page.click('#newtask'); await page.waitForTimeout(150);
  ok('UI-72 Arabic: the New task dialog is translated, project names included',
     /مهمة جديدة/.test(await page.textContent('#ntt')) && /إضافة مهمة/.test(await page.textContent('#nsave')) &&
     /DCR-26 - /.test((await page.$$eval('#np option', os => os.map(o => o.text))).join('|')) &&
     !/Data Center Relocation/.test((await page.$$eval('#np option', os => os.map(o => o.text))).join('|')));
  await page.click('[data-close]'); await page.click('#langbtn'); await page.waitForTimeout(150);

  // --- Mobile layout
  await page.setViewportSize({ width: 390, height: 844 });
  await login('MAYA.SAID'); await page.waitForTimeout(100);
  await page.screenshot({ path: `${OUT}/21_mobile_dashboard.png` });
  ok('UI-30 no horizontal overflow on mobile', await page.evaluate(() => document.documentElement.scrollWidth <= 392));
  await nav('#screens');
  ok('UI-39 screens page fits a phone', await page.evaluate(() => document.documentElement.scrollWidth <= 392));
  await page.screenshot({ path: `${OUT}/24_mobile_screens.png` });

  ok('UI-31 no JavaScript errors', errors.length === 0, errors.join(' | '));
  console.log(`==== RESULT: ${pass} passed, ${fail} failed ====`);
  await browser.close();
  process.exit(fail ? 1 : 0);
})();
