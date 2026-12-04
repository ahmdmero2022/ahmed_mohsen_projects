--------------------------------------------------------------------------------
-- EMH - 15_main_attachment.sql
-- Upgrade for an existing installation: main document and additional attachments.
--   * EMH_ATTACHMENTS.ATTACHMENT_ROLE  MAIN | ADDITIONAL (existing files become ADDITIONAL)
--   * at most one MAIN per message (unique index UX_EMH_ATTACHMENTS_MAIN)
--   * EMH_MAIL_CATEGORIES.MAIN_DOCUMENT_REQUIRED (DECISION and CHANGE_REQUEST set to Y)
-- A new installation gets all of this from 01_tables.sql, 02_indexes.sql and 10_seed_data.sql.
-- Safe to run more than once. Run as EMH, then in this order:
--   1. this script
--   2. packages/emh_mail_pkg.pks and packages/emh_mail_pkg.pkb
--   3. 05_views.sql (ORA-12006 / ORA-00955 for the materialized view and its index can be ignored)
--------------------------------------------------------------------------------
SET DEFINE OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
  PROCEDURE run_if (p_missing IN BOOLEAN, p_sql IN VARCHAR2) IS
  BEGIN
    IF p_missing THEN EXECUTE IMMEDIATE p_sql; END IF;
  END;
  FUNCTION col_missing (p_table VARCHAR2, p_col VARCHAR2) RETURN BOOLEAN IS
    n PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO n FROM user_tab_columns WHERE table_name = p_table AND column_name = p_col;
    RETURN n = 0;
  END;
  FUNCTION obj_missing (p_type VARCHAR2, p_name VARCHAR2) RETURN BOOLEAN IS
    n PLS_INTEGER;
  BEGIN
    IF p_type = 'CONSTRAINT' THEN
      SELECT COUNT(*) INTO n FROM user_constraints WHERE constraint_name = p_name;
    ELSE
      SELECT COUNT(*) INTO n FROM user_indexes WHERE index_name = p_name;
    END IF;
    RETURN n = 0;
  END;
BEGIN
  run_if(col_missing('EMH_ATTACHMENTS', 'ATTACHMENT_ROLE'),
         'ALTER TABLE emh_attachments ADD (attachment_role VARCHAR2(10) DEFAULT ''ADDITIONAL'' NOT NULL)');
  run_if(obj_missing('CONSTRAINT', 'CK_EMH_ATTACHMENTS_ROLE'),
         'ALTER TABLE emh_attachments ADD CONSTRAINT ck_emh_attachments_role CHECK (attachment_role IN (''MAIN'',''ADDITIONAL''))');
  run_if(obj_missing('INDEX', 'UX_EMH_ATTACHMENTS_MAIN'),
         'CREATE UNIQUE INDEX ux_emh_attachments_main ON emh_attachments (CASE WHEN attachment_role = ''MAIN'' THEN message_id END)');
  run_if(col_missing('EMH_MAIL_CATEGORIES', 'MAIN_DOCUMENT_REQUIRED'),
         'ALTER TABLE emh_mail_categories ADD (main_document_required VARCHAR2(1) DEFAULT ''N'' NOT NULL)');
  run_if(obj_missing('CONSTRAINT', 'CK_EMH_CAT_MAIN_DOC'),
         'ALTER TABLE emh_mail_categories ADD CONSTRAINT ck_emh_cat_main_doc CHECK (main_document_required IN (''Y'',''N''))');
END;
/

UPDATE emh_mail_categories SET main_document_required = 'Y'
 WHERE category_code IN ('DECISION', 'CHANGE_REQUEST') AND main_document_required = 'N';
COMMIT;

PROMPT 15_main_attachment.sql done. Now recompile emh_mail_pkg and re-run 05_views.sql.
