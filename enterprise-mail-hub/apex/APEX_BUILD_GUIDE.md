# Enterprise Mail Hub — APEX 24.1 build guide

> **The ready-made application is `apex/f200_enterprise_mail_hub.sql`.** Import it instead
> of building by hand (see README, Install step 4). This guide describes how the pages
> are built, so you can change or extend them in Page Designer. The export was generated
> by `apex/build/gen_app.py` through the APEX import API and then re-exported by APEX.
> Where the export differs from the steps below, the export is the reference.

This guide builds the APEX application on top of the database layer in `database/`.
All business rules (DLP, approval routing, SLA, retention, access checks) are in PL/SQL
packages, so every page is a thin, declarative layer. Region SQL for every page is in
`page_sql/region_queries.sql`.

Application: **Enterprise Mail Hub (EMH)**, parsing schema `EMH`, Universal Theme 42,
theme style *Vita*, navigation *Side menu*, language English (add Arabic with
Translations later — see the end of this guide).

## 1. Prerequisites

1. Database objects installed with `database/install.sql` and no invalid objects.
2. Workspace mapped to schema `EMH`.
3. Grant APEX to the schema if you call `apex_mail`: nothing extra on APEX 24.1 — APEX
   packages are public synonyms.
4. Optional: SMTP configured in *Administration Services → Instance Settings → Email*
   and `EMH_SETTINGS.SMTP_ENABLED = 'Y'` for e-mail alerts.

## 2. Create the application

*App Builder → Create → New Application*

| Setting | Value |
|---|---|
| Name | Enterprise Mail Hub |
| Appearance | Vita, Side menu |
| Pages | Create only **Home** (we add the rest below) |
| Features | Access Control **off** (EMH has its own roles), Activity Reporting **on**, Configuration Options **off** |
| Advanced | Application ID: your choice; Authentication: leave default for now |

### 2.1 Static files

*Shared Components → Static Application Files → Create File*: upload

- `static/emh-theme.css`
- `static/emh-app.js`
- `static/fonts/*.woff2` — upload into a folder named `fonts` (keep the folder name, the
  CSS uses `url("fonts/...")`).

*Shared Components → User Interface Attributes → CSS → File URLs*:
`#APP_FILES#emh-theme#MIN#.css`
*JavaScript → File URLs*: `#APP_FILES#emh-app#MIN#.js`

*Theme Roller* (optional; `emh-theme.css` already sets these through CSS variables): open on any
page, set **Primary** `#24439C` (royal blue), **Header** `#24439C`, **Navigation** `#172A63`,
**Accent** `#C9A227` (gold), **Body background** `#F3F5FA`, then *Save As* style
"EMH Royal" and set it as current. All colours live as tokens at the top of `emh-theme.css`
(`--emh-royal*`, `--emh-gold*`), so changing the palette means changing those lines only.

