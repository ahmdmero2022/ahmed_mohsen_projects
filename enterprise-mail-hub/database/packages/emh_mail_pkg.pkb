-- emh_mail_pkg body - see emh_mail_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_mail_pkg IS

  ------------------------------------------------------------------ helpers --
  FUNCTION get_message (p_message_id IN NUMBER) RETURN emh_messages%ROWTYPE IS
    r emh_messages%ROWTYPE;
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id;
    RETURN r;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Message ' || p_message_id || ' does not exist.');
  END get_message;

  -- Locks and returns a draft that the current user may edit.
  FUNCTION lock_own_draft (p_message_id IN NUMBER) RETURN emh_messages%ROWTYPE IS
    r emh_messages%ROWTYPE;
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id FOR UPDATE;
    IF r.sender_emp_id <> emh_util_pkg.current_emp_id THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You can only edit your own drafts.');
    END IF;
    IF r.status NOT IN ('DRAFT', 'REJECTED') THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state,
        'Message is ' || r.status || ' and can no longer be edited.');
    END IF;
    RETURN r;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Draft ' || p_message_id || ' does not exist.');
  END lock_own_draft;

  PROCEDURE validate_context (p_project_id IN NUMBER, p_operation_id IN NUMBER) IS
    v_op_project emh_operations.project_id%TYPE;
  BEGIN
    IF p_project_id IS NOT NULL AND p_operation_id IS NOT NULL THEN
      SELECT project_id INTO v_op_project FROM emh_operations WHERE operation_id = p_operation_id;
      IF v_op_project IS NOT NULL AND v_op_project <> p_project_id THEN
        emh_util_pkg.raise_error(emh_util_pkg.c_err_validation,
          'The selected operation belongs to a different project.');
      END IF;
    END IF;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Operation ' || p_operation_id || ' does not exist.');
  END validate_context;

  -- Returns the current user's recipient row id for a delivered message.
  FUNCTION own_recipient_id (p_message_id IN NUMBER) RETURN NUMBER IS
    v_id emh_message_recipients.recipient_id%TYPE;
  BEGIN
    SELECT r.recipient_id
      INTO v_id
      FROM emh_message_recipients r
      JOIN emh_messages m ON m.message_id = r.message_id
     WHERE r.message_id = p_message_id
       AND r.emp_id     = emh_util_pkg.current_emp_id
       AND r.delivered_on IS NOT NULL
       AND m.status     = 'SENT';
    RETURN v_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'This message is not in your mailbox.');
  END own_recipient_id;

  ------------------------------------------------------------------- drafts --
  FUNCTION create_draft (
    p_subject           IN emh_messages.subject%TYPE,
    p_body_html         IN CLOB,
    p_priority          IN emh_messages.priority%TYPE          DEFAULT 'NORMAL',
    p_class_code        IN emh_messages.class_code%TYPE        DEFAULT 'INTERNAL',
    p_category_code     IN emh_messages.category_code%TYPE     DEFAULT 'INFO',
    p_project_id        IN emh_messages.project_id%TYPE        DEFAULT NULL,
    p_operation_id      IN emh_messages.operation_id%TYPE      DEFAULT NULL,
    p_response_required IN emh_messages.response_required%TYPE DEFAULT 'N',
    p_response_due_on   IN emh_messages.response_due_on%TYPE   DEFAULT NULL
  ) RETURN emh_messages.message_id%TYPE IS
    v_id emh_messages.message_id%TYPE;
  BEGIN
    validate_context(p_project_id, p_operation_id);
    INSERT INTO emh_messages (
      subject, body_html, body_text, sender_emp_id, status, priority, class_code, category_code,
      project_id, operation_id, response_required, response_due_on)
    VALUES (
      NVL(TRIM(p_subject), '(no subject)'), p_body_html, emh_util_pkg.html_to_text(p_body_html),
      emh_util_pkg.current_emp_id, 'DRAFT', p_priority, p_class_code, p_category_code,
      p_project_id, p_operation_id, NVL(p_response_required, 'N'),
      CASE WHEN p_response_required = 'Y' THEN p_response_due_on END)
    RETURNING message_id INTO v_id;
    RETURN v_id;
  END create_draft;

  PROCEDURE update_draft (
    p_message_id        IN emh_messages.message_id%TYPE,
    p_subject           IN emh_messages.subject%TYPE,
    p_body_html         IN CLOB,
    p_priority          IN emh_messages.priority%TYPE,
    p_class_code        IN emh_messages.class_code%TYPE,
    p_category_code     IN emh_messages.category_code%TYPE,
    p_project_id        IN emh_messages.project_id%TYPE,
    p_operation_id      IN emh_messages.operation_id%TYPE,
    p_response_required IN emh_messages.response_required%TYPE,
    p_response_due_on   IN emh_messages.response_due_on%TYPE
  ) IS
    r emh_messages%ROWTYPE := lock_own_draft(p_message_id);
  BEGIN
    validate_context(p_project_id, p_operation_id);
    UPDATE emh_messages
       SET subject           = NVL(TRIM(p_subject), '(no subject)'),
           body_html         = p_body_html,
           body_text         = emh_util_pkg.html_to_text(p_body_html),
           priority          = p_priority,
           class_code        = p_class_code,
           category_code     = p_category_code,
           project_id        = p_project_id,
           operation_id      = p_operation_id,
           response_required = NVL(p_response_required, 'N'),
           response_due_on   = CASE WHEN p_response_required = 'Y' THEN p_response_due_on END,
           status            = 'DRAFT'          -- a REJECTED mail becomes a draft again once edited
     WHERE message_id = r.message_id;
  END update_draft;

  PROCEDURE set_recipients (
    p_message_id IN emh_messages.message_id%TYPE,
    p_to_ids     IN VARCHAR2,
    p_cc_ids     IN VARCHAR2 DEFAULT NULL,
    p_bcc_ids    IN VARCHAR2 DEFAULT NULL,
    p_list_ids   IN VARCHAR2 DEFAULT NULL
  ) IS
    r      emh_messages%ROWTYPE := lock_own_draft(p_message_id);
    v_to   SYS.ODCINUMBERLIST := emh_util_pkg.split_ids(p_to_ids);
    v_cc   SYS.ODCINUMBERLIST := emh_util_pkg.split_ids(p_cc_ids);
    v_bcc  SYS.ODCINUMBERLIST := emh_util_pkg.split_ids(p_bcc_ids);
    v_list SYS.ODCINUMBERLIST := emh_util_pkg.split_ids(p_list_ids);
  BEGIN
    DELETE FROM emh_message_recipients WHERE message_id = r.message_id;

    -- One set-based insert: union all sources, keep the most visible type per employee.
    INSERT INTO emh_message_recipients (message_id, emp_id, recipient_type, via_list_id)
    SELECT r.message_id, src.emp_id,
           DECODE(MIN(src.rank_no), 1, 'TO', 2, 'CC', 'BCC'),
           MIN(src.list_id) KEEP (DENSE_RANK FIRST ORDER BY src.rank_no)
      FROM (SELECT COLUMN_VALUE AS emp_id, 1 AS rank_no, CAST(NULL AS NUMBER) AS list_id FROM TABLE(v_to)
            UNION ALL
            SELECT COLUMN_VALUE, 2, NULL FROM TABLE(v_cc)
            UNION ALL
            SELECT COLUMN_VALUE, 3, NULL FROM TABLE(v_bcc)
            UNION ALL
            SELECT m.emp_id, 1, m.list_id
              FROM emh_distribution_list_members m
              JOIN emh_distribution_lists l ON l.list_id = m.list_id
             WHERE m.list_id IN (SELECT COLUMN_VALUE FROM TABLE(v_list))
               AND (l.is_public = 'Y' OR l.owner_emp_id = r.sender_emp_id)) src
      JOIN emh_employees e ON e.emp_id = src.emp_id AND e.status = 'ACTIVE'
     WHERE src.emp_id <> r.sender_emp_id           -- never deliver to yourself
     GROUP BY src.emp_id;
  END set_recipients;

  FUNCTION add_attachment (
    p_message_id IN emh_messages.message_id%TYPE,
    p_file_name  IN emh_attachments.file_name%TYPE,
    p_mime_type  IN emh_attachments.mime_type%TYPE,
    p_content    IN BLOB,
    p_role       IN emh_attachments.attachment_role%TYPE DEFAULT c_att_additional
  ) RETURN emh_attachments.attachment_id%TYPE IS
    r          emh_messages%ROWTYPE := lock_own_draft(p_message_id);
    v_allowed  emh_classifications.allow_attachments%TYPE;
    v_ext      VARCHAR2(20) := LOWER(REGEXP_SUBSTR(p_file_name, '\.([[:alnum:]]+)$', 1, 1, NULL, 1));
    v_size     NUMBER := DBMS_LOB.getlength(p_content);
    v_max_mb   NUMBER := TO_NUMBER(emh_util_pkg.get_setting('MAX_ATTACHMENT_MB', '20'));
    v_id       emh_attachments.attachment_id%TYPE;
  BEGIN
    IF p_role IS NULL OR p_role NOT IN (c_att_main, c_att_additional) THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Attachment role must be MAIN or ADDITIONAL.');
    END IF;
    SELECT allow_attachments INTO v_allowed FROM emh_classifications WHERE class_code = r.class_code;
    IF v_allowed = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_policy_block,
        'Attachments are not permitted for ' || r.class_code || ' messages.');
    END IF;
    -- Extension allow-list: the browser-reported MIME type alone is not trusted.
    IF v_ext IS NULL OR INSTR(',' || emh_util_pkg.get_setting('ALLOWED_FILE_EXT', 'pdf,docx,xlsx,pptx,png,jpg,txt,csv,zip') || ',',
                              ',' || v_ext || ',') = 0 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'File type .' || NVL(v_ext, '?') || ' is not allowed.');
    END IF;
    IF v_size IS NULL OR v_size = 0 OR v_size > v_max_mb * 1024 * 1024 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'File must be between 1 byte and ' || v_max_mb || ' MB.');
    END IF;

    IF p_role = c_att_main THEN
      UPDATE emh_attachments SET attachment_role = c_att_additional
       WHERE message_id = r.message_id AND attachment_role = c_att_main;
    END IF;
    INSERT INTO emh_attachments (message_id, file_name, mime_type, file_size, sha256_hash, file_content, attachment_role)
    VALUES (r.message_id, p_file_name, p_mime_type, v_size,
            LOWER(RAWTOHEX(DBMS_CRYPTO.hash(p_content, DBMS_CRYPTO.hash_sh256))), p_content, p_role)
    RETURNING attachment_id INTO v_id;
    RETURN v_id;
  END add_attachment;

  FUNCTION needs_main_document (
    p_category_code IN emh_mail_categories.category_code%TYPE,
    p_message_id    IN emh_messages.message_id%TYPE
  ) RETURN VARCHAR2 IS
    v_req  emh_mail_categories.main_document_required%TYPE;
    v_n    PLS_INTEGER;
  BEGIN
    SELECT main_document_required INTO v_req FROM emh_mail_categories WHERE category_code = p_category_code;
    IF v_req = 'N' THEN RETURN 'N'; END IF;
    SELECT COUNT(*) INTO v_n FROM emh_attachments WHERE message_id = p_message_id AND attachment_role = c_att_main;
    RETURN CASE WHEN v_n = 0 THEN 'Y' ELSE 'N' END;
  EXCEPTION WHEN NO_DATA_FOUND THEN RETURN 'N';
  END needs_main_document;

  PROCEDURE set_sign_on_send (p_message_id IN emh_messages.message_id%TYPE, p_flag IN VARCHAR2) IS
    r emh_messages%ROWTYPE := lock_own_draft(p_message_id);
  BEGIN
    IF NVL(p_flag, 'X') NOT IN ('Y', 'N') THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Sign on send must be Y or N.');
    END IF;
    UPDATE emh_messages SET sign_on_send = p_flag WHERE message_id = r.message_id;
  END set_sign_on_send;

  PROCEDURE set_main_attachment (p_attachment_id IN emh_attachments.attachment_id%TYPE) IS
    v_message_id emh_attachments.message_id%TYPE;
    r            emh_messages%ROWTYPE;
  BEGIN
    SELECT message_id INTO v_message_id FROM emh_attachments WHERE attachment_id = p_attachment_id;
    r := lock_own_draft(v_message_id);
    UPDATE emh_attachments SET attachment_role = c_att_additional
     WHERE message_id = r.message_id AND attachment_role = c_att_main AND attachment_id <> p_attachment_id;
    UPDATE emh_attachments SET attachment_role = c_att_main WHERE attachment_id = p_attachment_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Attachment not found.');
  END set_main_attachment;

  PROCEDURE remove_attachment (p_attachment_id IN emh_attachments.attachment_id%TYPE) IS
    v_message_id emh_attachments.message_id%TYPE;
    r            emh_messages%ROWTYPE;
  BEGIN
    SELECT message_id INTO v_message_id FROM emh_attachments WHERE attachment_id = p_attachment_id;
    r := lock_own_draft(v_message_id);
    DELETE FROM emh_attachments WHERE attachment_id = p_attachment_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Attachment not found.');
  END remove_attachment;

  ------------------------------------------------------------------ sending --
  FUNCTION send_message (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2 IS
    r              emh_messages%ROWTYPE := lock_own_draft(p_message_id);
    v_recipients   PLS_INTEGER;
    v_class_appr   emh_classifications.requires_approval%TYPE;
    v_dlp_action   VARCHAR2(20);
    v_reason       VARCHAR2(400);
    v_broadcast    PLS_INTEGER := TO_NUMBER(emh_util_pkg.get_setting('BROADCAST_THRESHOLD', '25'));
    v_main_req     emh_mail_categories.main_document_required%TYPE;
    v_mains        PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO v_recipients FROM emh_message_recipients WHERE message_id = r.message_id;
    IF v_recipients = 0 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Add at least one recipient before sending.');
    END IF;
    IF r.response_required = 'Y' AND r.response_due_on IS NOT NULL AND r.response_due_on < SYSDATE THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Response due date must be in the future.');
    END IF;
    -- Some categories are the document itself (a decision record, a change request): no main document, no mail
    SELECT main_document_required INTO v_main_req FROM emh_mail_categories WHERE category_code = r.category_code;
    IF v_main_req = 'Y' THEN
      SELECT COUNT(*) INTO v_mains FROM emh_attachments
       WHERE message_id = r.message_id AND attachment_role = c_att_main;
      IF v_mains = 0 THEN
        emh_util_pkg.raise_error(emh_util_pkg.c_err_validation,
          'This category needs a main document. Attach it as the main document before sending.');
      END IF;
    END IF;

    -- 1) Data-loss-prevention scan (writes EMH_POLICY_VIOLATIONS rows)
    v_dlp_action := emh_gov_pkg.scan_dlp(r.message_id);
    IF v_dlp_action = 'BLOCK' THEN
      UPDATE emh_messages SET status = 'BLOCKED' WHERE message_id = r.message_id;
      emh_util_pkg.log_event('MAIL_BLOCKED', 'MESSAGE', r.message_id, 'Blocked by DLP policy');
      emh_notify_pkg.notify_role('GOV_OFFICER', 'POLICY_VIOLATION',
        'Message blocked by DLP policy: ' || SUBSTR(r.subject, 1, 200), 41, r.message_id);
      RETURN c_outcome_blocked;
    END IF;

    -- 2) Does governance require an approval before release?
    SELECT requires_approval INTO v_class_appr FROM emh_classifications WHERE class_code = r.class_code;
    IF v_class_appr = 'Y' THEN
      v_reason := 'Classification ' || r.class_code || ' requires approval';
    ELSIF v_dlp_action = 'REQUIRE_APPROVAL' THEN
      v_reason := 'Content matched a DLP rule that requires approval';
    ELSIF v_recipients >= v_broadcast THEN
      v_reason := 'Broadcast to ' || v_recipients || ' recipients (threshold ' || v_broadcast || ')';
    END IF;

    IF v_reason IS NOT NULL THEN
      emh_gov_pkg.submit_for_approval(r.message_id, v_reason);
      RETURN c_outcome_pending;
    END IF;

    release_message(r.message_id);
    RETURN c_outcome_sent;
  END send_message;

  PROCEDURE release_message (p_message_id IN emh_messages.message_id%TYPE) IS
    r            emh_messages%ROWTYPE;
    v_sla_hours  NUMBER;
    v_retention  emh_classifications.retention_days%TYPE;
    v_due        DATE;
    v_sender     emh_employees.full_name%TYPE;
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id FOR UPDATE;
    IF r.status NOT IN ('DRAFT', 'PENDING_APPROVAL', 'REJECTED') THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state, 'Message is already ' || r.status || '.');
    END IF;

    SELECT retention_days INTO v_retention FROM emh_classifications WHERE class_code = r.class_code;

    -- Response SLA: explicit due date > operation SLA > category default SLA
    IF r.response_required = 'Y' THEN
      SELECT COALESCE(o.sla_hours, c.default_sla_hours, 48)
        INTO v_sla_hours
        FROM emh_mail_categories c
        LEFT JOIN emh_operations o ON o.operation_id = r.operation_id
       WHERE c.category_code = r.category_code;
      v_due := NVL(r.response_due_on, SYSDATE + v_sla_hours / 24);
    END IF;

    UPDATE emh_messages
       SET status          = 'SENT',
           ref_no          = NVL(ref_no, emh_util_pkg.next_ref_no),
           sent_on         = SYSDATE,
           response_due_on = v_due,
           retention_until = TRUNC(SYSDATE) + v_retention
     WHERE message_id = r.message_id
    RETURNING ref_no INTO r.ref_no;

    UPDATE emh_message_recipients
       SET delivered_on    = SYSDATE,
           folder          = 'INBOX',
           response_status = CASE WHEN r.response_required = 'Y' AND recipient_type = 'TO'
                                  THEN 'PENDING' ELSE 'NA' END
     WHERE message_id = r.message_id;

    -- A reply closes the sender's own pending response on the parent message.
    IF r.parent_message_id IS NOT NULL THEN
      UPDATE emh_message_recipients
         SET response_status = 'RESPONDED',
             responded_on    = SYSDATE
       WHERE message_id      = r.parent_message_id
         AND emp_id          = r.sender_emp_id
         AND response_status IN ('PENDING', 'ACKNOWLEDGED', 'OVERDUE');
    END IF;

    SELECT full_name INTO v_sender FROM emh_employees WHERE emp_id = r.sender_emp_id;
    FOR rc IN (SELECT emp_id FROM emh_message_recipients WHERE message_id = r.message_id) LOOP
      emh_notify_pkg.notify(rc.emp_id, 'NEW_MAIL',
        CASE WHEN r.priority IN ('HIGH','URGENT') THEN '[' || r.priority || '] ' END
          || v_sender || ': ' || SUBSTR(r.subject, 1, 200), 3, r.message_id);
    END LOOP;

    emh_util_pkg.log_event('MAIL_SENT', 'MESSAGE', r.message_id, r.ref_no || ' class=' || r.class_code);

    -- Seal as the sender when asked to (covers the text, metadata and every attachment).
    emh_sign_pkg.seal_on_release(r.message_id);
  END release_message;

  ---------------------------------------------------- reply / forward --------
  FUNCTION reply (p_message_id IN emh_messages.message_id%TYPE, p_reply_all IN VARCHAR2 DEFAULT 'N')
    RETURN emh_messages.message_id%TYPE IS
    r        emh_messages%ROWTYPE := get_message(p_message_id);
    v_me     NUMBER := emh_util_pkg.current_emp_id;
    v_id     emh_messages.message_id%TYPE;
  BEGIN
    IF emh_security_pkg.can_view_message(p_message_id, v_me) = 'N' OR r.status <> 'SENT' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You cannot reply to this message.');
    END IF;

    INSERT INTO emh_messages (thread_id, parent_message_id, subject, body_html, body_text, sender_emp_id,
                              status, priority, class_code, category_code, project_id, operation_id)
    VALUES (r.thread_id, r.message_id,
            CASE WHEN UPPER(r.subject) LIKE 'RE:%' THEN r.subject ELSE SUBSTR('RE: ' || r.subject, 1, 400) END,
            NULL, NULL, v_me, 'DRAFT', 'NORMAL', r.class_code, 'INFO', r.project_id, r.operation_id)
    RETURNING message_id INTO v_id;

    -- Original sender goes to TO; reply-all adds the other visible recipients (never BCC).
    INSERT INTO emh_message_recipients (message_id, emp_id, recipient_type)
    SELECT v_id, emp_id, MIN(rtype)
      FROM (SELECT r.sender_emp_id AS emp_id, 'TO' AS rtype FROM dual
            UNION ALL
            SELECT rr.emp_id, rr.recipient_type
              FROM emh_message_recipients rr
             WHERE p_reply_all = 'Y'
               AND rr.message_id = r.message_id
               AND rr.recipient_type IN ('TO','CC'))
     WHERE emp_id <> v_me
     GROUP BY emp_id;
    RETURN v_id;
  END reply;

  FUNCTION forward (p_message_id IN emh_messages.message_id%TYPE)
    RETURN emh_messages.message_id%TYPE IS
    r          emh_messages%ROWTYPE := get_message(p_message_id);
    v_allowed  emh_classifications.allow_forward%TYPE;
    v_id       emh_messages.message_id%TYPE;
    v_quote    CLOB;
  BEGIN
    IF emh_security_pkg.can_view_message(p_message_id) = 'N' OR r.status <> 'SENT' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You cannot forward this message.');
    END IF;
    SELECT allow_forward INTO v_allowed FROM emh_classifications WHERE class_code = r.class_code;
    IF v_allowed = 'N' THEN
      emh_util_pkg.log_event('FORWARD_DENIED', 'MESSAGE', r.message_id, r.class_code);
      emh_util_pkg.raise_error(emh_util_pkg.c_err_policy_block,
        r.class_code || ' messages cannot be forwarded.');
    END IF;

    v_quote := '<p></p><hr><p><b>Forwarded message ' || r.ref_no || '</b></p>' || r.body_html;
    INSERT INTO emh_messages (thread_id, parent_message_id, subject, body_html, body_text, sender_emp_id,
                              status, priority, class_code, category_code, project_id, operation_id)
    VALUES (r.thread_id, r.message_id,
            CASE WHEN UPPER(r.subject) LIKE 'FW:%' THEN r.subject ELSE SUBSTR('FW: ' || r.subject, 1, 400) END,
            v_quote, emh_util_pkg.html_to_text(v_quote), emh_util_pkg.current_emp_id, 'DRAFT',
            r.priority, r.class_code, r.category_code, r.project_id, r.operation_id)
    RETURNING message_id INTO v_id;

    INSERT INTO emh_attachments (message_id, file_name, mime_type, file_size, sha256_hash, file_content, attachment_role)
    SELECT v_id, file_name, mime_type, file_size, sha256_hash, file_content, attachment_role
      FROM emh_attachments
     WHERE message_id = r.message_id;

    emh_util_pkg.log_event('MAIL_FORWARD_DRAFT', 'MESSAGE', r.message_id, 'new draft ' || v_id);
    RETURN v_id;
  END forward;

  -------------------------------------------------------- recipient actions --
  PROCEDURE mark_read (p_message_id IN emh_messages.message_id%TYPE) IS
    v_rid   NUMBER;
    v_class emh_messages.class_code%TYPE;
  BEGIN
    BEGIN
      v_rid := own_recipient_id(p_message_id);
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = emh_util_pkg.c_err_not_allowed THEN
          RETURN;   -- sender/auditor viewing: no read receipt to record
        END IF;
        RAISE;
    END;
    UPDATE emh_message_recipients
       SET read_on = SYSDATE
     WHERE recipient_id = v_rid
       AND read_on IS NULL;
    IF SQL%ROWCOUNT = 1 THEN
      SELECT class_code INTO v_class FROM emh_messages WHERE message_id = p_message_id;
      IF v_class IN ('CONFIDENTIAL', 'RESTRICTED') THEN
        emh_util_pkg.log_event('MAIL_READ', 'MESSAGE', p_message_id, 'Read receipt (' || v_class || ')');
      END IF;
    END IF;
  END mark_read;

  PROCEDURE mark_unread (p_message_id IN emh_messages.message_id%TYPE) IS
    v_rid NUMBER := own_recipient_id(p_message_id);
  BEGIN
    UPDATE emh_message_recipients SET read_on = NULL WHERE recipient_id = v_rid;
  END mark_unread;

  PROCEDURE toggle_flag (p_message_id IN emh_messages.message_id%TYPE) IS
    v_rid NUMBER := own_recipient_id(p_message_id);
  BEGIN
    UPDATE emh_message_recipients
       SET flagged = CASE flagged WHEN 'Y' THEN 'N' ELSE 'Y' END
     WHERE recipient_id = v_rid;
  END toggle_flag;

  PROCEDURE acknowledge (p_message_id IN emh_messages.message_id%TYPE) IS
    v_rid NUMBER := own_recipient_id(p_message_id);
  BEGIN
    UPDATE emh_message_recipients
       SET response_status = 'ACKNOWLEDGED',
           read_on         = NVL(read_on, SYSDATE)
     WHERE recipient_id    = v_rid
       AND response_status IN ('PENDING', 'OVERDUE');
    IF SQL%ROWCOUNT = 0 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state, 'This message does not await your acknowledgement.');
    END IF;
    emh_util_pkg.log_event('MAIL_ACKNOWLEDGED', 'MESSAGE', p_message_id);
  END acknowledge;

  PROCEDURE move_to_folder (p_message_id IN emh_messages.message_id%TYPE, p_folder IN VARCHAR2) IS
    r     emh_messages%ROWTYPE := get_message(p_message_id);
    v_rid NUMBER;
  BEGIN
    IF p_folder NOT IN ('INBOX', 'ARCHIVE', 'TRASH') THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Unknown folder ' || p_folder || '.');
    END IF;
    IF r.sender_emp_id = emh_util_pkg.current_emp_id AND r.status <> 'DRAFT' THEN
      UPDATE emh_messages
         SET sender_folder = CASE p_folder WHEN 'INBOX' THEN 'SENT' ELSE p_folder END
       WHERE message_id = r.message_id;
    ELSE
      v_rid := own_recipient_id(p_message_id);
      UPDATE emh_message_recipients SET folder = p_folder WHERE recipient_id = v_rid;
    END IF;
  END move_to_folder;

  PROCEDURE recall (p_message_id IN emh_messages.message_id%TYPE) IS
    r       emh_messages%ROWTYPE;
    v_read  NUMBER;
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id FOR UPDATE;
    IF r.sender_emp_id <> emh_util_pkg.current_emp_id THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only the sender can recall a message.');
    END IF;
    IF r.status <> 'SENT' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state, 'Only sent messages can be recalled.');
    END IF;
    SELECT COUNT(*) INTO v_read FROM emh_message_recipients WHERE message_id = r.message_id AND read_on IS NOT NULL;
    IF v_read > 0 THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state,
        'Recall is not possible: ' || v_read || ' recipient(s) already opened the message.');
    END IF;

    UPDATE emh_messages SET status = 'RECALLED', recalled_on = SYSDATE WHERE message_id = r.message_id;
    UPDATE emh_message_recipients SET response_status = 'NA' WHERE message_id = r.message_id;
    FOR rc IN (SELECT emp_id FROM emh_message_recipients WHERE message_id = r.message_id) LOOP
      emh_notify_pkg.notify(rc.emp_id, 'RECALL', 'Message ' || r.ref_no || ' was recalled by the sender.');
    END LOOP;
    emh_util_pkg.log_event('MAIL_RECALLED', 'MESSAGE', r.message_id, r.ref_no);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Message ' || p_message_id || ' does not exist.');
  END recall;

  PROCEDURE delete_draft (p_message_id IN emh_messages.message_id%TYPE) IS
    r emh_messages%ROWTYPE := lock_own_draft(p_message_id);
  BEGIN
    DELETE FROM emh_messages WHERE message_id = r.message_id;   -- cascades recipients/attachments
  END delete_draft;

  PROCEDURE link_context (
    p_message_id   IN emh_messages.message_id%TYPE,
    p_project_id   IN emh_messages.project_id%TYPE,
    p_operation_id IN emh_messages.operation_id%TYPE
  ) IS
    r emh_messages%ROWTYPE := get_message(p_message_id);
  BEGIN
    IF NOT (   r.sender_emp_id = emh_util_pkg.current_emp_id
            OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y'
            OR (p_project_id IS NOT NULL AND emh_security_pkg.can_manage_project(p_project_id) = 'Y')) THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You are not allowed to re-link this message.');
    END IF;
    validate_context(p_project_id, p_operation_id);

    UPDATE emh_messages
       SET project_id   = p_project_id,
           operation_id = p_operation_id
     WHERE thread_id = r.thread_id;
    emh_util_pkg.log_event('MAIL_LINKED', 'MESSAGE', r.message_id,
      'thread ' || r.thread_id || ' -> project ' || NVL(TO_CHAR(p_project_id), '-')
      || ', operation ' || NVL(TO_CHAR(p_operation_id), '-'));
  END link_context;

END emh_mail_pkg;
/
