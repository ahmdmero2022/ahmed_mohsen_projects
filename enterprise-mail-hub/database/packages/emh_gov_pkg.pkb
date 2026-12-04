-- emh_gov_pkg body - see emh_gov_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_gov_pkg IS

  FUNCTION action_rank (p_action IN VARCHAR2) RETURN PLS_INTEGER IS
  BEGIN
    RETURN CASE p_action WHEN 'BLOCK' THEN 4 WHEN 'REQUIRE_APPROVAL' THEN 3
                         WHEN 'WARN'  THEN 2 WHEN 'LOG' THEN 1 ELSE 0 END;
  END action_rank;

  -- Returns a masked excerpt: first 2 and last 2 characters only.
  FUNCTION mask (p_text IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    IF p_text IS NULL OR LENGTH(p_text) <= 4 THEN
      RETURN '****';
    END IF;
    RETURN SUBSTR(p_text, 1, 2) || RPAD('*', LEAST(LENGTH(p_text) - 4, 20), '*') || SUBSTR(p_text, -2);
  END mask;

  FUNCTION scan_dlp (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2 IS
    v_subject emh_messages.subject%TYPE;
    v_body    CLOB;
    v_match   VARCHAR2(400);
    v_best    VARCHAR2(20) := 'NONE';
  BEGIN
    SELECT subject, body_text INTO v_subject, v_body FROM emh_messages WHERE message_id = p_message_id;

    -- Re-scan replaces earlier open findings for the same message (draft edited and re-sent).
    DELETE FROM emh_policy_violations WHERE message_id = p_message_id AND review_status = 'OPEN';

    FOR rule IN (SELECT rule_id, match_pattern, applies_to, rule_action
                   FROM emh_dlp_rules
                  WHERE active_flag = 'Y') LOOP
      v_match := NULL;
      IF rule.applies_to IN ('SUBJECT', 'BOTH') THEN
        v_match := REGEXP_SUBSTR(v_subject, rule.match_pattern, 1, 1, 'i');
      END IF;
      IF v_match IS NULL AND rule.applies_to IN ('BODY', 'BOTH') AND v_body IS NOT NULL THEN
        v_match := DBMS_LOB.substr(REGEXP_SUBSTR(v_body, rule.match_pattern, 1, 1, 'i'), 400, 1);
      END IF;

      IF v_match IS NOT NULL THEN
        v_match := mask(v_match);   -- never persist the sensitive value itself
        INSERT INTO emh_policy_violations (message_id, rule_id, matched_text, action_taken, detected_on)
        VALUES (p_message_id, rule.rule_id, v_match, rule.rule_action, SYSDATE);
        IF action_rank(rule.rule_action) > action_rank(v_best) THEN
          v_best := rule.rule_action;
        END IF;
      END IF;
    END LOOP;

    IF v_best <> 'NONE' THEN
      emh_util_pkg.log_event('DLP_MATCH', 'MESSAGE', p_message_id, 'Strongest action: ' || v_best);
    END IF;
    RETURN v_best;
  END scan_dlp;

  FUNCTION preview_dlp (p_subject IN VARCHAR2, p_body_html IN CLOB) RETURN VARCHAR2 IS
    v_text  CLOB := emh_util_pkg.html_to_text(p_body_html);
    v_msg   VARCHAR2(4000);
  BEGIN
    FOR rule IN (SELECT rule_name, match_pattern, applies_to, rule_action
                   FROM emh_dlp_rules
                  WHERE active_flag = 'Y'
                    AND rule_action <> 'LOG'
                  ORDER BY CASE rule_action WHEN 'BLOCK' THEN 1 WHEN 'REQUIRE_APPROVAL' THEN 2 ELSE 3 END) LOOP
      IF (rule.applies_to IN ('SUBJECT','BOTH') AND REGEXP_LIKE(p_subject, rule.match_pattern, 'i'))
         OR (rule.applies_to IN ('BODY','BOTH') AND v_text IS NOT NULL AND REGEXP_LIKE(v_text, rule.match_pattern, 'i')) THEN
        v_msg := SUBSTR(v_msg || CASE WHEN v_msg IS NOT NULL THEN '; ' END
                 || rule.rule_name || ' (' || REPLACE(rule.rule_action, '_', ' ') || ')', 1, 4000);
      END IF;
    END LOOP;
    RETURN CASE WHEN v_msg IS NOT NULL THEN 'Policy check: ' || v_msg END;
  END preview_dlp;

  FUNCTION resolve_approver (p_sender_emp_id IN emh_employees.emp_id%TYPE) RETURN emh_employees.emp_id%TYPE IS
    v_approver emh_employees.emp_id%TYPE;
    v_ooo      emh_employees.out_of_office%TYPE;
    v_ooo_till emh_employees.ooo_until%TYPE;
    v_delegate emh_employees.delegate_emp_id%TYPE;
  BEGIN
    SELECT COALESCE(e.manager_emp_id, NULLIF(d.head_emp_id, e.emp_id))
      INTO v_approver
      FROM emh_employees   e
      JOIN emh_departments d ON d.dept_id = e.dept_id
     WHERE e.emp_id = p_sender_emp_id;

    IF v_approver IS NULL THEN
      SELECT MIN(er.emp_id)
        INTO v_approver
        FROM emh_employee_roles er
        JOIN emh_employees e ON e.emp_id = er.emp_id AND e.status = 'ACTIVE'
       WHERE er.role_code = 'GOV_OFFICER'
         AND er.emp_id   <> p_sender_emp_id;
    END IF;
    IF v_approver IS NULL THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found,
        'No approver could be resolved (no manager, department head or governance officer).');
    END IF;

    SELECT out_of_office, ooo_until, delegate_emp_id
      INTO v_ooo, v_ooo_till, v_delegate
      FROM emh_employees WHERE emp_id = v_approver;
    IF v_ooo = 'Y' AND NVL(v_ooo_till, SYSDATE + 1) > SYSDATE AND v_delegate IS NOT NULL
       AND v_delegate <> p_sender_emp_id THEN
      v_approver := v_delegate;
    END IF;
    RETURN v_approver;
  END resolve_approver;

  PROCEDURE submit_for_approval (p_message_id IN emh_messages.message_id%TYPE, p_reason IN VARCHAR2) IS
    v_sender   emh_messages.sender_emp_id%TYPE;
    v_subject  emh_messages.subject%TYPE;
    v_approver emh_employees.emp_id%TYPE;
    v_step     NUMBER;
    v_appr_id  emh_approvals.approval_id%TYPE;
  BEGIN
    SELECT sender_emp_id, subject INTO v_sender, v_subject
      FROM emh_messages WHERE message_id = p_message_id FOR UPDATE;
    v_approver := resolve_approver(v_sender);

    -- Old pending steps (e.g. from a previous, rejected round) are closed first.
    UPDATE emh_approvals SET decision = 'CANCELLED'
     WHERE message_id = p_message_id AND decision = 'PENDING';
    SELECT NVL(MAX(step_no), 0) + 1 INTO v_step FROM emh_approvals WHERE message_id = p_message_id;

    INSERT INTO emh_approvals (message_id, step_no, approver_emp_id, reason, requested_on)
    VALUES (p_message_id, v_step, v_approver, SUBSTR(p_reason, 1, 400), SYSDATE)
    RETURNING approval_id INTO v_appr_id;

    UPDATE emh_messages SET status = 'PENDING_APPROVAL' WHERE message_id = p_message_id;

    emh_notify_pkg.notify(v_approver, 'APPROVAL_REQUEST',
      'Approval needed: ' || SUBSTR(v_subject, 1, 200), 31, v_appr_id);
    emh_util_pkg.log_event('APPROVAL_REQUESTED', 'MESSAGE', p_message_id, p_reason);
  END submit_for_approval;

  -- Locks the pending approval and checks that the caller may decide on it.
  FUNCTION lock_for_decision (p_approval_id IN NUMBER) RETURN emh_approvals%ROWTYPE IS
    r        emh_approvals%ROWTYPE;
    v_me     NUMBER := emh_util_pkg.current_emp_id;
    v_deleg  emh_employees.delegate_emp_id%TYPE;
    v_sender emh_messages.sender_emp_id%TYPE;
  BEGIN
    SELECT * INTO r FROM emh_approvals WHERE approval_id = p_approval_id FOR UPDATE;
    IF r.decision <> 'PENDING' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state, 'This approval was already ' || LOWER(r.decision) || '.');
    END IF;
    SELECT delegate_emp_id INTO v_deleg FROM emh_employees WHERE emp_id = r.approver_emp_id;
    SELECT sender_emp_id   INTO v_sender FROM emh_messages WHERE message_id = r.message_id;

    IF v_me = v_sender THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You cannot approve your own message (segregation of duties).');
    END IF;
    -- NVL is essential: with v_deleg NULL the OR would yield NULL, NOT NULL is
    -- NULL, and the IF would silently let ANY user approve (covered by TC-DB-07).
    IF NOT (   v_me = r.approver_emp_id
            OR v_me = NVL(v_deleg, -1)
            OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y') THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You are not the approver of this message.');
    END IF;
    RETURN r;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Approval ' || p_approval_id || ' does not exist.');
  END lock_for_decision;

  PROCEDURE approve (p_approval_id IN emh_approvals.approval_id%TYPE, p_comment IN VARCHAR2 DEFAULT NULL) IS
    r        emh_approvals%ROWTYPE := lock_for_decision(p_approval_id);
    v_sender emh_messages.sender_emp_id%TYPE;
    v_ref    emh_messages.ref_no%TYPE;
  BEGIN
    UPDATE emh_approvals
       SET decision         = 'APPROVED',
           decision_comment = p_comment,
           acting_emp_id    = emh_util_pkg.current_emp_id,
           decided_on       = SYSDATE
     WHERE approval_id = r.approval_id;

    emh_mail_pkg.release_message(r.message_id);

    SELECT sender_emp_id, ref_no INTO v_sender, v_ref FROM emh_messages WHERE message_id = r.message_id;
    emh_notify_pkg.notify(v_sender, 'APPROVAL_DECISION', 'Your message ' || v_ref || ' was approved and delivered.', 3, r.message_id);
    emh_util_pkg.log_event('APPROVAL_APPROVED', 'MESSAGE', r.message_id, p_comment);
  END approve;

  PROCEDURE reject (p_approval_id IN emh_approvals.approval_id%TYPE, p_comment IN VARCHAR2) IS
    r         emh_approvals%ROWTYPE;
    v_sender  emh_messages.sender_emp_id%TYPE;
    v_subject emh_messages.subject%TYPE;
  BEGIN
    IF TRIM(p_comment) IS NULL THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'A comment is required when rejecting.');
    END IF;
    r := lock_for_decision(p_approval_id);

    UPDATE emh_approvals
       SET decision         = 'REJECTED',
           decision_comment = p_comment,
           acting_emp_id    = emh_util_pkg.current_emp_id,
           decided_on       = SYSDATE
     WHERE approval_id = r.approval_id;

    UPDATE emh_messages SET status = 'REJECTED' WHERE message_id = r.message_id
    RETURNING sender_emp_id, subject INTO v_sender, v_subject;

    emh_notify_pkg.notify(v_sender, 'APPROVAL_DECISION',
      'Rejected: ' || SUBSTR(v_subject, 1, 150) || ' - ' || SUBSTR(p_comment, 1, 100), 4, r.message_id);
    emh_util_pkg.log_event('APPROVAL_REJECTED', 'MESSAGE', r.message_id, p_comment);
  END reject;

  PROCEDURE set_legal_hold (p_message_id IN emh_messages.message_id%TYPE, p_hold IN VARCHAR2, p_reason IN VARCHAR2) IS
    v_thread emh_messages.thread_id%TYPE;
  BEGIN
    IF emh_util_pkg.has_role('GOV_OFFICER') = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only governance officers can manage legal holds.');
    END IF;
    IF p_hold NOT IN ('Y','N') OR TRIM(p_reason) IS NULL THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Hold flag must be Y/N and a reason is required.');
    END IF;
    SELECT thread_id INTO v_thread FROM emh_messages WHERE message_id = p_message_id;
    UPDATE emh_messages SET legal_hold = p_hold WHERE thread_id = v_thread;
    emh_util_pkg.log_event(CASE p_hold WHEN 'Y' THEN 'LEGAL_HOLD_SET' ELSE 'LEGAL_HOLD_RELEASED' END,
                           'THREAD', v_thread, p_reason);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Message ' || p_message_id || ' does not exist.');
  END set_legal_hold;

  PROCEDURE review_violation (
    p_violation_id IN emh_policy_violations.violation_id%TYPE,
    p_status       IN emh_policy_violations.review_status%TYPE,
    p_comment      IN VARCHAR2
  ) IS
  BEGIN
    IF emh_util_pkg.has_role('GOV_OFFICER') = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only governance officers can review violations.');
    END IF;
    UPDATE emh_policy_violations
       SET review_status  = p_status,
           review_comment = p_comment,
           reviewed_by    = emh_util_pkg.current_user,
           reviewed_on    = SYSDATE
     WHERE violation_id = p_violation_id;
    IF SQL%ROWCOUNT = 0 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Violation ' || p_violation_id || ' does not exist.');
    END IF;
    emh_util_pkg.log_event('VIOLATION_REVIEWED', 'VIOLATION', p_violation_id, p_status || ': ' || p_comment);
  END review_violation;

  PROCEDURE escalate_overdue IS
  BEGIN
    -- 1) set-based status change
    UPDATE emh_message_recipients r
       SET r.response_status = 'OVERDUE'
     WHERE r.response_status = 'PENDING'
       AND EXISTS (SELECT 1 FROM emh_messages m
                    WHERE m.message_id = r.message_id
                      AND m.status     = 'SENT'
                      AND m.response_due_on < SYSDATE);

    -- 2) notify + escalate the rows not escalated yet
    FOR x IN (SELECT r.ROWID AS rid, r.emp_id, m.message_id, m.ref_no, m.subject, m.sender_emp_id, e.manager_emp_id
                FROM emh_message_recipients r
                JOIN emh_messages  m ON m.message_id = r.message_id
                JOIN emh_employees e ON e.emp_id     = r.emp_id
               WHERE r.response_status = 'OVERDUE'
                 AND r.escalated_on IS NULL) LOOP
      emh_notify_pkg.notify(x.emp_id, 'RESPONSE_OVERDUE', 'Response overdue: ' || x.ref_no || ' ' || SUBSTR(x.subject, 1, 150), 3, x.message_id);
      emh_notify_pkg.notify(x.sender_emp_id, 'RESPONSE_OVERDUE', 'No response yet on ' || x.ref_no, 3, x.message_id);
      IF x.manager_emp_id IS NOT NULL THEN
        emh_notify_pkg.notify(x.manager_emp_id, 'ESCALATION', 'Escalation: team member has not responded to ' || x.ref_no, 60, x.message_id);
      END IF;
      UPDATE emh_message_recipients SET escalated_on = SYSDATE WHERE ROWID = x.rid;
    END LOOP;
    emh_util_pkg.log_event('SLA_ESCALATION_RUN', 'JOB', NULL);
    COMMIT;
  END escalate_overdue;

  PROCEDURE purge_expired IS
    v_ids   SYS.ODCINUMBERLIST;
  BEGIN
    SELECT message_id BULK COLLECT INTO v_ids
      FROM emh_messages
     WHERE retention_until < TRUNC(SYSDATE)
       AND legal_hold = 'N'
       AND status IN ('SENT','RECALLED','REJECTED','BLOCKED');

    IF v_ids.COUNT > 0 THEN
      -- keep tasks, drop the link to the purged mail; detach replies from purged parents
      FORALL i IN 1 .. v_ids.COUNT
        UPDATE emh_tasks SET source_message_id = NULL WHERE source_message_id = v_ids(i);
      FORALL i IN 1 .. v_ids.COUNT
        UPDATE emh_messages SET parent_message_id = NULL WHERE parent_message_id = v_ids(i);
      FORALL i IN 1 .. v_ids.COUNT
        DELETE FROM emh_messages WHERE message_id = v_ids(i);
    END IF;
    emh_util_pkg.log_event('RETENTION_PURGE', 'JOB', NULL, v_ids.COUNT || ' message(s) purged');
    COMMIT;
  END purge_expired;

END emh_gov_pkg;
/
