--------------------------------------------------------------------------------
-- EMH - 04_triggers.sql
-- Triggers are used ONLY for things that must happen on every DML regardless of
-- caller: who/when audit columns, normalisation and append-only protection.
-- All business logic lives in the EMH_*_PKG packages.
--------------------------------------------------------------------------------

CREATE OR REPLACE TRIGGER trg_emh_departments_biu
  BEFORE INSERT OR UPDATE ON emh_departments
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_departments_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_employees_biu
  BEFORE INSERT OR UPDATE ON emh_employees
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
  :new.username := UPPER(TRIM(:new.username));
  :new.email    := LOWER(TRIM(:new.email));
END trg_emh_employees_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_distribution_lists_biu
  BEFORE INSERT OR UPDATE ON emh_distribution_lists
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_distribution_lists_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_projects_biu
  BEFORE INSERT OR UPDATE ON emh_projects
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_projects_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_operations_biu
  BEFORE INSERT OR UPDATE ON emh_operations
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_operations_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_messages_biu
  BEFORE INSERT OR UPDATE ON emh_messages
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
  IF INSERTING THEN
    -- thread root = itself unless created as a reply/forward
    :new.thread_id := NVL(:new.thread_id, :new.message_id);
  END IF;
END trg_emh_messages_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_dlp_rules_biu
  BEFORE INSERT OR UPDATE ON emh_dlp_rules
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_dlp_rules_biu;
/

CREATE OR REPLACE TRIGGER trg_emh_tasks_biu
  BEFORE INSERT OR UPDATE ON emh_tasks
  FOR EACH ROW
BEGIN
  IF INSERTING THEN
    :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
    :new.created_on := COALESCE(:new.created_on, SYSDATE);
  ELSE
    :new.updated_by := emh_util_pkg.current_user;
    :new.updated_on := SYSDATE;
  END IF;
END trg_emh_tasks_biu;
/

-- Tables that only carry created_by/created_on
CREATE OR REPLACE TRIGGER trg_emh_attachments_bi
  BEFORE INSERT ON emh_attachments
  FOR EACH ROW
BEGIN
  :new.created_by := COALESCE(:new.created_by, emh_util_pkg.current_user);
  :new.created_on := COALESCE(:new.created_on, SYSDATE);
  :new.file_size  := COALESCE(:new.file_size, DBMS_LOB.getlength(:new.file_content));
END trg_emh_attachments_bi;
/

CREATE OR REPLACE TRIGGER trg_emh_employee_roles_bi
  BEFORE INSERT ON emh_employee_roles
  FOR EACH ROW
BEGIN
  :new.granted_by := COALESCE(:new.granted_by, emh_util_pkg.current_user);
  :new.granted_on := COALESCE(:new.granted_on, SYSDATE);
END trg_emh_employee_roles_bi;
/

CREATE OR REPLACE TRIGGER trg_emh_project_members_bi
  BEFORE INSERT ON emh_project_members
  FOR EACH ROW
BEGIN
  :new.added_by := COALESCE(:new.added_by, emh_util_pkg.current_user);
  :new.added_on := COALESCE(:new.added_on, SYSDATE);
END trg_emh_project_members_bi;
/

CREATE OR REPLACE TRIGGER trg_emh_notifications_bi
  BEFORE INSERT ON emh_notifications
  FOR EACH ROW
BEGIN
  :new.created_on := COALESCE(:new.created_on, SYSDATE);
END trg_emh_notifications_bi;
/

CREATE OR REPLACE TRIGGER trg_emh_settings_biu
  BEFORE INSERT OR UPDATE ON emh_settings
  FOR EACH ROW
BEGIN
  :new.updated_by := emh_util_pkg.current_user;
  :new.updated_on := SYSDATE;
END trg_emh_settings_biu;
/

-- Audit trail is append-only. Even the schema owner cannot rewrite history
-- through normal DML; purging old audit rows needs a deliberate DBA action
-- (disable trigger -> purge -> enable), which itself shows in DBA audit.
CREATE OR REPLACE TRIGGER trg_emh_audit_log_ro
  BEFORE UPDATE OR DELETE ON emh_audit_log
BEGIN
  RAISE_APPLICATION_ERROR(-20900, 'EMH_AUDIT_LOG is append-only: UPDATE/DELETE is not permitted.');
END trg_emh_audit_log_ro;
/

-- Messages under legal hold can never be physically deleted.
CREATE OR REPLACE TRIGGER trg_emh_messages_bd
  BEFORE DELETE ON emh_messages
  FOR EACH ROW
BEGIN
  IF :old.legal_hold = 'Y' THEN
    RAISE_APPLICATION_ERROR(-20901, 'Message ' || NVL(:old.ref_no, TO_CHAR(:old.message_id))
                                    || ' is under legal hold and cannot be deleted.');
  END IF;
END trg_emh_messages_bd;
/

-- A signature is evidence: it can be removed only with its message (retention purge cascades),
-- never changed. A changed row would also fail verification, this makes it impossible in the first place.
CREATE OR REPLACE TRIGGER trg_emh_signatures_ro
  BEFORE UPDATE ON emh_signatures
BEGIN
  RAISE_APPLICATION_ERROR(-20900, 'EMH_SIGNATURES cannot be changed: signatures are evidence.');
END trg_emh_signatures_ro;
/