*Static files → icons/*: `app-icon-32/144-rounded/192/512.png` and `apple-touch-icon.png`
(royal-blue tile, gold envelope). The login page and the browser tab use them.

## 3. Shared components

### 3.1 Application items

| Item | Scope | Session state protection |
|---|---|---|
| G_EMP_ID | Application | Restricted — may not be set from browser |
| G_EMP_NAME | Application | Restricted |
| G_DEPT_ID | Application | Restricted |
| G_ATTACHMENT_ID | Application | Checksum required — session level |
| SESSION_USER_NAME | Application | Restricted |
| SESSION_LVL | Application | Restricted |

`G_EMP_ID` is the identity every query binds to. It is set only by the post-authentication
procedure, never from a URL.

### 3.2 Authentication scheme

*Shared Components → Authentication Schemes → Create → Based on a pre-configured scheme →
Custom*

| Setting | Value |
|---|---|
| Name | EMH Custom (AUTH.Pkg_Security) |
| Authentication Function Name | `auth.pkg_security.authenticate` |
| Post-Authentication Procedure Name | `emh_security_pkg.post_auth` |
| Session Not Valid → Go to | Login page |

`emh_security_pkg.post_auth` calls `auth.pkg_security.post_auth` when the setting
`USE_AUTH_PKG = 'Y'`, then maps `APP_USER` to `EMH_EMPLOYEES.USERNAME` and fills
`G_EMP_ID`, `G_EMP_NAME`, `G_DEPT_ID`. A user that has no active employee record is
refused.

> Use the **hardened** `authenticate` / `post_auth` version of `AUTH.Pkg_Security`
> (salted SHA-256, generic error message, lockout). The legacy `Authenticate_User_` /
> `Process_Login_` pair has known security issues — see section 9 of the design document.

For a first local test without the AUTH package: use *Oracle APEX Accounts* scheme, set
`USE_AUTH_PKG = 'N'` and create APEX users with the same usernames as `EMH_EMPLOYEES`.

### 3.3 Authorization schemes

Create one per role. *Shared Components → Authorization Schemes → Create → From scratch*,
Type **PL/SQL Function Returning Boolean**, Evaluation point **Once per session**.

| Scheme | Code | Used on |
|---|---|---|
| IS_ADMIN | `RETURN emh_security_pkg.is_authorized('ADMIN');` | pages 70–79 |
| IS_GOV_OFFICER | `RETURN emh_security_pkg.is_authorized('GOV_OFFICER');` | pages 40–44, 47–48 |
| IS_AUDITOR_OR_GOV | `RETURN emh_security_pkg.is_authorized('AUDITOR') OR emh_security_pkg.is_authorized('GOV_OFFICER');` | page 50, register report 60 |
| IS_PMO | `RETURN emh_security_pkg.is_authorized('PMO');` | create/edit project |
| IS_MANAGER | `RETURN emh_security_pkg.is_authorized('MANAGER');` | dashboard "Organisation" scope |

`is_authorized` returns TRUE for ADMIN on every role. Error message for all:
*"You don't have access to this page."*

Set *Application → Security → Authorization Scheme* to **Must Not Be Public User**.

### 3.4 Lists of values

Create the LOVs in `page_sql/region_queries.sql` → section *LISTS OF VALUES*:
`LOV_EMPLOYEES`, `LOV_DISTRIBUTION_LISTS`, `LOV_CLASSIFICATIONS`, `LOV_CATEGORIES`,
`LOV_MY_PROJECTS`, `LOV_OPERATIONS` (cascading on project), plus static LOVs:

- `LOV_PRIORITY`: Low;LOW, Normal;NORMAL, High;HIGH, Urgent;URGENT
- `LOV_TASK_STATUS`: Open;OPEN, In progress;IN_PROGRESS, Blocked;BLOCKED, Done;DONE, Cancelled;CANCELLED
- `LOV_FOLDERS`: Inbox;INBOX, Awaiting my response;AWAITING, Flagged;FLAGGED, Sent;SENT, Drafts and returned;DRAFTS, Archive;ARCHIVE, Trash;TRASH

### 3.5 Error handling function

*Application → Edit Application Definition → Error Handling → Error Handling Function*:
`emh_apex_error_handler`. Create it in the EMH schema:

```sql
-- Full source: database/13_apex_error_handler.sql
CREATE OR REPLACE FUNCTION emh_apex_error_handler (p_error IN apex_error.t_error)
  RETURN apex_error.t_error_result IS
  r apex_error.t_error_result := apex_error.init_error_result(p_error);
BEGIN
  -- Package errors -20910..-20914 carry a user-facing message: show it without the ORA- prefix
  IF p_error.ora_sqlcode BETWEEN -20914 AND -20910 THEN
    r.message          := apex_error.get_first_ora_error_text(p_error);
    r.display_location := apex_error.c_inline_in_notification;
  ELSIF p_error.is_internal_error
        AND p_error.apex_error_code NOT LIKE 'APEX.AUTHORIZATION.ACCESS_DENIED%'
        AND p_error.apex_error_code NOT LIKE 'APEX.SESSION%'
        AND p_error.apex_error_code NOT LIKE 'APEX.PAGE.DUPLICATE_SUBMIT%' THEN
    -- Keep the technical detail in the audit trail, show the user a reference only
    emh_util_pkg.log_event('APP_ERROR', 'PAGE', apex_application.g_flow_step_id,
      substr(p_error.apex_error_code || ': ' || p_error.message || ' ' || p_error.ora_sqlerrm || ' ' || p_error.component.name, 1, 3900));
    r.message         := 'Something went wrong. Reference: ' || apex_application.g_instance;
    r.additional_info := NULL;
  ELSIF p_error.ora_sqlcode IN (-1, -2091, -2290, -2291, -2292) THEN
    r.message := apex_error.get_first_ora_error_text(p_error);
  END IF;
  RETURN r;
END emh_apex_error_handler;
/
```

### 3.6 Navigation menu

| Entry | Target | Badge (list entry → *Badge value* SQL) | Authorization |
|---|---|---|---|
| Dashboard | page 1 | | |
| Mailbox | page 2, P2_FOLDER=INBOX | unread count | |
| Approvals | page 30 | pending approvals | |
| Tasks | page 20 (also 21, 22) | | |
| Projects | page 10 | | |
| Operations | page 15 | | |
| Governance | page 40 | | IS_GOV_OFFICER |
| Audit trail | page 50 | | IS_AUDITOR_OR_GOV |
| Reports | page 60 | | |
| Administration | page 70 | | IS_ADMIN |

Navigation bar: **Compose** (button-style entry, page 4, icon `fa-pencil`),
**Notifications** (badge = unread notifications, opens page 5 as popup),
user menu with *Sign out*.

## 4. Pages

Page numbers match the prototype routes and `region_queries.sql`.

### Page 0 — Global page
- Region *Classification banner*: Dynamic Content (PL/SQL), template *Blank with
  Attributes*, position *Before Content Body* (`REGION_POSITION_01`). Server-side
  condition: expression `:APP_PAGE_ID in (3, 4)`.
  - The PL/SQL reads the class of `P3_MESSAGE_ID` (after `can_view_message`) or the value of
    `P4_CLASS_CODE`.
  - It returns `<div class="emh-class-banner emh-class-banner--CONFIDENTIAL|RESTRICTED">`
    with a handling instruction, or nothing for Public and Internal mail.

### Page 5 — Notifications (modal dialog)
- Navigation bar entry *Notifications*: icon `fa-bell-o`, target page 5 (clear cache
  `RP,5`), *User Defined Attributes*: 1 = `&G_NOTIF_UNREAD.` (badge), 2 =
  `icon-only emh-nav-notif`.
- `G_NOTIF_UNREAD` is set by an application computation (before header, SQL query):
  `select nullif(count(*), 0) from emh_notifications where emp_id = :G_EMP_ID and is_read = 'N'`.
  Using `nullif` hides the badge when the count is 0.
- Region *Notifications* (static ID `notifications`): Dynamic Content listing the latest 50
  notifications. Unread ones, and all from the last 7 days, are shown unless `P5_SHOW = 'ALL'`.
  - Each entry's link is `javascript:apex.page.submit({request:'OPEN', set:{P5_NOTIFICATION_ID: <id>}})`.
- Items: `P5_NOTIFICATION_ID` (hidden, unprotected; the process checks ownership),
  `P5_SHOW`, `P5_TARGET_URL` (hidden, protected).
- Process *Open notification* (request `OPEN`):
  - selects the row for `:G_EMP_ID` and calls `emh_notify_pkg.mark_read`;
  - sets `P5_TARGET_URL` with `apex_page.get_url`: message → page 3, approval → 30,
    policy finding → 40, task → 20, escalation → 61, otherwise → 2.
- Branch *Function returning URL* `return :P5_TARGET_URL;`, when request = `OPEN`. A branch
  from a modal page to a normal page makes APEX close the dialog and redirect the parent.
  Do **not** use plain `target="_top"` links in the dialog: they do not navigate the parent.
- Buttons *Show older* (sets `P5_SHOW := 'ALL'`) and *Mark all as read*
  (`emh_notify_pkg.mark_all_read`). *Mark all as read* is shown only when something is
  unread.

### Page 1 — Dashboard
1. Region *Status strip* (seq 10) — Dynamic Content, PL/SQL from the queries file.
   Template *Blank with Attributes*.
2. Region *Scope* (seq 15, static ID `emh-scope`, CSS class `emh-scope`) — Dynamic
   Content that returns the scope note (`<p id="emh-scope-note">`). Everyone sees the note.
3. Item `P1_SCOPE` in *Scope* — Radio Group, static LOV *Me* `ME` / *Organisation* `ORG`,
   default `ME`, 2 columns, template option *Display as Pill Button*. Server-side
   condition (PL/SQL expression): the user has the MANAGER, AUDITOR or ADMIN role.
4. Every dashboard query uses this guard, so a forged `ORG` value from an employee still
   returns only their own data:
   `nvl(:P1_SCOPE,'ME') = 'ORG' and (has_role('MANAGER')='Y' or has_role('AUDITOR')='Y' or has_role('ADMIN')='Y')`

   | Region | Organisation | Me |
   |---|---|---|
   | *Mail volume, last 60 days* (area, two series) | `mv_emh_daily_volume` | Sent mail where I am the sender or a delivered recipient |
   | *Response SLA, last 3 months* (donut) | All rows of `v_emh_response_tracking` | Rows where I am sender or recipient |
   | *Project communication health* (classic report) | All active, on-hold and planned projects | Projects I am a member of (`emh_project_members`) |
   | *Mail by department, last 30 days* (horizontal bar) | `mv_emh_daily_volume` by sender department | Mail I received, by sender department |

   Each query uses `union all` of the two branches, and only one branch returns rows.
5. Set *Page Items to Submit* = `P1_SCOPE` on the three chart regions, on each chart
   series, and on the classic report.
6. Dynamic action *Refresh dashboard on scope change* (Change on `P1_SCOPE`): a JavaScript
   action updates the scope note text, then four *Refresh* actions refresh the four regions.

### Page 2 — Mailbox
Layout: three columns — folder list (2 cols), message list (4 cols), reading pane (6 cols).

1. Items: `P2_FOLDER` (hidden, default `INBOX`, value protected = No — it is only a
   filter, the query is bound to `G_EMP_ID`), `P2_MESSAGE_ID` (hidden, value protected =
   No; the reading pane rechecks access with `can_view_message`).
2. Region *Folders* — List region with `LOV_FOLDERS` entries linking to
   `f?p=&APP_ID.:2:&SESSION.::NO:RP:P2_FOLDER:INBOX` etc. Template *Navigation Menu*,
   badge counts as in the queries file.
3. Region *Search* — **Faceted Search** on the *Messages* region. Facets:
   - Search (columns SUBJECT, SNIPPET, SENDER_NAME, REF_NO)
   - Classification `CLASS_CODE` (checkbox group, LOV_CLASSIFICATIONS)
   - Project `PROJECT_CODE` (radio)
   - Priority `PRIORITY` (checkbox)
   - Unread only `IS_UNREAD` (checkbox, Y)
4. Region *Messages* — Classic report on the query from the file, template **Content Row**
   (or a custom row template, see 4.1), Static ID `messages`, Pagination *Scroll*,
   Rows per page 50.
5. Region *Outbox* — same template; server-side condition `P2_FOLDER IN ('SENT','DRAFTS')`
   (and the *Messages* region gets the opposite condition).
6. Region *Reading pane* — Dynamic Content with the PL/SQL from the file, Static ID
   `reading`, Items to submit `P2_MESSAGE_ID`.
7. Page attribute *Function and Global Variable Declaration*: none. *Execute when page
   loads*: `emh.initMailbox(); emh.initShortcuts('&COMPOSE_URL.');`.

#### 4.1 Custom report template "EMH Mail Row" (recommended)

*Shared Components → Templates → Create → Report → Named Column (row template)*, Row
template 1:

```html
<div class="emh-mail-row #ROW_CSS#" data-class="#CLASS_CODE#" data-id="#MESSAGE_ID#" tabindex="0" role="button">
  <div class="emh-mail-row__top">
    <span class="emh-mail-row__from">#SENDER_NAME#</span>
    <span class="emh-mail-row__time">#SINCE#</span>
  </div>
  <div class="emh-mail-row__subject">#SUBJECT#</div>
  <div class="emh-mail-row__snippet">#SNIPPET#</div>
  <div class="emh-mail-row__chips">
    <span class="emh-chip">#PROJECT_CODE#</span><span class="emh-chip emh-chip--#PRIORITY#">#PRIORITY#</span>
  </div>
</div>
```

The `data-class` attribute draws the coloured classification tab on the row's leading
edge (styled in `emh-theme.css`).

### Page 3 — Message (normal page)
1. Item `P3_MESSAGE_ID` — hidden, **Session State Protection: Checksum Required – Session
   Level**. Links to page 3 are created with `apex_page.get_url`, which adds the checksum.
2. Before Header process *Check access + mark read* (from the file). It stops the page if
   `can_view_message` returns `N`, and audits the attempt.
3. Region *Header* — Static Content with a template that renders the registry stamp:
   `<div class="emh-stamp" data-class="&P3_CLASS_CODE.">…`.
4. Region *Body* — Display Only item `P3_BODY_HTML`, *Format: HTML* with
   `apex_escape.html_allowlist`.
5. Region *Conversation* — Classic report, template **Timeline**.
6. Region *Attachments* (static ID `attachments`) — Dynamic Content. The main document
   (`attachment_role = 'MAIN'`) comes first as a card (`emh-maindoc`) with **Preview**
   (opens modal page 6 with `P6_ATTACHMENT_ID`) and **Download**; the other files follow
   under *Additional attachments* (`emh-attlist`). Each file shows `emh_sign_pkg.attachment_status`
   as a *Signed* / *Changed since signing* badge. Download links call the application process
   `EMH_DOWNLOAD` with `G_ATTACHMENT_ID` and `G_INLINE = N`, built with
   `apex_page.get_url(..., p_plain_url => true)`.
6a. Region *Signatures* (static ID `signatures`) — Dynamic Content listing signer, job, reason
   (sender / approver / recipient receipt), time, *EMH seal* and the status from
   `emh_sign_pkg.verify_status` (with `verify_detail` when not valid). Shown when the message
   is SENT or has signatures. Item `P3_CAN_SIGN` is set in the load process from
   `emh_sign_pkg.can_sign`. Buttons: **Sign** (Hot, condition `:P3_CAN_SIGN = 'Y'`,
   confirmation in *information* style) → process `emh_sign_pkg.sign`; **Verify signatures**
   (when a signature exists) → process that sets `apex_application.g_print_success_message`
   from `emh_sign_pkg.verify_message`.
7. Buttons: Reply, Reply all, Forward, Acknowledge, Flag, Create task, Archive, Delete,
   Recall. Each button runs one package call (see file) and has a server-side condition:
   - *Recall*: sender only and `status = 'SENT'` (the package also refuses once read).
   - *Forward*: hidden when the classification has `allow_forward = 'N'` (the package
     refuses anyway).
   - *Acknowledge*: visible when the current user's `response_status = 'PENDING'`.
8. Region *Legal hold* (GOV_OFFICER only): switch calling `emh_gov_pkg.set_legal_hold`.

### Page 4 — Compose (Modal dialog, width 900)
Items and processes in the file. Points to get right:
- `P4_TO`, `P4_CC`, `P4_BCC`: **Combobox**, *Multiple values* on, separator `:`,
  LOV_EMPLOYEES, *Manual entries* off.
- `P4_BODY`: **Rich Text Editor**, *Format HTML*, toolbar *Intermediate*.
- `P4_MAIN_ATTACHMENT` (*Main document*): **File Upload**, single file, storage
  `APEX_APPLICATION_TEMP_FILES`, inline help explaining that a new main document replaces the
  current one (which stays as an additional attachment).
- `P4_ATTACHMENTS` (*Additional attachments*): **File Upload**, *Allow multiple files*, storage
  `APEX_APPLICATION_TEMP_FILES`, purge at end of request, max size 20 MB.
- `P4_SIGN_ON_SEND`: **Switch** *Sign when sent* → `emh_mail_pkg.set_sign_on_send`.
- Region *Attachments of this draft*: Dynamic Content with **Make main** / **Remove** links
  (request `MAKE_MAIN` / `REMOVE_ATT`, id in `P4_ATT_ID` with checksum); a Before Header
  process (sequence 5) calls `set_main_attachment` or `remove_attachment` and redirects.
- Validation *Main document attached* (request SEND):
  `:P4_MAIN_ATTACHMENT IS NOT NULL OR emh_mail_pkg.needs_main_document(:P4_CATEGORY_CODE, :P4_MESSAGE_ID) = 'N'`.
- The save process adds the main file with role `MAIN` and the others with `ADDITIONAL`
  (`emh_mail_pkg.add_attachment`).
- `P4_POLICY_HINT`: Display Only, template *Hidden label*, CSS class `emh-banner emh-banner--warn`,
  server-side condition "item is not null".
- Dynamic action *Policy hint*: Event *Key Release* on `P4_SUBJECT, P4_BODY` →
  JavaScript `emh.schedulePolicyCheck()`. Second DA: Custom event `emhPolicyCheck`
  (selector `body`) → Execute Server-side Code with the `preview_dlp` line, submit
  `P4_SUBJECT,P4_BODY`, return `P4_POLICY_HINT`.
- Buttons: **Send** (Hot, request `SEND`), **Save draft** (request `SAVE`), Cancel.
- Validation: at least one recipient when request = SEND:
  `:P4_TO IS NOT NULL OR :P4_CC IS NOT NULL OR :P4_LISTS IS NOT NULL`.
- Validation: `P4_RESPONSE_DUE_ON` must be in the future when entered.
- Process *Save draft / Send*, then *Close Dialog*. On page 2 add a DA *Dialog Closed* →
  refresh *Messages* and *Outbox*.

### Page 6 — Attachment viewer (Modal dialog, width 1000, height auto)
- `P6_ATTACHMENT_ID`: hidden, checksum required; the region checks `can_view_message` first.
- Region *Viewer* (Dynamic Content): header with file name, role, size, type and signature
  badge; **Previous** / **Next** (from `LAG` / `LEAD` over the message's attachments, main
  document first) and the position *n of m*; **Download**.
- Body by file extension: `pdf` → `<iframe class="emh-viewer__frame">`, `png` / `jpg` →
  `<img>`, both from `EMH_DOWNLOAD` with `G_INLINE = Y`; `csv` → HTML table, `txt` →
  `<pre>` (first 30,000 bytes, escaped); anything else → a download prompt.
- Footer: the file's SHA-256.
- `EMH_DOWNLOAD` serves inline only when `G_INLINE = 'Y'` **and** the extension is pdf, png,
  jpg or jpeg; the content type comes from the extension, never from the stored MIME type.
  It clears `G_INLINE` and logs `ATTACHMENT_PREVIEW` or `ATTACHMENT_DOWNLOAD`.
- `emh-app.js` moves to the previous / next file with the arrow keys (swapped in Arabic).

### Pages 10–12 — Projects
- 10 *Projects*: **Cards** region (title `PROJECT_NAME`, subtitle `PROJECT_CODE`, badge
  `HEALTH`, body: PM, mail last 30 days, overdue responses, open tasks; progress bar from
  `PROGRESS_PCT`). Card action → page 11.
- 11 *Project workspace*: Region display selector (tabs) with *Correspondence* (IR),
  *Open responses* (IR), *Tasks* (IR, with operation code and due date), *Team* (classic
  report on `emh_project_members`). Header region with KPIs from `v_emh_project_comm`.
  The *Tasks* IR has an **Add task** button (hot, icon `fa-plus`, position *Right of
  Interactive Report Search Bar*) that opens page 22 with `P22_PROJECT_ID = &P11_PROJECT_ID.`;
  server-side condition `emh_security_pkg.can_add_task(:P11_PROJECT_ID, null) = 'Y'`.
  A dynamic action on *Dialog Closed* of that region refreshes it.
- 12 *Edit project* (modal, IS_PMO): Form on `EMH_PROJECTS`; *Team* IG calls
  `emh_ops_pkg.add_project_member`.

### Pages 15–17 — Operations
Same pattern as projects, using `v_emh_operation_comm`. Show `SLA_HOURS` prominently —
it drives the response deadline for mail linked to the operation.
Page 16 also has a *Tasks* IR (`where operation_id = :P16_OPERATION_ID`) with the same
**Add task** button, passing `P22_OPERATION_ID` and using
`emh_security_pkg.can_add_task(null, :P16_OPERATION_ID)`.

### Page 20 — Tasks
Interactive Report with *Saved reports* "Board" (Group by STATUS) — or a **Cards**
region grouped by status to match the prototype's board. Row action *Open source
message* → page 3. Status change → modal 21 calling `emh_ops_pkg.set_task_status`. A **New task**
button opens page 22 with nothing chosen.

### Page 22 — New task (modal, width 720)
Static region *Task* with:
- `P22_PROJECT_ID` select list: active, planned or on-hold projects where
  `emh_security_pkg.can_add_task(project_id, null) = 'Y'`; null text *- No project -*.
- `P22_OPERATION_ID` select list, cascading on the project: operations not completed or
  cancelled, of the chosen project if any, where `can_add_task(o.project_id, o.operation_id) = 'Y'`.
- `P22_TITLE` (required, 300), `P22_DESCRIPTION` (textarea).
- `P22_ASSIGNEE_ID` select list, cascading on project and operation: active employees where
  `emh_security_pkg.works_on(nvl(op.project_id, :P22_PROJECT_ID), :P22_OPERATION_ID, e.emp_id) = 'Y'`.
  Its label is marked required, but the check is a page validation that runs only once a
  project or operation is chosen, so the user first sees *Choose the project or the operation*.
- `P22_PRIORITY` (LOV_PRIORITY, default NORMAL), `P22_DUE_DATE` (date picker, DD-MON-YYYY).

Buttons in a *Buttons Container* region in the dialog footer: *Cancel* (dynamic action
*Cancel Dialog*) and *Add task* (hot). Validations: project or operation; due date not in the
past; assignee. Process `emh_ops_pkg.create_task` (no source message), success message
*Task added. The assignee has been told.*, then *Close Dialog*. The package repeats every
rule, so the page is only a convenience.

### Pages 30–31 — Approvals
- 30: Interactive Report on the approval queue query. Highlight rows with
  `WAITING_HOURS > 24` (gold). Link column → modal 31.
- 31 (modal): read-only message preview (reuse the page 3 header region as a shared
  region via *Copy to other page*), item `P31_COMMENT` (Textarea), buttons
  **Approve** and **Reject** (Reject requires a comment — validation plus the CHECK
  constraint in the table).

### Pages 40–44 — Governance centre (IS_GOV_OFFICER)
- 40 *Policy findings* IR; row → modal 44 *Review finding* (`review_violation`).
- 41 *DLP rules*: Interactive Grid on `EMH_DLP_RULES` with the regex validation from the
  file — it rejects patterns Oracle cannot compile (for example `\b`).
- 42 *Classifications*: Interactive Grid on `EMH_CLASSIFICATIONS` (retention days,
  requires approval, allow forward, allow attachments).
- 47 / 48 *Mail categories*: report and modal form on `EMH_MAIL_CATEGORIES` (standard reply
  time, *Main document required* Yes / No). The *Governance* navigation entry has child
  entries for Policy findings (40), DLP rules (41), Classifications (42), Mail categories (47)
  and Legal holds (43).
- 43 *Legal holds*: IR + *Place hold* button.

### Page 50 — Audit trail (IS_AUDITOR_OR_GOV)
Interactive Report, read-only, default sort `EVENT_DATE desc`, *Download* enabled
(CSV, XLSX, PDF). `EMH_AUDIT_LOG` is append-only (trigger `trg_emh_audit_log_ro`), so
there is no edit link.

### Pages 60–62 — Reports
- 60 *Communication register* — IR with public saved reports.
- 61 *Response SLA* — IR, control break on `RECIPIENT_DEPT`, highlight `BREACHED`.
- 62 *SLA by department* — classic report + bar chart from the same query.
Enable *Download → PDF* (APEX 24.1 native PDF printing, no BI Publisher needed).

### Pages 70–79 — Administration (IS_ADMIN)
Interactive Grids on: employees (70), departments (71), employee roles (72),
distribution lists + members (73), categories (74), settings (75). Page 79 manages the
automations (below). The side menu shows these pages as sub-entries of *Administration*.

### Automations (Shared Components → Automations) and page 79
The scheduled work runs as three APEX Automations instead of `DBMS_SCHEDULER` jobs. They
ship inside the application export, run as the parsing schema `EMH`, and log every run.

| Static ID | Name | Schedule (calendar rule) | Action (PL/SQL) |
|---|---|---|---|
| `emh-sla-escalation` | Response deadline escalation | `FREQ=HOURLY;BYMINUTE=5` | `emh_gov_pkg.escalate_overdue;` |
| `emh-retention-purge` | Retention purge | `FREQ=DAILY;BYHOUR=2;BYMINUTE=15` | `emh_gov_pkg.purge_expired;` |
| `emh-volume-refresh` | Dashboard volume refresh | `FREQ=DAILY;BYHOUR=1;BYMINUTE=0` | `dbms_mview.refresh('MV_EMH_DAILY_VOLUME', 'C');` |

To create one by hand: *Shared Components → Automations → Create*, Type *Scheduled*,
Actions Initiated On *Always*, then the schedule above, then one action of type *Execute
Code* with the PL/SQL. Set *Static ID* in lower case with hyphens; APEX changes it to that
form anyway.

Points to know:

- **APEX imports every automation as Disabled.** `install_f200_as.sql` ends with
  `@enable_automations.sql`, which calls `apex_automation.enable` for each `emh-%`
  automation. After an import through App Builder, run that script or select *Resume* on
  page 79.
- Automations run through the APEX scheduler job `ORACLE_APEX_AUTOMATIONS`. If nothing runs,
  check that this job is enabled in `dba_scheduler_jobs` (owner `APEX_240100`).
- Remove the old jobs when you upgrade (`database/17_jobs_to_automations.sql`), or the work
  runs twice. `database/11_jobs.sql` stays only for a database without APEX.

Page 79 *Automations* (IS_ADMIN) has three regions:

1. *Automations* — classic report on `apex_appl_automations`: name in the session language,
   status chip (`ACTIVE` / `DISABLED`), the schedule in words, last run and last result
   (from `apex_automation_log`; *Not run yet* when empty) and next run.
2. *Run or pause an automation* — select list `P79_AUTOMATION` and the buttons *Run now*,
   *Pause* and *Resume*. Each calls `apex_automation.execute` / `disable` / `enable` and
   writes `AUTOMATION_RUN` / `_DISABLE` / `_ENABLE` to the audit trail.
3. *Recent runs* — the last 30 rows of `apex_automation_log`, with the first error message
   from `apex_automation_msg_log`.

### Page 9999 — Login
Created by the wizard. Keep the default items `P9999_USERNAME`, `P9999_PASSWORD`.

1. Page *CSS Classes*: `emh-login` (blue top edge on the sign-in card).
2. Region *Enterprise Mail Hub* (the wizard's login region) → *Source* → HTML:
   `<p class="emh-login__hint">Use your company account.</p>`. The theme CSS moves it
   under the title. Keep internal names (such as the authentication package) off this
   page: it is public.
3. The icon above the title is the application icon, `icons/app-icon-512.png` in the static files.

For the split layout shown in the prototype screens, copy the `.login*` rules from
`prototype/shell.css` into the page's *CSS → Inline* and wrap the wizard regions in a
region with CSS class `login`.

## 5. Application processes

| Name | Point | Code |
|---|---|---|
| EMH_DOWNLOAD | Ajax Callback / On demand | from the file (access check + audit + `apex_http.download`) |
| MARK_READ | Ajax Callback (page 2) | from the file |

## 6. Security checklist (APEX side)

- Every report binds `:G_EMP_ID` — no report trusts a page item for identity.
- `P3_MESSAGE_ID`, `P4_MESSAGE_ID`, `G_ATTACHMENT_ID`: checksum required.
- All page items of type *Hidden* holding IDs: *Value Protected* = Yes unless the
  item is a filter that the query rechecks.
- *Application → Security → Browser Security*: Embed in frames **Deny**, HTML escaping
  mode **Extended**, Rejoin sessions **Disabled**.
- *Session Management*: maximum session idle 30 minutes.
- Rich text is displayed with `apex_escape.html_allowlist`.
- Optional row-level security in the database: `database/12_vpd_optional.sql`.

## 7. Arabic, right to left, light and dark theme

The export already contains everything below. These steps describe how it is set up, so
you can change it or rebuild it by hand.

### 7.1 Language

1. *Shared Components → Globalization Attributes*: Primary language `en`; *Application
   Language Derived From* = **Session**.
2. *Translate Application → Map Your Application*: language `ar`, translated application
   ID **2001** (the install script uses `<app id> × 10 + 1`), *Right to left* on.
3. *Seed*, then translate. The generator does it with `apex/build/apex_translate.py apply`,
   which loads `translations_ar.json` (`ui` section) into the repository with
   `apex_lang.update_translated_string` and publishes. *Publish* again after every change
   to the primary application, or the Arabic app shows the old pages.
4. *Text Messages*: every text built in PL/SQL or SQL uses `apex_lang.message`, with an
   `en` and an `ar` version:

   | Key | Used for |
   |---|---|
   | `EMH_*` | Greetings, KPI captions, notifications, hints, dialog texts |
   | `EMH_C_<CODE>` | Labels of stored codes: status, priority, classification, category, health |
   | APEX keys (`APEXIR_*`, `PAGINATION.*`, `SINCE_*`, `APEX.FS.*`, …) | Arabic versions of APEX's own texts, language `ar` only |

   Messages used from JavaScript have *Used in JavaScript* on and are read with
   `apex.lang.getMessage`.
5. Status chips: the region query adds a translated column, e.g.
   `apex_lang.message('EMH_C_' || status_code) as status_code_l`, shown in place of the code.
6. Static LOVs are shared components (`LOV_<ITEM>`), so their display values are in the
   repository; inline `STATIC2:` lists are not.
7. Names from reference data: views, LOVs and report SQL call
   `emh_util_pkg.loc(name, name_ar)` (returns the Arabic column when the session language is
   `ar` and it is not empty). Admin forms have an Arabic field per name, with
   *Custom Attributes* `dir="rtl" lang="ar"`.
8. Code columns in classic and interactive reports: the query is wrapped as
   `select q.*, apex_lang.message('EMH_C_' || q.status) as status_l from (…) q`; the code
   column is hidden (still used by filters and links) and `STATUS_L` takes its place and
   heading.
9. The footer version is `&APP_TEXT$EMH_RELEASE.` (*Application → Version*), so it reads
   "الإصدار 1.0" in Arabic. Interactive report link texts use `&APP_TEXT$<KEY>.` the same way.

### 7.2 Language switch

| Component | Setting |
|---|---|
| Application item | `G_LANG_CHOSEN` (session state protection: restricted) |
| Navigation bar entries | **العربية** → request `EMH_LANG_AR`, condition `apex_util.get_session_lang <> 'ar'`; **English** → request `EMH_LANG_EN`, condition `= 'ar'`; class `emh-nav-lang` |
| Application process `EMH_SET_LANGUAGE` | *Before Header*, condition request in `EMH_LANG_AR,EMH_LANG_EN`: `apex_util.set_session_lang`; signed in → `apex_util.set_preference('EMH_LANGUAGE')`; public → `apex_util.set_session_state('G_LANG_CHOSEN')`; then redirect to the same page |
| Application process `EMH_RESTORE_LANGUAGE` | *After Authentication*: a language chosen on the sign-in page (`G_LANG_CHOSEN`) is saved as the preference; otherwise the saved preference is applied |
| Sign-in page | Two links under the button to `f?p=&APP_ID.:9999:&APP_SESSION.:EMH_LANG_AR` / `EMH_LANG_EN`; CSS hides the one for the current language |

Universal Theme switches to right to left by itself for the Arabic app. `emh-theme.css`
uses logical properties (`inset-inline-start`, `padding-inline`), so the classification
tab moves to the right edge, and `unicode-bidi: plaintext` on subjects, names and message
text keeps English content readable inside the Arabic layout.

### 7.3 Light and dark theme

1. *Shared Components → Themes → Universal Theme → Styles*: keep **Vita** (current) and
   **Vita - Dark** public; set the others to not public. On Vita - Dark set *CSS Classes*
   to `emh-dark`; `emh-theme.css` uses it to switch the EMH colours.
2. *User Interface Attributes*: **Enable End User Style Selection** on.
3. Navigation bar: two icon-only entries, moon (`fa-moon-o`, class
   `emh-nav-theme emh-nav-theme--dark`) and sun (`fa-sun-o`, class
   `emh-nav-theme emh-nav-theme--light`), with target `javascript:emh.toggleTheme('DARK');`
   and `'LIGHT'`. The CSS shows only the one that applies.
4. Application process `EMH_SET_THEME` (*Ajax Callback*): looks up the style ID by name in
   `apex_application_theme_styles`, then `apex_theme.set_user_style` (remembered) and
   `apex_theme.set_session_style` (now). `emh.toggleTheme` in `emh-app.js` calls it and
   reloads the page.
5. Colours are CSS variables in `emh-theme.css` with a light value (`:root`) and a dark value
   (`.emh-dark`). Charts: on every chart region set *Attributes → Advanced → Initialization
   JavaScript Function* to `function(options) { return emh.chartOptions(options); }`. The
   function replaces the light colours named in the chart SQL (`#24439C`, `#C9A227`,
   `#B3362F`, `#9DB1E8`) with `--emh-chart-1` … `--emh-chart-4` of the current theme and gives
   area series a translucent fill. Use chart type *Line with Area* for volume over time.

## 8. Smoke test after build

1. Sign in as MAYA.SAID → dashboard shows the status strip with numbers.
2. Compose to Youssef with "password: x" in the body → *Not sent* (blocked).
3. Compose CONFIDENTIAL to Karim → *Sent for approval*.
4. Sign in as YOUSSEF.NABIL → Approvals → approve.
5. Sign in as KARIM.ADEL → mail is in the inbox with the CONFIDENTIAL stamp.
6. Sign in as MAYA.SAID → open `f?p=…:40` directly → access refused.

The full test procedure is in the design document, section 10.

## 9. Reference screens

The clickable prototype has a **Screens** page that shows how the finished APEX pages look.
Open the prototype, then select *See screens of the real APEX app* on its sign-in page, or
**About → APEX screens** after sign-in. Use it to check your pages after a change. The
Screens page belongs to the prototype only: there is nothing to build for it in APEX.

| Screen | APEX page | Signed in as | Screenshot taken by |
|---|---|---|---|
| Sign in | 9999 | — | sign-in page, cropped to the card |
| Dashboard, organisation view | 1 | YOUSSEF.NABIL (scope *Organisation*) | `apex_flows.js` |
| Mailbox with reading pane | 2 | MAYA.SAID | `apex_flows.js` |
| Message | 3 | MAYA.SAID | `apex_flows.js` |
| Compose | 4 | MAYA.SAID | `apex_flows.js` |
| Confidential mail held for approval | 3 (banner from page 0) | MAYA.SAID | `apex_flows.js` |
| Approval review | 30/31 | YOUSSEF.NABIL | `apex_flows.js` |
| Notifications | 5 | MAYA.SAID | `apex_flows.js` |
| DLP rule check | 41, *Create* dialog | RAMI.AZIZ | `apex_flows.js` |
| Communication register | 60 | RAMI.AZIZ | `apex_smoke.js` |
| Automations | 79 | EMH_ADMIN | `apex_flows.js` (`flow_automations.png`, also used as `admin_p79`) |

The test scripts write their screenshots (1440 × 900) to `docs/screens/apex/`. The
prototype shows WebP copies of the same files, under the same names, in
`prototype/screens/`. After you change a page, run the APEX tests again and replace the
matching WebP file. Run this from the project folder (it needs Pillow):

```python
from PIL import Image

name = "flow_compose"  # the screenshot to refresh
png = f"docs/screens/apex/{name}.png"
Image.open(png).save(f"prototype/screens/{name}.webp", quality=80)
```

To add a screen to the page, put its WebP file in `prototype/screens/` and add a line
(file name, title, one-sentence description) to the `SCREENS` list in `prototype/app.js`.
