-- Error handling function referenced by the APEX application (Application Attributes > Error Handling).
-- Run as EMH after APEX is installed (it uses the APEX_ERROR package).
CREATE OR REPLACE FUNCTION emh_apex_error_handler (p_error IN apex_error.t_error)
  RETURN apex_error.t_error_result IS
  r apex_error.t_error_result := apex_error.init_error_result(p_error);
BEGIN
  -- Package errors -20910..-20914 carry a user-facing message: show it without the ORA- prefix
  IF p_error.ora_sqlcode BETWEEN -20914 AND -20910 THEN
    r.message          := apex_error.get_first_ora_error_text(p_error);
    r.display_location := apex_error.c_inline_in_notification;
  ELSIF p_error.is_internal_error
        AND p_error.apex_error_code NOT LIKE 'APEX.AUTHORIZATION.ACCESS_DENIED%'
        AND p_error.apex_error_code NOT LIKE 'APEX.SESSION%'
        AND p_error.apex_error_code NOT LIKE 'APEX.PAGE.DUPLICATE_SUBMIT%' THEN
    -- Keep the technical detail in the audit trail, show the user a reference only
    emh_util_pkg.log_event('APP_ERROR', 'PAGE', apex_application.g_flow_step_id,
      substr(p_error.apex_error_code || ': ' || p_error.message || ' ' || p_error.ora_sqlerrm || ' ' || p_error.component.name, 1, 3900));
    -- Text Message EMH_ERROR_REF (English and Arabic) is part of the application
    r.message         := apex_lang.message('EMH_ERROR_REF', apex_application.g_instance);
    r.additional_info := NULL;
  ELSIF p_error.ora_sqlcode IN (-1, -2091, -2290, -2291, -2292) THEN
    r.message := apex_error.get_first_ora_error_text(p_error);
  END IF;
  RETURN r;
END emh_apex_error_handler;
/
SHOW ERRORS
