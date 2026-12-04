--------------------------------------------------------------------------------
-- EMH - 05_views.sql   Reporting & page-source views.
-- Row-level restriction is applied by the APEX region query
-- (WHERE owner_emp_id = :G_EMP_ID) and, as defence in depth, optionally by the
-- VPD policy in 12_vpd_optional.sql.
--------------------------------------------------------------------------------

-- One row per delivered copy of a message (recipient mailbox).
CREATE OR REPLACE VIEW v_emh_mailbox AS
SELECT r.recipient_id,
       r.emp_id                         AS owner_emp_id,
       m.message_id,
       m.ref_no,
       m.thread_id,
       m.subject,
       DBMS_LOB.substr(m.body_text, 180, 1) AS snippet,
       m.sender_emp_id,
       emh_util_pkg.loc(s.full_name, s.full_name_ar)                      AS sender_name,
       m.priority,
       m.class_code,
       emh_util_pkg.loc(c.class_name, c.class_name_ar) AS class_name,
       c.badge_color                    AS class_color,
       m.category_code,
       emh_util_pkg.loc(cat.category_name, cat.category_name_ar) AS category_name,
       cat.icon_css                     AS category_icon,
       m.project_id,
       p.project_code,
       emh_util_pkg.loc(p.project_name, p.project_name_ar) AS project_name,
       m.operation_id,
       o.operation_code,
       emh_util_pkg.loc(o.operation_name, o.operation_name_ar) AS operation_name,
       r.recipient_type,
       r.folder,
       r.flagged,
       r.delivered_on,
       r.read_on,
       CASE WHEN r.read_on IS NULL THEN 'Y' ELSE 'N' END AS is_unread,
       r.response_status,
       m.response_due_on,
       m.legal_hold,
       (SELECT COUNT(*) FROM emh_attachments a WHERE a.message_id = m.message_id) AS attachment_count,
       (SELECT a.file_name FROM emh_attachments a
         WHERE a.message_id = m.message_id AND a.attachment_role = 'MAIN') AS main_document,
       (SELECT COUNT(*) FROM emh_signatures s WHERE s.message_id = m.message_id) AS signature_count
  FROM emh_message_recipients r
  JOIN emh_messages        m   ON m.message_id     = r.message_id
  JOIN emh_employees       s   ON s.emp_id         = m.sender_emp_id
  JOIN emh_classifications c   ON c.class_code     = m.class_code
  JOIN emh_mail_categories cat ON cat.category_code = m.category_code
  LEFT JOIN emh_projects   p   ON p.project_id     = m.project_id
  LEFT JOIN emh_operations o   ON o.operation_id   = m.operation_id
 WHERE m.status = 'SENT'
   AND r.delivered_on IS NOT NULL;

-- Sender's view: sent items, drafts, pending/rejected/blocked mail.
CREATE OR REPLACE VIEW v_emh_outbox AS
SELECT m.message_id,
       m.sender_emp_id                  AS owner_emp_id,
       m.ref_no,
       m.thread_id,
       m.subject,
       DBMS_LOB.substr(m.body_text, 180, 1) AS snippet,
       m.status,
       m.sender_folder,
       m.priority,
       m.class_code,
       c.badge_color                    AS class_color,
       m.category_code,
       m.project_id,
       p.project_code,
       m.operation_id,
       o.operation_code,
       m.sent_on,
       NVL(m.updated_on, m.created_on)  AS last_change_on,
       m.response_required,
       m.response_due_on,
       (SELECT LISTAGG(emh_util_pkg.loc(e.full_name, e.full_name_ar), ', ' ON OVERFLOW TRUNCATE '...' WITH COUNT)
               WITHIN GROUP (ORDER BY DECODE(r.recipient_type, 'TO', 1, 'CC', 2, 3), e.full_name)
          FROM emh_message_recipients r
          JOIN emh_employees e ON e.emp_id = r.emp_id
         WHERE r.message_id = m.message_id
           AND r.recipient_type <> 'BCC')                                        AS recipients,
       (SELECT COUNT(*) FROM emh_message_recipients r WHERE r.message_id = m.message_id)      AS recipient_count,
       (SELECT COUNT(r.read_on) FROM emh_message_recipients r WHERE r.message_id = m.message_id) AS read_count,
       (SELECT COUNT(*) FROM emh_message_recipients r
         WHERE r.message_id = m.message_id AND r.response_status IN ('RESPONDED','ACKNOWLEDGED')) AS responded_count
  FROM emh_messages             m
  JOIN emh_classifications      c ON c.class_code   = m.class_code
  LEFT JOIN emh_projects        p ON p.project_id   = m.project_id
  LEFT JOIN emh_operations      o ON o.operation_id = m.operation_id;

