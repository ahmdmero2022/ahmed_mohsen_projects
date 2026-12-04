-- emh_security_pkg body - see emh_security_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_security_pkg IS

  FUNCTION can_view_message (
    p_message_id IN emh_messages.message_id%TYPE,
    p_emp_id     IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2 IS
    v_emp_id emh_employees.emp_id%TYPE := NVL(p_emp_id, emh_util_pkg.current_emp_id);
    v_hit    NUMBER;
  BEGIN
    IF emh_util_pkg.has_role('AUDITOR', v_emp_id) = 'Y'
       OR emh_util_pkg.has_role('GOV_OFFICER', v_emp_id) = 'Y' THEN
      RETURN 'Y';
    END IF;

    SELECT COUNT(*)
      INTO v_hit
      FROM emh_messages m
     WHERE m.message_id = p_message_id
       AND (   m.sender_emp_id    = v_emp_id
            OR m.on_behalf_emp_id = v_emp_id
            OR EXISTS (SELECT 1 FROM emh_message_recipients r
                        WHERE r.message_id = m.message_id
                          AND r.emp_id     = v_emp_id
                          AND r.delivered_on IS NOT NULL
                          AND m.status     = 'SENT')
            OR EXISTS (SELECT 1 FROM emh_approvals a
                        WHERE a.message_id = m.message_id
                          AND (a.approver_emp_id = v_emp_id OR a.acting_emp_id = v_emp_id))
            OR (    m.class_code <> 'RESTRICTED'
                AND m.status = 'SENT'
                AND EXISTS (SELECT 1 FROM emh_project_members pm
                             WHERE pm.project_id  = m.project_id
                               AND pm.emp_id      = v_emp_id
                               AND pm.member_role = 'PM')));
    RETURN CASE WHEN v_hit > 0 THEN 'Y' ELSE 'N' END;
  END can_view_message;

  FUNCTION can_manage_project (p_project_id IN emh_projects.project_id%TYPE) RETURN VARCHAR2 IS
    v_hit NUMBER;
  BEGIN
    IF emh_util_pkg.has_role('ADMIN') = 'Y' OR emh_util_pkg.has_role('PMO') = 'Y' THEN
      RETURN 'Y';
    END IF;
    SELECT COUNT(*)
      INTO v_hit
      FROM emh_project_members
     WHERE project_id  = p_project_id
       AND emp_id      = emh_util_pkg.current_emp_id
       AND member_role IN ('PM','LEAD');
    RETURN CASE WHEN v_hit > 0 THEN 'Y' ELSE 'N' END;
  END can_manage_project;

  FUNCTION works_on (
    p_project_id   IN emh_projects.project_id%TYPE,
    p_operation_id IN emh_operations.operation_id%TYPE,
    p_emp_id       IN emh_employees.emp_id%TYPE DEFAULT NULL
  ) RETURN VARCHAR2 IS
    v_emp_id emh_employees.emp_id%TYPE := NVL(p_emp_id, emh_util_pkg.current_emp_id);
    v_hit    NUMBER;
  BEGIN
    IF p_operation_id IS NOT NULL THEN
      SELECT COUNT(*)
        INTO v_hit
        FROM emh_operations o
        JOIN emh_employees  e ON e.emp_id = v_emp_id AND e.status = 'ACTIVE'
       WHERE o.operation_id = p_operation_id
         AND (   o.owner_emp_id = e.emp_id
              OR o.dept_id      = e.dept_id
              OR EXISTS (SELECT 1 FROM emh_project_members pm
                          WHERE pm.project_id  = o.project_id
                            AND pm.emp_id      = e.emp_id
                            AND pm.member_role IN ('PM','LEAD','MEMBER')));
    ELSIF p_project_id IS NOT NULL THEN
      SELECT COUNT(*)
        INTO v_hit
        FROM emh_project_members pm
        JOIN emh_employees       e ON e.emp_id = pm.emp_id AND e.status = 'ACTIVE'
       WHERE pm.project_id  = p_project_id
         AND pm.emp_id      = v_emp_id
         AND pm.member_role IN ('PM','LEAD','MEMBER');
    ELSE
      v_hit := 0;
    END IF;
    RETURN CASE WHEN v_hit > 0 THEN 'Y' ELSE 'N' END;
  END works_on;

  FUNCTION can_add_task (
    p_project_id   IN emh_projects.project_id%TYPE,
    p_operation_id IN emh_operations.operation_id%TYPE
  ) RETURN VARCHAR2 IS
  BEGIN
    IF p_project_id IS NULL AND p_operation_id IS NULL THEN
      RETURN 'N';
    END IF;
    IF emh_util_pkg.has_role('ADMIN') = 'Y' OR emh_util_pkg.has_role('PMO') = 'Y' THEN
      RETURN 'Y';
    END IF;
    RETURN works_on(p_project_id, p_operation_id);
  END can_add_task;

  FUNCTION is_authorized (p_role_code IN VARCHAR2) RETURN BOOLEAN IS
  BEGIN
    RETURN emh_util_pkg.has_role(p_role_code) = 'Y'
        OR emh_util_pkg.has_role('ADMIN')     = 'Y';
  END is_authorized;

  PROCEDURE post_auth IS
    r_emp emh_employees%ROWTYPE;
  BEGIN
    IF emh_util_pkg.get_setting('USE_AUTH_PKG', 'N') = 'Y' THEN
      -- House authentication package; dynamic so EMH compiles without it.
      EXECUTE IMMEDIATE 'BEGIN auth.pkg_security.post_auth; END;';
    END IF;

    SELECT * INTO r_emp
      FROM emh_employees
     WHERE username = emh_util_pkg.current_user;

    IF r_emp.status <> 'ACTIVE' THEN
      emh_util_pkg.log_event('LOGIN_DENIED', 'EMPLOYEE', r_emp.emp_id, 'Status ' || r_emp.status);
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Your mailbox is not active. Contact the system administrator.');
    END IF;

    apex_util.set_session_state('G_EMP_ID',   r_emp.emp_id);
    apex_util.set_session_state('G_EMP_NAME', r_emp.full_name);
    apex_util.set_session_state('G_DEPT_ID',  r_emp.dept_id);
    emh_util_pkg.log_event('LOGIN', 'EMPLOYEE', r_emp.emp_id);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.log_event('LOGIN_DENIED', 'EMPLOYEE', NULL, 'No employee profile');
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found,
        'You are authenticated but have no EMH mailbox. Contact the system administrator.');
  END post_auth;

END emh_security_pkg;
/
