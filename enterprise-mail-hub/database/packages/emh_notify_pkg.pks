--------------------------------------------------------------------------------
-- EMH - 06_pkg_security_notify.sql
--   emh_security_pkg : authorization checks used by APEX authorization schemes,
--                      region conditions, VPD and the other packages.
--   emh_notify_pkg   : in-app notifications + optional SMTP alert (APEX_MAIL).
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_notify_pkg AUTHID DEFINER IS

  -- Creates an in-app notification and, when the employee opted in and the
  -- SMTP_ENABLED setting is 'Y', queues a short alert e-mail through APEX_MAIL.
  -- The alert never contains message content - only a reference and a link -
  -- so classified text never leaves the database.
  PROCEDURE notify (
    p_emp_id     IN emh_notifications.emp_id%TYPE,
    p_type       IN emh_notifications.notif_type%TYPE,
    p_title      IN emh_notifications.title%TYPE,
    p_link_page  IN emh_notifications.link_page%TYPE DEFAULT NULL,
    p_link_id    IN emh_notifications.link_id%TYPE   DEFAULT NULL
  );

  -- Notifies every active holder of a role (e.g. all GOV_OFFICERs).
  PROCEDURE notify_role (
    p_role_code  IN emh_roles.role_code%TYPE,
    p_type       IN emh_notifications.notif_type%TYPE,
    p_title      IN emh_notifications.title%TYPE,
    p_link_page  IN emh_notifications.link_page%TYPE DEFAULT NULL,
    p_link_id    IN emh_notifications.link_id%TYPE   DEFAULT NULL
  );

  PROCEDURE mark_read     (p_notification_id IN emh_notifications.notification_id%TYPE);
  PROCEDURE mark_all_read;

END emh_notify_pkg;
/