-- Pending approvals, with the resolved delegate so the queue can show both.
CREATE OR REPLACE VIEW v_emh_approval_queue AS
SELECT a.approval_id,
       a.message_id,
       a.step_no,
       a.approver_emp_id,
       emh_util_pkg.loc(ap.full_name, ap.full_name_ar)                    AS approver_name,
       ap.delegate_emp_id,
       a.reason,
       a.decision,
       a.requested_on,
       a.decided_on,
       a.decision_comment,
       ROUND((NVL(a.decided_on, SYSDATE) - a.requested_on) * 24, 1) AS waiting_hours,
       m.subject,
       m.class_code,
       m.priority,
       m.sender_emp_id,
       emh_util_pkg.loc(s.full_name, s.full_name_ar)                     AS sender_name,
       emh_util_pkg.loc(d.dept_name, d.dept_name_ar)                     AS sender_dept,
       (SELECT COUNT(*) FROM emh_message_recipients r WHERE r.message_id = m.message_id) AS recipient_count,
       (SELECT COUNT(*) FROM emh_policy_violations v WHERE v.message_id = m.message_id)  AS violation_count
  FROM emh_approvals   a
  JOIN emh_messages    m  ON m.message_id = a.message_id
  JOIN emh_employees   ap ON ap.emp_id    = a.approver_emp_id
  JOIN emh_employees   s  ON s.emp_id     = m.sender_emp_id
  JOIN emh_departments d  ON d.dept_id    = s.dept_id;

-- Response tracking per recipient (SLA report / overdue list).
CREATE OR REPLACE VIEW v_emh_response_tracking AS
SELECT r.recipient_id,
       m.message_id,
       m.ref_no,
       m.subject,
       m.priority,
       m.category_code,
       m.project_id,
       p.project_code,
       m.operation_id,
       o.operation_code,
       m.sender_emp_id,
       emh_util_pkg.loc(s.full_name, s.full_name_ar)                     AS sender_name,
       r.emp_id                        AS recipient_emp_id,
       emh_util_pkg.loc(e.full_name, e.full_name_ar)                     AS recipient_name,
       e.dept_id                       AS recipient_dept_id,
       emh_util_pkg.loc(d.dept_name, d.dept_name_ar)                     AS recipient_dept,
       e.manager_emp_id                AS recipient_manager_id,
       m.sent_on,
       m.response_due_on,
       r.response_status,
       r.responded_on,
       r.escalated_on,
       ROUND((NVL(r.responded_on, SYSDATE) - m.sent_on) * 24, 1) AS elapsed_hours,
       CASE
         WHEN r.response_status IN ('RESPONDED','ACKNOWLEDGED') AND r.responded_on <= m.response_due_on THEN 'MET'
         WHEN r.response_status IN ('RESPONDED','ACKNOWLEDGED')                                          THEN 'LATE'
         WHEN m.response_due_on < SYSDATE                                                               THEN 'BREACHED'
         ELSE 'OPEN'
       END                             AS sla_result
  FROM emh_message_recipients r
  JOIN emh_messages    m ON m.message_id = r.message_id
  JOIN emh_employees   s ON s.emp_id     = m.sender_emp_id
  JOIN emh_employees   e ON e.emp_id     = r.emp_id
  JOIN emh_departments d ON d.dept_id    = e.dept_id
  LEFT JOIN emh_projects   p ON p.project_id   = m.project_id
  LEFT JOIN emh_operations o ON o.operation_id = m.operation_id
 WHERE m.status = 'SENT'
   AND m.response_required = 'Y'
   AND r.recipient_type = 'TO';

