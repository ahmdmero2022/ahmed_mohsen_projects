---
title: "Enterprise Mail Hub — Design Document"
subtitle: "Governed internal mail, linked to projects and operations · Oracle APEX 24.1 / Oracle Database 19c"
date: "Version 1.0 — December 2026"
---

# 1. Purpose and scope

Enterprise Mail Hub (EMH) is an internal mail system that runs inside the company's Oracle
APEX platform. It is not a replacement for external e-mail. It is the system of record for
**internal official correspondence**: requests, decisions, approvals, issues and risks that
belong to a project or an operation and must be traceable later.

What EMH adds to ordinary mail:

| Need | How EMH meets it |
|---|---|
| Know which project or operation a message belongs to | Every message can be linked to a project and/or an operation; workspaces show all correspondence per project/operation |
| Make sure requests get answered | "Response required" with a due date derived from the operation SLA or category; hourly escalation to the recipient's manager |
| Protect sensitive information | Four classifications (Public, Internal, Confidential, Restricted), DLP rules that warn, require approval or block |
| Governance and review | Approval routing for classified mail and broadcasts, delegation, governance officer review of findings, legal hold |
| Evidence | Registry reference number per message, read receipts on classified mail, append-only audit trail, retention by classification |
| Management view | Dashboards and reports on volume, SLA performance and project communication health |

Out of scope for version 1: external (Internet) mail, mobile push, full-text search across
attachments (an Oracle Text index is prepared but commented out), e-signature.

# 2. Users and roles

| Role | Who | Can do |
|---|---|---|
| USER | Every employee | Mailbox, compose, reply, forward (if allowed), tasks, own projects and operations |
| MANAGER | Line managers | Above + team SLA dashboards; receives escalations; default approver for the team |
| PMO | PMO analysts | Above + all projects, portfolio communication reports |
| GOV_OFFICER | Governance office | Approve any pending mail, review DLP findings, DLP rules, classifications, legal hold, audit trail |
| AUDITOR | Internal audit | Read-only: any message metadata and content, audit trail, all reports |
| ADMIN | System administrators | Configuration pages; implicitly holds every role |

Roles are granted in `EMH_EMPLOYEE_ROLES`. Identity comes from the house authentication
package (`AUTH.Pkg_Security`); the employee record is matched on `USERNAME`.

# 3. Architecture

![Architecture](../diagrams/architecture.png){width=95%}

**Design rules**

1. **The database enforces the rules.** Every state change goes through a PL/SQL package.
   APEX pages call the packages; they never insert into mail tables directly. The same
   rules therefore apply to APEX pages, APEX Automations, and any future REST (ORDS) client.
2. **Identity is never taken from the browser.** Queries bind `:G_EMP_ID`, set only by the
   post-authentication procedure. Packages read `SYS_CONTEXT('APEX$SESSION','APP_USER')`.
3. **Access is checked twice.** Region queries restrict rows to the user's mailbox, and
   `emh_security_pkg.can_view_message` is checked again before a message, its attachments
   or its thread are shown.
4. **Everything important is audited** through an autonomous-transaction logger, so the
   audit row survives even when the business transaction rolls back.

## 3.1 PL/SQL packages

| Package | Responsibility |
|---|---|
| `emh_util_pkg` | Current user/employee, roles (`has_role`), settings, audit logger, reference numbers, error codes |
| `emh_security_pkg` | `can_view_message`, `can_manage_project`, `is_authorized` (authorization schemes), `post_auth` |
| `emh_mail_pkg` | Draft, recipients (incl. distribution lists), attachments (main document / additional, `set_main_attachment`, `needs_main_document`), sign when sent, send, release, reply, forward, read/flag/folder, acknowledge, recall |
| `emh_gov_pkg` | DLP scan/preview, approver resolution, submit/approve/reject, legal hold, finding review, SLA escalation, retention purge |
| `emh_notify_pkg` | In-app notifications, optional content-free e-mail alerts via `APEX_MAIL` |
| `emh_ops_pkg` | Tasks from mail, task status, project membership |
| `emh_sign_pkg` | Message manifest, `sign`, `can_sign`, `seal_on_release`, `verify` / `verify_message`, `attachment_status`, `rotate_key` |

Error codes raised by the packages (shown to users by the APEX error handling function):
-20910 not found, -20911 not allowed, -20912 invalid state, -20913 validation,
-20914 blocked by policy.

## 3.2 Automations (scheduled work)

The scheduled work runs as APEX Automations, defined in the application (*Shared Components →
Automations*) rather than as `DBMS_SCHEDULER` jobs in the schema. They travel with the
application export, run as the parsing schema `EMH`, log every run in `APEX_AUTOMATION_LOG`,
and administrators can run, pause and resume them on page 79 without a database session.

| Automation (static ID) | Schedule | Action |
|---|---|---|
| Response deadline escalation (`emh-sla-escalation`) | Every hour at minute 05 | `emh_gov_pkg.escalate_overdue`: marks overdue responses, notifies recipient, manager and sender |
| Retention purge (`emh-retention-purge`) | Every day at 02:15 | `emh_gov_pkg.purge_expired`: deletes mail past its retention date unless on legal hold |
| Dashboard volume refresh (`emh-volume-refresh`) | Every day at 01:00 | Refreshes `MV_EMH_DAILY_VOLUME` for the dashboard |

- APEX runs all automations through its own scheduler job `ORACLE_APEX_AUTOMATIONS`, which
  must be enabled.
- APEX imports automations as *Disabled*. `apex/install_f200_as.sql` enables them at the end
  (`apex/enable_automations.sql`); after an import through App Builder run that script or
  select *Resume* on page 79.
- When upgrading from the job-based version, `database/17_jobs_to_automations.sql` drops the
  three old jobs so the work does not run twice. `database/11_jobs.sql` is kept only for a
  database without APEX; never use both.

# 4. Data model

## 4.1 Overview

![Entity overview](../diagrams/erd_overview.png){width=95%}

## 4.2 Main entities

| Table | Meaning | Key rules |
|---|---|---|
| `EMH_MESSAGES` | One row per message (draft or sent) | Status DRAFT → PENDING_APPROVAL / BLOCKED / SENT / REJECTED / RECALLED; `ref_no` unique; delete refused while `legal_hold = 'Y'` |
| `EMH_MESSAGE_RECIPIENTS` | One row per recipient per message: the mailbox | Unique (message, employee); folder, read, flag, response status, escalation |
| `EMH_ATTACHMENTS` | Files, BLOB with SHA-256 | `attachment_role` MAIN (the document the message is about) or ADDITIONAL; at most one MAIN per message (unique function-based index `ux_emh_attachments_main`); size check ≤ 50 MB at table level, setting limit and extension allow-list in the package |
| `EMH_SIGNATURES` | Signatures on sent messages | Signer, reason (AUTHOR / APPROVAL / RECEIPT), type (SEAL now, PKI later), the manifest (JSON) and its SHA-256, the HMAC seal and the key used; one per signer and reason; rows are read-only (trigger raises -20900) |
| `EMH_SIGN_KEYS` | Keys for the EMH seal | One active key; retired keys stay so old signatures can still be verified |
| `EMH_APPROVALS` | Approval steps | Rejection requires a comment (CHECK constraint) |
| `EMH_DLP_RULES` / `EMH_POLICY_VIOLATIONS` | Policy rules and their findings | Matched text stored masked |
| `EMH_CLASSIFICATIONS` | Public / Internal / Confidential / Restricted | Approval needed, retention days, forward and attachment permissions |
| `EMH_MAIL_CATEGORIES` | Request, Decision, Issue, Risk, Change request… | Standard reply time; `main_document_required` (Y for Decision records and Change requests) |
| `EMH_PROJECTS`, `EMH_OPERATIONS` | Work the mail belongs to | Operation `sla_hours` drives response deadlines |
| `EMH_TASKS` | Actions created from mail | Keeps the source message and inherits project/operation |
| `EMH_AUDIT_LOG` | Evidence | Append-only (update/delete trigger raises -20900) |

