--------------------------------------------------------------------------------
-- EMH - APEX region sources, LOVs and processes (copy into Page Designer).
-- Every query binds :G_EMP_ID / :APP_USER - never string-concatenate items.
--------------------------------------------------------------------------------

/* ===================== SHARED COMPONENTS: LISTS OF VALUES ================= */
-- LOV_EMPLOYEES (recipients / assignees) - Popup LOV / Combobox (multi-value)
SELECT e.full_name || ' - ' || d.dept_name AS d,
       e.emp_id                              AS r
  FROM emh_employees e
  JOIN emh_departments d ON d.dept_id = e.dept_id
 WHERE e.status = 'ACTIVE'
 ORDER BY e.full_name;

-- LOV_DISTRIBUTION_LISTS
SELECT list_name AS d, list_id AS r
  FROM emh_distribution_lists
 WHERE is_public = 'Y' OR owner_emp_id = :G_EMP_ID
 ORDER BY list_name;

-- LOV_CLASSIFICATIONS
SELECT class_name AS d, class_code AS r FROM emh_classifications ORDER BY sort_order;

-- LOV_CATEGORIES
SELECT category_name AS d, category_code AS r FROM emh_mail_categories ORDER BY category_name;

-- LOV_MY_PROJECTS (projects the user belongs to; PMO/ADMIN see all)
SELECT p.project_code || ' - ' || p.project_name AS d, p.project_id AS r
  FROM emh_projects p
 WHERE p.status IN ('PLANNED','ACTIVE','ON_HOLD')
   AND (   EXISTS (SELECT 1 FROM emh_project_members m WHERE m.project_id = p.project_id AND m.emp_id = :G_EMP_ID)
        OR emh_util_pkg.has_role('PMO') = 'Y' OR emh_util_pkg.has_role('ADMIN') = 'Y')
 ORDER BY p.project_code;

-- LOV_OPERATIONS (cascading on :P4_PROJECT_ID - set "Cascading LOV Parent Item")
SELECT o.operation_code || ' - ' || o.operation_name AS d, o.operation_id AS r
  FROM emh_operations o
 WHERE o.status NOT IN ('COMPLETED','CANCELLED')
   AND (:P4_PROJECT_ID IS NULL OR o.project_id IS NULL OR o.project_id = :P4_PROJECT_ID)
 ORDER BY o.operation_code;