-- Communication health per project (Projects cards + project workspace KPIs).
CREATE OR REPLACE VIEW v_emh_project_comm AS
SELECT p.project_id,
       p.project_code,
       emh_util_pkg.loc(p.project_name, p.project_name_ar) AS project_name,
       p.status,
       p.health,
       p.priority,
       p.progress_pct,
       p.start_date,
       p.end_date,
       p.dept_id,
       emh_util_pkg.loc(d.dept_name, d.dept_name_ar) AS dept_name,
       p.pm_emp_id,
       emh_util_pkg.loc(pm.full_name, pm.full_name_ar) AS pm_name,
       (SELECT COUNT(*) FROM emh_project_members x WHERE x.project_id = p.project_id) AS member_count,
       (SELECT COUNT(*) FROM emh_messages m WHERE m.project_id = p.project_id AND m.status = 'SENT') AS mail_total,
       (SELECT COUNT(*) FROM emh_messages m WHERE m.project_id = p.project_id AND m.status = 'SENT'
                                             AND m.sent_on >= SYSDATE - 30)  AS mail_30d,
       (SELECT MAX(m.sent_on) FROM emh_messages m WHERE m.project_id = p.project_id AND m.status = 'SENT') AS last_mail_on,
       (SELECT COUNT(*) FROM v_emh_response_tracking t
         WHERE t.project_id = p.project_id AND t.response_status IN ('PENDING','OVERDUE'))  AS open_responses,
       (SELECT COUNT(*) FROM v_emh_response_tracking t
         WHERE t.project_id = p.project_id AND t.response_status = 'OVERDUE')               AS overdue_responses,
       (SELECT COUNT(*) FROM emh_tasks t WHERE t.project_id = p.project_id
                                           AND t.status NOT IN ('DONE','CANCELLED'))        AS open_tasks,
       (SELECT COUNT(*) FROM emh_approvals a JOIN emh_messages m ON m.message_id = a.message_id
         WHERE m.project_id = p.project_id AND a.decision = 'PENDING')                      AS pending_approvals
  FROM emh_projects    p
  JOIN emh_departments d  ON d.dept_id = p.dept_id
  JOIN emh_employees   pm ON pm.emp_id = p.pm_emp_id;

-- Same for operations.
CREATE OR REPLACE VIEW v_emh_operation_comm AS
SELECT o.operation_id,
       o.operation_code,
       emh_util_pkg.loc(o.operation_name, o.operation_name_ar) AS operation_name,
       o.operation_type,
       o.status,
       o.sla_hours,
       o.dept_id,
       emh_util_pkg.loc(d.dept_name, d.dept_name_ar) AS dept_name,
       o.owner_emp_id,
       emh_util_pkg.loc(ow.full_name, ow.full_name_ar) AS owner_name,
       o.project_id,
       p.project_code,
       (SELECT COUNT(*) FROM emh_messages m WHERE m.operation_id = o.operation_id AND m.status = 'SENT') AS mail_total,
       (SELECT MAX(m.sent_on) FROM emh_messages m WHERE m.operation_id = o.operation_id AND m.status = 'SENT') AS last_mail_on,
       (SELECT COUNT(*) FROM v_emh_response_tracking t
         WHERE t.operation_id = o.operation_id AND t.response_status = 'OVERDUE')           AS overdue_responses,
       (SELECT COUNT(*) FROM emh_tasks t WHERE t.operation_id = o.operation_id
                                           AND t.status NOT IN ('DONE','CANCELLED'))        AS open_tasks
  FROM emh_operations  o
  JOIN emh_departments d  ON d.dept_id = o.dept_id
  JOIN emh_employees   ow ON ow.emp_id = o.owner_emp_id
  LEFT JOIN emh_projects p ON p.project_id = o.project_id;

