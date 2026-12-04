--------------------------------------------------------------------------------
-- EMH - 09_pkg_ops.sql
-- emh_ops_pkg: integration of mail with projects and operations -
--              action items (tasks) raised from mail, project membership.
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_ops_pkg AUTHID DEFINER IS

  -- Turns a message into an action item. Project/operation are inherited from
  -- the message unless given explicitly. Caller must be able to view the mail.
  FUNCTION create_task_from_message (
    p_message_id   IN emh_messages.message_id%TYPE,
    p_assignee_id  IN emh_tasks.assignee_emp_id%TYPE,
    p_title        IN emh_tasks.title%TYPE     DEFAULT NULL,
    p_due_date     IN emh_tasks.due_date%TYPE  DEFAULT NULL,
    p_priority     IN emh_tasks.priority%TYPE  DEFAULT NULL
  ) RETURN emh_tasks.task_id%TYPE;

  -- Creates a task without a message, in a project or an operation (at least one of them).
  -- An operation that belongs to a project puts the task in that project too; a project that
  -- does not match the operation's raises c_err_validation. Raises c_err_invalid_state when the
  -- project is closed or cancelled, or the operation completed or cancelled; c_err_not_allowed
  -- unless emh_security_pkg.can_add_task; c_err_validation when the assignee does not work on it
  -- (emh_security_pkg.works_on), the title is empty or the due date is in the past.
  FUNCTION create_task (
    p_title        IN emh_tasks.title%TYPE,
    p_assignee_id  IN emh_tasks.assignee_emp_id%TYPE,
    p_project_id   IN emh_tasks.project_id%TYPE   DEFAULT NULL,
    p_operation_id IN emh_tasks.operation_id%TYPE DEFAULT NULL,
    p_due_date     IN emh_tasks.due_date%TYPE     DEFAULT NULL,
    p_priority     IN emh_tasks.priority%TYPE     DEFAULT 'NORMAL',
    p_description  IN emh_tasks.description%TYPE  DEFAULT NULL
  ) RETURN emh_tasks.task_id%TYPE;

  -- Assignee, assigner or project manager changes the status.
  PROCEDURE set_task_status (p_task_id IN emh_tasks.task_id%TYPE, p_status IN emh_tasks.status%TYPE);

  -- PM/LEAD/ADMIN/PMO adds (or updates the role of) a project member.
  PROCEDURE add_project_member (
    p_project_id IN emh_project_members.project_id%TYPE,
    p_emp_id     IN emh_project_members.emp_id%TYPE,
    p_role       IN emh_project_members.member_role%TYPE DEFAULT 'MEMBER'
  );

END emh_ops_pkg;
/