/* ============================ PAGE 0 - GLOBAL ============================== */
-- Navigation bar badge "Notifications" (List entry badge value, SQL query):
SELECT COUNT(*) FROM emh_notifications WHERE emp_id = :G_EMP_ID AND is_read = 'N';
-- Navigation menu badge for "Mailbox":
SELECT COUNT(*) FROM v_emh_mailbox WHERE owner_emp_id = :G_EMP_ID AND folder = 'INBOX' AND is_unread = 'Y';
-- Navigation menu badge for "Approvals":
SELECT COUNT(*) FROM v_emh_approval_queue q
 WHERE q.decision = 'PENDING' AND q.sender_emp_id <> :G_EMP_ID
   AND (q.approver_emp_id = :G_EMP_ID OR q.delegate_emp_id = :G_EMP_ID OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y');

/* =========================== PAGE 1 - DASHBOARD ============================ */
-- Region "Status strip" (Dynamic Content, PL/SQL Function Body returning CLOB)
DECLARE
  v_unread NUMBER; v_await NUMBER; v_overdue NUMBER; v_appr NUMBER; v_tasks NUMBER;
  FUNCTION item (p_val NUMBER, p_label VARCHAR2, p_url VARCHAR2, p_mod VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN '<a class="emh-strip__item ' || p_mod || '" href="' || p_url || '"><div class="emh-strip__value">'
        || p_val || '</div><div class="emh-strip__label">' || apex_escape.html(p_label) || '</div></a>';
  END;
BEGIN
  SELECT COUNT(CASE WHEN folder = 'INBOX' AND is_unread = 'Y' THEN 1 END),
         COUNT(CASE WHEN response_status IN ('PENDING','OVERDUE') THEN 1 END),
         COUNT(CASE WHEN response_status = 'OVERDUE' THEN 1 END)
    INTO v_unread, v_await, v_overdue
    FROM v_emh_mailbox WHERE owner_emp_id = :G_EMP_ID;
  SELECT COUNT(*) INTO v_appr FROM v_emh_approval_queue
   WHERE decision = 'PENDING' AND sender_emp_id <> :G_EMP_ID
     AND (approver_emp_id = :G_EMP_ID OR delegate_emp_id = :G_EMP_ID);
  SELECT COUNT(*) INTO v_tasks FROM emh_tasks
   WHERE assignee_emp_id = :G_EMP_ID AND status NOT IN ('DONE','CANCELLED');
  RETURN '<div class="emh-strip">'
      || item(v_unread,  'Unread in inbox',         apex_page.get_url(p_page => 2, p_items => 'P2_FOLDER', p_values => 'INBOX'), 'emh-strip__item--lead')
      || item(v_await,   'Awaiting my response',    apex_page.get_url(p_page => 2, p_items => 'P2_FOLDER', p_values => 'AWAITING'), NULL)
      || item(v_overdue, 'Overdue responses',       apex_page.get_url(p_page => 2, p_items => 'P2_FOLDER', p_values => 'AWAITING'), CASE WHEN v_overdue > 0 THEN 'emh-strip__item--alert' END)
      || item(v_appr,    'Waiting for my approval', apex_page.get_url(p_page => 30), CASE WHEN v_appr > 0 THEN 'emh-strip__item--wait' END)
      || item(v_tasks,   'Open tasks',              apex_page.get_url(p_page => 20), NULL)
      || '</div>';
END;

-- Item P1_SCOPE (Radio Group, pill buttons): Me = ME (default), Organisation = ORG.
-- Shown only when this PL/SQL expression is true:
--   (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')
-- Every query below repeats the role check, so a forged ORG value returns personal data.
-- Page Items to Submit = P1_SCOPE on each region and chart series. A Change dynamic
-- action on P1_SCOPE updates the scope note and refreshes the four regions.

-- Region "Scope" (Dynamic Content) - scope note under the toggle
begin
  return '<p class="emh-scope__note" id="emh-scope-note">'
      || case when (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y'))
              then 'Showing all mail across the organisation. Volume and department figures refresh daily at 01:00.'
              else 'Showing mail you sent or received and the projects you belong to.' end || '</p>';
end;

-- Chart "Mail volume, last 60 days" (Area), series "All mail"
select to_char(mail_day, 'YYYY-MM-DD') as label, sum(n) as value
  from (select mail_day, mail_count as n
          from mv_emh_daily_volume
         where (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and mail_day >= trunc(sysdate) - 60
        union all
        select trunc(m.sent_on), 1
          from emh_messages m
         where not (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and m.status = 'SENT' and m.sent_on >= trunc(sysdate) - 60
           and (   m.sender_emp_id = :G_EMP_ID
                or exists (select 1 from emh_message_recipients r
                            where r.message_id = m.message_id and r.emp_id = :G_EMP_ID and r.delivered_on is not null)))
 group by mail_day
 order by mail_day;

-- Same chart, series "High priority" (colour #B7892F)
select to_char(mail_day, 'YYYY-MM-DD') as label, sum(n) as value
  from (select mail_day, high_priority_count as n
          from mv_emh_daily_volume
         where (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and mail_day >= trunc(sysdate) - 60
        union all
        select trunc(m.sent_on), case when m.priority in ('HIGH','URGENT') then 1 else 0 end
          from emh_messages m
         where not (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and m.status = 'SENT' and m.sent_on >= trunc(sysdate) - 60
           and (   m.sender_emp_id = :G_EMP_ID
                or exists (select 1 from emh_message_recipients r
                            where r.message_id = m.message_id and r.emp_id = :G_EMP_ID and r.delivered_on is not null)))
 group by mail_day
 order by mail_day;

-- Chart "Response SLA, last 3 months" (Donut)
select decode(sla_result, 'MET','Answered on time', 'LATE','Answered late',
                          'BREACHED','Overdue, no answer', 'Within deadline') as label,
       count(*) as value
  from v_emh_response_tracking
 where sent_on >= add_months(trunc(sysdate), -3)
   and ((nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) or sender_emp_id = :G_EMP_ID or recipient_emp_id = :G_EMP_ID)
 group by sla_result
 order by 1;

-- Classic report "Project communication health"
select project_id, project_code, project_name, health, mail_30d, open_responses,
       overdue_responses, open_tasks, pending_approvals
  from v_emh_project_comm v
 where status in ('ACTIVE','ON_HOLD','PLANNED')
   and ((nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) or exists (select 1 from emh_project_members pm where pm.project_id = v.project_id and pm.emp_id = :G_EMP_ID))
 order by overdue_responses desc, project_code;

-- Chart "Mail by department, last 30 days" (Bar, horizontal)
-- Organisation: all sent mail by sender department. Me: mail I received, by sender department.
select d.dept_name as label, sum(x.n) as value
  from (select v.dept_id, v.mail_count as n
          from mv_emh_daily_volume v
         where (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and v.mail_day >= trunc(sysdate) - 30
        union all
        select e.dept_id, 1
          from emh_message_recipients r
          join emh_messages  m on m.message_id = r.message_id
          join emh_employees e on e.emp_id = m.sender_emp_id
         where not (nvl(:P1_SCOPE, 'ME') = 'ORG' and (emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')) and r.emp_id = :G_EMP_ID and r.delivered_on >= trunc(sysdate) - 30) x
  join emh_departments d on d.dept_id = x.dept_id
 group by d.dept_name
 order by 2 desc;

/* ============================ PAGE 2 - MAILBOX ============================= */
-- Region "Messages" - Classic Report, template "Content Row" or the custom
-- report template "EMH Mail Row" (see build guide). Faceted Search region
-- filters this report (facets: CLASS_CODE, PROJECT_CODE, PRIORITY, CATEGORY_NAME).
-- P2_FOLDER : INBOX | AWAITING | FLAGGED | ARCHIVE | TRASH  (SENT/DRAFTS -> region "Outbox")
SELECT mb.message_id,
       mb.ref_no,
       mb.subject,
       mb.snippet,
       mb.sender_name,
       mb.class_code,
       mb.priority,
       mb.category_name,
       mb.project_code,
       mb.operation_code,
       mb.response_status,
       mb.response_due_on,
       mb.flagged,
       mb.is_unread,
       mb.attachment_count,
       mb.delivered_on,
       apex_util.get_since(mb.delivered_on) AS since,
       CASE WHEN mb.is_unread = 'Y' THEN 'is-unread' END AS row_css
  FROM v_emh_mailbox mb
 WHERE mb.owner_emp_id = :G_EMP_ID                       -- row-level restriction
   AND (   (:P2_FOLDER IN ('INBOX','ARCHIVE','TRASH') AND mb.folder = :P2_FOLDER)
        OR (:P2_FOLDER = 'AWAITING' AND mb.response_status IN ('PENDING','OVERDUE'))
        OR (:P2_FOLDER = 'FLAGGED'  AND mb.flagged = 'Y' AND mb.folder <> 'TRASH'))
 ORDER BY mb.delivered_on DESC;

-- Region "Outbox" (Sent / Drafts & returned), same template
SELECT o.message_id, o.ref_no, o.subject, o.snippet, 'To: ' || o.recipients AS sender_name,
       o.class_code, o.priority, o.project_code, o.operation_code, o.status,
       o.read_count || '/' || o.recipient_count AS read_ratio,
       NVL(o.sent_on, o.last_change_on) AS delivered_on
  FROM v_emh_outbox o
 WHERE o.owner_emp_id = :G_EMP_ID
   AND (   (:P2_FOLDER = 'SENT'   AND o.status IN ('SENT','PENDING_APPROVAL','BLOCKED','RECALLED') AND o.sender_folder = 'SENT')
        OR (:P2_FOLDER = 'DRAFTS' AND o.status IN ('DRAFT','REJECTED')))
 ORDER BY NVL(o.sent_on, o.last_change_on) DESC;

-- Region "Reading pane" (Dynamic Content, PL/SQL Function Body returning CLOB,
-- Items to Submit P2_MESSAGE_ID, refreshed by DA when P2_MESSAGE_ID changes)
DECLARE
  r emh_messages%ROWTYPE;
  v_sender emh_employees.full_name%TYPE;
BEGIN
  IF :P2_MESSAGE_ID IS NULL THEN
    RETURN '<div class="emh-empty" style="padding:2rem"><b>Select a message to read it</b></div>';
  END IF;
  IF emh_security_pkg.can_view_message(:P2_MESSAGE_ID) = 'N' THEN
    RETURN '<div class="emh-banner emh-banner--danger">You do not have access to this message.</div>';
  END IF;
  emh_mail_pkg.mark_read(:P2_MESSAGE_ID);
  SELECT * INTO r FROM emh_messages WHERE message_id = :P2_MESSAGE_ID;
  SELECT full_name INTO v_sender FROM emh_employees WHERE emp_id = r.sender_emp_id;
  RETURN '<article class="emh-reading">'
      || '<div class="emh-stamp" data-class="' || r.class_code || '"><span class="emh-stamp__ref">'
      || apex_escape.html(r.ref_no) || '</span><span class="emh-stamp__meta">' || r.class_code || '</span></div>'
      || '<h2 class="emh-reading__subject">' || apex_escape.html(r.subject) || '</h2>'
      || '<div class="emh-reading__head">' || apex_escape.html(v_sender) || ' &middot; '
      || TO_CHAR(r.sent_on, 'DD Mon YYYY HH24:MI') || '</div>'
      -- body_html comes from the Rich Text Editor; APEX sanitises it on input, escape again if
      -- your instance allows raw HTML paste: apex_escape.html_allowlist(r.body_html)
      || '<div class="emh-reading__body">' || apex_escape.html_allowlist(r.body_html) || '</div>'
      || '<a class="t-Button t-Button--small" href="'
      || apex_page.get_url(p_page => 3, p_items => 'P3_MESSAGE_ID', p_values => r.message_id)
      || '">Open full view</a></article>';
END;

-- Ajax Callback "MARK_READ" (Processing point: Ajax Callback, PL/SQL)
BEGIN
  emh_mail_pkg.mark_read(TO_NUMBER(apex_application.g_x01));
  apex_json.open_object; apex_json.write('ok', TRUE); apex_json.close_object;
END;

/* ========================= PAGE 3 - MESSAGE VIEW ========================== */
-- Pre-Rendering > Before Header process "Check access + mark read"
BEGIN
  IF emh_security_pkg.can_view_message(:P3_MESSAGE_ID) = 'N' THEN
    emh_util_pkg.log_event('ACCESS_DENIED', 'MESSAGE', :P3_MESSAGE_ID);
    apex_error.add_error(p_message => 'You do not have access to this message.', p_display_location => apex_error.c_on_error_page);
  END IF;
  emh_mail_pkg.mark_read(:P3_MESSAGE_ID);
END;

-- Region "Header" (Form region, read only) source:
SELECT m.message_id, m.ref_no, m.subject, m.body_html, m.class_code, c.class_name, m.priority,
       m.category_code, m.status, m.sent_on, m.response_due_on, m.legal_hold,
       s.full_name AS sender_name, s.job_title AS sender_title,
       p.project_code, p.project_name, o.operation_code, o.operation_name,
       (SELECT LISTAGG(e.full_name, ', ') WITHIN GROUP (ORDER BY e.full_name)
          FROM emh_message_recipients r JOIN emh_employees e ON e.emp_id = r.emp_id
         WHERE r.message_id = m.message_id AND r.recipient_type = 'TO') AS to_list,
       (SELECT LISTAGG(e.full_name, ', ') WITHIN GROUP (ORDER BY e.full_name)
          FROM emh_message_recipients r JOIN emh_employees e ON e.emp_id = r.emp_id
         WHERE r.message_id = m.message_id AND r.recipient_type = 'CC') AS cc_list
  FROM emh_messages m
  JOIN emh_classifications c ON c.class_code = m.class_code
  JOIN emh_employees s ON s.emp_id = m.sender_emp_id
  LEFT JOIN emh_projects p ON p.project_id = m.project_id
  LEFT JOIN emh_operations o ON o.operation_id = m.operation_id
 WHERE m.message_id = :P3_MESSAGE_ID;

-- Region "Conversation" (Classic report, Timeline template)
SELECT m.message_id, m.ref_no, e.full_name AS user_name, m.sent_on AS event_date,
       m.subject AS event_title, DBMS_LOB.substr(m.body_text, 200, 1) AS event_desc,
       CASE WHEN m.message_id = :P3_MESSAGE_ID THEN 'is-current' END AS event_status
  FROM emh_messages m JOIN emh_employees e ON e.emp_id = m.sender_emp_id
 WHERE m.thread_id = (SELECT thread_id FROM emh_messages WHERE message_id = :P3_MESSAGE_ID)
   AND m.status = 'SENT'
   AND emh_security_pkg.can_view_message(m.message_id) = 'Y'
 ORDER BY m.sent_on;

-- Region "Attachments" (Classic report). Download link column uses
-- apex_page.get_url(p_request => 'APPLICATION_PROCESS=EMH_DOWNLOAD', p_items => 'G_ATTACHMENT_ID', ...)
SELECT a.attachment_id, a.file_name, a.mime_type, ROUND(a.file_size / 1024) AS size_kb, a.sha256_hash
  FROM emh_attachments a WHERE a.message_id = :P3_MESSAGE_ID ORDER BY a.file_name;

-- Button processes (each a one-liner into the package, Server-side condition = button pressed)
-- REPLY      : :P4_MESSAGE_ID := emh_mail_pkg.reply(:P3_MESSAGE_ID, 'N');   -> branch to modal page 4
-- REPLY_ALL  : :P4_MESSAGE_ID := emh_mail_pkg.reply(:P3_MESSAGE_ID, 'Y');
-- FORWARD    : :P4_MESSAGE_ID := emh_mail_pkg.forward(:P3_MESSAGE_ID);
-- ACKNOWLEDGE: emh_mail_pkg.acknowledge(:P3_MESSAGE_ID);
-- FLAG       : emh_mail_pkg.toggle_flag(:P3_MESSAGE_ID);
-- ARCHIVE    : emh_mail_pkg.move_to_folder(:P3_MESSAGE_ID, 'ARCHIVE');
-- DELETE     : emh_mail_pkg.move_to_folder(:P3_MESSAGE_ID, 'TRASH');
-- RECALL     : emh_mail_pkg.recall(:P3_MESSAGE_ID);

-- Application Process "EMH_DOWNLOAD" (On Demand) - attachment download with access check
DECLARE
  r emh_attachments%ROWTYPE;
BEGIN
  SELECT * INTO r FROM emh_attachments WHERE attachment_id = :G_ATTACHMENT_ID;
  IF emh_security_pkg.can_view_message(r.message_id) = 'N' THEN
    emh_util_pkg.log_event('DOWNLOAD_DENIED', 'ATTACHMENT', r.attachment_id);
    RAISE_APPLICATION_ERROR(-20911, 'Access denied.');
  END IF;
  emh_util_pkg.log_event('ATTACHMENT_DOWNLOAD', 'ATTACHMENT', r.attachment_id, r.file_name);
  apex_http.download(p_blob => r.file_content, p_content_type => r.mime_type, p_filename => r.file_name);
END;

/* ========================== PAGE 4 - COMPOSE (modal) ====================== */
-- Items: P4_MESSAGE_ID (hidden, Session State Protection: Checksum Required - Session Level),
--        P4_TO, P4_CC, P4_BCC (Combobox, multiple values, LOV_EMPLOYEES, separator ':'),
--        P4_LISTS (Combobox multi, LOV_DISTRIBUTION_LISTS), P4_SUBJECT, P4_CLASS_CODE,
--        P4_CATEGORY_CODE, P4_PRIORITY, P4_RESPONSE_REQUIRED (Switch), P4_RESPONSE_DUE_ON,
--        P4_PROJECT_ID, P4_OPERATION_ID (cascading), P4_BODY (Rich Text Editor, HTML),
--        P4_ATTACHMENTS (File Upload, multiple, storage APEX_APPLICATION_TEMP_FILES),
--        P4_POLICY_HINT (Display Only, refreshed by DA)

-- Pre-Rendering "Load draft" (when P4_MESSAGE_ID is not null)
SELECT subject, body_html, class_code, category_code, priority, project_id, operation_id,
       response_required, response_due_on
  INTO :P4_SUBJECT, :P4_BODY, :P4_CLASS_CODE, :P4_CATEGORY_CODE, :P4_PRIORITY,
       :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED, :P4_RESPONSE_DUE_ON
  FROM emh_messages
 WHERE message_id = :P4_MESSAGE_ID
   AND sender_emp_id = :G_EMP_ID;                    -- only own drafts

SELECT LISTAGG(CASE WHEN recipient_type = 'TO' THEN emp_id END, ':') WITHIN GROUP (ORDER BY emp_id),
       LISTAGG(CASE WHEN recipient_type = 'CC' THEN emp_id END, ':') WITHIN GROUP (ORDER BY emp_id),
       LISTAGG(CASE WHEN recipient_type = 'BCC' THEN emp_id END, ':') WITHIN GROUP (ORDER BY emp_id)
  INTO :P4_TO, :P4_CC, :P4_BCC
  FROM emh_message_recipients WHERE message_id = :P4_MESSAGE_ID;

-- Dynamic Action "Policy hint" (Change/Key-release debounce on P4_SUBJECT, P4_BODY):
--   Execute Server-side Code, Items to Submit P4_SUBJECT,P4_BODY, Items to Return P4_POLICY_HINT
:P4_POLICY_HINT := emh_gov_pkg.preview_dlp(:P4_SUBJECT, :P4_BODY);

-- Process "Save draft / Send" (Processing, condition: request IN ('SAVE','SEND'))
DECLARE
  v_outcome VARCHAR2(30);
  v_att     NUMBER;
BEGIN
  IF :P4_MESSAGE_ID IS NULL THEN
    :P4_MESSAGE_ID := emh_mail_pkg.create_draft(:P4_SUBJECT, :P4_BODY, :P4_PRIORITY, :P4_CLASS_CODE,
                        :P4_CATEGORY_CODE, :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED,
                        TO_DATE(:P4_RESPONSE_DUE_ON, :APP_DATE_TIME_FORMAT));
  ELSE
    emh_mail_pkg.update_draft(:P4_MESSAGE_ID, :P4_SUBJECT, :P4_BODY, :P4_PRIORITY, :P4_CLASS_CODE,
                        :P4_CATEGORY_CODE, :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED,
                        TO_DATE(:P4_RESPONSE_DUE_ON, :APP_DATE_TIME_FORMAT));
  END IF;
  emh_mail_pkg.set_recipients(:P4_MESSAGE_ID, :P4_TO, :P4_CC, :P4_BCC, :P4_LISTS);

  FOR f IN (SELECT filename, mime_type, blob_content FROM apex_application_temp_files
             WHERE name IN (SELECT column_value FROM apex_string.split(:P4_ATTACHMENTS, ':'))) LOOP
    v_att := emh_mail_pkg.add_attachment(:P4_MESSAGE_ID, f.filename, f.mime_type, f.blob_content);
  END LOOP;

  IF :REQUEST = 'SEND' THEN
    v_outcome := emh_mail_pkg.send_message(:P4_MESSAGE_ID);
    apex_application.g_print_success_message := CASE v_outcome
      WHEN 'SENT'             THEN 'Sent.'
      WHEN 'PENDING_APPROVAL' THEN 'Sent for approval. Recipients get it once it is approved.'
      WHEN 'BLOCKED'          THEN 'Not sent: the message contains data that policy does not allow.'
    END;
  ELSE
    apex_application.g_print_success_message := 'Draft saved.';
  END IF;
END;
-- followed by "Close Dialog" process. Errors raised by the package (-20911..-20914)
-- surface through the application Error Handling Function (see build guide).

/* ========================= PAGE 10/11 - PROJECTS ========================== */
-- Page 10 Cards region (Title PROJECT_NAME, Subtitle PROJECT_CODE, badge HEALTH, body facts)
SELECT * FROM v_emh_project_comm
 WHERE status <> 'CANCELLED'
   AND (   emh_util_pkg.has_role('PMO') = 'Y' OR emh_util_pkg.has_role('ADMIN') = 'Y'
        OR EXISTS (SELECT 1 FROM emh_project_members m WHERE m.project_id = v_emh_project_comm.project_id
                                                         AND m.emp_id = :G_EMP_ID))
 ORDER BY project_code;

-- Page 11 "Correspondence" Interactive Report
SELECT m.message_id, m.ref_no, m.subject, e.full_name AS sender, m.class_code, m.category_code,
       m.priority, m.sent_on, m.response_due_on,
       (SELECT COUNT(*) FROM emh_message_recipients r WHERE r.message_id = m.message_id AND r.response_status = 'OVERDUE') AS overdue
  FROM emh_messages m JOIN emh_employees e ON e.emp_id = m.sender_emp_id
 WHERE m.project_id = :P11_PROJECT_ID
   AND m.status = 'SENT'
   AND emh_security_pkg.can_view_message(m.message_id) = 'Y';

-- Page 11 "Open responses" Interactive Report
SELECT ref_no, subject, recipient_name, recipient_dept, response_status, response_due_on, elapsed_hours
  FROM v_emh_response_tracking
 WHERE project_id = :P11_PROJECT_ID AND response_status IN ('PENDING','OVERDUE')
 ORDER BY response_due_on;

-- Page 11 "Tasks" Interactive Grid (editable: STATUS only; DML through process calling emh_ops_pkg.set_task_status)
SELECT task_id, title, assignee_name, status, priority, due_date, is_overdue, source_ref_no
  FROM v_emh_tasks WHERE project_id = :P11_PROJECT_ID;

/* ============================== PAGE 20 - TASKS =========================== */
SELECT task_id, title, status, priority, due_date, is_overdue, project_code, operation_code,
       assigned_by_name, assignee_name, source_message_id, source_ref_no
  FROM v_emh_tasks
 WHERE assignee_emp_id = :G_EMP_ID OR assigned_by_emp_id = :G_EMP_ID
 ORDER BY DECODE(status,'OPEN',1,'IN_PROGRESS',2,'BLOCKED',3,'DONE',4,5), due_date NULLS LAST;

/* ============================ PAGE 30 - APPROVALS ========================== */
SELECT approval_id, message_id, subject, class_code, priority, reason, sender_name, sender_dept,
       recipient_count, violation_count, requested_on, waiting_hours
  FROM v_emh_approval_queue
 WHERE decision = 'PENDING'
   AND sender_emp_id <> :G_EMP_ID
   AND (approver_emp_id = :G_EMP_ID OR delegate_emp_id = :G_EMP_ID OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y')
 ORDER BY requested_on;

-- Page 31 (modal) processes
-- APPROVE: emh_gov_pkg.approve(:P31_APPROVAL_ID, :P31_COMMENT);
-- REJECT : emh_gov_pkg.reject (:P31_APPROVAL_ID, :P31_COMMENT);   (validation: P31_COMMENT not null)

/* ======================= PAGE 40-43 - GOVERNANCE CENTER =================== */
-- 40 Policy findings (IR) ; Row action "Review" -> modal 44 calling emh_gov_pkg.review_violation
SELECT * FROM v_emh_policy_violations ORDER BY detected_on DESC;

-- 41 DLP rules (Interactive Grid on EMH_DLP_RULES). Column validation for MATCH_PATTERN:
-- (PL/SQL Function Body returning error text) - rejects patterns Oracle cannot compile
BEGIN
  IF REGEXP_LIKE('x', :MATCH_PATTERN) THEN NULL; END IF;
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  RETURN 'Invalid regular expression (Oracle POSIX syntax; \b is not supported): ' || SQLERRM;
END;

-- 42 Classifications (Interactive Grid on EMH_CLASSIFICATIONS)
-- 43 Legal holds (IR) + button "Place hold" -> emh_gov_pkg.set_legal_hold(:P43_MESSAGE_ID, 'Y', :P43_REASON)
SELECT m.message_id, m.ref_no, m.subject, m.class_code, s.full_name AS sender, m.sent_on, m.legal_hold, m.retention_until
  FROM emh_messages m JOIN emh_employees s ON s.emp_id = m.sender_emp_id
 WHERE m.legal_hold = 'Y' OR :P43_SHOW_ALL = 'Y';

/* ============================= PAGE 50 - AUDIT ============================ */
SELECT audit_id, CAST(event_ts AS DATE) AS event_date, username, event_type, entity_type, entity_id, details, client_ip
  FROM emh_audit_log
 WHERE event_ts >= SYSTIMESTAMP - NUMTODSINTERVAL(NVL(:P50_DAYS, 30), 'DAY');

/* ============================ PAGE 60-62 - REPORTS ======================== */
-- 60 Communication register (IR, saved public reports: "This month", "Confidential", "By project")
SELECT m.ref_no, m.subject, s.full_name AS sender, d.dept_name, m.class_code, m.category_code,
       m.priority, p.project_code, o.operation_code, m.sent_on,
       (SELECT COUNT(*) FROM emh_message_recipients r WHERE r.message_id = m.message_id) AS recipients
  FROM emh_messages m
  JOIN emh_employees s ON s.emp_id = m.sender_emp_id
  JOIN emh_departments d ON d.dept_id = s.dept_id
  LEFT JOIN emh_projects p ON p.project_id = m.project_id
  LEFT JOIN emh_operations o ON o.operation_id = m.operation_id
 WHERE m.status = 'SENT'
   AND (emh_util_pkg.has_role('AUDITOR') = 'Y' OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y'
        OR m.class_code IN ('PUBLIC','INTERNAL'));

-- 61 Response SLA report (IR, control break on RECIPIENT_DEPT, highlight BREACHED red)
SELECT * FROM v_emh_response_tracking WHERE (:P61_SLA_RESULT IS NULL OR sla_result = :P61_SLA_RESULT);

-- 62 SLA by department (Classic report + bar chart)
SELECT recipient_dept AS dept_name,
       COUNT(*) AS requests,
       ROUND(100 * SUM(CASE WHEN sla_result = 'MET' THEN 1 ELSE 0 END)
                 / NULLIF(SUM(CASE WHEN sla_result <> 'OPEN' THEN 1 ELSE 0 END), 0)) AS on_time_pct,
       ROUND(AVG(elapsed_hours), 1) AS avg_hours,
       SUM(CASE WHEN sla_result = 'BREACHED' THEN 1 ELSE 0 END) AS breached
  FROM v_emh_response_tracking
 WHERE sent_on >= ADD_MONTHS(TRUNC(SYSDATE), -3)
 GROUP BY recipient_dept
 ORDER BY on_time_pct NULLS LAST;
