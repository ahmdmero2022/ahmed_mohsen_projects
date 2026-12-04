--------------------------------------------------------------------------------
-- EMH - 02_indexes.sql
-- Rule: every FK column is indexed (Oracle does not do it automatically) +
--       composite indexes that match the hot access paths of the APEX pages.
--------------------------------------------------------------------------------

-- Organisation
CREATE INDEX ix_emh_departments_parent  ON emh_departments (parent_dept_id);
CREATE INDEX ix_emh_departments_head    ON emh_departments (head_emp_id);
CREATE INDEX ix_emh_employees_dept      ON emh_employees (dept_id);
CREATE INDEX ix_emh_employees_manager   ON emh_employees (manager_emp_id);
CREATE INDEX ix_emh_employees_delegate  ON emh_employees (delegate_emp_id);
CREATE INDEX ix_emh_emp_roles_role      ON emh_employee_roles (role_code);
CREATE INDEX ix_emh_dist_lists_owner    ON emh_distribution_lists (owner_emp_id);
CREATE INDEX ix_emh_dlm_emp             ON emh_distribution_list_members (emp_id);

-- Projects / operations
CREATE INDEX ix_emh_projects_dept       ON emh_projects (dept_id);
CREATE INDEX ix_emh_projects_pm         ON emh_projects (pm_emp_id);
CREATE INDEX ix_emh_projects_sponsor    ON emh_projects (sponsor_emp_id);
CREATE INDEX ix_emh_pm_emp              ON emh_project_members (emp_id);
CREATE INDEX ix_emh_operations_dept     ON emh_operations (dept_id);
CREATE INDEX ix_emh_operations_owner    ON emh_operations (owner_emp_id);
CREATE INDEX ix_emh_operations_project  ON emh_operations (project_id);

-- Mail (hot path)
-- Sender's mailbox: "my sent / drafts ordered by date"
CREATE INDEX ix_emh_messages_sender     ON emh_messages (sender_emp_id, status, sent_on);
CREATE INDEX ix_emh_messages_thread     ON emh_messages (thread_id);
CREATE INDEX ix_emh_messages_parent     ON emh_messages (parent_message_id);
CREATE INDEX ix_emh_messages_behalf     ON emh_messages (on_behalf_emp_id);
CREATE INDEX ix_emh_messages_class      ON emh_messages (class_code);
CREATE INDEX ix_emh_messages_category   ON emh_messages (category_code);
CREATE INDEX ix_emh_messages_project    ON emh_messages (project_id, sent_on);
CREATE INDEX ix_emh_messages_operation  ON emh_messages (operation_id, sent_on);
CREATE INDEX ix_emh_messages_sent_on    ON emh_messages (sent_on);
-- Retention job: only rows not on legal hold are candidates
CREATE INDEX ix_emh_messages_retention  ON emh_messages (retention_until, legal_hold);

-- Recipient mailbox: "my INBOX ordered by delivery date" (most executed query)
CREATE INDEX ix_emh_msg_recip_box       ON emh_message_recipients (emp_id, folder, delivered_on);
CREATE INDEX ix_emh_msg_recip_list      ON emh_message_recipients (via_list_id);
-- SLA job: pending responses only (function-based -> tiny index, NULLs not stored)
CREATE INDEX ix_emh_msg_recip_pending   ON emh_message_recipients (
  CASE WHEN response_status IN ('PENDING','OVERDUE') THEN message_id END);

CREATE INDEX ix_emh_attachments_msg     ON emh_attachments (message_id);
-- one main document per message: only MAIN rows have a key, so ADDITIONAL rows never collide
CREATE INDEX ix_emh_signatures_msg      ON emh_signatures (message_id);
CREATE INDEX ix_emh_signatures_signer   ON emh_signatures (signer_emp_id);
CREATE UNIQUE INDEX ux_emh_attachments_main ON emh_attachments (CASE WHEN attachment_role = 'MAIN' THEN message_id END);

-- Governance
CREATE INDEX ix_emh_approvals_approver  ON emh_approvals (approver_emp_id, decision);
CREATE INDEX ix_emh_approvals_acting    ON emh_approvals (acting_emp_id);
CREATE INDEX ix_emh_pv_msg              ON emh_policy_violations (message_id);
CREATE INDEX ix_emh_pv_rule             ON emh_policy_violations (rule_id);
CREATE INDEX ix_emh_pv_status           ON emh_policy_violations (review_status, detected_on);

-- Tasks
CREATE INDEX ix_emh_tasks_assignee      ON emh_tasks (assignee_emp_id, status);
CREATE INDEX ix_emh_tasks_assigner      ON emh_tasks (assigned_by_emp_id);
CREATE INDEX ix_emh_tasks_msg           ON emh_tasks (source_message_id);
CREATE INDEX ix_emh_tasks_project       ON emh_tasks (project_id);
CREATE INDEX ix_emh_tasks_operation     ON emh_tasks (operation_id);

-- Notifications / audit
CREATE INDEX ix_emh_notif_emp           ON emh_notifications (emp_id, is_read, created_on);
CREATE INDEX ix_emh_audit_entity        ON emh_audit_log (entity_type, entity_id);
CREATE INDEX ix_emh_audit_user_ts       ON emh_audit_log (username, event_ts);
CREATE INDEX ix_emh_audit_ts            ON emh_audit_log (event_ts);

-- Optional (needs Oracle Text - CTXAPP role): full-text search of mail bodies.
-- CREATE INDEX ix_emh_messages_ctx ON emh_messages (body_text)
--   INDEXTYPE IS CTXSYS.CONTEXT PARAMETERS ('SYNC (ON COMMIT)');
