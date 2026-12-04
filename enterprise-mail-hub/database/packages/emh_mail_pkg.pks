--------------------------------------------------------------------------------
-- EMH - 07_pkg_mail.sql
-- emh_mail_pkg: the message life-cycle.
--
--   DRAFT --send--> [DLP scan] --BLOCK--------------------------> BLOCKED
--                       |------needs approval--> PENDING_APPROVAL --approve--> SENT
--                       |                                        --reject---> REJECTED (editable again)
--                       '------otherwise-------------------------------------> SENT
--   SENT --recall (nobody has read it yet)--> RECALLED
--
-- Every public procedure checks that the caller is allowed to perform the
-- action, so the rules hold for any front-end (APEX page, REST, script).
--------------------------------------------------------------------------------
CREATE OR REPLACE PACKAGE emh_mail_pkg AUTHID DEFINER IS

  -- Send outcomes returned by send_message
  c_outcome_sent     CONSTANT VARCHAR2(20) := 'SENT';
  c_outcome_pending  CONSTANT VARCHAR2(20) := 'PENDING_APPROVAL';
  c_outcome_blocked  CONSTANT VARCHAR2(20) := 'BLOCKED';

  -- Creates a new draft owned by the current user and returns its id.
  FUNCTION create_draft (
    p_subject           IN emh_messages.subject%TYPE,
    p_body_html         IN CLOB,
    p_priority          IN emh_messages.priority%TYPE          DEFAULT 'NORMAL',
    p_class_code        IN emh_messages.class_code%TYPE        DEFAULT 'INTERNAL',
    p_category_code     IN emh_messages.category_code%TYPE     DEFAULT 'INFO',
    p_project_id        IN emh_messages.project_id%TYPE        DEFAULT NULL,
    p_operation_id      IN emh_messages.operation_id%TYPE      DEFAULT NULL,
    p_response_required IN emh_messages.response_required%TYPE DEFAULT 'N',
    p_response_due_on   IN emh_messages.response_due_on%TYPE   DEFAULT NULL
  ) RETURN emh_messages.message_id%TYPE;

  -- Updates an editable draft (status DRAFT or REJECTED) of the current user.
  PROCEDURE update_draft (
    p_message_id        IN emh_messages.message_id%TYPE,
    p_subject           IN emh_messages.subject%TYPE,
    p_body_html         IN CLOB,
    p_priority          IN emh_messages.priority%TYPE,
    p_class_code        IN emh_messages.class_code%TYPE,
    p_category_code     IN emh_messages.category_code%TYPE,
    p_project_id        IN emh_messages.project_id%TYPE,
    p_operation_id      IN emh_messages.operation_id%TYPE,
    p_response_required IN emh_messages.response_required%TYPE,
    p_response_due_on   IN emh_messages.response_due_on%TYPE
  );

  -- Replaces the recipients of a draft. Arguments are APEX multi-value strings
  -- of EMP_IDs ("12:15:20"); p_list_ids are distribution lists expanded into TO.
  -- An employee appearing twice keeps the most visible type (TO > CC > BCC).
  PROCEDURE set_recipients (
    p_message_id IN emh_messages.message_id%TYPE,
    p_to_ids     IN VARCHAR2,
    p_cc_ids     IN VARCHAR2 DEFAULT NULL,
    p_bcc_ids    IN VARCHAR2 DEFAULT NULL,
    p_list_ids   IN VARCHAR2 DEFAULT NULL
  );

  c_att_main       CONSTANT VARCHAR2(10) := 'MAIN';         -- the main document the message is about
  c_att_additional CONSTANT VARCHAR2(10) := 'ADDITIONAL';   -- supporting files added to it

  -- Adds an attachment to an editable draft (type/size/classification checked).
  -- p_role MAIN makes the file the message's main document; a main document already on the draft
  -- stays attached as an additional file, so nothing the sender uploaded is lost.
  FUNCTION add_attachment (
    p_message_id IN emh_messages.message_id%TYPE,
    p_file_name  IN emh_attachments.file_name%TYPE,
    p_mime_type  IN emh_attachments.mime_type%TYPE,
    p_content    IN BLOB,
    p_role       IN emh_attachments.attachment_role%TYPE DEFAULT c_att_additional
  ) RETURN emh_attachments.attachment_id%TYPE;

  -- Y = seal the message as its sender when it is released (sent, or approved later).
  PROCEDURE set_sign_on_send (p_message_id IN emh_messages.message_id%TYPE, p_flag IN VARCHAR2);

  -- Y when the category needs a main document and the message (NULL = not saved yet) has none.
  FUNCTION needs_main_document (
    p_category_code IN emh_mail_categories.category_code%TYPE,
    p_message_id    IN emh_messages.message_id%TYPE
  ) RETURN VARCHAR2;

  -- Makes an attachment of an editable draft its main document (the previous one becomes additional).
  PROCEDURE set_main_attachment (p_attachment_id IN emh_attachments.attachment_id%TYPE);

  PROCEDURE remove_attachment (p_attachment_id IN emh_attachments.attachment_id%TYPE);

  -- Runs governance (DLP + approval rules) and sends, queues or blocks the mail.
  -- Returns c_outcome_sent / c_outcome_pending / c_outcome_blocked.
  FUNCTION send_message (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2;

  -- Final delivery. Called by send_message and by emh_gov_pkg.approve - not by pages.
  PROCEDURE release_message (p_message_id IN emh_messages.message_id%TYPE);

  -- Reply / reply-all / forward create a new DRAFT in the same thread and return its id.
  FUNCTION reply   (p_message_id IN emh_messages.message_id%TYPE, p_reply_all IN VARCHAR2 DEFAULT 'N')
    RETURN emh_messages.message_id%TYPE;
  FUNCTION forward (p_message_id IN emh_messages.message_id%TYPE)
    RETURN emh_messages.message_id%TYPE;

  -- Recipient actions (current user's copy only)
  PROCEDURE mark_read     (p_message_id IN emh_messages.message_id%TYPE);
  PROCEDURE mark_unread   (p_message_id IN emh_messages.message_id%TYPE);
  PROCEDURE toggle_flag   (p_message_id IN emh_messages.message_id%TYPE);
  PROCEDURE acknowledge   (p_message_id IN emh_messages.message_id%TYPE);

  -- Moves the current user's copy (recipient or sender) to INBOX/ARCHIVE/TRASH.
  PROCEDURE move_to_folder (p_message_id IN emh_messages.message_id%TYPE, p_folder IN VARCHAR2);

  -- Sender withdraws a SENT message - allowed only while no recipient has read it.
  PROCEDURE recall (p_message_id IN emh_messages.message_id%TYPE);

  -- Deletes an unsent draft of the current user.
  PROCEDURE delete_draft (p_message_id IN emh_messages.message_id%TYPE);

  -- Links a sent message (whole thread) to a project and/or operation.
  -- Allowed for the sender, a GOV_OFFICER, or the project's PM/LEAD.
  PROCEDURE link_context (
    p_message_id   IN emh_messages.message_id%TYPE,
    p_project_id   IN emh_messages.project_id%TYPE,
    p_operation_id IN emh_messages.operation_id%TYPE
  );

END emh_mail_pkg;
/
