--------------------------------------------------------------------------------
-- EMH - automated database test suite (plain PL/SQL, no framework needed)
-- Pre-requisite: install.sql incl. demo seed data, in a DEV/TEST schema.
-- Run:  @tests/run_tests.sql     -> prints PASS/FAIL per case + summary.
-- Each case uses its own data (subject prefix "TC-") so it can be re-run.
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON SIZE UNLIMITED
SET DEFINE OFF
CREATE OR REPLACE FUNCTION emh_test_eid (p_user VARCHAR2) RETURN NUMBER IS v NUMBER;
BEGIN SELECT emp_id INTO v FROM emh_employees WHERE username = p_user; RETURN v; END;
/
DECLARE
  g_pass PLS_INTEGER := 0;
  g_fail PLS_INTEGER := 0;
  v_id   NUMBER;
  v_id2  NUMBER;
  v_res  VARCHAR2(100);
  v_n    NUMBER;
  v_s    VARCHAR2(4000);
  v_a1   NUMBER;
  v_a2   NUMBER;
  v_sig  NUMBER;
  v_n2   NUMBER;
  v_blob BLOB;
  FUNCTION pdf (p_text VARCHAR2) RETURN BLOB IS
  BEGIN RETURN TO_BLOB(UTL_RAW.cast_to_raw('%PDF-1.4 ' || p_text)); END;

  PROCEDURE ok (p_case VARCHAR2, p_cond BOOLEAN, p_info VARCHAR2 DEFAULT NULL) IS
  BEGIN
    IF p_cond THEN
      g_pass := g_pass + 1;
      DBMS_OUTPUT.put_line('PASS  ' || p_case);
    ELSE
      g_fail := g_fail + 1;
      DBMS_OUTPUT.put_line('FAIL  ' || p_case || CASE WHEN p_info IS NOT NULL THEN '  -> ' || p_info END);
    END IF;
  END;

  -- Asserts that the last call raised the expected ORA code
  PROCEDURE expect_error (p_case VARCHAR2, p_expected NUMBER, p_actual NUMBER, p_msg VARCHAR2) IS
  BEGIN
    ok(p_case, p_actual = p_expected, 'expected ' || p_expected || ' got ' || p_actual || ' ' || p_msg);
  END;

  PROCEDURE as_user (p_user VARCHAR2) IS BEGIN emh_util_pkg.set_acting_user(p_user); END;

  FUNCTION draft (p_from VARCHAR2, p_to VARCHAR2, p_subject VARCHAR2, p_body VARCHAR2 DEFAULT 'Test body',
                  p_class VARCHAR2 DEFAULT 'INTERNAL', p_resp VARCHAR2 DEFAULT 'N', p_cc VARCHAR2 DEFAULT NULL,
                  p_cat VARCHAR2 DEFAULT 'INFO') RETURN NUMBER IS
    v NUMBER;
  BEGIN
    as_user(p_from);
    v := emh_mail_pkg.create_draft('TC-' || p_subject, '<p>' || p_body || '</p>', 'NORMAL', p_class, p_cat,
                                   NULL, NULL, p_resp, NULL);
    emh_mail_pkg.set_recipients(v, p_to, p_cc);
    RETURN v;
  END;
