--------------------------------------------------------------------------------
-- EMH - 06_pkg_security_notify.sql
--   emh_security_pkg : authorization checks used by APEX authorization schemes,
--                      region conditions, VPD and the other packages.
--   emh_notify_pkg   : in-app notifications + optional SMTP alert (APEX_MAIL).
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_security_pkg AUTHID DEFINER IS

  -- 'Y' when the employee may open the message:
  --   sender / on-behalf sender, a delivered recipient, an approver of it,
  --   AUDITOR or GOV_OFFICER, or the PM of the linked project
  --   (PM access never applies to RESTRICTED mail).
  FUNCTION can_view_message (
    p_message_id IN emh_messages.message_id%TYPE,
    p_emp_id     IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2;

  -- 'Y' when the current user is PM/LEAD of the project, ADMIN or PMO.
  FUNCTION can_manage_project (p_project_id IN emh_projects.project_id%TYPE) RETURN VARCHAR2;

  -- 'Y' when the employee works on the project or operation, and so can be given a task in it:
  --   operation: its owner, an employee of its department, or someone who works on its project;
  --   project (no operation): a member as PM, LEAD or MEMBER. Stakeholders and observers only follow it.
  -- An inactive employee never works on anything.
  FUNCTION works_on (
    p_project_id   IN emh_projects.project_id%TYPE,
    p_operation_id IN emh_operations.operation_id%TYPE,
    p_emp_id       IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2;

  -- 'Y' when the current user may add a task to the project or operation without a message:
  -- someone who works on it (works_on), ADMIN or PMO.
  FUNCTION can_add_task (
    p_project_id   IN emh_projects.project_id%TYPE,
    p_operation_id IN emh_operations.operation_id%TYPE
  ) RETURN VARCHAR2;

  -- Boolean wrapper for APEX Authorization Schemes (PL/SQL Function Returning Boolean):
  --   RETURN emh_security_pkg.is_authorized('GOV_OFFICER');
  -- ADMIN implicitly holds every role.
  FUNCTION is_authorized (p_role_code IN VARCHAR2) RETURN BOOLEAN;

  -- APEX Post-Authentication procedure. Sets application items G_EMP_ID,
  -- G_EMP_NAME, G_DEPT_ID and writes a LOGIN audit row. When setting
  -- USE_AUTH_PKG = 'Y' it first calls AUTH.PKG_SECURITY.POST_AUTH (house package).
  PROCEDURE post_auth;

END emh_security_pkg;
/
