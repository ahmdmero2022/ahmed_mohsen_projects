--------------------------------------------------------------------------------
-- VALIDATION ONLY - DO NOT INSTALL IN AN APEX-ENABLED DATABASE.
-- Minimal stand-ins for the APEX APIs EMH calls, so the schema can be compiled
-- and unit-tested in a plain Oracle database without APEX installed.
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE apex_util IS
  PROCEDURE set_session_state (p_name IN VARCHAR2, p_value IN VARCHAR2);
  FUNCTION get_session_lang RETURN VARCHAR2;
END apex_util;
/
CREATE OR REPLACE PACKAGE BODY apex_util IS
  PROCEDURE set_session_state (p_name IN VARCHAR2, p_value IN VARCHAR2) IS
  BEGIN
    DBMS_OUTPUT.put_line('[stub] session state ' || p_name || '=' || p_value);
  END set_session_state;
  FUNCTION get_session_lang RETURN VARCHAR2 IS
  BEGIN
    RETURN 'en';
  END get_session_lang;
END apex_util;
/
CREATE OR REPLACE PACKAGE apex_mail IS
  g_sent PLS_INTEGER := 0;
  FUNCTION send (p_to IN VARCHAR2, p_from IN VARCHAR2, p_body IN CLOB,
                 p_body_html IN CLOB DEFAULT NULL, p_subj IN VARCHAR2 DEFAULT NULL) RETURN NUMBER;
  PROCEDURE push_queue;
END apex_mail;
/
CREATE OR REPLACE PACKAGE BODY apex_mail IS
  FUNCTION send (p_to IN VARCHAR2, p_from IN VARCHAR2, p_body IN CLOB,
                 p_body_html IN CLOB DEFAULT NULL, p_subj IN VARCHAR2 DEFAULT NULL) RETURN NUMBER IS
  BEGIN
    g_sent := g_sent + 1;
    RETURN g_sent;
  END send;
  PROCEDURE push_queue IS BEGIN NULL; END push_queue;
END apex_mail;
/
