--------------------------------------------------------------------------------
-- EMH - 08_pkg_gov.sql
-- emh_gov_pkg: governance - DLP scanning, approval workflow, legal hold,
--              retention purge and response-SLA escalation.
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_gov_pkg AUTHID DEFINER IS

  -- Scans subject/body of a message against active DLP rules, records a
  -- violation per matching rule, and returns the strongest action:
  -- 'NONE' < 'LOG' < 'WARN' < 'REQUIRE_APPROVAL' < 'BLOCK'.
  FUNCTION scan_dlp (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2;

  -- Read-only preview for the compose page (no rows written).
  -- Returns NULL when clean, otherwise a user-facing warning text.
  FUNCTION preview_dlp (p_subject IN VARCHAR2, p_body_html IN CLOB) RETURN VARCHAR2;

  -- Resolves who must approve mail from p_sender_emp_id:
  -- line manager -> department head -> first GOV_OFFICER; a manager who is
  -- out of office is replaced by his/her delegate.
  FUNCTION resolve_approver (p_sender_emp_id IN emh_employees.emp_id%TYPE) RETURN emh_employees.emp_id%TYPE;

  -- Puts the message in PENDING_APPROVAL and opens approval step 1.
  PROCEDURE submit_for_approval (p_message_id IN emh_messages.message_id%TYPE, p_reason IN VARCHAR2);

  -- Approver (or his/her delegate, or a GOV_OFFICER) decides.
  PROCEDURE approve (p_approval_id IN emh_approvals.approval_id%TYPE, p_comment IN VARCHAR2 DEFAULT NULL);
  PROCEDURE reject  (p_approval_id IN emh_approvals.approval_id%TYPE, p_comment IN VARCHAR2);

  -- GOV_OFFICER: places/removes a legal hold on a whole thread.
  PROCEDURE set_legal_hold (p_message_id IN emh_messages.message_id%TYPE, p_hold IN VARCHAR2, p_reason IN VARCHAR2);

  -- GOV_OFFICER: closes a DLP violation review.
  PROCEDURE review_violation (
    p_violation_id IN emh_policy_violations.violation_id%TYPE,
    p_status       IN emh_policy_violations.review_status%TYPE,
    p_comment      IN VARCHAR2
  );

  -- Scheduler: flags responses past their due date as OVERDUE, notifies the
  -- recipient and sender, and escalates to the recipient's manager once.
  PROCEDURE escalate_overdue;

  -- Scheduler: physically deletes messages past retention_until that are not
  -- on legal hold. Returns nothing; writes one RETENTION_PURGE audit row.
  PROCEDURE purge_expired;

END emh_gov_pkg;
/
