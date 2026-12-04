--------------------------------------------------------------------------------
-- EMH - 12_vpd_optional.sql   (OPTIONAL - requires EXECUTE ON SYS.DBMS_RLS)
-- Defence in depth: even if a future page/report forgets the
-- "owner_emp_id = :G_EMP_ID" filter, an APEX user can only SELECT the
-- recipient rows that belong to him/her. Batch jobs and the schema owner
-- (no APEX session) are not restricted. AUDITOR / GOV_OFFICER see all.
--------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION emh_vpd_recipients (
  p_schema IN VARCHAR2,
  p_object IN VARCHAR2
) RETURN VARCHAR2 AUTHID DEFINER IS
  v_user VARCHAR2(255) := SYS_CONTEXT('APEX$SESSION', 'APP_USER');
BEGIN
  IF v_user IS NULL THEN
    RETURN NULL;                                   -- not an APEX session
  END IF;
  IF emh_util_pkg.has_role('AUDITOR') = 'Y' OR emh_util_pkg.has_role('GOV_OFFICER') = 'Y' THEN
    RETURN NULL;
  END IF;
  -- recipient rows of my own mailbox, or rows of messages I sent
  RETURN 'emp_id = (SELECT e.emp_id FROM emh_employees e WHERE e.username = SYS_CONTEXT(''APEX$SESSION'',''APP_USER''))'
      || ' OR message_id IN (SELECT m.message_id FROM emh_messages m JOIN emh_employees e ON e.emp_id = m.sender_emp_id'
      || ' WHERE e.username = SYS_CONTEXT(''APEX$SESSION'',''APP_USER''))';
END emh_vpd_recipients;
/
BEGIN
  DBMS_RLS.add_policy(
    object_schema   => SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA'),
    object_name     => 'EMH_MESSAGE_RECIPIENTS',
    policy_name     => 'EMH_RECIPIENTS_SELECT',
    function_schema => SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA'),
    policy_function => 'EMH_VPD_RECIPIENTS',
    statement_types => 'SELECT',
    policy_type     => DBMS_RLS.context_sensitive);
END;
/
