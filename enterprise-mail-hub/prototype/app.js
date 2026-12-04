/* Enterprise Mail Hub - clickable prototype of the APEX 24.1 application.
   Data comes from data.js (exported from the real Oracle schema). Actions below
   mirror the PL/SQL rules in EMH_MAIL_PKG / EMH_GOV_PKG / EMH_OPS_PKG so that the
   UX can be reviewed end-to-end; in the real application every action is a call
   into those packages (see apex/APEX_BUILD_GUIDE.md). */
(function () {
  "use strict";
  const D = JSON.parse(JSON.stringify(window.EMH_DATA));
  const NOW = new Date(D.generated_on);
  const S = { me: null, route: "", folder: "INBOX", facet: {}, selected: null, notifOpen: false, tab: null, q: "" };
  D.notifications = [];
  let nextId = 900000;

  // ------------------------------------------------------------ helpers ----
  const $ = (sel, el = document) => el.querySelector(sel);
  const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const emp = (id) => D.employees.find((e) => e.emp_id === id) || { full_name: "Unknown", roles: "" };
  const msg = (id) => D.messages.find((m) => m.message_id === id);
  const proj = (id) => D.projects.find((p) => p.project_id === id);
  const oper = (id) => D.operations.find((o) => o.operation_id === id);
  // Who works on a project or an operation (emh_security_pkg.works_on): they can be given its tasks.
  // Operation: its owner, its department, or the PM / leads / members of its project.
  // Project: its PM, leads and members. Stakeholders and observers only follow it.
  const WORKS = ["PM", "LEAD", "MEMBER"];
  const worksOn = (projectId, operationId, empId = S.me.emp_id) => {
    const e = emp(empId), inProject = (pid) => !!pid && (D.project_members || []).some((m) => m.project_id === pid && m.emp_id === empId && WORKS.includes(m.member_role));
    if (operationId) { const o = oper(operationId); return !!o && (o.owner_emp_id === empId || o.dept_id === e.dept_id || inProject(o.project_id)); }
    return inProject(projectId);
  };
  // emh_security_pkg.can_add_task: someone who works on it, ADMIN or PMO.
  const canAddTask = (projectId, operationId) => !!(projectId || operationId) && (hasRole("PMO") || worksOn(projectId, operationId));
  const hasRole = (r, e = S.me) => (e.roles || "").split(",").includes(r) || (e.roles || "").split(",").includes("ADMIN");
  const initials = (n) => n.split(" ").map((x) => x[0]).slice(0, 2).join("");
  const d = (s) => (s ? new Date(s) : null);
  function when(s) {
    if (!s) return "";
    const t = d(s), diff = (NOW - t) / 36e5;
    if (diff < 24 && t.getDate() === NOW.getDate()) return t.toTimeString().slice(0, 5);
    if (diff < 24 * 6) return t.toLocaleDateString(EMH_I18N.locale(), { weekday: "short" }) + " " + t.toTimeString().slice(0, 5);
    return t.toLocaleDateString(EMH_I18N.locale(), { day: "numeric", month: "short" });
  }
  const fullDate = (s) => (s ? d(s).toLocaleString(EMH_I18N.locale(), { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }) : "—");
  const chip = (code, label) => `<span class="emh-chip emh-chip--${esc(code)}">${esc(label ?? title(code))}</span>`;
  const title = (s) => String(s || "").toLowerCase().replace(/_/g, " ").replace(/^\w/, (c) => c.toUpperCase());
  const icon = (name) => `<svg class="ico" viewBox="0 0 24 24" aria-hidden="true">${ICONS[name] || ""}</svg>`;
  const ICONS = {
    home: '<path d="M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    inbox: '<path d="M3 13l3-8h12l3 8v6a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z"/><path d="M3 13h5l1 3h6l1-3h5"/>',
    send: '<path d="M21 3L10 14"/><path d="M21 3l-7 18-4-7-7-4z"/>',
    draft: '<path d="M4 20h4l11-11-4-4L4 16z"/>',
    star: '<path d="M12 3l2.7 5.6 6.3.9-4.5 4.4 1 6.1L12 17l-5.5 3 1-6.1L3 9.5l6.3-.9z"/>',
    archive: '<path d="M3 4h18v4H3z"/><path d="M5 8v12h14V8"/><path d="M10 12h4"/>',
    check: '<path d="M4 12l5 5L20 6"/>',
    folder: '<path d="M3 6a1 1 0 0 1 1-1h5l2 2h9a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M19 12a7 7 0 0 0-.1-1.2l2-1.6-2-3.4-2.4 1a7 7 0 0 0-2-1.2L14 3h-4l-.5 2.6a7 7 0 0 0-2 1.2l-2.4-1-2 3.4 2 1.6a7 7 0 0 0 0 2.4l-2 1.6 2 3.4 2.4-1a7 7 0 0 0 2 1.2L10 21h4l.5-2.6a7 7 0 0 0 2-1.2l2.4 1 2-3.4-2-1.6c.1-.4.1-.8.1-1.2z"/>',
    shield: '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/>',
    chart: '<path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/>',
    list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    tasks: '<rect x="3" y="4" width="18" height="16" rx="1"/><path d="M7 9l2 2 4-4M7 15h10"/>',
    bell: '<path d="M6 16V11a6 6 0 1 1 12 0v5l2 2H4z"/><path d="M10 20a2 2 0 0 0 4 0"/>',
    logout: '<path d="M15 4h4v16h-4M10 8l-4 4 4 4M6 12h11"/>',
    users: '<circle cx="9" cy="8" r="3.5"/><path d="M2 20c.8-3.5 3.6-5.5 7-5.5s6.2 2 7 5.5M16 4.5a3.5 3.5 0 0 1 0 7M22 20c-.5-2.6-2.1-4.4-4.5-5.1"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    doc: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 12h6M9 16h6"/>',
    image: '<rect x="3" y="5" width="18" height="14" rx="1"/><circle cx="9" cy="10" r="1.6"/><path d="M21 16l-5-5-8 8"/>',
    ops: '<circle cx="12" cy="12" r="8"/><path d="M12 8v4l3 2"/>',
    clip: '<path d="M20 11.5l-8.2 8.2a5 5 0 0 1-7-7L13 4.5a3.3 3.3 0 0 1 4.7 4.7l-8.2 8.2a1.7 1.7 0 0 1-2.4-2.4L15 7.1"/>',
    eye: '<path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
    download: '<path d="M12 3v12M7 10l5 5 5-5M4 20h16"/>',
    seal: '<circle cx="12" cy="9" r="6"/><path d="M9.5 9l1.8 1.8L14.8 7.3M8.5 14l-1.5 7 5-3 5 3-1.5-7"/>',
    warn: '<path d="M12 3l10 18H2z"/><path d="M12 10v5M12 18h.01"/>',
    key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="M10.7 12.3L21 2M17 6l3 3M15 8l2 2"/>',
    pen: '<path d="M4 20h4l11-11-4-4L4 16z"/><path d="M13 7l4 4M4 20h16"/>',
    left: '<path d="M15 5l-7 7 7 7"/>', right: '<path d="M9 5l7 7-7 7"/>',
    sheet: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v4h4M9 11h6v6H9zM12 11v6M9 14h6"/>',
  };
  function toast(text, kind) {
    const t = document.createElement("div");
    t.className = "emh-toast" + (kind ? " emh-toast--" + kind : "");
    t.setAttribute("role", "status");
    t.textContent = text;
    document.body.appendChild(t);
    setTimeout(() => t.remove(), 4200);
  }
  function audit(event_type, entity_type, entity_id, details) {
    D.audit.unshift({ audit_id: nextId++, event_ts: new Date().toISOString().slice(0, 16), username: S.me.username, event_type, entity_type, entity_id, details });
  }
  function notify(emp_id, type, text, link) {
    D.notifications.unshift({ id: nextId++, emp_id, type, text, link, read: false, at: new Date().toISOString() });
  }

  // ---------------------------------------------------------- mailbox data --
  function myCopies() {
    return D.recipients.filter((r) => r.emp_id === S.me.emp_id && r.delivered_on && (msg(r.message_id) || {}).status === "SENT");
  }
  function mailboxRows(folder) {
    if (folder === "SENT")
      return D.messages.filter((m) => m.sender_emp_id === S.me.emp_id && m.status !== "DRAFT" && !m._trash)
        .map((m) => ({ m, r: null, at: m.sent_on || m.created_on }));
    if (folder === "DRAFTS")
      return D.messages.filter((m) => m.sender_emp_id === S.me.emp_id && (m.status === "DRAFT" || m.status === "REJECTED"))
        .map((m) => ({ m, r: null, at: m.created_on }));
    let copies = myCopies();
    if (folder === "FLAGGED") copies = copies.filter((r) => r.flagged === "Y" && r.folder !== "TRASH");
    else if (folder === "AWAITING") copies = copies.filter((r) => ["PENDING", "OVERDUE"].includes(r.response_status));
    else copies = copies.filter((r) => r.folder === folder);
    return copies.map((r) => ({ m: msg(r.message_id), r, at: r.delivered_on }));
  }
  const counts = () => {
    const c = myCopies();
    return {
      unread: c.filter((r) => r.folder === "INBOX" && !r.read_on).length,
      awaiting: c.filter((r) => ["PENDING", "OVERDUE"].includes(r.response_status)).length,
      overdue: c.filter((r) => r.response_status === "OVERDUE").length,
      approvals: myApprovals().length,
      tasks: D.tasks.filter((t) => t.assignee_emp_id === S.me.emp_id && !["DONE", "CANCELLED"].includes(t.status)).length,
      drafts: mailboxRows("DRAFTS").length,
    };
  };
  function myApprovals() {
    return D.approvals.filter((a) => a.decision === "PENDING" &&
      (a.approver_emp_id === S.me.emp_id || a.delegate_emp_id === S.me.emp_id || hasRole("GOV_OFFICER")) &&
      a.sender_emp_id !== S.me.emp_id);
  }

  // ----------------------------------------------------------------- shell --
  function nav() {
    const c = counts(), r = S.route.split("/")[0] || "dashboard";
    const a = (href, ico, label, n, show = true) => show ? `<a href="#${href}" class="${r === href.split("/")[0] && (href !== "mail" || true) ? "is-active" : ""}">${icon(ico)}<span>${label}</span>${n ? `<span class="n">${n}</span>` : ""}</a>` : "";
    return `<nav class="ut-nav" aria-label="Main">
      <a href="#compose" class="compose">${icon("plus")}<span>New message</span></a>
      ${a("dashboard", "home", "Dashboard")}
      ${a("mail/INBOX", "inbox", "Mailbox", c.unread)}
      ${a("approvals", "check", "Approvals", c.approvals)}
      ${a("tasks", "tasks", "My tasks", c.tasks)}
      <div class="grp">Work</div>
      ${a("projects", "folder", "Projects")}
      ${a("operations", "ops", "Operations")}
      ${a("reports", "chart", "Reports")}
      ${hasRole("GOV_OFFICER") || hasRole("AUDITOR") ? '<div class="grp">Governance</div>' : ""}
      ${a("governance", "shield", "Governance center", D.violations.filter((v) => v.review_status === "OPEN").length, hasRole("GOV_OFFICER") || hasRole("AUDITOR"))}
      ${a("audit", "list", "Audit trail", 0, hasRole("AUDITOR") || hasRole("GOV_OFFICER"))}
      ${hasRole("ADMIN") ? '<div class="grp">Administration</div>' : ""}
      ${a("admin", "users", "Employees & roles", 0, hasRole("ADMIN"))}
      <div class="grp">About</div>
      ${a("screens", "image", "APEX screens")}
      <a href="docs/design.html">${icon("doc")}<span>Design document</span></a>
    </nav>`;
  }
  function header() {
    const n = D.notifications.filter((x) => x.emp_id === S.me.emp_id && !x.read);
    return `<header class="ut-header">
      <div class="ut-logo"><svg width="26" height="26" viewBox="0 0 32 32" aria-hidden="true"><rect x="3" y="7" width="26" height="18" rx="2" fill="none" stroke="#fff" stroke-width="2"/><path d="M3 9l13 9 13-9" fill="none" stroke="#fff" stroke-width="2"/><circle cx="25" cy="23" r="5" fill="#c9a227" stroke="#24439c" stroke-width="2"/></svg>Enterprise Mail Hub</div>
      <form class="ut-search" role="search" onsubmit="return false"><input id="gsearch" type="search" placeholder="Search mail, reference numbers, projects" value="${esc(S.q)}" aria-label="Search"></form>
      <div class="ut-header__right">
        ${EMH_I18N.switches()}
        <button class="ut-iconbtn" id="bell" aria-label="Notifications">${icon("bell")}${n.length ? `<span class="ut-badge">${n.length}</span>` : ""}</button>
        <span class="ut-iconbtn" title="${esc(S.me.job_title)}"><span class="ut-avatar">${initials(S.me.full_name)}</span>${esc(S.me.full_name)}</span>
        <button class="ut-iconbtn" id="logout" aria-label="Sign out">${icon("logout")}</button>
      </div>
      ${S.notifOpen ? notifPopup() : ""}
    </header>`;
  }
  function notifPopup() {
    const list = D.notifications.filter((x) => x.emp_id === S.me.emp_id).slice(0, 15);
    return `<div class="notif-pop" role="dialog" aria-label="Notifications">
      <div class="emh-panel__head"><b>Notifications</b><button class="emh-btn emh-btn--quiet" id="markall">Mark all as read</button></div>
      ${list.length ? list.map((x) => `<a href="${x.link || "#"}" class="${x.read ? "" : "unread"}" data-nid="${x.id}">${esc(x.text)}<small>${when(x.at)}</small></a>`).join("") : '<div class="empty">Nothing new since you signed in.</div>'}
    </div>`;
  }

  // ---------------------------------------------------------------- login ---
  function loginPage() {
    const ledger = D.messages.filter((m) => m.ref_no).slice(0, 4).map((m) => `<div><span>${m.ref_no}</span>${esc(m.subject.slice(0, 42))}</div>`).join("");
    return `<div class="login"><div class="login__switches">${EMH_I18N.switches()}</div>
      <section class="login__brand">
        <div class="row" style="gap:.7rem;font-family:var(--emh-font-cond);font-weight:600;font-size:1.1rem">Enterprise Mail Hub</div>
        <div><h1>Every message filed, owned and answered.</h1>
        <p>Internal correspondence linked to the projects and operations it concerns, with approvals, retention and a complete audit trail.</p></div>
        <div class="login__ledger">${ledger}</div>
      </section>
      <section class="login__form">
        <form id="loginform">
          <div><h2 class="emh-h1">Sign in</h2><p class="emh-muted" style="margin:.4rem 0 0">Use your company account.</p></div>
          <div class="emh-field"><label for="u">Username</label>
            <select class="emh-select" id="u">${D.employees.map((e) => `<option value="${e.emp_id}" ${e.username === "MAYA.SAID" ? "selected" : ""}>${e.username} — ${esc(e.job_title)}</option>`).join("")}</select>
            <span class="emh-help">Prototype: pick any demo user. The real app uses your organisation's sign-in.</span></div>
          <div class="emh-field"><label for="p">Password</label><input class="emh-input" id="p" type="password" value="demo-password" autocomplete="current-password"></div>
          <button class="emh-btn emh-btn--primary" style="height:2.6rem;justify-content:center" id="signin">Sign in</button>
          <p class="emh-muted" style="margin:0;text-align:center"><a href="#screens">See screens of the real APEX app</a><br><a href="docs/design.html">Read the design document</a></p>
        </form>
      </section></div>`;
  }

  // ------------------------------------------------------------ dashboard ---
  function lineChart(rows) {
    const W = 640, H = 210, P = 30, max = Math.max(...rows.map((r) => r.mail_count), 1);
    const x = (i) => P + (i * (W - P * 2)) / (rows.length - 1 || 1), y = (v) => H - P - (v / max) * (H - P * 2);
    const pts = rows.map((r, i) => `${x(i)},${y(r.mail_count)}`).join(" ");
    const hi = rows.map((r, i) => `${x(i)},${y(r.high_count)}`).join(" ");
    const grid = [0, .5, 1].map((f) => `<line x1="${P}" x2="${W - P}" y1="${y(max * f)}" y2="${y(max * f)}" style="stroke:var(--emh-line-2)"/><text x="${P - 6}" y="${y(max * f) + 4}" font-size="10" text-anchor="end" style="fill:var(--emh-ink-3)">${Math.round(max * f)}</text>`).join("");
    const lbl = rows.filter((_, i) => i % 10 === 0).map((r) => { const i = rows.indexOf(r); return `<text x="${x(i)}" y="${H - 8}" font-size="10" text-anchor="middle" style="fill:var(--emh-ink-3)">${new Date(r.mail_day).toLocaleDateString(EMH_I18N.locale(), { day: "numeric", month: "short" })}</text>`; }).join("");
    return `<svg class="emh-chart" viewBox="0 0 ${W} ${H}" role="img" aria-label="Messages sent per day, last 60 days">${grid}${lbl}
      <polyline points="${P},${H - P} ${pts} ${W - P},${H - P}" style="fill:var(--emh-chart-1-fill)" stroke="none"/>
      <polyline points="${pts}" fill="none" style="stroke:var(--emh-chart-1)" stroke-width="2"/>
      <polyline points="${hi}" fill="none" style="stroke:var(--emh-chart-2)" stroke-width="1.6" stroke-dasharray="4 3"/></svg>
      <div class="emh-legend"><span><i style="background:var(--emh-chart-1)"></i>All messages</span><span><i style="background:var(--emh-chart-2)"></i>High / urgent</span></div>`;
  }
  function donut(parts) {
    const tot = parts.reduce((a, p) => a + p.v, 0) || 1; let acc = 0; const R = 54, C = 2 * Math.PI * R;
    const segs = parts.map((p) => { const len = (p.v / tot) * C; const s = `<circle r="${R}" cx="80" cy="80" fill="none" style="stroke:${p.c}" stroke-width="22" stroke-dasharray="${len} ${C - len}" stroke-dashoffset="${-acc}" transform="rotate(-90 80 80)"/>`; acc += len; return s; }).join("");
    const met = parts.find((p) => p.k === "MET");
    return `<div class="row" style="gap:1.25rem;flex-wrap:nowrap"><svg viewBox="0 0 160 160" width="150" role="img" aria-label="Response SLA outcome">${segs}
      <text x="80" y="78" text-anchor="middle" font-family="Plex Condensed" font-weight="600" font-size="26" style="fill:var(--emh-ink)">${Math.round(((met ? met.v : 0) / tot) * 100)}%</text>
      <text x="80" y="96" text-anchor="middle" font-size="10" style="fill:var(--emh-ink-3)">on time</text></svg>
      <div class="emh-legend" style="flex-direction:column">${parts.map((p) => `<span><i style="background:${p.c}"></i>${p.l} <b class="emh-num">${p.v}</b></span>`).join("")}</div></div>`;
  }
  function bars(rows, key, val, color = "var(--emh-chart-1)") {
    const max = Math.max(...rows.map((r) => r[val]), 1);
    return rows.map((r) => `<div style="display:grid;grid-template-columns:150px 1fr 40px;gap:.6rem;align-items:center;margin:.35rem 0;font-size:.85rem">
      <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(r[key])}</span>
      <span style="height:12px;background:var(--emh-line-2);border-radius:2px"><i style="display:block;height:100%;width:${(r[val] / max) * 100}%;background:${color};border-radius:2px"></i></span>
      <b class="emh-num" style="text-align:right">${r[val]}</b></div>`).join("");
  }
  function dashboard() {
    const c = counts();
    const sla = { MET: 0, LATE: 0, BREACHED: 0, OPEN: 0 }; D.sla.forEach((s) => (sla[s.sla_result] = s.cnt));
    const recent = mailboxRows("INBOX").sort((a, b) => d(b.at) - d(a.at)).slice(0, 6);
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Good ${NOW.getHours() < 12 ? "morning" : "afternoon"}, ${esc(S.me.full_name.split(" ")[0])}</h1>
      <p>${c.overdue ? `${c.overdue} response${c.overdue > 1 ? "s are" : " is"} overdue. Clear those first.` : "No overdue responses. Your mailbox is under control."}</p></div>
      <a class="emh-btn emh-btn--primary" href="#compose">${icon("plus")}New message</a></div>
    <div class="emh-strip">
      <a class="emh-strip__item emh-strip__item--lead" href="#mail/INBOX"><div class="emh-strip__value">${c.unread}</div><div class="emh-strip__label">Unread in inbox</div></a>
      <a class="emh-strip__item" href="#mail/AWAITING"><div class="emh-strip__value">${c.awaiting}</div><div class="emh-strip__label">Awaiting my response</div></a>
      <a class="emh-strip__item ${c.overdue ? "emh-strip__item--alert" : ""}" href="#mail/AWAITING"><div class="emh-strip__value">${c.overdue}</div><div class="emh-strip__label">Overdue responses</div></a>
      <a class="emh-strip__item ${c.approvals ? "emh-strip__item--wait" : ""}" href="#approvals"><div class="emh-strip__value">${c.approvals}</div><div class="emh-strip__label">Waiting for my approval</div></a>
      <a class="emh-strip__item" href="#tasks"><div class="emh-strip__value">${c.tasks}</div><div class="emh-strip__label">Open tasks</div></a>
    </div>
    <div class="grid-2">
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Mail volume, last 60 days</h2><span class="emh-muted" style="font-size:.8rem">Refreshed nightly</span></div><div class="emh-panel__body">${lineChart(D.daily_volume)}</div></section>
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Response SLA</h2><a href="#reports" class="emh-btn emh-btn--quiet">Open report</a></div><div class="emh-panel__body">
        ${donut([{ k: "MET", l: "Answered on time", v: sla.MET, c: "var(--emh-chart-1)" }, { k: "LATE", l: "Answered late", v: sla.LATE, c: "var(--emh-chart-2)" }, { k: "BREACHED", l: "Overdue, no answer", v: sla.BREACHED, c: "var(--emh-chart-3)" }, { k: "OPEN", l: "Within deadline", v: sla.OPEN, c: "var(--emh-chart-4)" }])}
      </div></section>
    </div>
    <div class="grid-2">
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Project communication health</h2><a href="#projects" class="emh-btn emh-btn--quiet">All projects</a></div>
        <div class="emh-panel__body--flush"><table class="emh-table"><thead><tr><th>Project</th><th>Health</th><th class="is-num">Mail, 30 days</th><th class="is-num">Overdue</th><th class="is-num">Open tasks</th></tr></thead><tbody>
        ${D.projects.map((p) => `<tr data-href="#project/${p.project_id}" style="cursor:pointer"><td><span class="emh-ref">${p.project_code}</span> ${esc(p.project_name)}</td><td>${chip(p.health)}</td><td class="is-num">${p.mail_30d}</td><td class="is-num" style="${p.overdue_responses ? "color:var(--emh-danger);font-weight:600" : ""}">${p.overdue_responses}</td><td class="is-num">${p.open_tasks}</td></tr>`).join("")}
        </tbody></table></div></section>
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Latest in your inbox</h2></div><ul class="emh-mail-list">${recent.map(rowHtml).join("") || '<li class="empty">Your inbox is empty.</li>'}</ul></section>
    </div>
    <div class="grid-2"><section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Volume by department</h2></div><div class="emh-panel__body">${bars(D.volume_by_dept, "dept_name", "mail_count", "var(--emh-cls-internal)")}</div></section>
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Response rate by department</h2></div><div class="emh-panel__body">${bars(D.sla_by_dept.map((x) => ({ ...x, met_pct: x.met_pct || 0 })), "dept_name", "met_pct", "var(--emh-chart-1)")}<p class="emh-help">Share of answered requests that met the deadline (%).</p></div></section></div>`;
  }

  // -------------------------------------------------------------- mailbox ---
  function rowHtml({ m, r, at }) {
    const unread = r && !r.read_on, sender = S.folder === "SENT" || S.folder === "DRAFTS" ? "To: " + recipientsOf(m).map((x) => emp(x.emp_id).full_name).join(", ") : emp(m.sender_emp_id).full_name;
    const ctx = [m.project_id && proj(m.project_id) ? `<span class="emh-ctx">${proj(m.project_id).project_code}</span>` : "", m.operation_id && oper(m.operation_id) ? `<span class="emh-ctx">${oper(m.operation_id).operation_code}</span>` : ""].join("");
    const extra = [m.class_code !== "INTERNAL" ? chip(m.class_code, title(m.class_code)) : "", ["HIGH", "URGENT"].includes(m.priority) ? chip(m.priority) : "",
      r && ["PENDING", "OVERDUE"].includes(r.response_status) ? chip(r.response_status, r.response_status === "OVERDUE" ? "Response overdue" : "Response due " + when(m.response_due_on)) : "",
      attChips(m.message_id),
      m.status !== "SENT" ? chip(m.status) : "", r && r.flagged === "Y" ? '<span class="emh-flag" title="Flagged">★</span>' : "", m.legal_hold === "Y" ? chip("RESTRICTED", "Legal hold") : ""].join("");
    return `<li class="emh-mail-row ${unread ? "is-unread" : ""} ${S.selected === m.message_id ? "is-selected" : ""}" data-class="${m.class_code}" data-mid="${m.message_id}" tabindex="0">
      <span class="emh-mail-row__from">${esc(sender)}</span><span class="emh-mail-row__time">${when(at)}</span>
      <span class="emh-mail-row__subject">${esc(m.subject)}</span>
      <span class="emh-mail-row__snippet">${esc((m.body_html || "").replace(/<[^>]+>/g, " ").trim().slice(0, 120))}</span>
      ${ctx || extra ? `<span class="emh-mail-row__meta">${ctx}${extra}</span>` : ""}</li>`;
  }
  const recipientsOf = (m) => D.recipients.filter((r) => r.message_id === m.message_id);
  function filteredRows() {
    let rows = mailboxRows(S.folder);
    const f = S.facet;
    if (f.cls) rows = rows.filter((x) => x.m.class_code === f.cls);
    if (f.proj) rows = rows.filter((x) => x.m.project_id === +f.proj);
    if (f.prio) rows = rows.filter((x) => x.m.priority === f.prio);
    if (S.q) { const q = S.q.toLowerCase(); rows = rows.filter((x) => (x.m.subject + " " + (x.m.ref_no || "") + " " + emp(x.m.sender_emp_id).full_name + " " + x.m.body_html).toLowerCase().includes(q)); }
    return rows.sort((a, b) => d(b.at) - d(a.at));
  }
  function mailbox() {
    const base = mailboxRows(S.folder), rows = filteredRows(), c = counts();
    const fl = (k, label, n) => `<a href="#mail/${k}" class="${S.folder === k ? "is-active" : ""}"><span>${label}</span><span class="emh-count">${n ?? ""}</span></a>`;
    const facet = (key, label, values) => `<div class="emh-facet"><h3>${label}</h3>${values.map(([v, l, n]) => `<label><span><input type="radio" name="${key}" value="${v}" ${String(S.facet[key] || "") === String(v) ? "checked" : ""}> ${esc(l)}</span><span class="emh-count">${n}</span></label>`).join("")}</div>`;
    const countBy = (fn) => { const m = {}; base.forEach((x) => { const k = fn(x.m); if (k) m[k] = (m[k] || 0) + 1; }); return m; };
    const byCls = countBy((m) => m.class_code), byProj = countBy((m) => m.project_id), byPrio = countBy((m) => m.priority);
    const sel = S.selected && rows.find((x) => x.m.message_id === S.selected) ? S.selected : null;
    return `<div class="mbx">
      <aside class="mbx__facets emh-facets" aria-label="Folders and filters">
        <div class="emh-facet"><h3>Folders</h3>${fl("INBOX", "Inbox", c.unread || "")}${fl("AWAITING", "Awaiting my response", c.awaiting || "")}${fl("FLAGGED", "Flagged")}${fl("SENT", "Sent")}${fl("DRAFTS", "Drafts & returned", c.drafts || "")}${fl("ARCHIVE", "Archive")}${fl("TRASH", "Deleted")}</div>
        ${facet("cls", "Classification", [["", "Any", base.length], ...Object.entries(byCls).map(([k, n]) => [k, title(k), n])])}
        ${facet("proj", "Project", [["", "Any", base.length], ...Object.entries(byProj).map(([k, n]) => [k, proj(+k) ? proj(+k).project_code : k, n])])}
        ${facet("prio", "Priority", [["", "Any", base.length], ...Object.entries(byPrio).map(([k, n]) => [k, title(k), n])])}
      </aside>
      <section class="mbx__list" aria-label="Messages"><div class="mbx__listhead"><h1 class="emh-h2">${{ INBOX: "Inbox", AWAITING: "Awaiting my response", FLAGGED: "Flagged", SENT: "Sent", DRAFTS: "Drafts & returned", ARCHIVE: "Archive", TRASH: "Deleted" }[S.folder]}</h1><span class="emh-muted emh-num" style="font-size:.8rem">${rows.length} message${rows.length === 1 ? "" : "s"}</span></div>
        <ul class="emh-mail-list">${rows.map(rowHtml).join("") || `<li class="empty"><b>No messages here</b>${S.folder === "AWAITING" ? "Nothing is waiting for your answer." : "Change the filters or pick another folder."}</li>`}</ul></section>
      <section class="mbx__read" aria-label="Message">${sel ? reading(sel) : '<div class="empty" style="margin-top:20vh"><b>Select a message to read it</b>The reference number, classification and linked project are shown with every message.</div>'}</section>
    </div>`;
  }
  function reading(id) {
    const m = msg(id), me = S.me.emp_id, r = D.recipients.find((x) => x.message_id === id && x.emp_id === me);
    const rc = recipientsOf(m), byType = (t) => rc.filter((x) => x.recipient_type === t && (t !== "BCC" || m.sender_emp_id === me)).map((x) => emp(x.emp_id).full_name).join(", ");
    const thread = D.messages.filter((x) => x.thread_id === m.thread_id && x.status === "SENT").sort((a, b) => d(a.sent_on) - d(b.sent_on));
    const isSender = m.sender_emp_id === me, unreadByAll = rc.every((x) => !x.read_on);
    const p = m.project_id && proj(m.project_id), o = m.operation_id && oper(m.operation_id);
    const btn = (act, label, cls = "") => `<button class="emh-btn ${cls}" data-act="${act}" data-mid="${id}">${label}</button>`;
    const cls = D.classifications.find((c) => c.class_code === m.class_code);
    let banners = "";
    if (r && ["PENDING", "OVERDUE"].includes(r.response_status)) banners += `<div class="emh-banner ${r.response_status === "OVERDUE" ? "emh-banner--danger" : "emh-banner--warn"}">${r.response_status === "OVERDUE" ? "Your response was due" : "A response is expected from you by"} <b>${fullDate(m.response_due_on)}</b>. Reply, or acknowledge if no written answer is needed.</div>`;
    if (m.status === "PENDING_APPROVAL") banners += `<div class="emh-banner emh-banner--warn">Waiting for approval by ${esc((D.approvals.find((a) => a.message_id === id && a.decision === "PENDING") || {}).approver_name || "the approver")}. Recipients cannot see it yet.</div>`;
    if (m.status === "REJECTED") { const a = D.approvals.find((x) => x.message_id === id && x.decision === "REJECTED"); banners += `<div class="emh-banner emh-banner--danger">Returned by ${esc(a ? a.approver_name : "approver")}: “${esc(a ? a.decision_comment : "")}”. Edit and send again.</div>`; }
    if (m.status === "BLOCKED") banners += `<div class="emh-banner emh-banner--danger">Blocked by data-loss prevention. The governance office has been notified. Remove the sensitive content and create a new message.</div>`;
    if (m.legal_hold === "Y") banners += `<div class="emh-banner emh-banner--info">This thread is under legal hold and cannot be deleted.</div>`;
    return `<article class="emh-reading">
      <div class="emh-reading__head">
        <div class="row" style="justify-content:space-between;align-items:flex-start">
          ${m.ref_no ? `<span class="emh-stamp" data-class="${m.class_code}"><span class="emh-stamp__ref">${m.ref_no}</span><span class="emh-stamp__meta">${esc(cls.class_name)} · filed ${fullDate(m.sent_on)}</span></span>` : chip(m.status)}
          <span class="row">${chip(m.class_code, cls.class_name)}${m.priority !== "NORMAL" ? chip(m.priority) : ""}${chip("x", (D.categories.find((c) => c.category_code === m.category_code) || {}).category_name)}</span>
        </div>
        <h2 class="emh-reading__subject">${esc(m.subject)}</h2>
        <dl class="emh-reading__people"><dt>From</dt><dd><b>${esc(emp(m.sender_emp_id).full_name)}</b> <span class="emh-muted">${esc(emp(m.sender_emp_id).job_title)}</span></dd>
          ${byType("TO") ? `<dt>To</dt><dd>${esc(byType("TO"))}</dd>` : ""}${byType("CC") ? `<dt>Cc</dt><dd>${esc(byType("CC"))}</dd>` : ""}${byType("BCC") ? `<dt>Bcc</dt><dd>${esc(byType("BCC"))}</dd>` : ""}
          ${p || o ? `<dt>Filed under</dt><dd>${p ? `<a href="#project/${p.project_id}" class="emh-ctx">${p.project_code}</a> ${esc(p.project_name)} ` : ""}${o ? `<a href="#operation/${o.operation_id}" class="emh-ctx">${o.operation_code}</a> ${esc(o.operation_name)}` : ""}</dd>` : `<dt>Filed under</dt><dd class="emh-muted">Not linked to a project or operation</dd>`}
          ${isSender && m.status === "SENT" ? `<dt>Read by</dt><dd>${rc.filter((x) => x.read_on).length} of ${rc.length}</dd>` : ""}
        </dl>
      </div>
      <div class="emh-reading__actions">
        ${m.status === "SENT" ? btn("reply", "Reply", "emh-btn--primary") + btn("replyall", "Reply all") + (cls.allow_forward === "Y" ? btn("forward", "Forward") : `<button class="emh-btn" disabled title="${cls.class_name} messages cannot be forwarded">Forward</button>`) : ""}
        ${m.status === "REJECTED" || m.status === "DRAFT" ? btn("edit", "Edit and send", "emh-btn--primary") : ""}
        ${r && ["PENDING", "OVERDUE"].includes(r.response_status) ? btn("ack", "Acknowledge") : ""}
        ${m.status === "SENT" ? btn("task", "Create task") : ""}
        ${r ? btn("flag", r.flagged === "Y" ? "Remove flag" : "Flag") : ""}
        ${r && r.folder !== "ARCHIVE" ? btn("archive", "Archive") : ""}
        ${(r && r.folder !== "TRASH" && m.legal_hold !== "Y") ? btn("trash", "Delete", "emh-btn--danger") : ""}
        ${isSender && m.status === "SENT" && unreadByAll ? btn("recall", "Recall", "emh-btn--danger") : ""}
      </div>
      ${banners}
      <div class="emh-reading__body">${m.body_html || '<p class="emh-muted">(empty message)</p>'}</div>
      ${attachmentsPanel(id)}${signaturesPanel(m)}
      ${thread.length > 1 ? `<h3 class="emh-h2" style="padding:0 1.5rem .5rem">Conversation</h3><ol class="emh-thread">${thread.map((t) => `<li class="${t.message_id === id ? "is-current" : ""}"><a href="#" data-open="${t.message_id}"><span class="emh-ref">${t.ref_no}</span></a> ${esc(emp(t.sender_emp_id).full_name)} <span class="emh-muted">${fullDate(t.sent_on)}</span></li>`).join("")}</ol>` : ""}
    </article>`;
  }


  // ------------------------------------------- attachments and signatures ---
  // Mirrors EMH_ATTACHMENTS (role MAIN / ADDITIONAL), EMH_SIGNATURES and EMH_SIGN_PKG.
  // A signature covers a manifest of the message: its details, the text and every file's SHA-256.
  const attsOf = (mid) => D.attachments.filter((a) => a.message_id === mid)
    .sort((a, b) => (a.attachment_role === "MAIN" ? 0 : 1) - (b.attachment_role === "MAIN" ? 0 : 1) || a.file_name.localeCompare(b.file_name) || a.attachment_id - b.attachment_id);
  const sigsOf = (mid) => D.signatures.filter((x) => x.message_id === mid).sort((a, b) => d(a.signed_on) - d(b.signed_on));
  const ext = (n) => ((/\.([A-Za-z0-9]+)$/.exec(n) || [])[1] || "").toLowerCase();
  const sizeLabel = (n) => `<span dir="ltr">${n < 1024 ? n + " B" : n < 1048576 ? (Math.round(n / 102.4) / 10) + " KB" : (Math.round(n / 104857.6) / 10) + " MB"}</span>`;
  const fileIcon = (n) => icon({ pdf: "doc", txt: "doc", docx: "doc", csv: "sheet", xlsx: "sheet", png: "image", jpg: "image", jpeg: "image" }[ext(n)] || "clip");
  const ALLOWED_EXT = ["pdf", "docx", "xlsx", "pptx", "png", "jpg", "txt", "csv", "zip"];
  const TYPES = { pdf: "application/pdf", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", csv: "text/csv", txt: "text/plain" };
  const b64bytes = (b64) => Uint8Array.from(atob(b64 || ""), (c) => c.charCodeAt(0));
  const hex = (buf) => Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
  const sha256 = async (data) => (window.crypto && crypto.subtle ? hex(await crypto.subtle.digest("SHA-256", typeof data === "string" ? new TextEncoder().encode(data) : data)) : "");
  // what a signature covers, from the message as it is now (emh_sign_pkg.manifest)
  function manifestOf(m) {
    const rc = recipientsOf(m).map((r) => ({ user: emp(r.emp_id).username, type: r.recipient_type })).sort((a, b) => (a.user + a.type).localeCompare(b.user + b.type));
    return { manifest_version: 1, message_id: m.message_id, ref_no: m.ref_no, subject: m.subject, sender: emp(m.sender_emp_id).username,
      classification: m.class_code, category: m.category_code, priority: m.priority, project: m.project_id ? (proj(m.project_id) || {}).project_code : null,
      response_required: m.response_required, sent_on: m.sent_on, recipients: rc,
      attachments: attsOf(m.message_id).map((a) => ({ attachment_id: a.attachment_id, role: a.attachment_role, file_name: a.file_name, mime_type: a.mime_type, size: a.file_size, sha256: a.sha256_hash })) };
  }
  // the text is compared with what it was when the signature was loaded or made (the DB keeps its SHA-256)
  D.signatures.forEach((g) => { const m = msg(g.message_id); g._text = m ? m.body_html : ""; });
  function verifySig(g) {   // emh_sign_pkg.verify: VALID, CHANGED or TAMPERED, and what changed
    if (g.tampered) return { status: "TAMPERED", detail: "The signature record does not match its seal." };
    const m = msg(g.message_id), a = g.manifest, b = manifestOf(m), out = [];
    if (g._text !== m.body_html) out.push("message text changed");
    if (a.subject !== b.subject) out.push("subject changed");
    a.attachments.forEach((x) => {
      const y = b.attachments.find((z) => z.attachment_id === x.attachment_id);
      if (!y) return out.push("file removed: " + x.file_name);
      if (x.sha256 !== y.sha256) out.push("file changed: " + x.file_name);
      if (x.role !== y.role) out.push("role changed: " + x.file_name);
      if (x.file_name !== y.file_name) out.push("file renamed: " + x.file_name);
    });
    b.attachments.forEach((y) => { if (!a.attachments.some((x) => x.attachment_id === y.attachment_id)) out.push("file added: " + y.file_name); });
    const meta = (k) => JSON.stringify([k.classification, k.category, k.priority, k.project, k.response_required, k.recipients.map((r) => r.user + r.type).sort()]);
    if (!out.length && meta(a) !== meta(b)) out.push("metadata changed (recipients, classification, category, project or dates)");
    return out.length ? { status: "CHANGED", detail: out.join("; ") } : { status: "VALID", detail: null };
  }
  function attStatus(a) {   // emh_sign_pkg.attachment_status: SIGNED, CHANGED or NONE
    const gs = sigsOf(a.message_id).filter((g) => g.manifest.attachments.some((x) => x.attachment_id === a.attachment_id));
    if (!gs.length) return "NONE";
    return gs.some((g) => g.manifest.attachments.find((x) => x.attachment_id === a.attachment_id).sha256 !== a.sha256_hash) ? "CHANGED" : "SIGNED";
  }
  const sigBadge = (st) => (st === "SIGNED" ? `<span class="emh-sig emh-sig--valid">${icon("seal")}Signed</span>` : st === "CHANGED" ? `<span class="emh-sig emh-sig--changed">${icon("warn")}Changed since signing</span>` : "");
  function attChips(mid) {
    const as = attsOf(mid), main = as.find((a) => a.attachment_role === "MAIN"), more = as.length - (main ? 1 : 0);
    return (main ? `<span class="emh-chip emh-chip--doc" title="Main document">${icon("doc")}${esc(main.file_name.length > 34 ? main.file_name.slice(0, 32) + "..." : main.file_name)}</span>` : "")
      + (more ? `<span class="emh-chip emh-chip--plain" title="Additional attachments">${icon("clip")}${more}</span>` : "")
      + (sigsOf(mid).length ? `<span class="emh-chip emh-chip--signed">${icon("seal")}Signed</span>` : "");
  }
  function attachmentsPanel(mid) {
    const as = attsOf(mid);
    if (!as.length) return "";
    const main = as.find((a) => a.attachment_role === "MAIN"), more = as.filter((a) => a !== main);
    return `<section class="emh-reading__atts" id="attachments" aria-label="Attachments"><h3 class="emh-h2">Attachments</h3>
      ${main ? `<section class="emh-maindoc" aria-label="Main document"><span class="emh-maindoc__icon">${fileIcon(main.file_name)}</span>
        <div class="emh-maindoc__text"><span class="emh-maindoc__label">Main document</span><span class="emh-maindoc__name" translate="no">${esc(main.file_name)}</span>
        <span class="emh-maindoc__meta">${sizeLabel(main.file_size)} ${sigBadge(attStatus(main))}</span></div>
        <div class="emh-maindoc__actions"><button class="emh-btn emh-btn--primary" data-view="${main.attachment_id}">${icon("eye")}Preview</button><button class="emh-btn" data-dl="${main.attachment_id}">${icon("download")}Download</button></div></section>` : ""}
      ${more.length ? `<h4 class="emh-attlist__title">Additional attachments</h4><ul class="emh-attlist">${more.map((a) => `<li class="emh-attlist__item">${fileIcon(a.file_name)}
        <a href="#" class="emh-attlist__name" data-view="${a.attachment_id}" translate="no">${esc(a.file_name)}</a><span class="emh-attlist__meta">${sizeLabel(a.file_size)}</span>${sigBadge(attStatus(a))}
        <button class="emh-attlist__dl emh-btn--quiet" data-dl="${a.attachment_id}" title="Download" aria-label="Download ${esc(a.file_name)}">${icon("download")}</button></li>`).join("")}</ul>` : ""}
    </section>`;
  }
  // the part the signed-in user has in a message: AUTHOR, APPROVAL or RECEIPT (emh_sign_pkg.reason_for)
  function signReason(m, e = S.me) {
    if (m.sender_emp_id === e.emp_id) return "AUTHOR";
    if (D.approvals.some((a) => a.message_id === m.message_id && a.approver_emp_id === e.emp_id && a.decision === "APPROVED")) return "APPROVAL";
    if (recipientsOf(m).some((r) => r.emp_id === e.emp_id)) return "RECEIPT";
    return null;
  }
  const canSign = (m) => { const why = m.status === "SENT" && signReason(m); return !!why && !sigsOf(m.message_id).some((g) => g.signer_emp_id === S.me.emp_id && g.sign_reason === why); };
  const REASON = { AUTHOR: "Signed as the sender", APPROVAL: "Signed as the approver", RECEIPT: "Signed as a recipient (receipt)" };
  function signaturesPanel(m) {
    const gs = sigsOf(m.message_id);
    if (m.status !== "SENT" && !gs.length) return "";
    const items = gs.map((g) => {
      const v = verifySig(g), e = emp(g.signer_emp_id);
      return `<li class="emh-signature emh-signature--${v.status.toLowerCase()}"><span class="emh-signature__seal">${icon(v.status === "VALID" ? "seal" : "warn")}</span>
        <div class="emh-signature__text"><span class="emh-signature__who">${esc(e.full_name)}</span><span class="emh-signature__role">${esc(e.job_title)} · ${REASON[g.sign_reason]}</span>
        <span class="emh-signature__when">${fullDate(g.signed_on)} · EMH seal</span>${v.detail ? `<span class="emh-signature__detail">${esc(v.detail)}</span>` : ""}</div>
        <span class="emh-signature__status">${{ VALID: "Valid", CHANGED: "Changed since signing", TAMPERED: "Signature record altered" }[v.status]}</span></li>`;
    }).join("");
    return `<section class="emh-reading__sigs" id="signatures" aria-label="Signatures"><div class="row" style="justify-content:space-between"><h3 class="emh-h2">Signatures</h3>
      <span class="row">${gs.length ? `<button class="emh-btn" data-verify="${m.message_id}">${icon("shield")}Verify signatures</button>` : ""}${canSign(m) ? `<button class="emh-btn emh-btn--primary" data-sign="${m.message_id}">${icon("pen")}Sign</button>` : ""}</span></div>
      ${items ? `<ul class="emh-signatures">${items}</ul>` : '<p class="emh-signatures__empty">Nobody has signed this message yet. A signature covers the text, the details (sender, recipients, classification, dates) and every attachment.</p>'}</section>`;
  }
  async function signMessage(m, reason) {   // emh_sign_pkg.sign / seal_on_release
    const man = manifestOf(m), signed_on = new Date().toISOString().slice(0, 16), signer = reason === "AUTHOR" ? m.sender_emp_id : S.me.emp_id;
    const msha = await sha256(JSON.stringify(man));
    const g = { signature_id: nextId++, message_id: m.message_id, signer_emp_id: signer, sign_reason: reason, sig_type: "SEAL", manifest: man,
      manifest_sha256: msha, seal_prefix: (await sha256(msha + "|" + emp(signer).username + "|" + reason + "|" + signed_on)).slice(0, 16), signed_on, status: "VALID", _text: m.body_html };
    D.signatures.push(g);
    audit("SIGNATURE_ADDED", "SIGNATURE", g.signature_id, `${m.ref_no} ${reason}`);
    return g;
  }
  async function doSign(id) {
    const m = msg(id), why = signReason(m);
    if (!canSign(m)) return;
    const ok = await confirmDialog("Sign this message?", "Your signature covers the text, the details and every attachment as they are now.", "Sign");
    if (!ok) return;
    await signMessage(m, why);
    toast("Signed. Your signature covers the text, the details and every attachment."); render();
  }
  function doVerify(id) {   // emh_sign_pkg.verify_message
    const res = sigsOf(id).map(verifySig), bad = res.find((v) => v.status !== "VALID");
    audit(bad ? "SIGNATURE_BROKEN" : "SIGNATURE_VERIFIED", "MESSAGE", id, bad ? bad.detail : "all valid");
    if (!res.length) toast("There is no signature to verify.");
    else if (!bad) toast("All signatures are valid: nothing has changed since signing.");
    else if (bad.status === "TAMPERED") toast("Warning: a signature record was altered. The governance office has been told.", "danger");
    else toast("Warning: the message, its details or an attachment changed after signing. See the signatures below.", "danger");
    render();
  }
  function confirmDialog(head, text, okLabel) {
    return new Promise((resolve) => {
      const root = $("#modal-root");
      root.innerHTML = `<div class="dlg-backdrop"><div class="dlg dlg--sm" role="alertdialog" aria-modal="true" aria-labelledby="cft"><div class="dlg__head"><h2 class="emh-h2" id="cft">${esc(head)}</h2></div>
        <div class="dlg__pad"><p style="margin:0">${esc(text)}</p></div><div class="dlg__foot"><span></span><span class="row"><button class="emh-btn" id="cfno">Cancel</button><button class="emh-btn emh-btn--primary" id="cfok">${esc(okLabel)}</button></span></div></div></div>`;
      const done = (v) => { root.innerHTML = ""; resolve(v); };
      $("#cfok").onclick = () => done(true); $("#cfno").onclick = () => done(false); $("#cfok").focus();
    });
  }
  function download(a) {
    const url = URL.createObjectURL(new Blob([b64bytes(a.content_b64)], { type: TYPES[ext(a.file_name)] || "application/octet-stream" }));
    const l = document.createElement("a"); l.href = url; l.download = a.file_name; document.body.appendChild(l); l.click(); l.remove();
    setTimeout(() => URL.revokeObjectURL(url), 30000);
    audit("ATTACHMENT_DOWNLOAD", "ATTACHMENT", a.attachment_id, a.file_name);
  }
  // Draws a simple PDF page as SVG: uncompressed content, filled rectangles and text (the demo documents the seed makes).
  // Anything else (compressed streams, images, several pages) returns null and goes to the browser's own PDF viewer.
  // The prototype needs this because the artifact sandbox does not let a frame show a PDF; the APEX page serves the
  // file from its own origin, where the browser's viewer works.
  function pdfPage(bytes) {
    const src = new TextDecoder("latin1").decode(bytes);
    if (/\/Filter/.test(src) || (src.match(/\/Type\s*\/Page\b/g) || []).length !== 1) return null;
    const box = /\/MediaBox\s*\[\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\]/.exec(src), st = /stream\r?\n([\s\S]*?)\r?\nendstream/.exec(src);
    if (!box || !st) return null;
    const W = +box[3], H = +box[4], fonts = {}, out = [];
    src.replace(/\/(F\d+)\s+(\d+)\s+0\s+R/g, (m, f, n) => { const o = new RegExp(n + "\\s+0\\s+obj[\\s\\S]*?/BaseFont\\s*/([\\w-]+)").exec(src); fonts[f] = o ? o[1] : "Helvetica"; });
    const toks = st[1].match(/\((?:\\.|[^\\)])*\)|\/?[^\s()\/]+/g) || [];
    let fill = "#000", font = "F1", size = 12, x = 0, y = 0, stack = [];
    const rgb = (a) => `rgb(${a.map((v) => Math.round(+v * 255)).join(",")})`;
    for (const t of toks) {
      if (t === "rg") fill = rgb(stack.splice(-3)); else if (t === "g") fill = rgb(Array(3).fill(stack.pop()));
      else if (t === "re") { const [rx, ry, rw, rh] = stack.splice(-4).map(Number); out.push({ rect: [rx, H - ry - rh, rw, rh], fill }); }
      else if (t === "Tf") { size = +stack.pop(); font = stack.pop().slice(1); }
      else if (t === "Td") { const [dx, dy] = stack.splice(-2).map(Number); x += dx; y += dy; }
      else if (t === "BT") { x = 0; y = 0; } else if (t === "Tj") { out.push({ text: stack.pop().slice(1, -1).replace(/\\(.)/g, "$1"), x, y: H - y, size, fill, bold: /Bold/.test(fonts[font] || "") }); }
      else if (/^(f|ET|q|Q|S|n)$/.test(t)) stack = []; else stack.push(t);
    }
    if (!out.length) return null;
    return `<div class="emh-viewer__pdf"><svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Page 1"><rect width="${W}" height="${H}" fill="#fff"/>${out.map((o) => o.rect
      ? `<rect x="${o.rect[0]}" y="${o.rect[1]}" width="${o.rect[2]}" height="${o.rect[3]}" fill="${o.fill}"/>`
      : `<text x="${o.x}" y="${o.y}" font-size="${o.size}" fill="${o.fill}" font-family="Helvetica, Arial, sans-serif" font-weight="${o.bold ? 700 : 400}">${esc(o.text)}</text>`).join("")}</svg></div>`;
  }
  // The viewer (APEX page 6): PDF in a frame, images, CSV as a table, text; anything else offers the download.
  let viewerUrl = null;
  function viewer(attId) {
    const a = D.attachments.find((x) => x.attachment_id === attId); if (!a) return;
    const list = attsOf(a.message_id), pos = list.indexOf(a), prev = list[pos - 1], next = list[pos + 1], x = ext(a.file_name), MAX = 30000;
    if (viewerUrl) { URL.revokeObjectURL(viewerUrl); viewerUrl = null; }
    const bytes = b64bytes(a.content_b64);
    let body;
    const drawn = x === "pdf" && pdfPage(bytes);
    if (drawn) body = `<div class="emh-viewer__sheet" translate="no">${drawn}</div>`;
    else if (x === "pdf" || ["png", "jpg", "jpeg"].includes(x)) {
      viewerUrl = URL.createObjectURL(new Blob([bytes], { type: TYPES[x] }));   // typed by extension, never by the uploaded MIME type
      body = x === "pdf" ? `<iframe class="emh-viewer__frame" title="${esc(a.file_name)}" src="${viewerUrl}"></iframe><p class="emh-viewer__more">If the document does not appear, your browser cannot show PDF files here. Download it to open it.</p>` : `<div class="emh-viewer__image"><img src="${viewerUrl}" alt="${esc(a.file_name)}"></div>`;
    } else if (x === "csv" || x === "txt") {
      const txt = new TextDecoder().decode(bytes.slice(0, MAX));
      body = x === "csv"
        ? `<div class="emh-viewer__sheet" translate="no"><table class="emh-viewer__table">${txt.replace(/\r/g, "").split("\n").filter((l) => l.trim()).slice(0, 500).map((l, i) => `<tr>${l.split(",").map((c) => (i ? "<td>" : '<th scope="col">') + esc(c.trim().replace(/^"|"$/g, "")) + (i ? "</td>" : "</th>")).join("")}</tr>`).join("")}</table></div>`
        : `<pre class="emh-viewer__text" translate="no">${esc(txt)}</pre>`;
      if (bytes.length > MAX) body += '<p class="emh-viewer__more">Showing the first part of the file. Download it to see all of it.</p>';
    } else body = `<div class="emh-viewer__none">${fileIcon(a.file_name)}<p>This type of file cannot be shown here. Download it to open it in its own program.</p><button class="emh-btn emh-btn--primary" data-dl="${a.attachment_id}">${icon("download")}Download</button></div>`;
    const nav = (t, label, ic, rel) => t ? `<a href="#" class="emh-viewer__nav" rel="${rel}" data-view="${t.attachment_id}">${rel === "prev" ? icon(ic) + label : label + icon(ic)}</a>` : `<span class="emh-viewer__nav is-disabled" aria-disabled="true">${rel === "prev" ? icon(ic) + label : label + icon(ic)}</span>`;
    $("#modal-root").innerHTML = `<div class="dlg-backdrop"><div class="dlg dlg--viewer" role="dialog" aria-modal="true" aria-label="Attachment"><div class="dlg__pad"><div class="emh-viewer">
      <header class="emh-viewer__head"><span class="emh-viewer__icon">${fileIcon(a.file_name)}</span>
        <div class="emh-viewer__title"><h2 class="emh-viewer__name" translate="no">${esc(a.file_name)}</h2>
        <span class="emh-viewer__meta"><span class="emh-chip emh-chip--${a.attachment_role === "MAIN" ? "doc" : "plain"}">${a.attachment_role === "MAIN" ? "Main document" : "Additional attachment"}</span> ${sizeLabel(a.file_size)} · <span dir="ltr">${esc(a.mime_type)}</span> ${sigBadge(attStatus(a))}</span></div>
        <nav class="emh-viewer__navs" aria-label="Attachments">${nav(prev, "Previous", "left", "prev")}<span class="emh-viewer__pos">${pos + 1} of ${list.length}</span>${nav(next, "Next", "right", "next")}
          <button class="emh-btn" data-dl="${a.attachment_id}">${icon("download")}Download</button><button class="emh-btn emh-btn--quiet" data-close aria-label="Close">✕</button></nav></header>
      <div class="emh-viewer__body">${body}</div>
      <footer class="emh-viewer__foot">${icon("key")} SHA-256 <code>${a.sha256_hash || "—"}</code></footer></div></div></div></div>`;
    const root = $("#modal-root");
    root.querySelectorAll("[data-view]").forEach((l) => (l.onclick = (e) => { e.preventDefault(); viewer(+l.dataset.view); }));
    root.querySelectorAll("[data-dl]").forEach((b) => (b.onclick = () => download(D.attachments.find((y) => y.attachment_id === +b.dataset.dl))));
    root.querySelectorAll("[data-close]").forEach((b) => (b.onclick = () => (root.innerHTML = "")));
    root.querySelector(".dlg-backdrop").onclick = (e) => { if (e.target.classList.contains("dlg-backdrop")) root.innerHTML = ""; };
    audit("ATTACHMENT_PREVIEW", "ATTACHMENT", a.attachment_id, a.file_name);
    (root.querySelector("a.emh-viewer__nav[rel=next]") || root.querySelector("[data-close]")).focus();
  }
  // left / right arrows move through the attachments of the message (swapped in Arabic, right to left)
  document.addEventListener("keydown", (e) => {
    if (!$("#modal-root .emh-viewer") || !["ArrowLeft", "ArrowRight"].includes(e.key) || /INPUT|TEXTAREA|SELECT/.test(e.target.tagName)) return;
    const fwd = (e.key === "ArrowRight") !== (document.documentElement.dir === "rtl");
    const l = $(`#modal-root a.emh-viewer__nav[rel=${fwd ? "next" : "prev"}]`);
    if (l) { e.preventDefault(); l.click(); }
  });
  // files chosen in the compose dialog, before they are stored (APEX_APPLICATION_TEMP_FILES)
  function readFiles(files) {
    return Promise.all(Array.from(files).map((f) => new Promise((resolve) => {
      const r = new FileReader();
      r.onload = async () => { const buf = r.result; let bin = ""; new Uint8Array(buf).forEach((b) => (bin += String.fromCharCode(b)));
        resolve({ file_name: f.name, mime_type: f.type || TYPES[ext(f.name)] || "application/octet-stream", file_size: f.size, content_b64: btoa(bin), sha256_hash: await sha256(buf) }); };
      r.readAsArrayBuffer(f);
    })));
  }

  // ------------------------------------------------------- compose / send ---
  const POSIX = (p) => p.replace(/\[:alnum:\]/g, "A-Za-z0-9").replace(/\[:space:\]/g, "\\s");
  function dlpCheck(subject, body) {
    const text = body.replace(/<[^>]+>/g, " "), hits = [];
    D.dlp_rules.filter((r) => r.active_flag === "Y").forEach((r) => {
      const re = new RegExp(POSIX(r.match_pattern), "i");
      if ((["SUBJECT", "BOTH"].includes(r.applies_to) && re.test(subject)) || (["BODY", "BOTH"].includes(r.applies_to) && re.test(text))) hits.push(r);
    });
    return hits;
  }
  function composeDialog(pre = {}) {
    const opts = (list, val, key, lbl, blank) => (blank ? `<option value="">${blank}</option>` : "") + list.map((x) => `<option value="${x[key]}" ${String(x[key]) === String(val ?? "") ? "selected" : ""}>${esc(typeof lbl === "function" ? lbl(x) : x[lbl])}</option>`).join("");
    const people = D.employees.filter((e) => e.emp_id !== S.me.emp_id);
    const picker = (id, sel) => `<div class="picker" id="${id}" data-sel="${(sel || []).join(",")}">${(sel || []).map((v) => `<span class="tok" data-v="${v}">${esc(emp(v).full_name)}<button type="button" aria-label="Remove">×</button></span>`).join("")}
      <select aria-label="Add recipient"><option value="">Add a person…</option>${people.map((e) => `<option value="${e.emp_id}">${esc(e.full_name)} · ${esc(e.dept_name)}</option>`).join("")}</select></div>`;
    $("#modal-root").innerHTML = `<div class="dlg-backdrop"><div class="dlg" role="dialog" aria-modal="true" aria-labelledby="dlgt">
      <div class="dlg__head"><h2 class="emh-h2" id="dlgt">${pre.title || "New message"}</h2><button class="emh-btn emh-btn--quiet" data-close aria-label="Close">✕</button></div>
      <form class="dlg__body" id="composeform">
        <div class="emh-field span-4"><label>To</label>${picker("to", pre.to)}</div>
        <div class="emh-field span-4"><label>Cc</label>${picker("cc", pre.cc)}</div>
        <div class="emh-field span-4"><label for="subj">Subject</label><input class="emh-input" id="subj" value="${esc(pre.subject || "")}" required></div>
        <div class="emh-field"><label for="cls">Classification</label><select class="emh-select" id="cls">${opts(D.classifications, pre.cls || "INTERNAL", "class_code", "class_name")}</select></div>
        <div class="emh-field"><label for="cat">Category</label><select class="emh-select" id="cat">${opts(D.categories, pre.cat || "INFO", "category_code", "category_name")}</select></div>
        <div class="emh-field"><label for="prio">Priority</label><select class="emh-select" id="prio">${["LOW", "NORMAL", "HIGH", "URGENT"].map((p) => `<option ${p === (pre.prio || "NORMAL") ? "selected" : ""} value="${p}">${title(p)}</option>`).join("")}</select></div>
        <div class="emh-field"><label for="resp">Response</label><select class="emh-select" id="resp"><option value="N">Not required</option><option value="Y" ${pre.resp === "Y" ? "selected" : ""}>Required (SLA)</option></select></div>
        <div class="emh-field span-2"><label for="proj">Project</label><select class="emh-select" id="proj">${opts(D.projects, pre.proj, "project_id", (p) => p.project_code + " – " + p.project_name, "No project")}</select></div>
        <div class="emh-field span-2"><label for="op">Operation</label><select class="emh-select" id="op">${opts(D.operations, pre.op, "operation_id", (o) => o.operation_code + " – " + o.operation_name, "No operation")}</select></div>
        <div class="emh-field span-4"><label for="body">Message</label><textarea class="emh-textarea" id="body">${esc(pre.body || "")}</textarea></div>
        <div class="emh-field span-2"><label for="maindoc">Main document</label><input type="file" class="emh-input emh-file" id="maindoc"><span class="emh-help">The document this message is about, such as the decision or the change form. A new main document replaces the current one, which stays as an additional attachment.</span></div>
        <div class="emh-field span-2"><label for="addfiles">Additional attachments</label><input type="file" class="emh-input emh-file" id="addfiles" multiple><span class="emh-help">Supporting files. Up to 20 MB each.</span></div>
        <div class="span-4 compose-atts" id="attbox" aria-live="polite"></div>
        <div class="emh-field span-4"><label class="emh-switch"><input type="checkbox" id="signsend" ${pre.sign === "Y" ? "checked" : ""}> Sign when sent</label><span class="emh-help">Adds your EMH signature when the message is delivered (after approval, if it needs one). It covers the text, the details and every attachment.</span></div>
        <div class="span-4" id="policy" aria-live="polite"></div>
      </form>
      <div class="dlg__foot"><span class="emh-help" id="clsHelp"></span><span class="row"><button class="emh-btn" data-close>Discard</button><button class="emh-btn" id="savedraft">Save draft</button><button class="emh-btn emh-btn--primary" id="sendbtn">${icon("send")}Send</button></span></div>
    </div></div>`;
    const root = $("#modal-root");
    root.querySelectorAll(".picker").forEach((pk) => {
      pk.querySelector("select").addEventListener("change", (e) => { const v = +e.target.value; if (!v) return; const sel = pk.dataset.sel ? pk.dataset.sel.split(",").map(Number) : []; if (!sel.includes(v)) sel.push(v); pk.outerHTML = picker(pk.id, sel); wirePickers(); policy(); });
    });
    function wirePickers() {
      root.querySelectorAll(".picker").forEach((pk) => {
        pk.querySelector("select").onchange = (e) => { const v = +e.target.value; if (!v) return; const sel = pk.dataset.sel ? pk.dataset.sel.split(",").map(Number) : []; if (!sel.includes(v)) sel.push(v); pk.outerHTML = picker(pk.id, sel); wirePickers(); policy(); };
        pk.querySelectorAll(".tok button").forEach((b) => (b.onclick = () => { const sel = pk.dataset.sel.split(",").map(Number).filter((x) => x !== +b.parentNode.dataset.v); pk.outerHTML = picker(pk.id, sel); wirePickers(); policy(); }));
      });
    }
    wirePickers();
    function policy() {
      const subj = $("#subj").value, body = $("#body").value, cls = D.classifications.find((c) => c.class_code === $("#cls").value), hits = dlpCheck(subj, body);
      const n = ["to", "cc"].reduce((a, k) => a + ($("#" + k).dataset.sel ? $("#" + k).dataset.sel.split(",").length : 0), 0);
      let h = "";
      if (hits.length) h += `<div class="emh-banner ${hits.some((x) => x.rule_action === "BLOCK") ? "emh-banner--danger" : "emh-banner--warn"}" style="margin:0">Policy check: ${hits.map((x) => esc(x.rule_name) + " (" + title(x.rule_action) + ")").join("; ")}</div>`;
      $("#policy").innerHTML = h;
      $("#clsHelp").textContent = cls.requires_approval === "Y" ? `${cls.class_name}: your manager approves before delivery. Kept ${Math.round(cls.retention_days / 365)} years.` : `${cls.class_name}: delivered immediately. Kept ${Math.round(cls.retention_days / 365)} years.${n >= 25 ? " 25+ recipients need approval." : ""}`;
    }
    ["subj", "body", "cls"].forEach((i) => $("#" + i).addEventListener("input", policy)); policy();
    // attachments of this draft: the files already stored (editing a draft, forwarding) and the ones chosen now
    const pending = (pre.atts || []).map((a) => ({ ...a }));
    function attBox() {
      $("#attbox").innerHTML = pending.length ? `<ul class="emh-attlist">${pending.map((a, i) => `<li class="emh-attlist__item ${a.attachment_role === "MAIN" ? "is-main" : ""}">${fileIcon(a.file_name)}<span class="emh-attlist__name" translate="no">${esc(a.file_name)}</span>
        ${a.attachment_role === "MAIN" ? '<span class="emh-chip emh-chip--doc">Main document</span>' : `<a href="#" class="emh-attlist__act" data-mkmain="${i}">Make main</a>`}<span class="emh-attlist__meta">${sizeLabel(a.file_size)}</span><a href="#" class="emh-attlist__act" data-rmatt="${i}">Remove</a></li>`).join("")}</ul>` : "";
      root.querySelectorAll("[data-mkmain]").forEach((l) => (l.onclick = (e) => { e.preventDefault(); pending.forEach((a, i) => (a.attachment_role = i === +l.dataset.mkmain ? "MAIN" : "ADDITIONAL")); attBox(); }));
      root.querySelectorAll("[data-rmatt]").forEach((l) => (l.onclick = (e) => { e.preventDefault(); pending.splice(+l.dataset.rmatt, 1); attBox(); }));
    }
    const take = async (input, role) => {
      const files = await readFiles(input.files); input.value = "";
      for (const f of files) {
        if (!ALLOWED_EXT.includes(ext(f.file_name))) { toast(`File type .${ext(f.file_name) || "?"} is not allowed.`, "danger"); continue; }
        if (!f.file_size || f.file_size > 20 * 1048576) { toast("File must be between 1 byte and 20 MB.", "danger"); continue; }
        if (role === "MAIN") pending.forEach((a) => (a.attachment_role = "ADDITIONAL"));
        pending.push({ ...f, attachment_role: role });
      }
      attBox();
    };
    $("#maindoc").onchange = (e) => take(e.target, "MAIN");
    $("#addfiles").onchange = (e) => take(e.target, "ADDITIONAL");
    attBox();
    // the same checks as emh_mail_pkg.add_attachment / send_message, before anything is stored
    const attProblem = (sending) => {
      const cls = $("#cls").value, cat = D.categories.find((c) => c.category_code === $("#cat").value);
      if (pending.length && D.classifications.find((c) => c.class_code === cls).allow_attachments === "N") return `Attachments are not permitted for ${cls} messages.`;
      if (sending && cat.main_document_required === "Y" && !pending.some((a) => a.attachment_role === "MAIN")) return "This category needs a main document. Attach it as the main document before sending.";
      return null;
    };
    root.querySelectorAll("[data-close]").forEach((b) => (b.onclick = () => (root.innerHTML = "")));
    $("#savedraft").onclick = () => { const err = attProblem(false); if (err) return toast(err, "danger"); const m = buildMessage(pre, pending); if (m) { root.innerHTML = ""; toast("Draft saved."); go("#mail/DRAFTS"); } };
    $("#sendbtn").onclick = () => { const err = attProblem(true); if (err) return toast(err, "danger"); const m = buildMessage(pre, pending); if (m) { root.innerHTML = ""; sendMessage(m); } };
    $("#subj").focus();
  }
  function buildMessage(pre, pending = []) {
    const to = $("#to").dataset.sel ? $("#to").dataset.sel.split(",").map(Number) : [], cc = $("#cc").dataset.sel ? $("#cc").dataset.sel.split(",").map(Number) : [];
    if (!$("#subj").value.trim()) { toast("Enter a subject before sending.", "danger"); return null; }
    let m = pre.edit_id ? msg(pre.edit_id) : null;
    if (!m) { m = { message_id: nextId++, thread_id: null, parent_message_id: pre.parent || null, sender_emp_id: S.me.emp_id, created_on: new Date().toISOString(), legal_hold: "N" }; m.thread_id = pre.thread || m.message_id; D.messages.unshift(m); }
    Object.assign(m, { subject: $("#subj").value.trim(), body_html: "<p>" + esc($("#body").value).replace(/\n/g, "<br>") + "</p>", class_code: $("#cls").value, category_code: $("#cat").value, priority: $("#prio").value, response_required: $("#resp").value, project_id: +$("#proj").value || null, operation_id: +$("#op").value || null, status: "DRAFT" });
    D.recipients = D.recipients.filter((r) => r.message_id !== m.message_id);
    to.forEach((e) => D.recipients.push({ recipient_id: nextId++, message_id: m.message_id, emp_id: e, recipient_type: "TO", folder: "INBOX", flagged: "N", response_status: "NA" }));
    cc.filter((e) => !to.includes(e)).forEach((e) => D.recipients.push({ recipient_id: nextId++, message_id: m.message_id, emp_id: e, recipient_type: "CC", folder: "INBOX", flagged: "N", response_status: "NA" }));
    m.sign_on_send = $("#signsend").checked ? "Y" : "N";
    D.attachments = D.attachments.filter((a) => a.message_id !== m.message_id);
    pending.forEach((a) => D.attachments.push({ ...a, attachment_id: a.message_id === m.message_id && a.attachment_id ? a.attachment_id : nextId++, message_id: m.message_id, created_on: a.created_on || new Date().toISOString().slice(0, 16) }));
    return m;
  }
  function sendMessage(m) {   // mirrors emh_mail_pkg.send_message
    const rc = recipientsOf(m);
    if (!rc.length) { toast("Add at least one recipient before sending.", "danger"); go("#mail/DRAFTS"); return; }
    const hits = dlpCheck(m.subject, m.body_html);
    D.violations = D.violations.filter((v) => !(v.message_id === m.message_id && v.review_status === "OPEN"));
    hits.forEach((h) => D.violations.unshift({ violation_id: nextId++, message_id: m.message_id, ref_no: null, subject: m.subject, message_status: "", sender_name: S.me.full_name, sender_dept: S.me.dept_name, rule_name: h.rule_name, severity: h.severity, action_taken: h.rule_action, matched_text: "****", detected_on: new Date().toISOString(), review_status: "OPEN" }));
    if (hits.some((h) => h.rule_action === "BLOCK")) {
      m.status = "BLOCKED"; audit("MAIL_BLOCKED", "MESSAGE", m.message_id, "Blocked by DLP policy");
      D.employees.filter((e) => hasRole("GOV_OFFICER", e) && !(e.roles || "").includes("ADMIN")).forEach((e) => notify(e.emp_id, "POLICY_VIOLATION", "Message blocked by DLP: " + m.subject, "#governance"));
      toast("Not sent: the message contains data that policy does not allow (" + hits.filter((h) => h.rule_action === "BLOCK").map((h) => h.rule_name).join(", ") + ").", "danger");
      S.selected = m.message_id; go("#mail/SENT"); return;
    }
    const cls = D.classifications.find((c) => c.class_code === m.class_code);
    let reason = cls.requires_approval === "Y" ? `Classification ${m.class_code} requires approval` : hits.some((h) => h.rule_action === "REQUIRE_APPROVAL") ? "Content matched a DLP rule that requires approval" : rc.length >= 25 ? `Broadcast to ${rc.length} recipients` : null;
    if (reason) {
      const approver = resolveApprover(S.me);
      m.status = "PENDING_APPROVAL";
      D.approvals.unshift({ approval_id: nextId++, message_id: m.message_id, step_no: 1, approver_emp_id: approver.emp_id, approver_name: approver.full_name, delegate_emp_id: null, reason, decision: "PENDING", requested_on: new Date().toISOString(), waiting_hours: 0, subject: m.subject, class_code: m.class_code, priority: m.priority, sender_emp_id: S.me.emp_id, sender_name: S.me.full_name, sender_dept: S.me.dept_name, recipient_count: rc.length, violation_count: hits.length });
      notify(approver.emp_id, "APPROVAL_REQUEST", "Approval needed: " + m.subject, "#approvals");
      audit("APPROVAL_REQUESTED", "MESSAGE", m.message_id, reason);
      toast(`Sent for approval to ${approver.full_name}. Recipients get it once it's approved.`, "warn");
      S.selected = m.message_id; go("#mail/SENT"); return;
    }
    release(m); toast(`Sent as ${m.ref_no}.`); S.selected = m.message_id; go("#mail/SENT");
  }
  function resolveApprover(e) { const mgr = e.manager_emp_id ? emp(e.manager_emp_id) : D.employees.find((x) => hasRole("GOV_OFFICER", x)); return mgr; }
  function release(m) {
    const year = new Date().getFullYear(), seq = Math.max(...D.messages.filter((x) => x.ref_no).map((x) => +x.ref_no.slice(-6))) + 1;
    m.ref_no = m.ref_no || `EMH-${year}-${String(seq).padStart(6, "0")}`; m.status = "SENT"; m.sent_on = new Date().toISOString();
    const cat = D.categories.find((c) => c.category_code === m.category_code), op = m.operation_id && oper(m.operation_id);
    if (m.response_required === "Y") m.response_due_on = new Date(Date.now() + ((op && op.sla_hours) || cat.default_sla_hours || 48) * 36e5).toISOString();
    recipientsOf(m).forEach((r) => { r.delivered_on = m.sent_on; r.response_status = m.response_required === "Y" && r.recipient_type === "TO" ? "PENDING" : "NA"; notify(r.emp_id, "NEW_MAIL", emp(m.sender_emp_id).full_name + ": " + m.subject, "#mail/INBOX"); });
    if (m.parent_message_id) D.recipients.filter((r) => r.message_id === m.parent_message_id && r.emp_id === m.sender_emp_id && ["PENDING", "ACKNOWLEDGED", "OVERDUE"].includes(r.response_status)).forEach((r) => { r.response_status = "RESPONDED"; r.responded_on = m.sent_on; });
    audit("MAIL_SENT", "MESSAGE", m.message_id, m.ref_no + " class=" + m.class_code);
    if (m.sign_on_send === "Y") signMessage(m, "AUTHOR").then(render);   // emh_sign_pkg.seal_on_release
  }

  // --------------------------------------------------------- mail actions ---
  function action(act, id) {
    const m = msg(id), r = D.recipients.find((x) => x.message_id === id && x.emp_id === S.me.emp_id);
    const quote = `\n\n----- ${m.ref_no} from ${emp(m.sender_emp_id).full_name} -----\n` + (m.body_html || "").replace(/<br>/g, "\n").replace(/<[^>]+>/g, "");
    switch (act) {
      case "reply": case "replyall": {
        const others = act === "replyall" ? recipientsOf(m).filter((x) => x.recipient_type !== "BCC" && x.emp_id !== S.me.emp_id).map((x) => x.emp_id) : [];
        const to = [m.sender_emp_id, ...others].filter((x, i, a) => x !== S.me.emp_id && a.indexOf(x) === i);
        return composeDialog({ title: "Reply", to, subject: /^re:/i.test(m.subject) ? m.subject : "RE: " + m.subject, cls: m.class_code, proj: m.project_id, op: m.operation_id, parent: m.message_id, thread: m.thread_id, body: quote });
      }
      case "forward":
        audit("MAIL_FORWARD_DRAFT", "MESSAGE", id, "");
        return composeDialog({ title: "Forward", subject: /^fw:/i.test(m.subject) ? m.subject : "FW: " + m.subject, cls: m.class_code, prio: m.priority, proj: m.project_id, op: m.operation_id, parent: m.message_id, thread: m.thread_id, body: quote, atts: attsOf(id).map(({ attachment_id, message_id, ...a }) => a) });
      case "edit":
        return composeDialog({ title: "Edit and send", edit_id: id, to: recipientsOf(m).filter((x) => x.recipient_type === "TO").map((x) => x.emp_id), cc: recipientsOf(m).filter((x) => x.recipient_type === "CC").map((x) => x.emp_id), subject: m.subject, cls: m.class_code, cat: m.category_code, prio: m.priority, proj: m.project_id, op: m.operation_id, resp: m.response_required, body: (m.body_html || "").replace(/<[^>]+>/g, ""), atts: attsOf(id), sign: m.sign_on_send });
      case "ack": r.response_status = "ACKNOWLEDGED"; r.responded_on = new Date().toISOString(); audit("MAIL_ACKNOWLEDGED", "MESSAGE", id); toast("Acknowledged. The sender can see it."); break;
      case "flag": r.flagged = r.flagged === "Y" ? "N" : "Y"; break;
      case "archive": r.folder = "ARCHIVE"; toast("Moved to Archive."); S.selected = null; break;
      case "trash": r.folder = "TRASH"; toast("Moved to Deleted. Retention rules still apply."); S.selected = null; break;
      case "recall":
        if (recipientsOf(m).some((x) => x.read_on)) { toast("Recall is not possible: a recipient already opened it.", "danger"); break; }
        m.status = "RECALLED"; recipientsOf(m).forEach((x) => notify(x.emp_id, "RECALL", `Message ${m.ref_no} was recalled by the sender.`)); audit("MAIL_RECALLED", "MESSAGE", id, m.ref_no); toast(`Recalled ${m.ref_no}. Nobody had opened it.`); break;
      case "task": return taskDialog(m);
    }
    render();
  }
  function taskDialog(m) {
    const assignees = D.employees;
    $("#modal-root").innerHTML = `<div class="dlg-backdrop"><div class="dlg dlg--sm" role="dialog" aria-modal="true" aria-labelledby="tdt">
      <div class="dlg__head"><h2 class="emh-h2" id="tdt">Create task from ${m.ref_no}</h2><button class="emh-btn emh-btn--quiet" data-close aria-label="Close">✕</button></div>
      <div class="dlg__body"><div class="emh-field span-4"><label for="tt">Task</label><input class="emh-input" id="tt" value="${esc(m.subject.replace(/^(re|fw): /i, ""))}"></div>
      <div class="emh-field span-2"><label for="ta">Assign to</label><select class="emh-select" id="ta">${assignees.map((e) => `<option value="${e.emp_id}" ${e.emp_id === S.me.emp_id ? "selected" : ""}>${esc(e.full_name)}</option>`).join("")}</select></div>
      <div class="emh-field span-2"><label for="td">Due</label><input type="date" class="emh-input" id="td" value="${new Date(Date.now() + 3 * 864e5).toISOString().slice(0, 10)}"></div>
      <p class="emh-help span-4">The task is filed under ${m.project_id ? proj(m.project_id).project_code : "no project"}${m.operation_id ? " / " + oper(m.operation_id).operation_code : ""}, the same as the message.</p></div>
      <div class="dlg__foot"><span></span><span class="row"><button class="emh-btn" data-close>Cancel</button><button class="emh-btn emh-btn--primary" id="tsave">Create task</button></span></div></div></div>`;
    $("#modal-root").querySelectorAll("[data-close]").forEach((b) => (b.onclick = () => ($("#modal-root").innerHTML = "")));
    $("#tsave").onclick = () => {
      const a = +$("#ta").value, t = { task_id: nextId++, title: $("#tt").value, status: "OPEN", priority: m.priority, due_date: $("#td").value, is_overdue: "N", assignee_emp_id: a, assignee_name: emp(a).full_name, assigned_by_emp_id: S.me.emp_id, assigned_by_name: S.me.full_name, project_id: m.project_id, project_code: m.project_id ? proj(m.project_id).project_code : null, operation_id: m.operation_id, operation_code: m.operation_id ? oper(m.operation_id).operation_code : null, source_message_id: m.message_id, source_ref_no: m.ref_no };
      D.tasks.unshift(t); notify(a, "TASK_ASSIGNED", "New task: " + t.title, "#tasks"); audit("TASK_CREATED", "TASK", t.task_id, "from message " + m.ref_no);
      $("#modal-root").innerHTML = ""; toast(`Task created for ${emp(a).full_name}.`); render();
    };
  }

  // A task without a message, in a project or an operation (emh_ops_pkg.create_task).
  function newTaskDialog(ctx = {}) {
    const openP = D.projects.filter((p) => ["PLANNED", "ACTIVE", "ON_HOLD"].includes(p.status) && canAddTask(p.project_id, null));
    const openO = D.operations.filter((o) => !["COMPLETED", "CANCELLED"].includes(o.status) && canAddTask(o.project_id, o.operation_id));
    const startP = ctx.operation_id ? (oper(ctx.operation_id).project_id || "") : (ctx.project_id || "");
    $("#modal-root").innerHTML = `<div class="dlg-backdrop"><div class="dlg dlg--sm" role="dialog" aria-modal="true" aria-labelledby="ntt">
      <div class="dlg__head"><h2 class="emh-h2" id="ntt">New task</h2><button class="emh-btn emh-btn--quiet" data-close aria-label="Close">✕</button></div>
      <div class="dlg__body">
      <div class="emh-field span-2"><label for="np">Project</label><select class="emh-select" id="np"><option value="">- No project -</option>${openP.map((p) => `<option value="${p.project_id}" ${p.project_id === +startP ? "selected" : ""}>${p.project_code} - ${esc(p.project_name)}</option>`).join("")}</select></div>
      <div class="emh-field span-2"><label for="no">Operation</label><select class="emh-select" id="no"></select></div>
      <div class="emh-field span-4"><label for="nt">Task</label><input class="emh-input" id="nt" maxlength="300" placeholder="What needs to be done"></div>
      <div class="emh-field span-4"><label for="nd">Details</label><textarea class="emh-textarea" id="nd" style="min-height:80px"></textarea></div>
      <div class="emh-field span-2"><label for="na">Assign to</label><select class="emh-select" id="na"></select></div>
      <div class="emh-field"><label for="npr">Priority</label><select class="emh-select" id="npr">${["LOW", "NORMAL", "HIGH", "URGENT"].map((v) => `<option value="${v}" ${v === "NORMAL" ? "selected" : ""}>${title(v)}</option>`).join("")}</select></div>
      <div class="emh-field"><label for="ndue">Due</label><input type="date" class="emh-input" id="ndue" min="${new Date().toISOString().slice(0, 10)}"></div>
      <p class="emh-help span-4" id="nhelp"></p></div>
      <div class="dlg__foot"><span></span><span class="row"><button class="emh-btn" data-close>Cancel</button><button class="emh-btn emh-btn--primary" id="nsave">Add task</button></span></div></div></div>`;
    const fillOps = (keep) => {
      const pid = +$("#np").value || null, ops = openO.filter((o) => !pid || o.project_id === pid);
      $("#no").innerHTML = `<option value="">- No operation -</option>` + ops.map((o) => `<option value="${o.operation_id}" ${o.operation_id === keep ? "selected" : ""}>${o.operation_code} - ${esc(o.operation_name)}</option>`).join("");
    };
    const fillPeople = () => {
      const pid = +$("#np").value || null, oid = +$("#no").value || null, before = +$("#na").value;
      const people = pid || oid ? D.employees.filter((e) => worksOn(oid ? oper(oid).project_id : pid, oid, e.emp_id)) : [];
      $("#na").innerHTML = `<option value="">- Select -</option>` + people.map((e) => `<option value="${e.emp_id}" ${e.emp_id === before ? "selected" : ""}>${esc(e.full_name)} - ${esc(e.dept_name)}</option>`).join("");
      $("#nhelp").textContent = oid ? `People who work on ${oper(oid).operation_code}: its owner, its department and its project team.` : pid ? `People who work on ${proj(pid).project_code}: its PM, leads and members.` : "Choose the project or the operation first.";
    };
    fillOps(ctx.operation_id || null); fillPeople();
    $("#np").onchange = () => { fillOps(null); fillPeople(); };
    $("#no").onchange = fillPeople;
    $("#modal-root").querySelectorAll("[data-close]").forEach((b) => (b.onclick = () => ($("#modal-root").innerHTML = "")));
    $("#nt").focus();
    $("#nsave").onclick = () => {
      const oid = +$("#no").value || null, pid = oid ? (oper(oid).project_id || null) : (+$("#np").value || null), a = +$("#na").value, due = $("#ndue").value;
      if (!pid && !oid) return toast("Choose the project or the operation the task belongs to.", "danger");
      if (!$("#nt").value.trim()) return toast("Write what the task is.", "danger");
      if (!a || !worksOn(pid, oid, a)) return toast("Choose who does it. Only people who work on it can take it.", "danger");
      if (due && due < new Date().toISOString().slice(0, 10)) return toast("The due date cannot be in the past.", "danger");
      const t = { task_id: nextId++, title: $("#nt").value.trim(), description: $("#nd").value.trim() || null, status: "OPEN", priority: $("#npr").value, due_date: due || null, is_overdue: "N",
        assignee_emp_id: a, assignee_name: emp(a).full_name, assigned_by_emp_id: S.me.emp_id, assigned_by_name: S.me.full_name,
        project_id: pid, project_code: pid ? proj(pid).project_code : null, operation_id: oid, operation_code: oid ? oper(oid).operation_code : null,
        source_message_id: null, source_ref_no: null };
      D.tasks.unshift(t);
      if (pid) proj(pid).open_tasks++;
      if (oid) oper(oid).open_tasks++;
      notify(a, "TASK_ASSIGNED", "New task: " + t.title, "#tasks");
      audit("TASK_CREATED", "TASK", t.task_id, `without a message, project ${pid || "-"}, operation ${oid || "-"}`);
      $("#modal-root").innerHTML = ""; toast(`Task added for ${emp(a).full_name}. They have been told.`); render();
    };
  }

  // ------------------------------------------------------------ approvals ---
  function approvals() {
    const mine = myApprovals(), decided = D.approvals.filter((a) => a.decision !== "PENDING" && (a.approver_emp_id === S.me.emp_id || a.sender_emp_id === S.me.emp_id)), sent = D.approvals.filter((a) => a.decision === "PENDING" && a.sender_emp_id === S.me.emp_id);
    const row = (a, actions) => `<tr><td>${chip(a.class_code)}</td><td><a href="#" data-open="${a.message_id}"><b>${esc(a.subject)}</b></a><div class="emh-muted" style="font-size:.8rem">${esc(a.reason)}</div></td><td>${esc(a.sender_name)}<div class="emh-muted" style="font-size:.8rem">${esc(a.sender_dept)}</div></td><td class="is-num">${a.recipient_count}</td><td class="is-num">${Math.max(0, Math.round((NOW - d(a.requested_on)) / 36e5))} h</td><td>${actions ? `<span class="row"><button class="emh-btn emh-btn--primary" data-approve="${a.approval_id}">Approve</button><button class="emh-btn emh-btn--danger" data-reject="${a.approval_id}">Return</button></span>` : chip(a.decision)}</td></tr>`;
    const tbl = (rows, actions, empty) => rows.length ? `<table class="emh-table"><thead><tr><th>Class</th><th>Message</th><th>From</th><th class="is-num">Recipients</th><th class="is-num">Waiting</th><th>${actions ? "Decision" : "Status"}</th></tr></thead><tbody>${rows.map((a) => row(a, actions)).join("")}</tbody></table>` : `<div class="empty">${empty}</div>`;
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Approvals</h1><p>Classified mail, policy matches and broadcasts wait here until someone other than the sender approves them.</p></div></div>
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Waiting for my decision</h2><span class="emh-muted">${mine.length}</span></div><div class="emh-panel__body--flush">${tbl(mine, true, "Nothing is waiting for your approval.")}</div></section>
      <div class="grid-2"><section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">My messages in approval</h2></div><div class="emh-panel__body--flush">${tbl(sent, false, "None of your messages are waiting.")}</div></section>
      <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Recently decided</h2></div><div class="emh-panel__body--flush">${tbl(decided.slice(0, 8), false, "No decisions yet.")}</div></section></div>`;
  }
  function decide(id, approve) {
    const a = D.approvals.find((x) => x.approval_id === id), m = msg(a.message_id);
    const finish = (comment) => {
      a.decision = approve ? "APPROVED" : "REJECTED"; a.decision_comment = comment; a.decided_on = new Date().toISOString();
      if (approve) { release(m); notify(m.sender_emp_id, "APPROVAL_DECISION", `Your message ${m.ref_no} was approved and delivered.`, "#mail/SENT"); toast(`Approved. ${m.ref_no} delivered to ${recipientsOf(m).length} recipient(s).`); audit("APPROVAL_APPROVED", "MESSAGE", m.message_id, comment); }
      else { m.status = "REJECTED"; notify(m.sender_emp_id, "APPROVAL_DECISION", "Returned: " + m.subject + " – " + comment, "#mail/DRAFTS"); toast("Returned to the sender with your comment."); audit("APPROVAL_REJECTED", "MESSAGE", m.message_id, comment); }
      $("#modal-root").innerHTML = ""; render();
    };
    if (approve) return finish(null);
    $("#modal-root").innerHTML = `<div class="dlg-backdrop"><div class="dlg dlg--sm" role="dialog" aria-modal="true" aria-labelledby="rjt"><div class="dlg__head"><h2 class="emh-h2" id="rjt">Return to sender</h2><button class="emh-btn emh-btn--quiet" data-close aria-label="Close">✕</button></div>
      <div class="dlg__body"><div class="emh-field span-4"><label for="rc">What should the sender change?</label><textarea class="emh-textarea" style="min-height:110px" id="rc"></textarea><span class="emh-help">Required. The sender sees this comment.</span></div></div>
      <div class="dlg__foot"><span></span><span class="row"><button class="emh-btn" data-close>Cancel</button><button class="emh-btn emh-btn--danger" id="rjok">Return message</button></span></div></div></div>`;
    $("#modal-root").querySelectorAll("[data-close]").forEach((b) => (b.onclick = () => ($("#modal-root").innerHTML = "")));
    $("#rjok").onclick = () => { const c = $("#rc").value.trim(); if (!c) return toast("Add a comment so the sender knows what to fix.", "danger"); finish(c); };
  }

  // ------------------------------------------------- projects / operations ---
  function projects() {
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Projects</h1><p>Each project collects its correspondence, open responses and action items in one workspace.</p></div></div>
    <div class="emh-tiles">${D.projects.map((p) => `<a class="emh-tile" href="#project/${p.project_id}">
      <div class="row" style="justify-content:space-between"><span class="emh-tile__code">${p.project_code}</span><span class="row">${chip(p.health, title(p.health))}${chip("x", title(p.status))}</span></div>
      <div class="emh-tile__title">${esc(p.project_name)}</div>
      <div class="emh-muted" style="font-size:.85rem">PM ${esc(p.pm_name)} · ${esc(p.dept_name)}</div>
      <div><div class="row" style="justify-content:space-between;font-size:.8rem;margin-bottom:.3rem"><span class="emh-muted">Progress</span><b class="emh-num">${p.progress_pct}%</b></div><div class="emh-progress"><i style="width:${p.progress_pct}%"></i></div></div>
      <div class="emh-tile__facts"><div><b>${p.mail_30d}</b><span>mail, 30 days</span></div><div><b style="${p.overdue_responses ? "color:var(--emh-danger)" : ""}">${p.overdue_responses}</b><span>overdue</span></div><div><b>${p.open_tasks}</b><span>open tasks</span></div></div></a>`).join("")}</div>`;
  }
  function workspace(kind, id) {
    const isP = kind === "project", x = isP ? proj(id) : oper(id); if (!x) return "<div class='empty'>Not found.</div>";
    const key = isP ? "project_id" : "operation_id";
    const mails = D.messages.filter((m) => m[key] === id && m.status === "SENT" && (hasRole("AUDITOR") || hasRole("GOV_OFFICER") || m.class_code !== "RESTRICTED")).sort((a, b) => d(b.sent_on) - d(a.sent_on));
    const tasks = D.tasks.filter((t) => t[key] === id);
    const pending = D.recipients.filter((r) => mails.some((m) => m.message_id === r.message_id) && ["PENDING", "OVERDUE"].includes(r.response_status));
    const tab = S.tab || "mail";
    return `<div class="emh-pagehead"><div><span class="emh-ref" style="font-size:1rem">${isP ? x.project_code : x.operation_code}</span>
      <h1 class="emh-h1">${esc(isP ? x.project_name : x.operation_name)}</h1>
      <p>${isP ? `PM ${esc(x.pm_name)} · ${esc(x.dept_name)} · ${x.member_count} members` : `${title(x.operation_type)} operation owned by ${esc(x.owner_name)} · SLA ${x.sla_hours ?? "—"} h`}</p></div>
      <span class="row">${isP ? chip(x.health, "Health " + title(x.health)) : ""}${chip("x", title(x.status))}<button class="emh-btn emh-btn--primary" id="wsnew">${icon("plus")}Message about this ${kind}</button></span></div>
    <div class="emh-strip" style="margin-bottom:1rem">
      <div class="emh-strip__item"><div class="emh-strip__value">${mails.length}</div><div class="emh-strip__label">Messages filed</div></div>
      <div class="emh-strip__item ${pending.some((p) => p.response_status === "OVERDUE") ? "emh-strip__item--alert" : ""}"><div class="emh-strip__value">${pending.filter((p) => p.response_status === "OVERDUE").length}</div><div class="emh-strip__label">Overdue responses</div></div>
      <div class="emh-strip__item"><div class="emh-strip__value">${pending.filter((p) => p.response_status === "PENDING").length}</div><div class="emh-strip__label">Responses due</div></div>
      <div class="emh-strip__item"><div class="emh-strip__value">${tasks.filter((t) => !["DONE", "CANCELLED"].includes(t.status)).length}</div><div class="emh-strip__label">Open tasks</div></div>
      ${isP ? `<div class="emh-strip__item"><div class="emh-strip__value">${x.progress_pct}%</div><div class="emh-strip__label">Delivery progress</div></div>` : ""}
    </div>
    <div class="tabs" role="tablist"><a class="${tab === "mail" ? "is-active" : ""}" data-tab="mail" role="tab">Correspondence</a><a class="${tab === "resp" ? "is-active" : ""}" data-tab="resp" role="tab">Open responses</a><a class="${tab === "tasks" ? "is-active" : ""}" data-tab="tasks" role="tab">Tasks</a></div>
    <section class="emh-panel"><div class="emh-panel__body--flush">
    ${tab === "mail" ? `<table class="emh-table"><thead><tr><th>Reference</th><th>Subject</th><th>From</th><th>Class</th><th>Sent</th></tr></thead><tbody>${mails.slice(0, 40).map((m) => `<tr><td><a href="#" data-open="${m.message_id}" class="emh-ref">${m.ref_no}</a></td><td>${esc(m.subject)}</td><td>${esc(emp(m.sender_emp_id).full_name)}</td><td>${chip(m.class_code)}</td><td class="emh-num">${fullDate(m.sent_on)}</td></tr>`).join("") || '<tr><td colspan="5" class="empty">No correspondence filed yet.</td></tr>'}</tbody></table>` : ""}
    ${tab === "resp" ? `<table class="emh-table"><thead><tr><th>Reference</th><th>Waiting for</th><th>Status</th><th>Due</th></tr></thead><tbody>${pending.map((r) => { const m = msg(r.message_id); return `<tr><td><span class="emh-ref">${m.ref_no}</span> ${esc(m.subject)}</td><td>${esc(emp(r.emp_id).full_name)}</td><td>${chip(r.response_status)}</td><td class="emh-num">${fullDate(m.response_due_on)}</td></tr>`; }).join("") || '<tr><td colspan="4" class="empty">Every request has been answered.</td></tr>'}</tbody></table>` : ""}
    ${tab === "tasks" ? taskTable(tasks) : ""}
    </div></section>
    ${tab === "tasks" && canAddTask(isP ? id : null, isP ? null : id) && (isP ? !["CLOSED", "CANCELLED"].includes(x.status) : !["COMPLETED", "CANCELLED"].includes(x.status)) ? `<p class="row" style="margin-top:.75rem"><button class="emh-btn emh-btn--primary" id="wstask">${icon("plus")}Add task</button><span class="emh-muted" style="font-size:.85rem">No message needed. Only people who work on this ${kind} can take it.</span></p>` : ""}`;
  }
  const taskTable = (tasks) => `<table class="emh-table"><thead><tr><th>Task</th><th>Assignee</th><th>Status</th><th>Due</th><th>Source</th></tr></thead><tbody>${tasks.map((t) => `<tr><td>${esc(t.title)}</td><td>${esc(t.assignee_name)}</td><td>${chip(t.status)}</td><td class="emh-num" style="${t.is_overdue === "Y" ? "color:var(--emh-danger);font-weight:600" : ""}">${t.due_date ? new Date(t.due_date).toLocaleDateString(EMH_I18N.locale()) : "—"}</td><td>${t.source_ref_no ? `<a href="#" data-open="${t.source_message_id}" class="emh-ref">${t.source_ref_no}</a>` : "—"}</td></tr>`).join("") || '<tr><td colspan="5" class="empty">No tasks yet. Add one here or create one from a message.</td></tr>'}</tbody></table>`;
  function operations() {
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Operations</h1><p>Running business operations and the correspondence that drives them.</p></div></div>
    <section class="emh-panel"><div class="emh-panel__body--flush"><table class="emh-table"><thead><tr><th>Code</th><th>Operation</th><th>Type</th><th>Owner</th><th>Status</th><th class="is-num">SLA (h)</th><th class="is-num">Messages</th><th class="is-num">Overdue</th><th class="is-num">Open tasks</th></tr></thead><tbody>
    ${D.operations.map((o) => `<tr data-href="#operation/${o.operation_id}" style="cursor:pointer"><td class="emh-ref">${o.operation_code}</td><td>${esc(o.operation_name)}${o.project_code ? ` <span class="emh-ctx">${o.project_code}</span>` : ""}</td><td>${title(o.operation_type)}</td><td>${esc(o.owner_name)}</td><td>${chip(o.status === "BLOCKED" ? "RED" : "x", title(o.status))}</td><td class="is-num">${o.sla_hours ?? "—"}</td><td class="is-num">${o.mail_total}</td><td class="is-num" style="${o.overdue_responses ? "color:var(--emh-danger);font-weight:600" : ""}">${o.overdue_responses}</td><td class="is-num">${o.open_tasks}</td></tr>`).join("")}
    </tbody></table></div></section>`;
  }

  // ---------------------------------------------------------------- tasks ---
  function tasks() {
    const mine = D.tasks.filter((t) => t.assignee_emp_id === S.me.emp_id || t.assigned_by_emp_id === S.me.emp_id);
    const cols = [["OPEN", "To do"], ["IN_PROGRESS", "In progress"], ["BLOCKED", "Blocked"], ["DONE", "Done"]];
    const next = { OPEN: "IN_PROGRESS", IN_PROGRESS: "DONE", BLOCKED: "IN_PROGRESS" };
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">My tasks</h1><p>Action items assigned to you or by you. They start from a message or are added to a project or an operation.</p></div><button class="emh-btn emh-btn--primary" id="newtask">${icon("plus")}New task</button></div>
    <div class="emh-board">${cols.map(([k, l]) => { const ts = mine.filter((t) => t.status === k); return `<section class="emh-board__col" aria-label="${l}"><h3>${l}<span class="emh-muted emh-num">${ts.length}</span></h3>
      ${ts.map((t) => `<div class="emh-task ${t.is_overdue === "Y" && k !== "DONE" ? "is-overdue" : ""}"><div class="emh-task__title">${esc(t.title)}</div>
        <div class="emh-task__meta"><span>${t.project_code || t.operation_code || "General"}</span><span>${t.due_date ? "Due " + new Date(t.due_date).toLocaleDateString(EMH_I18N.locale(), { day: "numeric", month: "short" }) : ""}</span></div>
        <div class="emh-task__meta" style="margin-top:.35rem"><span>${t.assignee_emp_id === S.me.emp_id ? "From " + esc(t.assigned_by_name) : "For " + esc(t.assignee_name)}</span>${next[k] && t.assignee_emp_id === S.me.emp_id ? `<button class="emh-btn emh-btn--quiet" style="height:1.6rem;padding:0 .4rem" data-taskmove="${t.task_id}" data-to="${next[k]}">${next[k] === "DONE" ? "Mark done" : "Start"}</button>` : ""}</div></div>`).join("") || '<p class="emh-muted" style="font-size:.8rem;margin:.3rem">Nothing here.</p>'}</section>`; }).join("")}</div>`;
  }

  // ------------------------------------------------------- governance etc ---
  function governance() {
    const tab = S.tab || "viol";
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Governance center</h1><p>Policy findings, data-loss-prevention rules, classifications, mail categories and legal holds.</p></div></div>
    <div class="tabs" role="tablist"><a data-tab="viol" class="${tab === "viol" ? "is-active" : ""}">Policy findings</a><a data-tab="rules" class="${tab === "rules" ? "is-active" : ""}">DLP rules</a><a data-tab="cls" class="${tab === "cls" ? "is-active" : ""}">Classifications</a><a data-tab="cat" class="${tab === "cat" ? "is-active" : ""}">Mail categories</a><a data-tab="hold" class="${tab === "hold" ? "is-active" : ""}">Legal holds</a></div>
    <section class="emh-panel"><div class="emh-panel__body--flush">
    ${tab === "viol" ? `<table class="emh-table"><thead><tr><th>Detected</th><th>Rule</th><th>Severity</th><th>Action</th><th>Message</th><th>Sender</th><th>Matched (masked)</th><th>Review</th></tr></thead><tbody>${D.violations.map((v) => `<tr><td class="emh-num">${fullDate(v.detected_on)}</td><td>${esc(v.rule_name)}</td><td>${chip(v.severity)}</td><td>${chip(v.action_taken === "BLOCK" ? "BLOCKED" : "PENDING", title(v.action_taken))}</td><td>${esc(v.subject)}</td><td>${esc(v.sender_name)}</td><td><code>${esc(v.matched_text)}</code></td><td>${v.review_status === "OPEN" && hasRole("GOV_OFFICER") ? `<span class="row"><button class="emh-btn" data-review="${v.violation_id}" data-st="CONFIRMED">Confirm</button><button class="emh-btn emh-btn--quiet" data-review="${v.violation_id}" data-st="FALSE_POSITIVE">False positive</button></span>` : chip(v.review_status === "OPEN" ? "PENDING" : "MET", title(v.review_status))}</td></tr>`).join("") || '<tr><td colspan="8" class="empty">No findings.</td></tr>'}</tbody></table>` : ""}
    ${tab === "rules" ? `<table class="emh-table"><thead><tr><th>Rule</th><th>Pattern (POSIX regex)</th><th>Scope</th><th>Action</th><th>Severity</th><th>Active</th></tr></thead><tbody>${D.dlp_rules.map((r) => `<tr><td><b>${esc(r.rule_name)}</b></td><td><code style="font-size:.78rem">${esc(r.match_pattern)}</code></td><td>${title(r.applies_to)}</td><td>${chip(r.rule_action === "BLOCK" ? "BLOCKED" : r.rule_action === "WARN" ? "x" : "PENDING", title(r.rule_action))}</td><td>${chip(r.severity)}</td><td>${r.active_flag === "Y" ? "Yes" : "No"}</td></tr>`).join("")}</tbody></table>` : ""}
    ${tab === "cls" ? `<table class="emh-table"><thead><tr><th>Classification</th><th>Approval before delivery</th><th>Forwarding</th><th>Attachments</th><th class="is-num">Retention</th></tr></thead><tbody>${D.classifications.map((c) => `<tr><td>${chip(c.class_code, c.class_name)}</td><td>${c.requires_approval === "Y" ? "Required" : "No"}</td><td>${c.allow_forward === "Y" ? "Allowed" : "Blocked"}</td><td>${c.allow_attachments === "Y" ? "Allowed" : "Blocked"}</td><td class="is-num">${Math.round(c.retention_days / 365)} years</td></tr>`).join("")}</tbody></table>` : ""}
    ${tab === "cat" ? `<table class="emh-table"><thead><tr><th>Category</th><th>Code</th><th class="is-num">Standard reply time (hours)</th><th>Main document required</th></tr></thead><tbody>${D.categories.map((c) => `<tr><td><b>${esc(c.category_name)}</b></td><td><code>${c.category_code}</code></td><td class="is-num">${c.default_sla_hours ?? "—"}</td><td><label class="emh-switch"><input type="checkbox" data-mdr="${c.category_code}" ${c.main_document_required === "Y" ? "checked" : ""} ${hasRole("GOV_OFFICER") ? "" : "disabled"}> ${c.main_document_required === "Y" ? "Required" : "No"}</label></td></tr>`).join("")}</tbody></table>` : ""}
    ${tab === "hold" ? `<table class="emh-table"><thead><tr><th>Reference</th><th>Subject</th><th>Class</th><th>Sender</th><th>Status</th></tr></thead><tbody>${D.messages.filter((m) => m.legal_hold === "Y").map((m) => `<tr><td class="emh-ref">${m.ref_no || "—"}</td><td>${esc(m.subject)}</td><td>${chip(m.class_code)}</td><td>${esc(emp(m.sender_emp_id).full_name)}</td><td>${chip(m.status)}</td></tr>`).join("")}</tbody></table>` : ""}
    </div></section>`;
  }
  function reports() {
    const rows = D.sla_by_dept;
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Reports</h1><p>Interactive reports in the APEX app support saved views, filters, charts and CSV/PDF download. These are the published defaults.</p></div><button class="emh-btn" id="csv">Download SLA report (CSV)</button></div>
    <div class="grid-2" style="margin-top:0"><section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Response SLA by department</h2></div><div class="emh-panel__body--flush"><table class="emh-table"><thead><tr><th>Department</th><th class="is-num">Requests</th><th class="is-num">On time</th><th class="is-num">Avg. hours to answer</th></tr></thead><tbody>${rows.map((r) => `<tr><td>${esc(r.dept_name)}</td><td class="is-num">${r.total}</td><td class="is-num">${r.met_pct ?? "—"}%</td><td class="is-num">${r.avg_hours}</td></tr>`).join("")}</tbody></table></div></section>
    <section class="emh-panel"><div class="emh-panel__head"><h2 class="emh-h2">Mail by project</h2></div><div class="emh-panel__body">${bars(D.projects.map((p) => ({ k: p.project_code + " " + p.project_name, v: p.mail_total })), "k", "v", "var(--emh-chart-1)")}</div></section></div>
    <section class="emh-panel" style="margin-top:1rem"><div class="emh-panel__head"><h2 class="emh-h2">Operations correspondence</h2></div><div class="emh-panel__body">${bars(D.operations.map((o) => ({ k: o.operation_code, v: o.mail_total })), "k", "v", "var(--emh-cls-internal)")}</div></section>`;
  }
  function auditPage() {
    const q = (S.facet.aq || "").toLowerCase(), rows = D.audit.filter((a) => !q || JSON.stringify(a).toLowerCase().includes(q)).slice(0, 120);
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Audit trail</h1><p>Append-only record of sign-ins, sending, approvals, policy events and read receipts for classified mail.</p></div>
      <input class="emh-input" style="max-width:300px" id="aq" placeholder="Filter by user, event or reference" value="${esc(S.facet.aq || "")}" aria-label="Filter audit trail"></div>
    <section class="emh-panel"><div class="emh-panel__body--flush"><table class="emh-table"><thead><tr><th>When</th><th>User</th><th>Event</th><th>Object</th><th>Details</th></tr></thead><tbody>
    ${rows.map((a) => `<tr><td class="emh-num">${fullDate(a.event_ts)}</td><td>${esc(a.username)}</td><td>${esc(title(a.event_type))}</td><td>${esc(title(a.entity_type))} ${a.entity_id ?? ""}</td><td>${esc(a.details || "")}</td></tr>`).join("")}
    </tbody></table></div></section>`;
  }
  function admin() {
    return `<div class="emh-pagehead"><div><h1 class="emh-h1">Employees & roles</h1><p>Mailbox owners, their manager (used for approvals and escalation) and granted roles.</p></div></div>
    <section class="emh-panel"><div class="emh-panel__body--flush"><table class="emh-table"><thead><tr><th>Name</th><th>Username</th><th>Department</th><th>Job title</th><th>Manager</th><th>Roles</th></tr></thead><tbody>
    ${D.employees.map((e) => `<tr><td><b>${esc(e.full_name)}</b></td><td>${e.username}</td><td>${esc(e.dept_name)}</td><td>${esc(e.job_title)}</td><td>${e.manager_emp_id ? esc(emp(e.manager_emp_id).full_name) : "—"}</td><td><span class="row">${(e.roles || "").split(",").map((r) => chip("x", title(r))).join("")}</span></td></tr>`).join("")}
    </tbody></table></div></section>`;
  }

  // -------------------------------------------------------------- screens ---
  // Screenshots of the Oracle APEX 24.1 build, taken by its automated browser tests (tests/apex).
  const SCREENS = [
    ["login_card", "Sign in", "The public sign-in page (page 9999). The real app checks the password against your organisation's accounts."],
    ["flow_dashboard_scope_org", "Dashboard, organisation view", "Status strip, mail volume, response SLA, project health and mail by department. Managers switch between Me and Organisation."],
    ["flow_mailbox_reading", "Mailbox with reading pane", "Folders, filters for classification, project, priority and category, and the selected message beside the list."],
    ["flow_message", "Message", "Reference number, classification, project and operation links, actions, and the whole conversation."],
    ["flow_compose", "Compose", "Recipients and distribution lists, classification, project or operation link, reply deadline and the live policy check."],
    ["flow_confidential_banner", "Confidential mail held for approval", "The classification banner shows on the message; recipients get it once an approver releases it."],
    ["flow_approval_review", "Approval review", "The approver sees why approval is needed, then approves or rejects with a comment."],
    ["flow_notifications", "Notifications", "The latest notifications from the bell. Each one opens its message, task or approval."],
    ["flow_dlp_validation", "DLP rule check", "A rule whose pattern Oracle cannot compile is refused, with the reason."],
    ["rami_p60", "Communication register", "Every sent message with reference, sender, department, classification and links, for auditors."],
    ["admin_p79", "Automations", "Administrators see the response-deadline escalation, retention purge and dashboard refresh automations, run one now, or pause and resume it."],
  ];
  function screens(standalone) {
    const grid = SCREENS.map(([f, t, c], i) => `<figure class="scr-item">
        <button class="scr-thumb" data-i="${i}" aria-label="Open ${esc(t)} full size"><img src="screens/${f}.webp" alt="${esc(t)}" loading="lazy"></button>
        <figcaption><b>${esc(t)}</b><span>${esc(c)}</span></figcaption></figure>`).join("");
    const body = `<div class="emh-pagehead"><div><h1 class="emh-h1">Screens of the APEX application</h1>
        <p>Captured from the Oracle APEX 24.1 build by its automated browser tests. This prototype mirrors these pages. Select a screen to see it full size. The <a href="docs/design.html">design document</a> describes every page.</p></div></div>
      <div class="scr-grid">${grid}</div>`;
    return standalone
      ? `<div class="scr--open"><header class="scr-top"><span>Enterprise Mail Hub</span><a href="#" id="scr-back">Back to sign in</a></header><div class="scr-body">${body}</div></div>`
      : body;
  }
  function screenBox(i) {
    const n = SCREENS.length, k = ((i % n) + n) % n, [f, t, c] = SCREENS[k];
    $("#modal-root").innerHTML = `<div class="scr-box" role="dialog" aria-modal="true" aria-label="${esc(t)}" data-i="${k}">
      <div class="scr-box__bar"><b>${esc(t)}</b><span>${k + 1} of ${n}</span>
        <button id="scr-prev" aria-label="Previous screen">Previous</button><button id="scr-next" aria-label="Next screen">Next</button><button id="scr-close">Close</button></div>
      <img src="screens/${f}.webp" alt="${esc(t)}"><p>${esc(c)}</p></div>`;
    $("#scr-prev").onclick = () => screenBox(k - 1);
    $("#scr-next").onclick = () => screenBox(k + 1);
    $("#scr-close").onclick = () => { $("#modal-root").innerHTML = ""; const b = document.querySelector(`.scr-thumb[data-i="${k}"]`); if (b) b.focus(); };
    $("#scr-close").focus();
  }
  function wireScreens() {
    document.querySelectorAll(".scr-thumb").forEach((b) => { b.onclick = () => screenBox(+b.dataset.i); });
    const back = $("#scr-back"); if (back) back.onclick = (e) => { e.preventDefault(); history.replaceState(null, "", location.pathname + location.search); render(); };
  }
  document.addEventListener("keydown", (e) => {
    const box = document.querySelector(".scr-box"); if (!box) return;
    if (e.key === "ArrowLeft") screenBox(+box.dataset.i - 1);
    if (e.key === "ArrowRight") screenBox(+box.dataset.i + 1);
  });

  // --------------------------------------------------------------- router ---
  function go(h) { if (location.hash === h) render(); else location.hash = h; }
  function render() {
    const app = $("#app");
    if (!S.me && location.hash === "#screens") { app.innerHTML = screens(true); document.title = "Screens · Enterprise Mail Hub"; wireScreens(); return; }
    if (!S.me) { app.innerHTML = loginPage(); wireLogin(); return; }
    const [r, arg] = (location.hash.slice(1) || "dashboard").split("/");
    S.route = location.hash.slice(1) || "dashboard";
    if (r === "compose") { history.replaceState(null, "", "#" + (S.prev || "dashboard")); S.route = S.prev || "dashboard"; renderPage(); composeDialog(); return; }
    S.prev = S.route;
    if (r === "mail") S.folder = arg || "INBOX";
    renderPage();
  }
  function renderPage() {
    const [r, arg] = S.route.split("/");
    const guard = (cond, html) => (cond ? html : `<div class="empty"><b>You don't have access to this page</b>Ask an administrator for the required role.</div>`);
    const pages = { dashboard, mail: mailbox, approvals, tasks, projects, operations, reports,
      project: () => workspace("project", +arg), operation: () => workspace("operation", +arg),
      screens: () => screens(false), governance: () => guard(hasRole("GOV_OFFICER") || hasRole("AUDITOR"), governance()), audit: () => guard(hasRole("AUDITOR") || hasRole("GOV_OFFICER"), auditPage()), admin: () => guard(hasRole("ADMIN"), admin()) };
    const html = (pages[r] || dashboard)();
    $("#app").innerHTML = header() + nav() + `<main class="ut-body ${r === "mail" ? "ut-body--flush" : ""}" id="main">${html}</main>`;
    document.title = ({ dashboard: "Dashboard", mail: "Mailbox", approvals: "Approvals", tasks: "My tasks", projects: "Projects", operations: "Operations", reports: "Reports", screens: "Screens", governance: "Governance center", audit: "Audit trail", admin: "Employees" }[r] || "Workspace") + " · Enterprise Mail Hub";
    wire(); if (r === "screens") wireScreens();
  }
  function wireLogin() {
    EMH_I18N.wire(render);
    $("#loginform").onsubmit = (e) => { e.preventDefault(); S.me = emp(+$("#u").value); audit("LOGIN", "EMPLOYEE", S.me.emp_id, ""); S.selected = null; S.facet = {}; location.hash = "#dashboard"; render(); };
  }
  function openMessage(id) {
    const m = msg(id); S.selected = id;
    const r = D.recipients.find((x) => x.message_id === id && x.emp_id === S.me.emp_id);
    if (r && !r.read_on) { r.read_on = new Date().toISOString(); if (["CONFIDENTIAL", "RESTRICTED"].includes(m.class_code)) audit("MAIL_READ", "MESSAGE", id, "Read receipt (" + m.class_code + ")"); }
    if (!S.route.startsWith("mail")) { S.folder = r ? r.folder : "SENT"; go("#mail/" + S.folder); } else render();
  }
  function wire() {
    const main = $("#main");
    main.querySelectorAll(".emh-mail-row").forEach((el) => { el.onclick = () => openMessage(+el.dataset.mid); el.onkeydown = (e) => { if (e.key === "Enter") openMessage(+el.dataset.mid); }; });
    main.querySelectorAll("[data-act]").forEach((b) => (b.onclick = () => action(b.dataset.act, +b.dataset.mid)));
    main.querySelectorAll("[data-open]").forEach((a) => (a.onclick = (e) => { e.preventDefault(); openMessage(+a.dataset.open); }));
    main.querySelectorAll("[data-href]").forEach((tr) => (tr.onclick = () => go(tr.dataset.href)));
    main.querySelectorAll("[data-view]").forEach((b) => (b.onclick = (e) => { e.preventDefault(); viewer(+b.dataset.view); }));
    main.querySelectorAll("[data-dl]").forEach((b) => (b.onclick = () => download(D.attachments.find((a) => a.attachment_id === +b.dataset.dl))));
    main.querySelectorAll("[data-sign]").forEach((b) => (b.onclick = () => doSign(+b.dataset.sign)));
    main.querySelectorAll("[data-verify]").forEach((b) => (b.onclick = () => doVerify(+b.dataset.verify)));
    main.querySelectorAll("[data-mdr]").forEach((b) => (b.onchange = () => { const c = D.categories.find((x) => x.category_code === b.dataset.mdr); c.main_document_required = b.checked ? "Y" : "N"; audit("CATEGORY_UPDATED", "CATEGORY", c.category_code, "main_document_required=" + c.main_document_required); toast(`${c.category_name}: ${b.checked ? "a main document is now required" : "a main document is no longer required"}.`); render(); }));
    main.querySelectorAll("[data-tab]").forEach((t) => (t.onclick = () => { S.tab = t.dataset.tab; render(); }));
    main.querySelectorAll("[data-approve]").forEach((b) => (b.onclick = () => decide(+b.dataset.approve, true)));
    main.querySelectorAll("[data-reject]").forEach((b) => (b.onclick = () => decide(+b.dataset.reject, false)));
    main.querySelectorAll("[data-taskmove]").forEach((b) => (b.onclick = () => { const t = D.tasks.find((x) => x.task_id === +b.dataset.taskmove); t.status = b.dataset.to; audit("TASK_STATUS", "TASK", t.task_id, "-> " + t.status); if (t.status === "DONE" && t.assigned_by_emp_id !== S.me.emp_id) notify(t.assigned_by_emp_id, "TASK_ASSIGNED", "Task completed: " + t.title, "#tasks"); toast(t.status === "DONE" ? "Task marked done." : "Task started."); render(); }));
    main.querySelectorAll("[data-review]").forEach((b) => (b.onclick = () => { const v = D.violations.find((x) => x.violation_id === +b.dataset.review); v.review_status = b.dataset.st; audit("VIOLATION_REVIEWED", "VIOLATION", v.violation_id, v.review_status); toast("Finding marked " + title(v.review_status).toLowerCase() + "."); render(); }));
    main.querySelectorAll(".mbx__facets input[type=radio]").forEach((i) => (i.onchange = () => { S.facet[i.name] = i.value; render(); }));
    const ws = $("#wsnew"); if (ws) ws.onclick = () => { const [k, id] = S.route.split("/"); composeDialog(k === "project" ? { proj: +id } : { op: +id, proj: (oper(+id) || {}).project_id }); };
    const wt = $("#wstask"); if (wt) wt.onclick = () => { const [k, id] = S.route.split("/"); newTaskDialog(k === "project" ? { project_id: +id } : { operation_id: +id }); };
    const nt = $("#newtask"); if (nt) nt.onclick = () => newTaskDialog();
    const aq = $("#aq"); if (aq) aq.oninput = () => { S.facet.aq = aq.value; const pos = aq.selectionStart; render(); const n = $("#aq"); n.focus(); n.setSelectionRange(pos, pos); };
    const csv = $("#csv"); if (csv) csv.onclick = () => { const lines = [["department", "requests", "on_time_pct", "avg_hours"], ...D.sla_by_dept.map((r) => [r.dept_name, r.total, r.met_pct, r.avg_hours])].map((l) => l.join(",")).join("\n"); const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([lines], { type: "text/csv" })); a.download = "emh_sla_report.csv"; a.click(); toast("SLA report downloaded."); };
    EMH_I18N.wire(render);
    $("#gsearch").onkeydown = (e) => { if (e.key === "Enter") { S.q = e.target.value.trim(); S.folder = "INBOX"; go("#mail/INBOX"); } };
    $("#logout").onclick = () => { S.me = null; S.q = ""; location.hash = ""; render(); };
    $("#bell").onclick = () => { S.notifOpen = !S.notifOpen; render(); };
    const ma = $("#markall"); if (ma) ma.onclick = () => { D.notifications.forEach((x) => { if (x.emp_id === S.me.emp_id) x.read = true; }); S.notifOpen = false; render(); };
    document.querySelectorAll(".notif-pop a[data-nid]").forEach((a) => (a.onclick = () => { D.notifications.find((x) => x.id === +a.dataset.nid).read = true; S.notifOpen = false; }));
  }
  // Filters belong to the folder being viewed: changing page/folder clears them
  // (APEX: the faceted search is reset by "Clear Cache" on the navigation link).
  window.addEventListener("hashchange", () => { S.tab = null; S.notifOpen = false; S.facet = {}; render(); });
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") $("#modal-root").innerHTML = ""; });
  window.EMH_PROTO = { state: S, data: D, render };
  render();
})();
