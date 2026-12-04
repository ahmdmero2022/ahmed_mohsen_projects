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

  -- Creates a stand-alone task (from a project/operation workspace).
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
