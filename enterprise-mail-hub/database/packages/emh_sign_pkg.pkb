CREATE OR REPLACE PACKAGE BODY emh_sign_pkg AS

  c_hash_sh256 CONSTANT PLS_INTEGER := DBMS_CRYPTO.hash_sh256;

  FUNCTION sha256 (p_blob IN BLOB) RETURN VARCHAR2 IS
  BEGIN
    IF p_blob IS NULL OR DBMS_LOB.getlength(p_blob) = 0 THEN RETURN NULL; END IF;
    RETURN LOWER(RAWTOHEX(DBMS_CRYPTO.hash(p_blob, c_hash_sh256)));
  END sha256;

  FUNCTION sha256 (p_clob IN CLOB) RETURN VARCHAR2 IS
  BEGIN
    IF p_clob IS NULL OR DBMS_LOB.getlength(p_clob) = 0 THEN RETURN NULL; END IF;
    RETURN LOWER(RAWTOHEX(DBMS_CRYPTO.hash(p_clob, c_hash_sh256)));
  END sha256;

  FUNCTION iso (p_date IN DATE) RETURN VARCHAR2 IS
  BEGIN
    RETURN TO_CHAR(p_date, 'YYYY-MM-DD"T"HH24:MI:SS');
  END iso;

  --------------------------------------------------------------- manifest --
  FUNCTION manifest (p_message_id IN emh_messages.message_id%TYPE) RETURN CLOB IS
    r      emh_messages%ROWTYPE;
    o      JSON_OBJECT_T := JSON_OBJECT_T();
    a      JSON_ARRAY_T  := JSON_ARRAY_T();
    e      JSON_OBJECT_T;
    v_txt  VARCHAR2(400);
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id;
    o.put('manifest_version', 1);
    o.put('message_id', r.message_id);
    o.put('ref_no', r.ref_no);
    o.put('subject', r.subject);
    o.put('text_sha256', sha256(r.body_html));
    SELECT username INTO v_txt FROM emh_employees WHERE emp_id = r.sender_emp_id;
    o.put('sender', v_txt);
    IF r.on_behalf_emp_id IS NOT NULL THEN
      SELECT username INTO v_txt FROM emh_employees WHERE emp_id = r.on_behalf_emp_id;
      o.put('on_behalf_of', v_txt);
    END IF;
    o.put('classification', r.class_code);
    o.put('category', r.category_code);
    o.put('priority', r.priority);
    IF r.project_id IS NOT NULL THEN
      SELECT project_code INTO v_txt FROM emh_projects WHERE project_id = r.project_id;
      o.put('project', v_txt);
    END IF;
    IF r.operation_id IS NOT NULL THEN
      SELECT operation_code INTO v_txt FROM emh_operations WHERE operation_id = r.operation_id;
      o.put('operation', v_txt);
    END IF;
    o.put('response_required', r.response_required);
    o.put('sent_on', iso(r.sent_on));

    FOR x IN (SELECT e.username, mr.recipient_type
                FROM emh_message_recipients mr JOIN emh_employees e ON e.emp_id = mr.emp_id
               WHERE mr.message_id = r.message_id
               ORDER BY DECODE(mr.recipient_type, 'TO', 1, 'CC', 2, 3), e.username) LOOP
      e := JSON_OBJECT_T();
      e.put('user', x.username);
      e.put('type', x.recipient_type);
      a.append(e);
    END LOOP;
    o.put('recipients', a);

    a := JSON_ARRAY_T();
    FOR x IN (SELECT attachment_id, attachment_role, file_name, mime_type, file_size, file_content
                FROM emh_attachments WHERE message_id = r.message_id
               ORDER BY DECODE(attachment_role, 'MAIN', 1, 2), file_name, attachment_id) LOOP
      e := JSON_OBJECT_T();
      e.put('attachment_id', x.attachment_id);
      e.put('role', x.attachment_role);
      e.put('file_name', x.file_name);
      e.put('mime_type', x.mime_type);
      e.put('size', x.file_size);
      e.put('sha256', sha256(x.file_content));   -- from the stored bytes, not from SHA256_HASH
      a.append(e);
    END LOOP;
    o.put('attachments', a);
    RETURN o.to_clob;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Message not found.');
  END manifest;

  ---------------------------------------------------------------- keys -----
  FUNCTION active_key (p_key_id OUT emh_sign_keys.key_id%TYPE) RETURN RAW IS
    v_key emh_sign_keys.key_value%TYPE;
  BEGIN
    SELECT key_id, key_value INTO p_key_id, v_key
      FROM emh_sign_keys WHERE status = 'ACTIVE'
     ORDER BY created_on DESC FETCH FIRST 1 ROW ONLY;
    RETURN v_key;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN                       -- first signature: create the key
      v_key := DBMS_CRYPTO.randombytes(32);
      INSERT INTO emh_sign_keys (key_value) VALUES (v_key) RETURNING key_id INTO p_key_id;
      emh_util_pkg.log_event('SIGN_KEY_CREATED', 'SIGN_KEY', p_key_id);
      RETURN v_key;
  END active_key;

  PROCEDURE rotate_key IS
    v_id NUMBER;
    v_k  RAW(64);
  BEGIN
    IF emh_util_pkg.has_role('ADMIN') = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only an administrator can rotate the signing key.');
    END IF;
    UPDATE emh_sign_keys SET status = 'RETIRED', retired_on = SYSDATE WHERE status = 'ACTIVE';
    v_k := active_key(v_id);
  END rotate_key;

  -- What the seal covers: the manifest hash plus who signed, why, when and how.
  FUNCTION payload (s IN emh_signatures%ROWTYPE) RETURN RAW IS
    v_user emh_employees.username%TYPE;
  BEGIN
    SELECT username INTO v_user FROM emh_employees WHERE emp_id = s.signer_emp_id;
    RETURN UTL_I18N.string_to_raw(s.manifest_sha256 || '|' || s.message_id || '|' || v_user || '|' ||
                                  s.sign_reason || '|' || iso(s.signed_on) || '|' || s.sig_type || '|' || s.key_id,
                                  'AL32UTF8');
  END payload;

  ---------------------------------------------------------------- signing --
  FUNCTION do_sign (
    p_message_id IN emh_messages.message_id%TYPE,
    p_signer     IN emh_employees.emp_id%TYPE,
    p_reason     IN emh_signatures.sign_reason%TYPE,
    p_signed_on  IN DATE DEFAULT NULL           -- NULL = now
  ) RETURN emh_signatures.signature_id%TYPE IS
    s     emh_signatures%ROWTYPE;
    v_key RAW(64);
  BEGIN
    s.message_id      := p_message_id;
    s.signer_emp_id   := p_signer;
    s.sign_reason     := p_reason;
    s.sig_type        := 'SEAL';
    s.manifest        := manifest(p_message_id);
    s.manifest_sha256 := sha256(s.manifest);
    s.signed_on       := NVL(p_signed_on, SYSDATE);
    v_key             := active_key(s.key_id);
    s.signature_value := LOWER(RAWTOHEX(DBMS_CRYPTO.mac(payload(s), DBMS_CRYPTO.hmac_sh256, v_key)));
    INSERT INTO emh_signatures (message_id, signer_emp_id, sign_reason, sig_type, manifest, manifest_sha256,
                                signature_value, key_id, signed_on)
    VALUES (s.message_id, s.signer_emp_id, s.sign_reason, s.sig_type, s.manifest, s.manifest_sha256,
            s.signature_value, s.key_id, s.signed_on)
    RETURNING signature_id INTO s.signature_id;
    emh_util_pkg.log_event('SIGNATURE_ADDED', 'MESSAGE', p_message_id, p_reason || ' ' || s.manifest_sha256);
    RETURN s.signature_id;
  EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'You have already signed this message.');
  END do_sign;

  -- The part p_emp_id has in a message, as a signing reason (NULL = none).
  FUNCTION reason_for (r IN emh_messages%ROWTYPE, v_me IN NUMBER) RETURN VARCHAR2 IS
    v_n    PLS_INTEGER;
    v_why  emh_signatures.sign_reason%TYPE;
  BEGIN
    IF v_me IN (r.sender_emp_id, NVL(r.on_behalf_emp_id, -1)) THEN
      v_why := 'AUTHOR';
    ELSE
      SELECT COUNT(*) INTO v_n FROM emh_approvals
       WHERE message_id = r.message_id AND decision = 'APPROVED' AND v_me IN (approver_emp_id, NVL(acting_emp_id, -1));
      IF v_n > 0 THEN
        v_why := 'APPROVAL';
      ELSE
        SELECT COUNT(*) INTO v_n FROM emh_message_recipients
         WHERE message_id = r.message_id AND emp_id = v_me AND delivered_on IS NOT NULL;
        IF v_n > 0 THEN v_why := 'RECEIPT'; END IF;
      END IF;
    END IF;
    RETURN v_why;
  END reason_for;

  FUNCTION can_sign (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2 IS
    r      emh_messages%ROWTYPE;
    v_me   emh_employees.emp_id%TYPE := emh_util_pkg.current_emp_id;
    v_why  emh_signatures.sign_reason%TYPE;
    v_n    PLS_INTEGER;
  BEGIN
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id;
    IF r.status <> 'SENT' THEN RETURN 'N'; END IF;
    v_why := reason_for(r, v_me);
    IF v_why IS NULL THEN RETURN 'N'; END IF;
    SELECT COUNT(*) INTO v_n FROM emh_signatures
     WHERE message_id = r.message_id AND signer_emp_id = v_me AND sign_reason = v_why;
    RETURN CASE WHEN v_n = 0 THEN 'Y' ELSE 'N' END;
  EXCEPTION WHEN NO_DATA_FOUND THEN RETURN 'N';
  END can_sign;

  FUNCTION sign (p_message_id IN emh_messages.message_id%TYPE) RETURN emh_signatures.signature_id%TYPE IS
    r      emh_messages%ROWTYPE;
    v_me   emh_employees.emp_id%TYPE := emh_util_pkg.current_emp_id;
    v_why  emh_signatures.sign_reason%TYPE;
  BEGIN
    BEGIN
      SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id;
    EXCEPTION WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Message not found.');
    END;
    IF r.status <> 'SENT' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_invalid_state, 'Only a sent message can be signed.');
    END IF;
    v_why := reason_for(r, v_me);
    IF v_why IS NULL THEN
      emh_util_pkg.log_event('ACCESS_DENIED', 'MESSAGE', r.message_id, 'sign');
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only the sender, an approver or a recipient can sign this message.');
    END IF;
    RETURN do_sign(r.message_id, v_me, v_why);
  END sign;

  PROCEDURE seal_on_release (p_message_id IN emh_messages.message_id%TYPE) IS
    v_flag   emh_messages.sign_on_send%TYPE;
    v_sender emh_messages.sender_emp_id%TYPE;
    v_sent   emh_messages.sent_on%TYPE;
    v_n      PLS_INTEGER;
    v_id     NUMBER;
  BEGIN
    SELECT sign_on_send, sender_emp_id, sent_on INTO v_flag, v_sender, v_sent FROM emh_messages WHERE message_id = p_message_id;
    IF v_flag = 'Y' THEN
      SELECT COUNT(*) INTO v_n FROM emh_signatures
       WHERE message_id = p_message_id AND signer_emp_id = v_sender AND sign_reason = 'AUTHOR';
      -- the seal is part of sending: it carries the message's sent date, not the time the code ran
      IF v_n = 0 THEN v_id := do_sign(p_message_id, v_sender, 'AUTHOR', v_sent); END IF;
    END IF;
  END seal_on_release;

  -------------------------------------------------------------- verifying --
  -- Says in words what differs between the signed manifest and the message now.
  FUNCTION what_changed (p_signed IN CLOB, p_now IN CLOB) RETURN VARCHAR2 IS
    a      JSON_OBJECT_T := JSON_OBJECT_T.parse(p_signed);
    b      JSON_OBJECT_T := JSON_OBJECT_T.parse(p_now);
    fa     JSON_ARRAY_T  := a.get_array('attachments');
    fb     JSON_ARRAY_T  := b.get_array('attachments');
    v_out  VARCHAR2(4000);
    v_hit  BOOLEAN;
    PROCEDURE add (p IN VARCHAR2) IS
    BEGIN
      v_out := SUBSTR(v_out || CASE WHEN v_out IS NOT NULL THEN '; ' END || p, 1, 4000);
    END;
    FUNCTION f (arr JSON_ARRAY_T, i PLS_INTEGER, k VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
      RETURN TREAT(arr.get(i) AS JSON_OBJECT_T).get_string(k);
    END;
  BEGIN
    IF NVL(a.get_string('text_sha256'), '-') <> NVL(b.get_string('text_sha256'), '-') THEN add('message text changed'); END IF;
    IF NVL(a.get_string('subject'), '-') <> NVL(b.get_string('subject'), '-') THEN add('subject changed'); END IF;
    FOR i IN 0 .. fa.get_size - 1 LOOP
      v_hit := FALSE;
      FOR j IN 0 .. fb.get_size - 1 LOOP
        IF f(fa, i, 'attachment_id') = f(fb, j, 'attachment_id') THEN
          v_hit := TRUE;
          IF f(fa, i, 'sha256') <> f(fb, j, 'sha256') THEN add('file changed: ' || f(fa, i, 'file_name')); END IF;
          IF f(fa, i, 'role') <> f(fb, j, 'role') THEN add('role changed: ' || f(fa, i, 'file_name')); END IF;
          IF f(fa, i, 'file_name') <> f(fb, j, 'file_name') THEN add('file renamed: ' || f(fa, i, 'file_name')); END IF;
        END IF;
      END LOOP;
      IF NOT v_hit THEN add('file removed: ' || f(fa, i, 'file_name')); END IF;
    END LOOP;
    FOR j IN 0 .. fb.get_size - 1 LOOP
      v_hit := FALSE;
      FOR i IN 0 .. fa.get_size - 1 LOOP
        IF f(fa, i, 'attachment_id') = f(fb, j, 'attachment_id') THEN v_hit := TRUE; END IF;
      END LOOP;
      IF NOT v_hit THEN add('file added: ' || f(fb, j, 'file_name')); END IF;
    END LOOP;
    RETURN NVL(v_out, 'metadata changed (recipients, classification, category, project or dates)');
  END what_changed;

  FUNCTION verify (
    p_signature_id IN  emh_signatures.signature_id%TYPE,
    p_detail       OUT VARCHAR2
  ) RETURN VARCHAR2 IS
    s     emh_signatures%ROWTYPE;
    v_key emh_sign_keys.key_value%TYPE;
    v_now CLOB;
  BEGIN
    SELECT * INTO s FROM emh_signatures WHERE signature_id = p_signature_id;
    IF s.sig_type = 'PKI' THEN
      p_detail := 'Personal certificate signature: verify it with the company certificate service.';
      RETURN c_unverified;
    END IF;
    SELECT key_value INTO v_key FROM emh_sign_keys WHERE key_id = s.key_id;
    IF sha256(s.manifest) <> s.manifest_sha256
       OR LOWER(RAWTOHEX(DBMS_CRYPTO.mac(payload(s), DBMS_CRYPTO.hmac_sh256, v_key))) <> s.signature_value THEN
      p_detail := 'The signature record does not match its seal.';
      RETURN c_tampered;
    END IF;
    v_now := manifest(s.message_id);
    IF sha256(v_now) = s.manifest_sha256 THEN
      p_detail := NULL;
      RETURN c_valid;
    END IF;
    p_detail := what_changed(s.manifest, v_now);
    RETURN c_changed;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Signature not found.');
  END verify;

  FUNCTION verify_status (p_signature_id IN emh_signatures.signature_id%TYPE) RETURN VARCHAR2 IS
    v_detail VARCHAR2(4000);
  BEGIN
    RETURN verify(p_signature_id, v_detail);
  END verify_status;

  FUNCTION verify_detail (p_signature_id IN emh_signatures.signature_id%TYPE) RETURN VARCHAR2 IS
    v_detail VARCHAR2(4000);
    v_status VARCHAR2(10);
  BEGIN
    v_status := verify(p_signature_id, v_detail);
    RETURN v_detail;
  END verify_detail;

  FUNCTION verify_message (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2 IS
    v_result VARCHAR2(10) := 'NONE';
    v_status VARCHAR2(10);
    v_detail VARCHAR2(4000);
  BEGIN
    IF emh_security_pkg.can_view_message(p_message_id) = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Access denied.');
    END IF;
    FOR s IN (SELECT signature_id FROM emh_signatures WHERE message_id = p_message_id ORDER BY signed_on) LOOP
      v_status := verify(s.signature_id, v_detail);
      IF v_status = c_valid THEN
        emh_util_pkg.log_event('SIGNATURE_VERIFIED', 'SIGNATURE', s.signature_id);
        IF v_result = 'NONE' THEN v_result := c_valid; END IF;
      ELSE
        emh_util_pkg.log_event('SIGNATURE_BROKEN', 'SIGNATURE', s.signature_id, SUBSTR(v_status || ': ' || v_detail, 1, 4000));
        IF v_result IN ('NONE', c_valid) THEN v_result := v_status; END IF;
      END IF;
    END LOOP;
    RETURN v_result;
  END verify_message;

  FUNCTION attachment_status (p_attachment_id IN emh_attachments.attachment_id%TYPE) RETURN VARCHAR2 IS
    v_msg   emh_attachments.message_id%TYPE;
    v_blob  BLOB;
    v_now   VARCHAR2(64);
    v_seen  BOOLEAN := FALSE;
  BEGIN
    SELECT message_id, file_content INTO v_msg, v_blob FROM emh_attachments WHERE attachment_id = p_attachment_id;
    v_now := sha256(v_blob);
    FOR s IN (SELECT jt.sha FROM emh_signatures sg,
                     JSON_TABLE(sg.manifest, '$.attachments[*]'
                       COLUMNS (att_id NUMBER PATH '$.attachment_id', sha VARCHAR2(64) PATH '$.sha256')) jt
               WHERE sg.message_id = v_msg AND jt.att_id = p_attachment_id) LOOP
      IF s.sha = v_now THEN RETURN 'SIGNED'; END IF;
      v_seen := TRUE;
    END LOOP;
    RETURN CASE WHEN v_seen THEN 'CHANGED' ELSE 'NONE' END;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN RETURN 'NONE';
  END attachment_status;

END emh_sign_pkg;
/
