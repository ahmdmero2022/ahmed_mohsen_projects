-- emh_util_pkg body - see emh_util_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_util_pkg IS

  g_acting_user VARCHAR2(255);

  FUNCTION current_user RETURN VARCHAR2 IS
  BEGIN
    RETURN UPPER(COALESCE(SYS_CONTEXT('APEX$SESSION', 'APP_USER'),
                          g_acting_user,
                          SYS_CONTEXT('USERENV', 'SESSION_USER')));
  END current_user;

  FUNCTION current_emp_id RETURN emh_employees.emp_id%TYPE IS
    v_emp_id emh_employees.emp_id%TYPE;
  BEGIN
    SELECT emp_id
      INTO v_emp_id
      FROM emh_employees
     WHERE username = current_user
       AND status   = 'ACTIVE';
    RETURN v_emp_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      raise_error(c_err_not_found, 'No active employee profile for user ' || current_user || '.');
  END current_emp_id;

  PROCEDURE set_acting_user (p_username IN VARCHAR2) IS
  BEGIN
    g_acting_user := UPPER(TRIM(p_username));
  END set_acting_user;

  FUNCTION has_role (
    p_role_code IN emh_roles.role_code%TYPE,
    p_emp_id    IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2 IS
    v_found NUMBER;
  BEGIN
    SELECT COUNT(*)
      INTO v_found
      FROM emh_employee_roles er
      JOIN emh_employees      e ON e.emp_id = er.emp_id
     WHERE er.role_code = p_role_code
       AND e.status     = 'ACTIVE'
       AND (   (p_emp_id IS NOT NULL AND e.emp_id = p_emp_id)
            OR (p_emp_id IS NULL     AND e.username = current_user))
       AND ROWNUM = 1;
    RETURN CASE WHEN v_found > 0 THEN 'Y' ELSE 'N' END;
  END has_role;

  FUNCTION get_setting (p_key IN VARCHAR2, p_default IN VARCHAR2 DEFAULT NULL) RETURN VARCHAR2 IS
    v_value emh_settings.setting_value%TYPE;
  BEGIN
    SELECT setting_value INTO v_value FROM emh_settings WHERE setting_key = p_key;
    RETURN NVL(v_value, p_default);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RETURN p_default;
  END get_setting;

  PROCEDURE log_event (
    p_event_type  IN emh_audit_log.event_type%TYPE,
    p_entity_type IN emh_audit_log.entity_type%TYPE,
    p_entity_id   IN emh_audit_log.entity_id%TYPE DEFAULT NULL,
    p_details     IN VARCHAR2 DEFAULT NULL
  ) IS
    PRAGMA AUTONOMOUS_TRANSACTION;
    v_ip VARCHAR2(60);
  BEGIN
    BEGIN
      v_ip := SUBSTR(OWA_UTIL.get_cgi_env('REMOTE_ADDR'), 1, 60);   -- only set inside ORDS/APEX
    EXCEPTION
      WHEN OTHERS THEN
        v_ip := SYS_CONTEXT('USERENV', 'IP_ADDRESS');               -- deliberate: IP is best-effort
    END;

    INSERT INTO emh_audit_log (username, event_type, entity_type, entity_id, details, client_ip, apex_session)
    VALUES (current_user, p_event_type, p_entity_type, p_entity_id,
            SUBSTR(p_details, 1, 4000), v_ip, SYS_CONTEXT('APEX$SESSION', 'APP_SESSION'));
    COMMIT;
  END log_event;

  FUNCTION next_ref_no RETURN VARCHAR2 IS
  BEGIN
    RETURN 'EMH-' || TO_CHAR(SYSDATE, 'YYYY') || '-' || LPAD(emh_ref_seq.NEXTVAL, 6, '0');
  END next_ref_no;

  FUNCTION html_to_text (p_html IN CLOB) RETURN CLOB IS
    v_text CLOB;
  BEGIN
    IF p_html IS NULL THEN
      RETURN NULL;
    END IF;
    v_text := REGEXP_REPLACE(p_html, '<(br|/p|/div|/li)[^>]*>', CHR(10), 1, 0, 'i');
    v_text := REGEXP_REPLACE(v_text, '<[^>]+>', '');
    v_text := REPLACE(REPLACE(REPLACE(REPLACE(v_text, '&nbsp;', ' '), '&lt;', '<'), '&gt;', '>'), '&amp;', '&');
    RETURN v_text;
  END html_to_text;

  FUNCTION split_ids (p_list IN VARCHAR2, p_sep IN VARCHAR2 DEFAULT ':') RETURN SYS.ODCINUMBERLIST IS
    v_result SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST();
    v_token  VARCHAR2(100);
    v_count  PLS_INTEGER;
  BEGIN
    IF TRIM(p_list) IS NULL THEN
      RETURN v_result;
    END IF;
    v_count := REGEXP_COUNT(p_list, '[^' || p_sep || ',]+');
    FOR i IN 1 .. v_count LOOP
      v_token := TRIM(REGEXP_SUBSTR(p_list, '[^' || p_sep || ',]+', 1, i));
      IF NOT REGEXP_LIKE(v_token, '^[0-9]+$') THEN
        raise_error(c_err_validation, 'Invalid identifier in list: ' || SUBSTR(v_token, 1, 30));
      END IF;
      v_result.EXTEND;
      v_result(v_result.COUNT) := TO_NUMBER(v_token);
    END LOOP;
    RETURN v_result;
  END split_ids;

  FUNCTION loc (p_en IN VARCHAR2, p_ar IN VARCHAR2) RETURN VARCHAR2 IS
    PRAGMA UDF;
  BEGIN
    IF p_ar IS NOT NULL AND apex_util.get_session_lang = 'ar' THEN
      RETURN p_ar;
    END IF;
    RETURN p_en;
  END loc;

  PROCEDURE raise_error (p_code IN PLS_INTEGER, p_message IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(p_code, p_message);
  END raise_error;

END emh_util_pkg;
/
