--------------------------------------------------------------------------------
-- EMH - 03_pkg_util.sql  :  shared utilities (identity, roles, settings, audit)
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_util_pkg AUTHID DEFINER IS

  -- Error numbers raised by EMH business rules (-20900 .. -20999 range).
  c_err_not_found        CONSTANT PLS_INTEGER := -20910;
  c_err_not_allowed      CONSTANT PLS_INTEGER := -20911;
  c_err_invalid_state    CONSTANT PLS_INTEGER := -20912;
  c_err_validation       CONSTANT PLS_INTEGER := -20913;
  c_err_policy_block     CONSTANT PLS_INTEGER := -20914;

  -- Username of the caller: APEX APP_USER when running inside APEX,
  -- otherwise the acting user set by set_acting_user (jobs/tests), else DB user.
  FUNCTION current_user RETURN VARCHAR2;

  -- EMP_ID of current_user; raises c_err_not_found if the user has no employee row.
  FUNCTION current_emp_id RETURN emh_employees.emp_id%TYPE;

  -- For scheduler jobs, scripts and unit tests ONLY (never call from APEX pages).
  PROCEDURE set_acting_user (p_username IN VARCHAR2);

  -- 'Y'/'N' so it can be used directly in SQL (APEX conditions, VPD, views).
  FUNCTION has_role (
    p_role_code IN emh_roles.role_code%TYPE,
    p_emp_id    IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2;

  -- Reads EMH_SETTINGS; returns p_default when the key is missing or NULL.
  FUNCTION get_setting (p_key IN VARCHAR2, p_default IN VARCHAR2 DEFAULT NULL) RETURN VARCHAR2;

  -- Writes one audit row in an autonomous transaction, so the trail survives
  -- even when the caller's transaction is rolled back (e.g. a blocked send).
  PROCEDURE log_event (
    p_event_type  IN emh_audit_log.event_type%TYPE,
    p_entity_type IN emh_audit_log.entity_type%TYPE,
    p_entity_id   IN emh_audit_log.entity_id%TYPE DEFAULT NULL,
    p_details     IN VARCHAR2 DEFAULT NULL
  );

  -- Next business reference number, e.g. EMH-2026-000123.
  FUNCTION next_ref_no RETURN VARCHAR2;

  -- Very small HTML -> text conversion used for DLP scanning and snippets.
  FUNCTION html_to_text (p_html IN CLOB) RETURN CLOB;

  -- Splits an APEX multi-value string ("1:5:9") into a collection of numbers.
  FUNCTION split_ids (p_list IN VARCHAR2, p_sep IN VARCHAR2 DEFAULT ':') RETURN SYS.ODCINUMBERLIST;

  -- Display value in the user's language: the Arabic value when the APEX session
  -- language is Arabic and one is stored, else the English value. Outside APEX
  -- (jobs, e-mail alerts, SQL*Plus) it always returns the English value.
  FUNCTION loc (p_en IN VARCHAR2, p_ar IN VARCHAR2) RETURN VARCHAR2;

  -- Raises an application error with a consistent format.
  PROCEDURE raise_error (p_code IN PLS_INTEGER, p_message IN VARCHAR2);

END emh_util_pkg;
/