Reference tables carry optional Arabic display columns (`*_AR`, for example
`EMH_EMPLOYEES.FULL_NAME_AR` and `JOB_TITLE_AR`, `EMH_DEPARTMENTS.DEPT_NAME_AR`,
`EMH_PROJECTS.PROJECT_NAME_AR`). They are filled by `database/14_arabic_names.sql` for the
seed data and maintained on the administration forms. An empty value means "show the English
value". The function `emh_util_pkg.loc(english, arabic)` picks the right one for the current
session language; the views and report queries call it, so the stored English values and all
business logic stay unchanged.

The full column-level ERD is in Appendix A; the complete DDL is in Appendix B and in
`database/01_tables.sql` … `05_views.sql`.

## 4.3 Indexing and performance

- Every foreign key is indexed (43 indexes in `02_indexes.sql`).
- Mailbox access path: composite index `(emp_id, folder, delivered_on)` on
  recipients — the inbox query is an index range scan per user.
- Pending responses: function-based index on `CASE WHEN response_status IN
  ('PENDING','OVERDUE') THEN response_due_on END`, so the hourly escalation automation reads only open rows.
- Retention: index on `retention_until`.
- Dashboard volume chart reads the materialized view, not the message table.
- Expected volume: about 1,500 employees × 30 messages/day ≈ 16 M recipient rows per
  year. Above ~50 M rows, range-partition `EMH_MESSAGE_RECIPIENTS` by `delivered_on`
  (interval, monthly) — requires the Partitioning option on 19c EE.

# 5. Processes

## 5.1 Compose and send

![Compose and send](../diagrams/flow_send.png){width=78%}

## 5.2 Governance approval

![Approval](../diagrams/flow_approval.png){width=80%}

## 5.3 Response SLA and escalation

![SLA](../diagrams/flow_sla.png){width=78%}

## 5.4 Retention and legal hold

![Retention](../diagrams/flow_retention.png){width=62%}

## 5.5 Sign and verify

![Sign and verify](../diagrams/flow_signature.png){width=95%}

A signature covers a **manifest**: canonical JSON of the message metadata (reference number,
subject, sender, recipients, classification, category, priority, project, response flag, sent
date), the SHA-256 of the text, and the role, name, type, size and SHA-256 of every attachment,
recomputed from the stored file. The EMH seal is an HMAC-SHA256 with the active key over the
manifest hash, the signer, the reason and the time, so it proves the message, its files and
its details are unchanged since a named user signed it in EMH. Statuses: **VALID**, **CHANGED**
(the detail names what changed), **TAMPERED** (the signature row itself was altered) and
**UNVERIFIED** (a future personal-certificate signature with no verifier configured).

## 5.6 Business rules reference