BEGIN
  DBMS_OUTPUT.put_line('==== EMH database test suite ====');

  -- TC-DB-01 internal mail is delivered immediately with a reference number
  v_id  := draft('LINA.MANSOUR', emh_test_eid('MAYA.SAID'), 'internal send');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT ref_no INTO v_s FROM emh_messages WHERE message_id = v_id;
  SELECT COUNT(*) INTO v_n FROM v_emh_mailbox WHERE message_id = v_id AND owner_emp_id = emh_test_eid('MAYA.SAID');
  ok('TC-DB-01 internal mail delivered + ref no', v_res = 'SENT' AND REGEXP_LIKE(v_s, '^EMH-[0-9]{4}-[0-9]{6}$') AND v_n = 1, v_res || ' ' || v_s);

  -- TC-DB-02 recipient is notified
  SELECT COUNT(*) INTO v_n FROM emh_notifications WHERE emp_id = emh_test_eid('MAYA.SAID') AND link_id = v_id AND notif_type = 'NEW_MAIL';
  ok('TC-DB-02 new-mail notification created', v_n = 1);

  -- TC-DB-03 cannot send without recipients
  BEGIN
    v_id := draft('LINA.MANSOUR', NULL, 'no recipients');
    v_res := emh_mail_pkg.send_message(v_id);
    ok('TC-DB-03 send without recipients rejected', FALSE, 'no error raised');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-03 send without recipients rejected', -20913, SQLCODE, SQLERRM);
  END;

  -- TC-DB-04 CONFIDENTIAL mail waits for approval and is invisible to recipients
  v_id  := draft('MAYA.SAID', emh_test_eid('KARIM.ADEL'), 'confidential', 'Board pack', 'CONFIDENTIAL');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT COUNT(*) INTO v_n FROM v_emh_mailbox WHERE message_id = v_id;
  ok('TC-DB-04 confidential -> pending approval, not delivered', v_res = 'PENDING_APPROVAL' AND v_n = 0, v_res);

  -- TC-DB-05 approver is the sender's line manager
  SELECT COUNT(*) INTO v_n FROM emh_approvals WHERE message_id = v_id AND approver_emp_id = emh_test_eid('YOUSSEF.NABIL') AND decision = 'PENDING';
  ok('TC-DB-05 approval routed to line manager', v_n = 1);

  -- TC-DB-06 sender cannot approve own message (segregation of duties)
  SELECT approval_id INTO v_id2 FROM emh_approvals WHERE message_id = v_id AND decision = 'PENDING';
  BEGIN
    as_user('MAYA.SAID');
    emh_gov_pkg.approve(v_id2);
    ok('TC-DB-06 self approval blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-06 self approval blocked', -20911, SQLCODE, SQLERRM);
  END;

  -- TC-DB-07 unrelated user cannot approve
  BEGIN
    as_user('LAYLA.KAMAL');
    emh_gov_pkg.approve(v_id2);
    ok('TC-DB-07 non-approver blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-07 non-approver blocked', -20911, SQLCODE, SQLERRM);
  END;

  -- TC-DB-08 approval releases the mail
  as_user('YOUSSEF.NABIL');
  emh_gov_pkg.approve(v_id2, 'OK to share');
  SELECT status INTO v_s FROM emh_messages WHERE message_id = v_id;
  SELECT COUNT(*) INTO v_n FROM v_emh_mailbox WHERE message_id = v_id AND owner_emp_id = emh_test_eid('KARIM.ADEL');
  ok('TC-DB-08 approved mail delivered', v_s = 'SENT' AND v_n = 1, v_s);

  -- TC-DB-09 reject needs a comment; rejected mail returns to sender as editable
  v_id  := draft('MAYA.SAID', emh_test_eid('KARIM.ADEL'), 'confidential 2', 'Second pack', 'CONFIDENTIAL');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT approval_id INTO v_id2 FROM emh_approvals WHERE message_id = v_id AND decision = 'PENDING';
  as_user('YOUSSEF.NABIL');
  BEGIN
    emh_gov_pkg.reject(v_id2, NULL);
    ok('TC-DB-09a reject without comment blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-09a reject without comment blocked', -20913, SQLCODE, SQLERRM);
  END;
  emh_gov_pkg.reject(v_id2, 'Remove appendix B');
  as_user('MAYA.SAID');
  emh_mail_pkg.update_draft(v_id, 'TC-confidential 2 v2', '<p>Fixed</p>', 'NORMAL', 'CONFIDENTIAL', 'INFO', NULL, NULL, 'N', NULL);
  SELECT status INTO v_s FROM emh_messages WHERE message_id = v_id;
  ok('TC-DB-09b rejected mail editable again (DRAFT)', v_s = 'DRAFT', v_s);

  -- TC-DB-10 DLP: clear-text password is blocked and the secret is masked
  v_id  := draft('MAYA.SAID', emh_test_eid('YOUSSEF.NABIL'), 'creds', 'login with password: S3cretValue!');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT MAX(matched_text) INTO v_s FROM emh_policy_violations WHERE message_id = v_id;
  ok('TC-DB-10 DLP password blocked + masked', v_res = 'BLOCKED' AND INSTR(v_s, 'S3cret') = 0, v_res || ' ' || v_s);

  -- TC-DB-11 DLP: payment card number blocked
  v_id  := draft('NOUR.HAMDI', emh_test_eid('TAREK.ZAKI'), 'card', 'Card 4111 1111 1111 1111 exp 12/29');
  v_res := emh_mail_pkg.send_message(v_id);
  ok('TC-DB-11 DLP card number blocked', v_res = 'BLOCKED', v_res);

  -- TC-DB-12 DLP: IBAN requires approval (and is not mistaken for a card number)
  v_id  := draft('NOUR.HAMDI', emh_test_eid('TAREK.ZAKI'), 'iban', 'Pay to AE070331234567890123456 please');
  v_res := emh_mail_pkg.send_message(v_id);
  ok('TC-DB-12 DLP IBAN -> approval', v_res = 'PENDING_APPROVAL', v_res);

  -- TC-DB-13 DLP preview for compose page
  v_s := emh_gov_pkg.preview_dlp('hello', '<p>the tender value is 2M</p>');
  ok('TC-DB-13 DLP preview warns', v_s LIKE 'Policy check:%Tender%', v_s);

  -- TC-DB-14 reply closes the recipient's pending response
  v_id  := draft('NOUR.HAMDI', emh_test_eid('TAREK.ZAKI'), 'need answer', 'Please confirm', 'INTERNAL', 'Y', NULL, 'REQUEST');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT response_status INTO v_s FROM emh_message_recipients WHERE message_id = v_id;
  as_user('TAREK.ZAKI');
  v_id2 := emh_mail_pkg.reply(v_id);
  v_res := emh_mail_pkg.send_message(v_id2);
  SELECT response_status INTO v_res FROM emh_message_recipients WHERE message_id = v_id;
  ok('TC-DB-14 reply -> RESPONDED', v_s = 'PENDING' AND v_res = 'RESPONDED', v_s || '->' || v_res);

  -- TC-DB-15 reply is in the same thread
  SELECT COUNT(*) INTO v_n FROM emh_messages a, emh_messages b
   WHERE a.message_id = v_id AND b.message_id = v_id2 AND a.thread_id = b.thread_id AND b.parent_message_id = a.message_id;
  ok('TC-DB-15 reply threaded', v_n = 1);

  -- TC-DB-16 recall impossible once read
  as_user('TAREK.ZAKI');
  emh_mail_pkg.mark_read(v_id);
  BEGIN
    as_user('NOUR.HAMDI');
    emh_mail_pkg.recall(v_id);
    ok('TC-DB-16 recall after read blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-16 recall after read blocked', -20912, SQLCODE, SQLERRM);
  END;

  -- TC-DB-17 recall before read works and removes it from the inbox
  v_id  := draft('NOUR.HAMDI', emh_test_eid('TAREK.ZAKI'), 'oops', 'wrong file');
  v_res := emh_mail_pkg.send_message(v_id);
  emh_mail_pkg.recall(v_id);
  SELECT COUNT(*) INTO v_n FROM v_emh_mailbox WHERE message_id = v_id;
  ok('TC-DB-17 recall before read', v_n = 0);

  -- TC-DB-18 RESTRICTED mail cannot be forwarded
  as_user('RAMI.AZIZ');
  SELECT MIN(message_id) INTO v_id FROM emh_messages WHERE class_code = 'RESTRICTED';
  -- approve the seeded restricted mail first if still pending
  FOR a IN (SELECT approval_id FROM emh_approvals WHERE message_id = v_id AND decision = 'PENDING') LOOP
    emh_gov_pkg.approve(a.approval_id, 'Released to legal');
  END LOOP;
  BEGIN
    as_user('AMIR.SALEH');
    v_id2 := emh_mail_pkg.forward(v_id);
    ok('TC-DB-18 restricted forward blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-18 restricted forward blocked', -20914, SQLCODE, SQLERRM);
  END;

  -- TC-DB-19 access control: outsider cannot view, auditor can
  ok('TC-DB-19 outsider cannot view restricted mail', emh_security_pkg.can_view_message(v_id, emh_test_eid('HALA.RAMZY')) = 'N');
  ok('TC-DB-20 auditor can view any mail',          emh_security_pkg.can_view_message(v_id, emh_test_eid('DINA.FOUAD')) = 'Y');

  -- TC-DB-21 legal hold prevents physical deletion
  BEGIN
    DELETE FROM emh_messages WHERE message_id = v_id;
    ok('TC-DB-21 legal hold blocks delete', FALSE, 'deleted!');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-21 legal hold blocks delete', -20901, SQLCODE, SQLERRM);
  END;

  -- TC-DB-22 audit log is append-only
  BEGIN
    UPDATE emh_audit_log SET details = 'tampered' WHERE ROWNUM = 1;
    ok('TC-DB-22 audit log append-only', FALSE, 'updated!');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-22 audit log append-only', -20900, SQLCODE, SQLERRM);
  END;

  -- TC-DB-23 task from mail inherits project; stranger cannot change it
  SELECT MIN(message_id) INTO v_id FROM emh_messages WHERE project_id IS NOT NULL AND status = 'SENT'
     AND sender_emp_id = emh_test_eid('LINA.MANSOUR');
  as_user('LINA.MANSOUR');
  v_id2 := emh_ops_pkg.create_task_from_message(v_id, emh_test_eid('MAYA.SAID'), 'TC-follow up', TRUNC(SYSDATE) + 3);
  SELECT COUNT(*) INTO v_n FROM emh_tasks t JOIN emh_messages m ON m.message_id = t.source_message_id
   WHERE t.task_id = v_id2 AND t.project_id = m.project_id;
  ok('TC-DB-23 task inherits project', v_n = 1);
  BEGIN
    as_user('HALA.RAMZY');
    emh_ops_pkg.set_task_status(v_id2, 'DONE');
    ok('TC-DB-24 stranger cannot update task', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-24 stranger cannot update task', -20911, SQLCODE, SQLERRM);
  END;
  as_user('MAYA.SAID');
  emh_ops_pkg.set_task_status(v_id2, 'DONE');
  SELECT CASE WHEN completed_on IS NOT NULL THEN 'Y' END INTO v_s FROM emh_tasks WHERE task_id = v_id2;
  ok('TC-DB-25 assignee completes task', v_s = 'Y');

  -- TC-DB-26 distribution list expansion; TO wins over CC for duplicates
  SELECT list_id INTO v_n FROM emh_distribution_lists WHERE list_name = 'ERP Steering Committee';
  as_user('LINA.MANSOUR');
  v_id := emh_mail_pkg.create_draft('TC-list', '<p>x</p>');
  emh_mail_pkg.set_recipients(v_id, NULL, emh_test_eid('KARIM.ADEL'), NULL, TO_CHAR(v_n));
  SELECT COUNT(*) INTO v_n FROM emh_message_recipients WHERE message_id = v_id;
  SELECT recipient_type INTO v_s FROM emh_message_recipients WHERE message_id = v_id AND emp_id = emh_test_eid('KARIM.ADEL');
  ok('TC-DB-26 list expanded (5) and TO beats CC', v_n = 5 AND v_s = 'TO', v_n || ' ' || v_s);
  emh_mail_pkg.delete_draft(v_id);

  -- TC-DB-27 attachment rules: bad extension rejected, PDF hashed
  as_user('LINA.MANSOUR');
  v_id := emh_mail_pkg.create_draft('TC-attach', '<p>x</p>');
  BEGIN
    v_id2 := emh_mail_pkg.add_attachment(v_id, 'virus.exe', 'application/octet-stream', UTL_RAW.cast_to_raw('MZ'));
    ok('TC-DB-27a .exe rejected', FALSE, 'accepted');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-27a .exe rejected', -20913, SQLCODE, SQLERRM);
  END;
  v_id2 := emh_mail_pkg.add_attachment(v_id, 'plan.pdf', 'application/pdf', UTL_RAW.cast_to_raw('%PDF-1.7 test'));
  SELECT LENGTH(sha256_hash) INTO v_n FROM emh_attachments WHERE attachment_id = v_id2;
  ok('TC-DB-27b pdf stored with SHA-256', v_n = 64);
  emh_mail_pkg.delete_draft(v_id);

  -- TC-DB-28 attachments not allowed on RESTRICTED
  v_id := emh_mail_pkg.create_draft('TC-restricted attach', '<p>x</p>', 'NORMAL', 'RESTRICTED');
  BEGIN
    v_id2 := emh_mail_pkg.add_attachment(v_id, 'a.pdf', 'application/pdf', UTL_RAW.cast_to_raw('%PDF'));
    ok('TC-DB-28 restricted attachment blocked', FALSE, 'accepted');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-28 restricted attachment blocked', -20914, SQLCODE, SQLERRM);
  END;
  emh_mail_pkg.delete_draft(v_id);

  -- TC-DB-29 delegation: out-of-office approver is replaced by his delegate
  v_n := emh_test_eid('OMAR.FAROUK');
  UPDATE emh_employees SET out_of_office = 'Y', ooo_until = SYSDATE + 2, delegate_emp_id = v_n
   WHERE username = 'YOUSSEF.NABIL';
  ok('TC-DB-29 delegate receives approval', emh_gov_pkg.resolve_approver(emh_test_eid('MAYA.SAID')) = emh_test_eid('OMAR.FAROUK'));
  UPDATE emh_employees SET out_of_office = 'N', ooo_until = NULL, delegate_emp_id = NULL WHERE username = 'YOUSSEF.NABIL';

  -- TC-DB-30 Lina's manager Omar delegates to Lina herself -> must NOT route to the sender
  UPDATE emh_employees SET out_of_office = 'Y', ooo_until = SYSDATE + 2 WHERE username = 'OMAR.FAROUK';
  ok('TC-DB-30 delegate never equals sender', emh_gov_pkg.resolve_approver(emh_test_eid('LINA.MANSOUR')) = emh_test_eid('OMAR.FAROUK'));
  UPDATE emh_employees SET out_of_office = 'N', ooo_until = NULL WHERE username = 'OMAR.FAROUK';

  -- TC-DB-31 broadcast threshold triggers approval
  UPDATE emh_settings SET setting_value = '3' WHERE setting_key = 'BROADCAST_THRESHOLD';
  v_id  := draft('LAYLA.KAMAL', emh_test_eid('AMIR.SALEH') || ':' || emh_test_eid('NOUR.HAMDI') || ':' || emh_test_eid('TAREK.ZAKI'), 'broadcast');
  v_res := emh_mail_pkg.send_message(v_id);
  UPDATE emh_settings SET setting_value = '25' WHERE setting_key = 'BROADCAST_THRESHOLD';
  ok('TC-DB-31 broadcast needs approval', v_res = 'PENDING_APPROVAL', v_res);

  -- TC-DB-32 SLA escalation marks overdue and notifies the manager
  v_id  := draft('NOUR.HAMDI', emh_test_eid('LAYLA.KAMAL'), 'sla', 'please answer', 'INTERNAL', 'Y', NULL, 'REQUEST');
  v_res := emh_mail_pkg.send_message(v_id);
  UPDATE emh_messages SET response_due_on = SYSDATE - 1/24 WHERE message_id = v_id;
  emh_gov_pkg.escalate_overdue;
  SELECT response_status INTO v_s FROM emh_message_recipients WHERE message_id = v_id;
  SELECT COUNT(*) INTO v_n FROM emh_notifications WHERE emp_id = emh_test_eid('AMIR.SALEH') AND notif_type = 'ESCALATION' AND link_id = v_id;
  ok('TC-DB-32 overdue + manager escalation', v_s = 'OVERDUE' AND v_n = 1, v_s || ' ' || v_n);

  -- TC-DB-33 reply to the wrong user's mail is refused
  BEGIN
    as_user('HALA.RAMZY');
    v_id2 := emh_mail_pkg.reply(v_id);
    ok('TC-DB-33 reply to foreign mail blocked', FALSE, 'no error');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-33 reply to foreign mail blocked', -20911, SQLCODE, SQLERRM);
  END;

  -- TC-DB-34 editing someone else's draft is refused
  as_user('LINA.MANSOUR');
  v_id := emh_mail_pkg.create_draft('TC-mine', '<p>x</p>');
  BEGIN
    as_user('MAYA.SAID');
    emh_mail_pkg.delete_draft(v_id);
    ok('TC-DB-34 foreign draft protected', FALSE, 'deleted');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-34 foreign draft protected', -20911, SQLCODE, SQLERRM);
  END;


  -- TC-DB-36 main document: a second MAIN demotes the first; set_main_attachment swaps them
  v_id := draft('LINA.MANSOUR', emh_test_eid('MAYA.SAID'), 'main doc');
  v_a1 := emh_mail_pkg.add_attachment(v_id, 'first.pdf', 'application/pdf', pdf('one'), 'MAIN');
  v_a2 := emh_mail_pkg.add_attachment(v_id, 'second.pdf', 'application/pdf', pdf('two'), 'MAIN');
  SELECT LISTAGG(attachment_role, ',') WITHIN GROUP (ORDER BY attachment_id) INTO v_s FROM emh_attachments WHERE message_id = v_id;
  ok('TC-DB-36a second MAIN demotes the first', v_s = 'ADDITIONAL,MAIN', v_s);
  emh_mail_pkg.set_main_attachment(v_a1);
  SELECT LISTAGG(attachment_role, ',') WITHIN GROUP (ORDER BY attachment_id) INTO v_s FROM emh_attachments WHERE message_id = v_id;
  ok('TC-DB-36b set_main_attachment swaps main', v_s = 'MAIN,ADDITIONAL', v_s);
  BEGIN
    v_a2 := emh_mail_pkg.add_attachment(v_id, 'x.pdf', 'application/pdf', pdf('x'), 'COVER');
    ok('TC-DB-36c unknown role rejected', FALSE, 'accepted');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-36c unknown role rejected', -20913, SQLCODE, SQLERRM);
  END;

  -- TC-DB-37 a DECISION needs a main document before it is sent
  v_id := draft('LINA.MANSOUR', emh_test_eid('MAYA.SAID'), 'decision', 'We decided', 'INTERNAL', 'N', NULL, 'DECISION');
  v_a1 := emh_mail_pkg.add_attachment(v_id, 'notes.csv', 'text/csv', TO_BLOB(UTL_RAW.cast_to_raw('a,b')));
  BEGIN
    v_res := emh_mail_pkg.send_message(v_id);
    ok('TC-DB-37a decision without main document blocked', FALSE, v_res);
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-37a decision without main document blocked', -20913, SQLCODE, SQLERRM);
  END;
  v_a2 := emh_mail_pkg.add_attachment(v_id, 'decision.pdf', 'application/pdf', pdf('decision'), 'MAIN');
  v_res := emh_mail_pkg.send_message(v_id);
  ok('TC-DB-37b decision with main document sent', v_res = 'SENT', v_res);

  -- TC-DB-38 forward keeps the main document and the additional files
  as_user('MAYA.SAID');
  v_id2 := emh_mail_pkg.forward(v_id);
  SELECT LISTAGG(file_name || ':' || attachment_role, ',') WITHIN GROUP (ORDER BY file_name) INTO v_s
    FROM emh_attachments WHERE message_id = v_id2;
  ok('TC-DB-38 forward keeps attachment roles', v_s = 'decision.pdf:MAIN,notes.csv:ADDITIONAL', v_s);

  -- TC-DB-39 sign on send: the sender's seal is made on release and verifies
  v_id := draft('LINA.MANSOUR', emh_test_eid('MAYA.SAID'), 'sealed', 'Signed content');
  v_a1 := emh_mail_pkg.add_attachment(v_id, 'contract.pdf', 'application/pdf', pdf('contract v1'), 'MAIN');
  emh_mail_pkg.set_sign_on_send(v_id, 'Y');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT MAX(signature_id), COUNT(*) INTO v_sig, v_n FROM emh_signatures
   WHERE message_id = v_id AND sign_reason = 'AUTHOR' AND signer_emp_id = emh_test_eid('LINA.MANSOUR');
  ok('TC-DB-39 seal on send, verifies VALID', v_n = 1 AND emh_sign_pkg.verify_status(v_sig) = 'VALID'
     AND emh_sign_pkg.attachment_status(v_a1) = 'SIGNED', v_n || ' ' || emh_sign_pkg.verify_status(v_sig));

  -- TC-DB-40 the manifest covers metadata, text and each file's SHA-256
  SELECT manifest INTO v_s FROM emh_signatures WHERE signature_id = v_sig;
  ok('TC-DB-40 manifest holds metadata and file hashes',
     JSON_VALUE(v_s, '$.ref_no') IS NOT NULL AND JSON_VALUE(v_s, '$.attachments[0].role') = 'MAIN'
     AND LENGTH(JSON_VALUE(v_s, '$.attachments[0].sha256')) = 64 AND LENGTH(JSON_VALUE(v_s, '$.text_sha256')) = 64, SUBSTR(v_s, 1, 200));

  -- TC-DB-40b a seal made on release carries the message's sent date (also for a back-dated message)
  DECLARE
    v_m NUMBER := draft('LINA.MANSOUR', emh_test_eid('MAYA.SAID'), 'sealed later', 'Back-dated');
  BEGIN
    emh_mail_pkg.set_sign_on_send(v_m, 'Y');
    v_res := emh_mail_pkg.send_message(v_m);
    UPDATE emh_messages SET sent_on = sent_on - 10 WHERE message_id = v_m;
    DELETE FROM emh_signatures WHERE message_id = v_m;
    emh_sign_pkg.seal_on_release(v_m);
    SELECT COUNT(*) INTO v_n FROM emh_signatures g JOIN emh_messages m ON m.message_id = g.message_id
     WHERE g.message_id = v_m AND g.signed_on = m.sent_on AND emh_sign_pkg.verify_status(g.signature_id) = 'VALID';
    ok('TC-DB-40b release seal dated with the sent date', v_n = 1, v_n);
  END;

  -- TC-DB-41 the recipient signs a receipt; signing twice is refused
  as_user('MAYA.SAID');
  v_id2 := emh_sign_pkg.sign(v_id);
  SELECT sign_reason INTO v_s FROM emh_signatures WHERE signature_id = v_id2;
  ok('TC-DB-41a recipient signs a RECEIPT', v_s = 'RECEIPT', v_s);
  BEGIN
    v_id2 := emh_sign_pkg.sign(v_id);
    ok('TC-DB-41b second signature refused', FALSE, 'signed twice');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-41b second signature refused', -20913, SQLCODE, SQLERRM);
  END;

  -- TC-DB-42 someone with no part in the message cannot sign it
  BEGIN
    as_user('HALA.RAMZY');
    v_id2 := emh_sign_pkg.sign(v_id);
    ok('TC-DB-42 outsider cannot sign', FALSE, 'signed');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-42 outsider cannot sign', -20911, SQLCODE, SQLERRM);
  END;

  -- TC-DB-43 a file changed after signing -> CHANGED, and the report names the file
  v_blob := pdf('contract v2');
  UPDATE emh_attachments SET file_content = v_blob WHERE attachment_id = v_a1;
  v_res := emh_sign_pkg.verify(v_sig, v_s);
  ok('TC-DB-43 changed file detected', v_res = 'CHANGED' AND INSTR(v_s, 'contract.pdf') > 0
     AND emh_sign_pkg.attachment_status(v_a1) = 'CHANGED', v_res || ' ' || v_s);
  as_user('LINA.MANSOUR');
  ok('TC-DB-43b verify_message reports the problem', emh_sign_pkg.verify_message(v_id) = 'CHANGED');

  -- TC-DB-44 signatures cannot be edited (trigger); a forged row fails verification
  BEGIN
    UPDATE emh_signatures SET signed_on = signed_on - 1 WHERE signature_id = v_sig;
    ok('TC-DB-44a signature row is read-only', FALSE, 'updated');
  EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-44a signature row is read-only', -20900, SQLCODE, SQLERRM);
  END;
  EXECUTE IMMEDIATE 'ALTER TRIGGER trg_emh_signatures_ro DISABLE';
  UPDATE emh_signatures SET signed_on = signed_on - 1 WHERE signature_id = v_sig;
  v_res := emh_sign_pkg.verify_status(v_sig);
  EXECUTE IMMEDIATE 'ALTER TRIGGER trg_emh_signatures_ro ENABLE';
  ok('TC-DB-44b forged signature row -> TAMPERED', v_res = 'TAMPERED', v_res);

  -- TC-DB-45 sign on send waits for approval, then seals as the sender
  v_id := draft('KARIM.ADEL', emh_test_eid('SARA.KHALIL'), 'sealed confidential', 'Board pack', 'CONFIDENTIAL');
  emh_mail_pkg.set_sign_on_send(v_id, 'Y');
  v_res := emh_mail_pkg.send_message(v_id);
  SELECT COUNT(*) INTO v_n FROM emh_signatures WHERE message_id = v_id;
  FOR a IN (SELECT ap.approval_id, e.username FROM emh_approvals ap JOIN emh_employees e ON e.emp_id = ap.approver_emp_id
             WHERE ap.message_id = v_id AND ap.decision = 'PENDING') LOOP
    as_user(a.username);
    emh_gov_pkg.approve(a.approval_id, 'ok');
  END LOOP;
  SELECT COUNT(*) INTO v_n2 FROM emh_signatures WHERE message_id = v_id AND sign_reason = 'AUTHOR' AND signer_emp_id = emh_test_eid('KARIM.ADEL');
  ok('TC-DB-45 seal waits for approval, then signs as sender', v_res = 'PENDING_APPROVAL' AND v_n = 0 AND v_n2 = 1, v_res || ' ' || v_n || '/' || v_n2);

  -- TC-DB-46 tasks without a message, in a project or an operation
  DECLARE
    v_t NUMBER;
    v_erp NUMBER;
    v_mig NUMBER;
    FUNCTION prj (p_code VARCHAR2) RETURN NUMBER IS v NUMBER;
    BEGIN SELECT project_id INTO v FROM emh_projects WHERE project_code = p_code; RETURN v; END;
    FUNCTION opr (p_code VARCHAR2) RETURN NUMBER IS v NUMBER;
    BEGIN SELECT operation_id INTO v FROM emh_operations WHERE operation_code = p_code; RETURN v; END;
  BEGIN
    v_erp := prj('ERP-26');
    v_mig := opr('OP-DATAMIG');
    -- a: the PM adds a task in the project for a member; no message behind it
    as_user('LINA.MANSOUR');
    v_t := emh_ops_pkg.create_task('TC-Prepare cut-over checklist', emh_test_eid('NOUR.HAMDI'), prj('ERP-26'),
                                   p_due_date => TRUNC(SYSDATE) + 7, p_priority => 'HIGH', p_description => 'Steps and owners');
    SELECT COUNT(*) INTO v_n FROM emh_tasks
     WHERE task_id = v_t AND source_message_id IS NULL AND project_id = v_erp AND operation_id IS NULL
       AND assigned_by_emp_id = emh_test_eid('LINA.MANSOUR') AND status = 'OPEN' AND priority = 'HIGH';
    SELECT COUNT(*) INTO v_n2 FROM emh_notifications WHERE emp_id = emh_test_eid('NOUR.HAMDI') AND notif_type = 'TASK_ASSIGNED' AND link_id = v_t;
    ok('TC-DB-46a project task without a message; assignee notified', v_n = 1 AND v_n2 = 1, v_n || '/' || v_n2);

    -- b: an operation inside a project puts the task in that project as well
    as_user('MAYA.SAID');
    v_t := emh_ops_pkg.create_task('TC-Reconcile migrated vendors', emh_test_eid('YOUSSEF.NABIL'), p_operation_id => opr('OP-DATAMIG'));
    SELECT COUNT(*) INTO v_n FROM emh_tasks WHERE task_id = v_t AND operation_id = v_mig AND project_id = v_erp;
    ok('TC-DB-46b operation task takes the operation''s project', v_n = 1, v_n);

    -- c: a stakeholder only follows the project and cannot add tasks to it
    as_user('HALA.RAMZY');
    BEGIN
      v_t := emh_ops_pkg.create_task('TC-not mine', emh_test_eid('NOUR.HAMDI'), prj('ERP-26'));
      ok('TC-DB-46c stakeholder cannot add a task', FALSE, 'created ' || v_t);
    EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-46c stakeholder cannot add a task', -20911, SQLCODE, SQLERRM);
    END;

    -- d: the assignee must work on it (an observer does not)
    as_user('LINA.MANSOUR');
    BEGIN
      v_t := emh_ops_pkg.create_task('TC-observer task', emh_test_eid('OMAR.FAROUK'), prj('ERP-26'));
      ok('TC-DB-46d assignee must work on the project', FALSE, 'created ' || v_t);
    EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-46d assignee must work on the project', -20913, SQLCODE, SQLERRM);
    END;

    -- e: a task needs a project or an operation
    BEGIN
      v_t := emh_ops_pkg.create_task('TC-floating task', emh_test_eid('NOUR.HAMDI'));
      ok('TC-DB-46e project or operation required', FALSE, 'created ' || v_t);
    EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-46e project or operation required', -20913, SQLCODE, SQLERRM);
    END;

    -- f: the operation must belong to the chosen project
    as_user('KARIM.ADEL');
    BEGIN
      v_t := emh_ops_pkg.create_task('TC-mismatch', emh_test_eid('KARIM.ADEL'), prj('ERP-26'), opr('OP-MCLOSE'));
      ok('TC-DB-46f operation outside the project refused', FALSE, 'created ' || v_t);
    EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-46f operation outside the project refused', -20913, SQLCODE, SQLERRM);
    END;

    -- g: a department colleague of the operation can add and take its tasks; a cancelled operation takes none
    as_user('LAYLA.KAMAL');
    v_t := emh_ops_pkg.create_task('TC-Inspect pump 3', emh_test_eid('AMIR.SALEH'), p_operation_id => opr('OP-PLANTMNT'));
    ok('TC-DB-46g department colleague adds an operation task', v_t IS NOT NULL, v_t);
    UPDATE emh_operations SET status = 'CANCELLED' WHERE operation_code = 'OP-PLANTMNT';
    BEGIN
      v_t := emh_ops_pkg.create_task('TC-too late', emh_test_eid('AMIR.SALEH'), p_operation_id => opr('OP-PLANTMNT'));
      ok('TC-DB-46h cancelled operation takes no tasks', FALSE, 'created ' || v_t);
    EXCEPTION WHEN OTHERS THEN expect_error('TC-DB-46h cancelled operation takes no tasks', -20912, SQLCODE, SQLERRM);
    END;
    UPDATE emh_operations SET status = 'OPEN' WHERE operation_code = 'OP-PLANTMNT';

    -- i: PMO may add a task to a project it is not a member of; the assignee still has to work on it
    as_user('OMAR.FAROUK');
    v_t := emh_ops_pkg.create_task('TC-Portfolio review notes', emh_test_eid('HALA.RAMZY'), prj('ESS-26'));
    SELECT COUNT(*) INTO v_n FROM emh_audit_log WHERE event_type = 'TASK_CREATED' AND entity_id = v_t AND details LIKE 'without a message%';
    ok('TC-DB-46i PMO adds a task; audit says it has no message', v_n = 1, v_n);
  END;

  -- TC-DB-35 audit trail captured the key events of this run
  SELECT COUNT(DISTINCT event_type) INTO v_n FROM emh_audit_log
   WHERE event_type IN ('MAIL_SENT','APPROVAL_APPROVED','APPROVAL_REJECTED','MAIL_BLOCKED','MAIL_RECALLED','FORWARD_DENIED','TASK_CREATED',
                        'SIGNATURE_ADDED','SIGNATURE_BROKEN');
  ok('TC-DB-35 audit events recorded', v_n = 9, v_n || ' of 9');

  emh_util_pkg.set_acting_user(NULL);
  COMMIT;
  DBMS_OUTPUT.put_line('==== RESULT: ' || g_pass || ' passed, ' || g_fail || ' failed ====');
END;
/
DROP FUNCTION emh_test_eid;
