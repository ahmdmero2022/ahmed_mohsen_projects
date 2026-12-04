-- emh_notify_pkg body - see emh_notify_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_notify_pkg IS

  PROCEDURE send_email_alert (p_emp_id IN NUMBER, p_title IN VARCHAR2) IS
    v_email  emh_employees.email%TYPE;
    v_opt_in emh_employees.external_notify%TYPE;
    v_mail_id NUMBER;
  BEGIN
    IF emh_util_pkg.get_setting('SMTP_ENABLED', 'N') <> 'Y' THEN
      RETURN;
    END IF;
    SELECT email, external_notify INTO v_email, v_opt_in FROM emh_employees WHERE emp_id = p_emp_id;
    IF v_email IS NULL OR v_opt_in = 'N' THEN
      RETURN;
    END IF;
    v_mail_id := apex_mail.send(
      p_to   => v_email,
      p_from => emh_util_pkg.get_setting('SMTP_FROM', 'no-reply@company.local'),
      p_subj => '[EMH] ' || SUBSTR(p_title, 1, 180),
      p_body => p_title || CHR(10) || CHR(10)
                || 'Open the Enterprise Mail Hub to view it: '
                || emh_util_pkg.get_setting('APP_URL', '(application URL)'));
  EXCEPTION
    -- Deliberate: an SMTP problem must never roll back internal delivery.
    -- The failure is recorded in the audit trail for the administrators.
    WHEN OTHERS THEN
      emh_util_pkg.log_event('EMAIL_ALERT_FAILED', 'EMPLOYEE', p_emp_id, SUBSTR(SQLERRM, 1, 400));
  END send_email_alert;

  PROCEDURE notify (
    p_emp_id     IN emh_notifications.emp_id%TYPE,
    p_type       IN emh_notifications.notif_type%TYPE,
    p_title      IN emh_notifications.title%TYPE,
    p_link_page  IN emh_notifications.link_page%TYPE DEFAULT NULL,
    p_link_id    IN emh_notifications.link_id%TYPE   DEFAULT NULL
  ) IS
  BEGIN
    INSERT INTO emh_notifications (emp_id, notif_type, title, link_page, link_id)
    VALUES (p_emp_id, p_type, SUBSTR(p_title, 1, 300), p_link_page, p_link_id);
    send_email_alert(p_emp_id, p_title);
  END notify;

  PROCEDURE notify_role (
    p_role_code  IN emh_roles.role_code%TYPE,
    p_type       IN emh_notifications.notif_type%TYPE,
    p_title      IN emh_notifications.title%TYPE,
    p_link_page  IN emh_notifications.link_page%TYPE DEFAULT NULL,
    p_link_id    IN emh_notifications.link_id%TYPE   DEFAULT NULL
  ) IS
  BEGIN
    FOR r IN (SELECT er.emp_id
                FROM emh_employee_roles er
                JOIN emh_employees e ON e.emp_id = er.emp_id
               WHERE er.role_code = p_role_code
                 AND e.status     = 'ACTIVE') LOOP
      notify(r.emp_id, p_type, p_title, p_link_page, p_link_id);
    END LOOP;
  END notify_role;

  PROCEDURE mark_read (p_notification_id IN emh_notifications.notification_id%TYPE) IS
  BEGIN
    UPDATE emh_notifications
       SET is_read = 'Y'
     WHERE notification_id = p_notification_id
       AND emp_id          = emh_util_pkg.current_emp_id;   -- users touch only their own rows
  END mark_read;

  PROCEDURE mark_all_read IS
  BEGIN
    UPDATE emh_notifications
       SET is_read = 'Y'
     WHERE emp_id  = emh_util_pkg.current_emp_id
       AND is_read = 'N';
  END mark_all_read;

END emh_notify_pkg;
/