| Rule | Value (seed) | Where |
|---|---|---|
| Approval required | Confidential, Restricted, any DLP REQUIRE_APPROVAL hit, ≥ 25 recipients | `send_message`, setting `BROADCAST_THRESHOLD` |
| Approver | Sender's manager → department head → governance officer; out-of-office → delegate (never the sender) | `resolve_approver` |
| Who may decide | Approver, the approver's delegate, governance officer — never the sender | `lock_for_decision` |
| Response deadline | Explicit date › operation SLA hours › category default › 48 h | `release_message` |
| Retention | Public 3 y, Internal 5 y, Confidential 7 y, Restricted 10 y | `EMH_CLASSIFICATIONS.retention_days` |
| Forwarding | Not allowed for Restricted | `allow_forward` |
| Attachments | Not allowed on Restricted; max 20 MB; pdf, docx, xlsx, pptx, png, jpg, jpeg, txt, csv, zip, msg | settings + classification |
| Recall | Sender only, only while no recipient has read it | `recall` |
| Main document | At most one per message; a new one demotes the old to ADDITIONAL; Decision records and Change requests cannot be sent without one; forwarding keeps the roles | `add_attachment`, `set_main_attachment`, `needs_main_document`, `send_message` |
| Signing | Sent messages only; sender signs as AUTHOR, an approver who approved as APPROVAL, a recipient as RECEIPT; once per part; *Sign when sent* seals at release (after approval if needed), dated with the sent date; a signature made later carries the time of signing | `emh_sign_pkg.sign`, `seal_on_release` |
| Viewing in the browser | Inline only for PDF, PNG and JPEG, typed by file extension (never by the uploaded MIME type); text and CSV shown as text / table (first 30 KB); everything else downloads | `EMH_DOWNLOAD` process, page 6 |
| Read receipts | Logged for Confidential and Restricted | `mark_read` |
| Task without a message | Needs a project or an operation (an operation's project is taken from the operation; it must match a chosen project). Not on a closed or cancelled project, nor on a completed or cancelled operation. Added by the PM, lead or members of the project; for an operation also its owner and its department; and by PMO and administrators. The assignee must work on the project or operation (owner, department, or PM / lead / member); stakeholders and observers cannot be assigned | `emh_ops_pkg.create_task`, `emh_security_pkg.can_add_task`, `works_on` |

**DLP rules shipped in the seed** (Oracle POSIX regular expressions — `\b` is not supported
by Oracle, so word boundaries are written as `(^|[^[:alnum:]])`):

| Rule | Action | Severity |
|---|---|---|
| Payment card number | Block | Critical |
| Password disclosure (`password:` / `pwd=`) | Block | Critical |
| IBAN | Require approval | High |
| Salary information | Require approval | Medium |
| Tender / bid price | Warn | Medium |

# 6. User interface and user experience

## 6.1 Design language

The visual identity is a **registry office**: official correspondence that is filed,
stamped and traceable, not a consumer inbox.

| Token | Value | Used for |
|---|---|---|
| Ink | `#1C2733` | Header, text |
| Paper | `#F2F4F3` | Page background |
| Royal blue | `#24439C` (hover `#2F56C4`, navigation `#172A63`, tint `#E7ECF9`) | Header, primary actions, selection, links |
| Gold | `#C9A227` for fills, rules and badges (navy text on gold); `#8C6A0B` for gold text on white | Header rule, notification badge, anything waiting on a decision (pending approval, awaiting response), focus rings |
| Classification | green `#3f8f5a`, blue `#3a6ea5`, amber `#c27c1a`, red `#b3362f` | Public, Internal, Confidential, Restricted |
| Type | IBM Plex Sans (text), IBM Plex Sans Condensed (headings, numbers) | Bundled as static files — no external font service |

Two signature elements carry the identity:

- **Classification tab** — every mail row has a coloured tab on its leading edge; the tab
  gets wider as the classification gets stricter, so sensitivity is visible before reading.
- **Registry stamp** — an opened message shows its reference number in a stamp styled by
  classification, the way a registry office stamps incoming paper.

Accessibility: visible keyboard focus, colour is never the only signal (classification is
also written), WCAG AA contrast on text, reduced-motion respected, layout reflows to one
column on phones, logical CSS properties so Arabic (RTL) mirrors correctly.

### Arabic interface and right-to-left layout

The whole interface is available in **English and Arabic**. Choosing Arabic switches the page
direction to right to left: the navigation moves to the right, the classification tab moves
to the right-hand edge of each mail row, icons that point (sign out, next, back) are mirrored,
and numbers stay in Western digits so reference numbers and dates read the same in both
languages. Content that people type (names, subjects, message text) keeps its own direction,
so an English subject inside the Arabic layout still reads left to right and is not cut on
the wrong side.

| Part | How it is translated in APEX |
|---|---|
| Labels, headings, buttons, region titles, column headings, LOV values | APEX translation repository; app 200 is published as translated app 2001 (`ar`, right to left) |
| Text built in PL/SQL and SQL (greetings, KPI captions, status chips, notifications) | Text Messages (`EMH_*` keys) read with `apex_lang.message`, with English and Arabic versions |
| Codes stored in the database (status, priority, classification, category) | `EMH_C_<CODE>` Text Messages; the code stays in the table, only the label is translated |
| APEX's own texts (report toolbar, pagination, "2 months ago", dialogs, date picker) | Arabic versions of the APEX built-in messages, shipped in the application |
| Reference data names: people, job titles, departments, projects, operations, distribution lists, roles, DLP rules, classifications, categories, setting descriptions | `*_AR` columns read through `emh_util_pkg.loc` in views, LOVs and report SQL |
| Codes shown in reports (status, priority, type, audit event and entity, Y/N flags, job states) | Report columns pass the code through the `EMH_C_<CODE>` label; the code column stays hidden for filters and sorting |
| Approval reasons, card captions, error and "not found" messages, the footer version ("Release 1.0") | Text Messages; the stored approval reason is translated by pattern |

**Kept as written, on purpose:** text people type (subjects, message bodies, comments, task
titles), identifiers (reference numbers, project and operation codes, usernames, e-mail
addresses, DLP patterns, job names, URLs) and the audit trail details, which are an evidence
record and must show exactly what was logged.

### Light and dark theme

Each user can switch between a **light** theme (Vita with the EMH layer) and a **dark** theme
(Vita - Dark with the same layer). The dark theme keeps the identity: navy surfaces, the gold
rule and badges, and the same classification colours, lightened enough to keep AA contrast.

Colours are design tokens (`--emh-*` CSS variables in `emh-theme.css`), each with a light and a
dark value, so every component takes the right colour for the theme. Charts use their own
tokens, tuned for contrast on each background:

| Token | Used for | Light | Dark |
|---|---|---|---|
| `--emh-chart-1` | All mail, answered on time, bars | royal blue `#24439c` | soft blue `#7f9df2` |
| `--emh-chart-2` | High priority, answered late | gold `#b58f17` | bright gold `#e8c24f` |
| `--emh-chart-3` | Overdue, no answer | red `#b3362f` | coral `#f0776e` |
| `--emh-chart-4` | Within deadline (open) | pale blue `#b9c6ec` | slate `#3d4b74` |

In APEX every chart has the initialization function `emh.chartOptions` (in `emh-app.js`): the
chart SQL names its colours in the light palette and the function swaps them for the current
theme's tokens when the page loads; switching theme reloads the page. The mail volume chart is
a line with a translucent area, so the high-priority series never hides the total.

| Choice | Where | Remembered |
|---|---|---|
| Language | العربية / English link in the navigation bar and on the sign-in page | User preference `EMH_LANGUAGE`, restored at every sign-in |
| Theme | Moon / sun button in the navigation bar | APEX theme style user preference |

A language chosen on the sign-in page wins over the saved preference and becomes the new
preference.

## 6.2 Screens

The screens below are from the clickable prototype (`prototype/`), which runs on data
exported from the seeded database and mirrors the package rules. They were captured by the
automated UI test run.

![Sign in (page 9999)](../screens/01_login.png){width=92%}

![Dashboard (page 1) — status strip, volume trend, SLA, project health](../screens/02_dashboard.png){width=92%}

![Mailbox (page 2) — folders, facets, classification tabs, reading pane with registry stamp](../screens/03_mailbox_reading.png){width=92%}

![Compose (page 4) — live policy warning while typing](../screens/04_compose_policy_warning.png){width=92%}

![Compose a confidential message linked to a project](../screens/05_compose_confidential.png){width=92%}

![Sender view — waiting for approval](../screens/06_sent_pending_approval.png){width=92%}

![Create task from a message](../screens/07_create_task.png){width=92%}

![Tasks board (page 20)](../screens/08_tasks_board.png){width=92%}

![Projects (page 10)](../screens/09_projects.png){width=92%}

![Project workspace (page 11)](../screens/10_project_workspace.png){width=92%}

![Operations (page 15)](../screens/11_operations.png){width=92%}

![Approvals (page 30)](../screens/12_approvals.png){width=92%}

![Confidential message received](../screens/13_confidential_received.png){width=92%}

![Notifications](../screens/14_notifications.png){width=92%}

![Governance — policy findings (page 40)](../screens/15_governance_findings.png){width=92%}

![Governance — DLP rules (page 41)](../screens/16_governance_dlp_rules.png){width=92%}

![Governance — classifications (page 42)](../screens/17_governance_classifications.png){width=92%}

![Audit trail (page 50)](../screens/18_audit_trail.png){width=92%}

![Reports (page 60)](../screens/19_reports.png){width=92%}

![Administration — employees (page 70)](../screens/20_admin_employees.png){width=92%}

![Message with its main document, additional files and signatures (page 3)](../screens/30_message_attachments.png){width=92%}

![Attachment viewer (page 6) — CSV shown as a table, previous / next](../screens/31_viewer.png){width=92%}

![Compose (page 4) — main document, additional attachments, sign when sent](../screens/32_compose_attachments.png){width=92%}

![A file changed after signing — the signature and the file are marked](../screens/33_signature_changed.png){width=92%}

![Viewer in Arabic, right to left](../screens/34_ar_viewer.png){width=92%}

![Add task without a message, from a project (page 22)](../screens/35_add_task.png){width=92%}

![Operation page with its tasks and Add task](../screens/36_operation_tasks.png){width=92%}

![Dashboard on a phone](../screens/21_mobile_dashboard.png){width=40%}

### Screens page in the prototype

The prototype has a gallery of the real APEX screens, so people who review the prototype
can compare it with the delivered application. It is reachable in two ways:

- from the sign-in page, with the link *See screens of the real APEX app* (no sign-in needed);
- after sign-in, from **About → APEX screens** in the navigation menu.

Each card shows one APEX screen with a title and a one-line description. Selecting a card
opens a full-size viewer with *Previous*, *Next* and *Close*; the arrow keys move between
screens and Esc closes the viewer. On a phone the cards stack in one column. The 11 images
are WebP copies of the APEX test screenshots in `prototype/screens/` (about 520 KB in total).

| Screen in the gallery | APEX page |
|---|---|
| Sign in | 9999 |
| Dashboard, organisation view | 1 |
| Mailbox with reading pane | 2 |
| Message | 3 |
| Compose | 4 |
| Confidential mail held for approval | 3, with the banner from the global page 0 |
| Approval review | 30/31 |
| Notifications | 5 |
| DLP rule check | 41 (Governance — DLP rules) |
| Communication register | 60 |
| Automations | 79 |

![Prototype — Screens page (gallery of APEX screens)](../screens/22_screens.png){width=92%}

![Prototype — full-size viewer with Previous, Next and Close](../screens/23_screens_viewer.png){width=92%}

![Prototype — Screens page on a phone](../screens/24_mobile_screens.png){width=40%}

### Screens of the APEX application

Captured from the imported application (APEX 24.1, Universal Theme with the EMH theme
layer) by the automated APEX test run.

![APEX - Sign in (page 9999)](../screens/apex/login_card.png){width=45%}

![APEX - Dashboard (page 1)](../screens/apex/rami_p1.png){width=92%}

![APEX - Mailbox with reading pane (page 2)](../screens/apex/flow_mailbox_reading.png){width=92%}

![APEX - Message with actions and conversation (page 3)](../screens/apex/flow_message.png){width=92%}

![APEX - Compose (page 4)](../screens/apex/flow_compose.png){width=92%}

![APEX - Compose with main document, additional attachments and Sign when sent (page 4)](../screens/apex/flow_compose_attachments.png){width=92%}

![APEX - Message with attachments and signatures (page 3)](../screens/apex/flow_message_attachments.png){width=92%}

![APEX - Attachment viewer (page 6)](../screens/apex/flow_viewer.png){width=92%}

![APEX - Approval review dialog (pages 30/31)](../screens/apex/flow_approval_review.png){width=92%}

![APEX - Notifications dialog from the bell in the navigation bar (page 5)](../screens/apex/flow_notifications.png){width=92%}

![APEX - Classification banner from the global page on a Confidential message](../screens/apex/flow_confidential_banner.png){width=92%}

![APEX - New task without a message, opened from a project's Tasks tab (page 22)](../screens/apex/flow_add_task.png){width=92%}

![APEX - Operation page with its tasks and Add task (page 16)](../screens/apex/flow_operation_tasks.png){width=92%}

### Arabic and dark theme

![APEX - Sign in in Arabic](../screens/apex/ar_login.png){width=92%}

![APEX - Dashboard in Arabic, right to left](../screens/apex/ar_dashboard.png){width=92%}

![APEX - Mailbox in Arabic with the reading pane](../screens/apex/ar_mailbox.png){width=92%}

![APEX - Compose in Arabic](../screens/apex/ar_compose.png){width=92%}

![APEX - Response SLA report (interactive report) in Arabic](../screens/apex/ar_sla_report.png){width=92%}

![APEX - Dashboard in Arabic, dark theme](../screens/apex/ar_dark_dashboard.png){width=92%}

![APEX - Mailbox in Arabic, dark theme](../screens/apex/ar_dark_mailbox.png){width=92%}

![APEX - Dashboard in English, dark theme](../screens/apex/en_dark_dashboard.png){width=92%}

![APEX - Administration, Automations (page 79), after pausing the retention purge](../screens/apex/flow_automations.png){width=92%}

![Prototype - Dashboard in Arabic](../screens/26_ar_dashboard.png){width=92%}

![Prototype - Sign in in Arabic, dark theme](../screens/29_ar_dark_login.png){width=92%}

## 6.3 Page map

| Page | Name | APEX components | Authorization |
|---|---|---|---|
| 0 | Global page | Dynamic content: classification banner on pages 3 and 4 for Confidential and Restricted mail | all |
| 1 | Dashboard | Dynamic content (status strip), charts, classic report | all |
| 2 | Mailbox | Faceted search, classic report (EMH Mail Row template), dynamic content reading pane | all |
| 3 | Message | Dynamic content (message), timeline report, attachments (main document card + additional list), signatures with *Sign* / *Verify signatures*, action buttons, legal hold | all + `can_view_message` |
| 4 | Compose | Popup LOV (multi-value) recipients, textarea, *Main document* and *Additional attachments* file items, *Sign when sent*, draft attachments with *Make main* / *Remove*, server-side DA for the policy hint | all |
| 6 | Attachment (modal) | Dynamic content viewer: PDF frame, image, CSV table, text; previous / next; download; SHA-256 | all + `can_view_message` |
| 5 | Notifications (modal) | Dynamic content list; opening one marks it read and goes to the item; *Mark all as read*. Opened from the bell in the navigation bar, whose badge shows the unread count | all |
| 10–11 | Projects | Cards, region display selector, IR | members, PMO, auditors |
| 15–16 | Operations | Cards, IR; operation page lists its messages and its tasks, with *Add task* | all |
| 20–22 | Tasks | IR with control break, modal status form, modal *New task* form (project, cascading operation and assignee lists) opened from My tasks, a project's Tasks tab and an operation page | all; *Add task* only for people who may add (`can_add_task`) |
| 30–31 | Approvals | IR, modal decision | approver, delegate, GOV_OFFICER |
| 40–46 | Governance centre | IR + modal forms (findings, DLP rules, classifications, legal holds) | GOV_OFFICER |
| 47–48 | Mail categories | IR + modal form (standard reply time, main document required) | GOV_OFFICER |
| 50 | Audit trail | IR (download) | AUDITOR, GOV_OFFICER |
| 60–62 | Reports | IR, chart, classic report | all (register limited by classification) |
| 70–79 | Administration | IR + modal forms, role list, automations (run, pause, resume) | ADMIN (projects: PMO) |
| 9999 | Sign in | Login | public |

The delivered application is `apex/f200_enterprise_mail_hub.sql`. Build instructions for each page: Appendix C (`apex/APEX_BUILD_GUIDE.md`). Region SQL:
`apex/page_sql/region_queries.sql`.

# 7. Dashboards and reports

## 7.1 Dashboard (page 1)

| KPI / chart | Type | Source | Why it matters |
|---|---|---|---|
| Unread in inbox | Strip number | `v_emh_mailbox` | Personal workload |
| Awaiting my response | Strip number | `v_emh_mailbox` | What others are waiting on |
| Overdue responses | Strip number, red when > 0 | `v_emh_mailbox` | SLA risk |
| Waiting for my approval | Strip number, gold when > 0 | `v_emh_approval_queue` | Governance bottleneck |
| Open tasks | Strip number | `emh_tasks` | Follow-up |
| Mail volume, 60 days | Line | `mv_emh_daily_volume` | Trend; spikes before milestones |
| Response SLA | Donut (Met / Late / Overdue / Within deadline) | `v_emh_response_tracking` | Responsiveness; drills to report 61 |
| Project communication health | Table | `v_emh_project_comm` | Projects with silence or overdue answers |
| Volume by department | Bar | `mv_emh_daily_volume` | Load distribution |

**Scope.** The dashboard opens on *Me*: mail you sent or received, the response SLA of that
mail, the projects you are a member of, and mail you received by sender department. Managers,
auditors and administrators also see a *Me / Organisation* toggle (`P1_SCOPE`). *Organisation*
switches the four regions to all mail, refreshed in place without reloading the page. The
status strip is always personal. Every region query checks the role again, so an employee
who forges `P1_SCOPE=ORG` still gets only their own figures.

![APEX - Dashboard in Organisation scope](../screens/apex/flow_dashboard_scope_org.png){width=92%}

## 7.2 Reports

| No. | Report | Content | Audience |
|---|---|---|---|
| 60 | Communication register | Every sent message: reference, sender, department, classification, project, operation, date | Auditors see all; others Public/Internal only |
| 61 | Response SLA | One row per requested response: due, answered, elapsed hours, result | Managers, PMO |
| 62 | SLA by department | Requests, % on time, average hours, breached | Management |
| 40 | Policy findings | DLP hits with masked match and review status | Governance |
| 50 | Audit trail | All audited events | Audit, governance |
| 11 | Project correspondence | All mail, open responses and tasks of one project | Project team |

All Interactive Reports allow download to CSV, Excel and PDF.

# 8. Integration with projects and operations

- **Linking:** compose offers the user's projects and the operations of the chosen
  project (cascading list). A reply inherits the link.
- **Deadlines:** an operation's `sla_hours` sets the response deadline of mail linked to it.
- **Tasks:** any message can become a task; the task keeps the source message and
  project/operation and appears on the project workspace. Tasks can also be added without a
  message, straight on a project or an operation, by the people who work on it; the
  assignee is told through a notification and the audit trail records that the task has no
  source message.
- **Health:** `v_emh_project_comm` combines mail in the last 30 days, open and overdue
  responses, open tasks and pending approvals per project.
- **API option:** the packages are callable from ORDS REST handlers, so the projects or
  ERP system can post notifications as EMH messages (for example "milestone approved").

# 9. Security

## 9.1 Controls

| Threat | Control |
|---|---|
| Reading someone else's mail by changing an ID in the URL | Checksum on ID items; queries bound to `:G_EMP_ID`; `can_view_message` before showing a message, thread or attachment; denied attempts audited |
| Approving one's own mail | `lock_for_decision` refuses the sender; tested (TC-DB-06, TC-DB-07) |
| Leaking credentials, card numbers, IBANs | DLP blocks or routes to approval; findings stored masked |
| Forwarding restricted mail | `allow_forward = 'N'`; tested (TC-DB-18) |
| Malicious attachments | Extension allow-list, size limit, SHA-256 recorded; the viewer shows inline only PDF and images with a content type set from the extension, so an HTML or script file can never run in the application's origin |
| Changing a file or a message after it was signed | Signature manifest with SHA-256 of the text and of every file; HMAC seal; signature rows read-only; *Verify* names what changed and writes SIGNATURE_BROKEN to the audit trail |
| Stealing the seal key | Key in `EMH_SIGN_KEYS`, readable only by the EMH schema (no grants, not shown on any page); `rotate_key` retires it. For production keep the key in an Oracle wallet or an HSM and read it in `emh_sign_pkg` only. Personal certificates (PKI, `sig_type = 'PKI'`) can be added later with the same manifest |
| Cross-site scripting through rich text | `apex_escape.html_allowlist` on display; escaping everywhere else |
| Tampering with evidence | Audit log append-only; legal hold blocks deletion at trigger level |
| SQL injection | No dynamic SQL built from input; all values bound |
| Content leaving the system in alerts | E-mail alerts carry no subject or body, only a link |
| Optional defence in depth | VPD policy on recipients (`12_vpd_optional.sql`) |

## 9.2 Findings on the house authentication package `AUTH.Pkg_Security`

EMH authenticates through the shared package. Its legacy functions `Authenticate_User_`
and `Process_Login_` have issues that should be fixed before EMH goes live, in order of
severity:

1. **Passwords can be recovered.** Some are stored in plain text (`ready_flag = 0`), the rest
   with single DES and a key written in the package body (`'12345678'`). Anyone who can read
   the source or the table can recover every password. *Fix:* salted SHA-256 via
   `DBMS_CRYPTO`, migrated transparently at next login.
2. **`DBMS_OBFUSCATION_TOOLKIT` is deprecated** and DES is broken.
3. **User enumeration.** Different messages for "user not found", "wrong password" and
   "account disabled" tell an attacker which usernames exist. *Fix:* one generic message
   until the password is verified.
4. **No lockout or throttling** on failed attempts. *Fix:* `failed_logins`, `locked_until`.
5. `p_Password = ''` is never true in Oracle (`''` is NULL) — dead code.
6. `padstring` is used before it is declared — compiles only if declared in the spec.
7. `role_count NUMBER(2)` overflows with more than 99 rows.
8. Username case is handled differently in `users` (case-sensitive) and in `AUTHS`/ACL
   (`UPPER`). *Fix:* normalise once with `UPPER(TRIM())`.
9. No `NO_DATA_FOUND` handler when the app is missing from `AUTH.APPS`.
10. Hardcoded routing (app 135, pages 1/30/207) and use of the internal
    `Wwv_Flow_Custom_Auth_Std`. *Fix:* home page per app in `AUTH.APPS`; Custom
    authentication scheme with `authenticate` + `post_auth`.

EMH is configured for the hardened `auth.pkg_security.authenticate` /
`post_auth` pair (see the APEX build guide, section 3.2).

# 10. Testing

## 10.1 Strategy

| Level | Tool | What | Result |
|---|---|---|---|
| Database unit/integration | PL/SQL script `database/tests/run_tests.sql` | Every business rule through the package API, as different users | **63 passed, 0 failed** |
| Region SQL | python-oracledb parse of every query in `region_queries.sql` | Columns and syntax match the schema | All parse (except `apex_util.get_since`, APEX-only) |
| UI end-to-end | Playwright + Chromium, `tests/e2e_prototype.js` | 72 checks across 7 users on the prototype, incl. adding a task without a message from a project, an operation and My tasks, main document and additional files, the viewer (PDF, CSV, arrow keys, Arabic), signing, verifying and a changed file, mail categories, the Screens page, the online design document, mobile, Arabic / right to left, dark theme and JS errors | **72 passed, 0 failed** |
| APEX application, smoke | Playwright + Chromium through ORDS, `tests/apex/apex_smoke.js` | Every page as 3 roles: no APEX/ORA/JS errors; authorization blocks 12 forbidden page visits | **43 passed, 0 failed** |
| APEX application, flows | Playwright, `tests/apex/apex_flows.js` | Read in reading pane, reply and send, confidential mail to approval with classification banner, manager approves, DLP hint while typing, task from message and status dialog, notification badge, open a notification and mark all as read, DLP rule validation, dashboard Me / Organisation toggle (manager widens the project list, note follows, no JS errors, employee has no toggle), a Decision record refused without a main document, sent with a main document and an additional file and *Sign when sent*, the viewer (inline PDF headers, next file as a table), Verify, mail categories admin, a task added without a message from a project (people limited to those who work on it, Cancel closes the dialog), a task with neither project nor operation refused, the assignee sees it, no *Add task* for a stakeholder, a task added from an operation page, the *Administration* menu links to *Automations*, the three automations listed and active after import, *Run now* with a successful run in *Recent runs*, *Pause* and *Resume* | **51 passed, 0 failed** |
| APEX application, Arabic and theme | Playwright, `tests/apex/apex_i18n.js` | Arabic from the sign-in page, kept after sign-in, right to left; no untranslated message keys on 15 pages; report toolbar, headings and status chips in Arabic; dark and light theme switch; both choices remembered at the next sign-in; back to English | **13 passed, 0 failed** |
| APEX export re-install | SQL*Plus `@apex/install_f200_as.sql EMH 201` | The delivered `f200` file installs as a new app ID with its Arabic translation (published as `<id>1`) and passes the suites | **Passed** |
| User acceptance | Manual checklist (10.4) | Business scenarios by key users | To run in UAT |

The APEX suites also cover the fixes made with the Arabic data labels: the project page (11)
opens again (a PL/SQL `NOT EXISTS` in its access check did not compile), and pages 3, 11 and 16
opened without an ID show "This message / project / operation does not exist" instead of a
generic error.

The database tests ran on Oracle Database 23ai Free in a container, using only SQL and
PL/SQL features available in 19c (identity columns, `LISTAGG … ON OVERFLOW`, no BOOLEAN
columns, no 23ai-only syntax). Repeat the run on the target 19c database during
installation.

## 10.2 How to run

```bash
# database (as EMH, after install.sql) - prints PASS/FAIL per case and a summary
sqlplus emh@//host:1521/service @database/tests/run_tests.sql

# UI tests on the prototype
cd prototype && python3 -m http.server 8765 &
node tests/e2e_prototype.js http://localhost:8765/index.html docs/screens

# APEX application through ORDS (demo users need APEX accounts in DEV/TEST; their password in EMH_DEMO_PASSWORD)
export EMH_DEMO_PASSWORD='<demo users password>'
node tests/apex/apex_smoke.js http://host:8080/ords emh200
node tests/apex/apex_flows.js http://host:8080/ords emh200
node tests/apex/apex_i18n.js http://host:8080/ords emh200
```

The APEX tests ran on APEX 24.1.0 with ORDS 26.3 against Oracle Database 23ai Free.

The database test script creates its own messages (subject prefix `TC-`) through the
package API and leaves them in place, so it can be re-run; run it in DEV or TEST only, never
in production.

## 10.3 Database test cases

| ID | Case | Expected |
|---|---|---|
| TC-DB-01 | Send internal mail | Delivered, reference number assigned |
| TC-DB-02 | Notification | New-mail notification created |
| TC-DB-03 | Send without recipients | Refused |
| TC-DB-04 | Confidential mail | Pending approval, not delivered |
| TC-DB-05 | Approver | Routed to the line manager |
| TC-DB-06 | Self-approval | Refused |
| TC-DB-07 | Unrelated user approves | Refused |
| TC-DB-08 | Approve | Delivered |
| TC-DB-09a/b | Reject | Comment required; mail back to Drafts and editable |
| TC-DB-10 | Password in body | Blocked; finding masked |
| TC-DB-11 | Card number | Blocked |
| TC-DB-12 | IBAN | Approval required |
| TC-DB-13 | Policy preview | Warning returned while composing |
| TC-DB-14/15 | Reply | Response marked RESPONDED; reply threaded |
| TC-DB-16/17 | Recall | Refused after read; allowed before read |
| TC-DB-18 | Forward restricted | Refused |
| TC-DB-19/20 | View access | Outsider refused; auditor allowed |
| TC-DB-21 | Delete under legal hold | Refused |
| TC-DB-22 | Change audit log | Refused |
| TC-DB-23–25 | Tasks | Inherit project; stranger cannot update; assignee completes |
| TC-DB-26 | Distribution list | Expanded; TO wins over CC |
| TC-DB-27a/b | Attachments | .exe refused; PDF stored with SHA-256 |
| TC-DB-28 | Attachment on restricted | Refused |
| TC-DB-29/30 | Delegation | Delegate receives approval; delegate is never the sender |
| TC-DB-31 | Broadcast | Approval required at threshold |
| TC-DB-32 | SLA escalation (`emh_gov_pkg.escalate_overdue`) | Overdue marked; manager notified |
| TC-DB-33/34 | Ownership | Reply to foreign mail refused; foreign draft protected |
| TC-DB-35 | Audit | Events recorded (incl. SIGNATURE_ADDED and SIGNATURE_BROKEN) |
| TC-DB-36a/b/c | Main document | A second MAIN demotes the first; *make main* swaps them; an unknown role is refused |
| TC-DB-37a/b | Category rule | Decision record without a main document refused; with one it is sent |
| TC-DB-38 | Forward | Attachments keep their roles |
| TC-DB-39 | Sign when sent | Sealed at release, VALID; files show SIGNED |
| TC-DB-40 | Manifest | Holds the metadata, text hash and every file's hash |
| TC-DB-40b | Release seal date | A seal made when a message is released carries the message's sent date, also when the message was back-dated, and verifies as valid |
| TC-DB-41a/b | Receipt | Recipient signs; a second signature in the same part refused |
| TC-DB-42 | Outsider | Cannot sign |
| TC-DB-43/43b | Changed file | CHANGED and the detail names the file; *verify_message* reports it |
| TC-DB-44a/b | Signature record | Update refused (-20900); a forged row is TAMPERED |
| TC-DB-45 | Approval first | The seal waits for the approval and is made at delivery |
| TC-DB-46a | Task without a message | The project manager adds a task to the project; the assignee is notified |
| TC-DB-46b | Task on an operation | The task takes the operation's project |
| TC-DB-46c | Stakeholder | Cannot add a task (-20911) |
| TC-DB-46d | Assignee | An observer cannot be assigned (-20913) |
| TC-DB-46e | Neither | A task with no project and no operation is refused (-20913) |
| TC-DB-46f | Mismatch | An operation of another project is refused (-20913) |
| TC-DB-46g | Department | A colleague in the operation's department adds a task |
| TC-DB-46h | Cancelled operation | No new tasks (-20912) |
| TC-DB-46i | PMO | Adds a task to any project; the audit trail says *without a message* |

## 10.4 User acceptance checklist

| # | Scenario | User | Pass criteria |
|---|---|---|---|
| 1 | Sign in, see own dashboard numbers | Employee | Numbers match the mailbox folders |
| 2 | Send a request linked to a project, response required | Employee | Reference number; recipient sees "awaiting response" with the right due date |
| 3 | Reply to the request | Recipient | Request leaves "awaiting response" for the recipient |
| 4 | Send Confidential mail | Employee | Status "waiting for approval"; recipient does not see it yet |
| 5 | Approve / reject with comment | Manager | Approved mail delivered; rejected mail returns to sender's Drafts with the comment |
| 6 | Manager out of office | Manager + delegate | Request goes to the delegate |
| 7 | Type a password in a mail | Employee | Live warning; send blocked; governance officer sees masked finding |
| 8 | Open someone else's message by URL | Employee | Access refused; attempt in the audit trail |
| 9 | Leave a request unanswered past due date | Recipient | After the hourly escalation automation (or *Run now* on page 79): overdue, manager notified |
| 10 | Create task from mail | Employee | Task on the board and in the project workspace |
| 11 | Place a legal hold | Governance officer | Message survives the retention purge |
| 12 | Download report 61 to Excel | Manager | File opens with correct columns |
| 13 | Use on a phone | Any | No horizontal scrolling; all actions reachable |
| 14 | Keyboard only | Any | Every action reachable with Tab/Enter; focus visible |
| 15 | Switch to Arabic, send and read mail | Any | Layout right to left; every label in Arabic; English subjects still readable |
| 16 | Switch to the dark theme, sign out and in again | Any | Dark theme and language kept; text readable on every page; chart series clearly visible |
| 18 | Send a Decision record without a main document, then with one and *Sign when sent* | Employee | Refused first; then sent, *Signed as the sender*, files marked Signed |
| 19 | Open the main document and the other files in the viewer | Recipient | PDF and images shown in the page, CSV as a table; arrows move between files; Download works |
| 20 | Sign a received message, then *Verify signatures* | Recipient | Receipt signature listed; all signatures valid |
| 21 | Mark a category *Main document required* | Governance officer | Mail of that category cannot be sent without a main document |
| 22 | Add a task on a project from its *Tasks* tab, without a message | Project member | Only people who work on the project can be chosen; the assignee gets a notification and sees it in *My tasks* |
| 23 | Open a project as a stakeholder | Stakeholder | No *Add task* button |
| 24 | Open *Administration → Automations*, run *Dashboard volume refresh* now, pause and resume *Retention purge* | Administrator | Three automations, active after install; the run shows *Successful* under *Recent runs*; status changes to *Disabled* and back to *Active*; each action is in the audit trail |
| 17 | In Arabic, open the dashboard, projects, approvals and admin employees | Any / admin | Names of people, departments and projects, status and priority labels, approval reasons and the footer version in Arabic; subjects and codes as written |

# 11. Deployment

1. **DBA:** create user `EMH`, run `database/00_grants_as_dba.sql` (privileges, quota,
   `EXECUTE ON DBMS_CRYPTO`; optional `DBMS_RLS`, `CTXAPP`).
2. **As EMH:** `@database/install.sql` — tables, indexes, triggers, views, packages, seed,
   no scheduler jobs (the scheduled work is in the APEX application); ends with a list of
   invalid objects (must be empty).
3. For production run only part A of `10_seed_data.sql` (reference data: roles,
   classifications, categories, settings, DLP rules). Part B is the demo organisation and
   mail traffic for DEV/TEST/training. Load real departments, employees (usernames as in
   `AUTH.USERS`), roles, projects and operations instead.
4. Review settings in `EMH_SETTINGS` (`APP_URL`, `SMTP_ENABLED`, `BROADCAST_THRESHOLD`,
   `USE_AUTH_PKG = 'Y'`).
5. Optional: `@database/12_vpd_optional.sql`.
6. **As EMH, after APEX is installed:** `@database/13_apex_error_handler.sql` (the
   application's error handling function).
   *Upgrading an existing installation* to the Arabic names: run
   `@database/14_arabic_names.sql` (needs a UTF-8 client, `NLS_LANG=…AL32UTF8`; it stops
   otherwise), then `emh_util_pkg` spec and body, then `05_views.sql` (ORA-12006 and ORA-00955
   for the materialized view and its index can be ignored). A new install runs it from
   `install.sql`.
   *Upgrading to attachments with roles and signatures:* as SYS grant `EXECUTE ON
   DBMS_CRYPTO` to EMH if it is missing, then as EMH run `@database/15_main_attachment.sql`,
   `@database/16_signatures.sql`, the `emh_sign_pkg` and `emh_mail_pkg` specs, then their
   bodies, then `05_views.sql`. Both scripts are safe to run twice.
7. **APEX:** import `apex/f200_enterprise_mail_hub.sql` into the workspace mapped to `EMH`
   (*App Builder → Import*, or `@apex/install_f200_as.sql <WORKSPACE> <APP_ID>` in SQL*Plus).
   Static files (theme CSS, JavaScript, fonts) are inside the export. The install script
   also enables the three automations; after an App Builder import run
   `@apex/enable_automations.sql <WORKSPACE> <APP_ID>`. Check that the APEX job
   `ORACLE_APEX_AUTOMATIONS` is enabled.
   *Upgrading from the job-based version:* as EMH run `@database/17_jobs_to_automations.sql`.
8. **Authentication:** the export arrives with *Oracle APEX Accounts* current, for DEV/TEST.
   For production make *EMH Custom (AUTH.Pkg_Security)* current (*Shared Components →
   Authentication Schemes*) after the hardened `AUTH.Pkg_Security.authenticate` is
   installed (section 9.2). Both schemes call `emh_security_pkg.post_auth`.
9. Run the APEX test suites (section 10.2) and the UAT checklist.
10. Never run `database/uninstall.sql` or `database/tests/apex_stubs_for_validation.sql` in
   an APEX database.

# 12. User manual

## 12.1 Signing in

Open the EMH link, enter your company username and password. If sign-in fails you see one
general message; after five failed attempts the account is locked for 15 minutes.

![The sign-in page](../screens/apex/login_card.png){width=40%}

**Language.** Under the sign-in button choose **العربية** for Arabic or **English**. The page
turns at once, and your choice is kept the next time you sign in. Once signed in, use the
same link in the top bar to change language on any page.

**Theme.** Choose the moon button in the top bar for the dark theme, the sun button to go
back to the light theme. EMH remembers your choice.

## 12.2 Your dashboard

The strip at the top shows what needs your attention: unread mail, requests waiting for
your answer (red when overdue), approvals waiting for you (gold), and open tasks. Click a
number to open the list behind it.

The charts and the project table below the strip show your own mail and projects. If you are
a manager, auditor or administrator, use **Show figures for: Me / Organisation** to switch
them to the whole organisation. The line under the toggle tells you which view you are
looking at. Organisation volume and department figures are refreshed every night at 01:00.

**Notifications:** the bell at the top right shows how many notifications you have not
read. Click it to see the latest ones. Click a notification to go straight to the message,
task or approval; it is then marked as read. *Mark all as read* clears the badge, and
*Show older* lists notifications older than a week.

## 12.3 Reading mail

- **Folders:** Inbox, Awaiting my response, Flagged, Sent, Drafts and returned, Archive,
  Trash.
- The coloured tab on the left of each message shows its classification: green Public,
  blue Internal, amber Confidential, red Restricted (wider = more sensitive).
- Use the filters (classification, project, priority, unread) and the search box to narrow
  the list. Press `/` to jump to search.
- Click a message to read it. The stamp at the top shows its reference number — quote it
  when you refer to the message elsewhere.
- In the list, a gold chip shows the **main document** of a message, the paperclip how many
  other files it has, and *Signed* that someone signed it.
- **Attachments:** the main document is shown first, in a card with **Preview** and
  **Download**; the other files are listed under *Additional attachments*. Click a file name
  to open it in the **viewer**: PDF files and pictures are shown in the page, CSV files as a
  table and text files as text. Use **Previous** / **Next** or the arrow keys to move between
  the files, and **Download** to keep a copy. The SHA-256 fingerprint at the bottom identifies
  the exact file.
- **Signatures:** the *Signatures* section lists who signed, in what part (sender, approver,
  recipient receipt) and when. Click **Sign** to add your own signature, and **Verify
  signatures** to check that nothing changed since. *Changed since signing* next to a file, or
  a red signature, means the message, its details or that file differ from what was signed.
- A banner under the header marks **Confidential** (amber) and **Restricted** (red)
  messages, and drafts with those classifications. Restricted mail is for its named
  recipients only: do not forward, print or copy it outside EMH.

## 12.4 Writing mail

1. Click **Compose** (or press `c`).
2. Add people in **To**, **Cc**, **Bcc**, or a **distribution list**.
3. Choose the **classification**. When in doubt, choose Internal. Confidential and
   Restricted mail goes to your manager for approval before it is delivered.
4. Choose the **category** (Request, Decision, Issue, Risk…) and link the **project** and
   **operation** it belongs to.
5. Switch on **Response required** if you need an answer. Leave the date empty to use the
   operation's or category's standard deadline.
6. Write the message. Put the document the message is about in **Main document** (for
   example the decision or the change form; Decision records and Change requests cannot be
   sent without one) and any supporting files in **Additional attachments** (PDF, Office,
   images, CSV, ZIP; max 20 MB each; not allowed on Restricted mail). Under *Attachments of
   this draft* you can **Make main** another file or **Remove** one.
7. Switch on **Sign when sent** to add your signature when the message is delivered (after
   approval, if it needs one).
8. A yellow note appears while you type if the text looks sensitive (for example a
   password or bank account). Remove it, or the message may be blocked or sent for approval.
9. Click **Send**. The message shows one of: *Sent as EMH-…*, *Sent for approval to …*,
   or *Not sent* with the reason.

## 12.5 Answering, forwarding and other actions

| Action | What happens |
|---|---|
| Reply / Reply all | Answers in the same conversation and closes your pending response |
| Acknowledge | Tells the sender you received the request without replying in full |
| Forward | Not available for Restricted mail |
| Flag | Keeps the message in *Flagged* |
| Create task | Turns the message into a task with the same project and operation |
| Archive / Delete | Moves to Archive / Trash. Retention rules still apply |
| Recall | Takes back your sent message — only while nobody has opened it |

## 12.6 Approvals (managers and governance officers)

Open **Approvals**. Each line shows the sender, classification, reason (classification,
policy rule or broadcast) and how long it has waited. Open it, read, then **Approve** or
**Reject** — rejecting needs a comment, which the sender sees. You cannot approve your own
mail. When you will be out of office, ask the administrator to set your out-of-office flag and delegate (Administration → Employees); requests then go to your delegate.

## 12.7 Tasks, projects and operations

- **Tasks** shows a board: Open, In progress, Blocked, Done. Open a task to see the
  message it came from.
- **Projects** shows each project's health, correspondence, open responses and tasks.
- **Operations** shows the same for running operations, with their response SLA.

### Add a task without a message

Use this for work that did not start from a message, for example a step in a plan.

1. Open the project and select its **Tasks** tab, or open the operation, or go to **Tasks**.
2. Select **Add task** (on My tasks: **New task**). From a project or an operation, the
   dialog opens with it already chosen.
3. Choose the **Project**, the **Operation**, or both. The operation list shows the operations
   of the chosen project.
4. Type the **Task** and, if needed, **Details**.
5. In **Assign to**, choose a person. The list only shows people who work on the project or
   operation.
6. Set the **Priority** and, if needed, the **Due** date. The date cannot be in the past.
7. Select **Add task**. The person you chose gets a notification, and the task shows in their
   *My tasks*, on the project and on the operation.

You see **Add task** only if you may add tasks there: the project manager, lead and members
of the project; for an operation also its owner and the people in its department; and PMO and
administrators. Closed or cancelled projects and completed or cancelled operations take no
new tasks.

## 12.8 Governance officer

- **Policy findings:** review each blocked or flagged message and record a decision.
- **DLP rules:** add or change rules; the pattern is checked when you save.
- **Classifications:** retention, approval and forwarding settings.
- **Mail categories:** the standard reply time of each category and whether it needs a
  **main document** before it can be sent.
- **Legal hold:** place a hold on messages needed for an investigation; they are not
  deleted while the hold is on.

## 12.9 Auditor

**Audit trail** lists every important event (sent, read for classified mail, approved,
rejected, blocked, downloads, access refused, retention purge). Filter and download it.
The trail cannot be changed.

## 12.10 Administrator

Maintain employees, departments, roles, distribution lists, categories and settings. The
side menu shows them under *Administration*; select the arrow next to it to open the list.

**Automations.** *Administration → Automations* lists the three automations that run on
their own: response deadline escalation (every hour), retention purge and dashboard volume
refresh (every night). For each you see its status, schedule, last run, next run and last
result. To run one now, choose it under *Run or pause an automation* and select *Run now*;
the result appears under *Recent runs*, with the error message if it failed. Select *Pause*
to stop one (for example during a data migration) and *Resume* to start it again. Every
action is written to the audit trail. Forms for employees, departments, projects,
classifications, DLP rules and settings have an Arabic field next to each name or description
(for example *Full name in Arabic*). Fill it in so Arabic users see the name in Arabic; leave it
empty to show the English value.

# Appendix A — Detailed ERD

![Detailed ERD](../diagrams/erd.png){width=100%}

# Appendix B — DDL

The complete DDL follows (tables, indexes, triggers, views). Package specifications and
bodies are in `database/packages/`.