-- Tasks with display columns.
CREATE OR REPLACE VIEW v_emh_tasks AS
SELECT t.task_id,
       t.title,
       t.description,
       t.status,
       t.priority,
       t.due_date,
       t.completed_on,
       CASE WHEN t.status NOT IN ('DONE','CANCELLED') AND t.due_date < TRUNC(SYSDATE) THEN 'Y' ELSE 'N' END AS is_overdue,
       t.assignee_emp_id,
       emh_util_pkg.loc(a.full_name, a.full_name_ar)                     AS assignee_name,
       t.assigned_by_emp_id,
       emh_util_pkg.loc(b.full_name, b.full_name_ar)                     AS assigned_by_name,
       t.project_id,
       p.project_code,
       t.operation_id,
       o.operation_code,
       t.source_message_id,
       m.ref_no                        AS source_ref_no,
       t.created_on
  FROM emh_tasks t
  JOIN emh_employees a ON a.emp_id = t.assignee_emp_id
  JOIN emh_employees b ON b.emp_id = t.assigned_by_emp_id
  LEFT JOIN emh_projects   p ON p.project_id   = t.project_id
  LEFT JOIN emh_operations o ON o.operation_id = t.operation_id
  LEFT JOIN emh_messages   m ON m.message_id   = t.source_message_id;

-- Policy violations for the Governance Center.
CREATE OR REPLACE VIEW v_emh_policy_violations AS
SELECT v.violation_id,
       v.message_id,
       m.ref_no,
       m.subject,
       m.status                        AS message_status,
       emh_util_pkg.loc(s.full_name, s.full_name_ar)                     AS sender_name,
       emh_util_pkg.loc(d.dept_name, d.dept_name_ar)                     AS sender_dept,
       emh_util_pkg.loc(r.rule_name, r.rule_name_ar) AS rule_name,
       r.severity,
       v.action_taken,
       v.matched_text,
       v.detected_on,
       v.review_status,
       v.reviewed_by,
       v.reviewed_on,
       v.review_comment
  FROM emh_policy_violations v
  JOIN emh_dlp_rules   r ON r.rule_id    = v.rule_id
  JOIN emh_messages    m ON m.message_id = v.message_id
  JOIN emh_employees   s ON s.emp_id     = m.sender_emp_id
  JOIN emh_departments d ON d.dept_id    = s.dept_id;

-- Daily mail volume by department / classification / category.
-- Refreshed nightly by the APEX automation EMH_VOLUME_REFRESH, so the dashboard does not scan the
-- full message table on every page view.
CREATE MATERIALIZED VIEW mv_emh_daily_volume
  BUILD IMMEDIATE
  REFRESH COMPLETE ON DEMAND
AS
SELECT TRUNC(m.sent_on)      AS mail_day,
       e.dept_id,
       m.class_code,
       m.category_code,
       COUNT(*)              AS mail_count,
       SUM(CASE WHEN m.priority IN ('HIGH','URGENT') THEN 1 ELSE 0 END) AS high_priority_count,
       SUM(CASE WHEN m.project_id IS NOT NULL OR m.operation_id IS NOT NULL THEN 1 ELSE 0 END) AS linked_count
  FROM emh_messages  m
  JOIN emh_employees e ON e.emp_id = m.sender_emp_id
 WHERE m.status = 'SENT'
 GROUP BY TRUNC(m.sent_on), e.dept_id, m.class_code, m.category_code;

CREATE INDEX ix_mv_emh_daily_volume_day ON mv_emh_daily_volume (mail_day);
