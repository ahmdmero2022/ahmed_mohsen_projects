-- emh_ops_pkg body - see emh_ops_pkg.pks for the documented API
CREATE OR REPLACE PACKAGE BODY emh_ops_pkg IS

  FUNCTION insert_task (
    p_title IN VARCHAR2, p_description IN VARCHAR2, p_message_id IN NUMBER, p_project_id IN NUMBER,
    p_operation_id IN NUMBER, p_assignee_id IN NUMBER, p_due_date IN DATE, p_priority IN VARCHAR2
  ) RETURN NUMBER IS
    v_id     emh_tasks.task_id%TYPE;
    v_active emh_employees.status%TYPE;
  BEGIN
    SELECT status INTO v_active FROM emh_employees WHERE emp_id = p_assignee_id;
    IF v_active <> 'ACTIVE' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Tasks can only be assigned to active employees.');
    END IF;
    IF p_due_date IS NOT NULL AND p_due_date < TRUNC(SYSDATE) THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Due date cannot be in the past.');
    END IF;

    INSERT INTO emh_tasks (title, description, source_message_id, project_id, operation_id,
                           assignee_emp_id, assigned_by_emp_id, status, priority, due_date)
    VALUES (SUBSTR(p_title, 1, 300), p_description, p_message_id, p_project_id, p_operation_id,
            p_assignee_id, emh_util_pkg.current_emp_id, 'OPEN', NVL(p_priority, 'NORMAL'), p_due_date)
    RETURNING task_id INTO v_id;

    emh_notify_pkg.notify(p_assignee_id, 'TASK_ASSIGNED', 'New task: ' || SUBSTR(p_title, 1, 250), 20, v_id);
    emh_util_pkg.log_event('TASK_CREATED', 'TASK', v_id, 'from message ' || NVL(TO_CHAR(p_message_id), '-'));
    RETURN v_id;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Assignee ' || p_assignee_id || ' does not exist.');
  END insert_task;

  FUNCTION create_task_from_message (
    p_message_id   IN emh_messages.message_id%TYPE,
    p_assignee_id  IN emh_tasks.assignee_emp_id%TYPE,
    p_title        IN emh_tasks.title%TYPE     DEFAULT NULL,
    p_due_date     IN emh_tasks.due_date%TYPE  DEFAULT NULL,
    p_priority     IN emh_tasks.priority%TYPE  DEFAULT NULL
  ) RETURN emh_tasks.task_id%TYPE IS
    r emh_messages%ROWTYPE;
  BEGIN
    IF emh_security_pkg.can_view_message(p_message_id) = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You cannot create a task from this message.');
    END IF;
    SELECT * INTO r FROM emh_messages WHERE message_id = p_message_id;
    RETURN insert_task(
      p_title        => NVL(p_title, r.subject),
      p_description  => 'Raised from ' || r.ref_no || CHR(10) || DBMS_LOB.substr(r.body_text, 3000, 1),
      p_message_id   => r.message_id,
      p_project_id   => r.project_id,
      p_operation_id => r.operation_id,
      p_assignee_id  => p_assignee_id,
      p_due_date     => COALESCE(p_due_date, TRUNC(r.response_due_on)),
      p_priority     => NVL(p_priority, r.priority));
  END create_task_from_message;

  FUNCTION create_task (
    p_title        IN emh_tasks.title%TYPE,
    p_assignee_id  IN emh_tasks.assignee_emp_id%TYPE,
    p_project_id   IN emh_tasks.project_id%TYPE   DEFAULT NULL,
    p_operation_id IN emh_tasks.operation_id%TYPE DEFAULT NULL,
    p_due_date     IN emh_tasks.due_date%TYPE     DEFAULT NULL,
    p_priority     IN emh_tasks.priority%TYPE     DEFAULT 'NORMAL',
    p_description  IN emh_tasks.description%TYPE  DEFAULT NULL
  ) RETURN emh_tasks.task_id%TYPE IS
  BEGIN
    IF TRIM(p_title) IS NULL THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_validation, 'Task title is required.');
    END IF;
    RETURN insert_task(p_title, p_description, NULL, p_project_id, p_operation_id,
                       p_assignee_id, p_due_date, p_priority);
  END create_task;

  PROCEDURE set_task_status (p_task_id IN emh_tasks.task_id%TYPE, p_status IN emh_tasks.status%TYPE) IS
    r    emh_tasks%ROWTYPE;
    v_me NUMBER := emh_util_pkg.current_emp_id;
  BEGIN
    SELECT * INTO r FROM emh_tasks WHERE task_id = p_task_id FOR UPDATE;
    IF NOT (   v_me IN (r.assignee_emp_id, r.assigned_by_emp_id)
            OR (r.project_id IS NOT NULL AND emh_security_pkg.can_manage_project(r.project_id) = 'Y')) THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'You cannot change this task.');
    END IF;
    UPDATE emh_tasks
       SET status       = p_status,
           completed_on = CASE WHEN p_status = 'DONE' THEN SYSDATE END
     WHERE task_id = p_task_id;
    IF p_status = 'DONE' AND r.assigned_by_emp_id <> v_me THEN
      emh_notify_pkg.notify(r.assigned_by_emp_id, 'TASK_ASSIGNED', 'Task completed: ' || SUBSTR(r.title, 1, 250), 20, r.task_id);
    END IF;
    emh_util_pkg.log_event('TASK_STATUS', 'TASK', p_task_id, r.status || ' -> ' || p_status);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_found, 'Task ' || p_task_id || ' does not exist.');
  END set_task_status;

  PROCEDURE add_project_member (
    p_project_id IN emh_project_members.project_id%TYPE,
    p_emp_id     IN emh_project_members.emp_id%TYPE,
    p_role       IN emh_project_members.member_role%TYPE DEFAULT 'MEMBER'
  ) IS
  BEGIN
    IF emh_security_pkg.can_manage_project(p_project_id) = 'N' THEN
      emh_util_pkg.raise_error(emh_util_pkg.c_err_not_allowed, 'Only the project manager can manage members.');
    END IF;
    MERGE INTO emh_project_members t
    USING (SELECT p_project_id AS project_id, p_emp_id AS emp_id FROM dual) s
       ON (t.project_id = s.project_id AND t.emp_id = s.emp_id)
     WHEN MATCHED     THEN UPDATE SET t.member_role = p_role
     WHEN NOT MATCHED THEN INSERT (project_id, emp_id, member_role) VALUES (s.project_id, s.emp_id, p_role);
    emh_util_pkg.log_event('PROJECT_MEMBER', 'PROJECT', p_project_id, 'emp ' || p_emp_id || ' as ' || p_role);
  END add_project_member;

END emh_ops_pkg;
/
