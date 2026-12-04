--------------------------------------------------------------------------------
-- EMH - 10_seed_data.sql
-- Part A: reference data (required in every environment).
-- Part B: demo organisation + mail traffic (DEV/TEST/TRAINING only).
--         Demo mail is created through the real package API, so loading it
--         also exercises the business rules.
--------------------------------------------------------------------------------
SET DEFINE OFF

-------------------------------------------------------------- A. REFERENCE --
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('ADMIN',       'System Administrator', 'Full configuration access; implicitly holds every role');
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('GOV_OFFICER', 'Governance Officer',   'Approves classified mail, reviews DLP findings, manages legal holds');
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('AUDITOR',     'Auditor',              'Read-only access to all mail metadata, audit trail and reports');
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('PMO',         'PMO Analyst',          'Manages all projects and portfolio communication reports');
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('MANAGER',     'Line Manager',         'Sees team SLA dashboards and escalations');
INSERT INTO emh_roles (role_code, role_name, description) VALUES ('USER',        'Employee',             'Standard mailbox user');

INSERT INTO emh_classifications (class_code, class_name, sort_order, requires_approval, retention_days, allow_forward, allow_attachments, badge_color) VALUES ('PUBLIC',       'Public',       1, 'N', 1095, 'Y', 'Y', 'green');
INSERT INTO emh_classifications (class_code, class_name, sort_order, requires_approval, retention_days, allow_forward, allow_attachments, badge_color) VALUES ('INTERNAL',     'Internal',     2, 'N', 1825, 'Y', 'Y', 'blue');
INSERT INTO emh_classifications (class_code, class_name, sort_order, requires_approval, retention_days, allow_forward, allow_attachments, badge_color) VALUES ('CONFIDENTIAL', 'Confidential', 3, 'Y', 2555, 'Y', 'Y', 'amber');
INSERT INTO emh_classifications (class_code, class_name, sort_order, requires_approval, retention_days, allow_forward, allow_attachments, badge_color) VALUES ('RESTRICTED',   'Restricted',   4, 'Y', 3650, 'N', 'N', 'red');

INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('INFO',           'Information',      NULL, 'fa-info-circle');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('REQUEST',        'Request',          48,   'fa-hand-paper-o');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('APPROVAL',       'Approval Request', 24,   'fa-check-circle-o');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('DECISION',       'Decision Record',  NULL, 'fa-gavel');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('ISSUE',          'Issue',            24,   'fa-exclamation-triangle');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('RISK',           'Risk',             24,   'fa-shield');
INSERT INTO emh_mail_categories (category_code, category_name, default_sla_hours, icon_css) VALUES ('CHANGE_REQUEST', 'Change Request',   72,   'fa-exchange');
-- A decision record and a change request are the document itself: the mail cannot go without it
UPDATE emh_mail_categories SET main_document_required = 'Y' WHERE category_code IN ('DECISION','CHANGE_REQUEST');

INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('APP_URL', 'https://apex.company.local/ords/r/emh/mail-hub', 'Link used in e-mail alerts');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('SMTP_ENABLED', 'N', 'Y = send e-mail alerts through APEX_MAIL');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('SMTP_FROM', 'emh-no-reply@company.local', 'Sender address of e-mail alerts');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('BROADCAST_THRESHOLD', '25', 'Recipients count from which approval is required');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('MAX_ATTACHMENT_MB', '20', 'Maximum attachment size');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('ALLOWED_FILE_EXT', 'pdf,docx,xlsx,pptx,png,jpg,jpeg,txt,csv,zip,msg', 'Attachment extension allow-list');
INSERT INTO emh_settings (setting_key, setting_value, description) VALUES ('USE_AUTH_PKG', 'N', 'Y = post-auth also calls AUTH.PKG_SECURITY.POST_AUTH');

-- NOTE: Oracle regular expressions are POSIX ERE - "\b" word boundaries are NOT
-- supported; use (^|[^[:alnum:]]) ... ([^[:alnum:]]|$) instead.
INSERT INTO emh_dlp_rules (rule_name, description, match_pattern, applies_to, rule_action, severity, created_by, created_on)
VALUES ('Payment card number', 'Visa/Master/Amex style 13-16 digit numbers', '(^|[^[:alnum:]])([0-9]{4}[- ]?){3}[0-9]{1,4}([^[:alnum:]]|$)', 'BOTH', 'BLOCK', 'CRITICAL', 'SEED', SYSDATE);
INSERT INTO emh_dlp_rules (rule_name, description, match_pattern, applies_to, rule_action, severity, created_by, created_on)
VALUES ('IBAN', 'International bank account numbers', '(^|[^[:alnum:]])[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}([^[:alnum:]]|$)', 'BODY', 'REQUIRE_APPROVAL', 'HIGH', 'SEED', SYSDATE);
INSERT INTO emh_dlp_rules (rule_name, description, match_pattern, applies_to, rule_action, severity, created_by, created_on)
VALUES ('Password disclosure', 'Credentials shared in clear text', '(password|passwd|pwd)[[:space:]]*[:=]', 'BOTH', 'BLOCK', 'CRITICAL', 'SEED', SYSDATE);
INSERT INTO emh_dlp_rules (rule_name, description, match_pattern, applies_to, rule_action, severity, created_by, created_on)
VALUES ('Salary information', 'Compensation details', '(salary|payroll|bonus amount)', 'BOTH', 'REQUIRE_APPROVAL', 'MEDIUM', 'SEED', SYSDATE);
INSERT INTO emh_dlp_rules (rule_name, description, match_pattern, applies_to, rule_action, severity, created_by, created_on)
VALUES ('Tender / bid price', 'Commercially sensitive bid values', '(bid price|tender value)', 'BOTH', 'WARN', 'MEDIUM', 'SEED', SYSDATE);
COMMIT;

------------------------------------------------------------------ B. DEMO --
-- Temporary lookup helpers (schema-level so they can be used inside SQL);
-- dropped at the end of this script.
CREATE OR REPLACE FUNCTION emh_seed_dept_id (p_code VARCHAR2) RETURN NUMBER IS v NUMBER;
BEGIN SELECT dept_id INTO v FROM emh_departments WHERE dept_code = p_code; RETURN v; END;
/
CREATE OR REPLACE FUNCTION emh_seed_emp_id (p_user VARCHAR2) RETURN NUMBER IS v NUMBER;
BEGIN SELECT emp_id INTO v FROM emh_employees WHERE username = p_user; RETURN v; END;
/
DECLARE
  PROCEDURE dept (p_code VARCHAR2, p_name VARCHAR2) IS
  BEGIN
    INSERT INTO emh_departments (dept_code, dept_name, created_by, created_on) VALUES (p_code, p_name, 'SEED', SYSDATE);
  END;
  PROCEDURE emp (p_user VARCHAR2, p_name VARCHAR2, p_title VARCHAR2, p_dept VARCHAR2, p_mgr VARCHAR2, p_roles VARCHAR2) IS
    v_id NUMBER;
  BEGIN
    INSERT INTO emh_employees (username, full_name, email, job_title, dept_id, manager_emp_id, created_by, created_on)
    VALUES (p_user, p_name, LOWER(p_user) || '@company.local', p_title, emh_seed_dept_id(p_dept),
            CASE WHEN p_mgr IS NOT NULL THEN emh_seed_emp_id(p_mgr) END, 'SEED', SYSDATE)
    RETURNING emp_id INTO v_id;
    FOR r IN (SELECT REGEXP_SUBSTR(p_roles || ',USER', '[^,]+', 1, LEVEL) AS role_code FROM dual
              CONNECT BY LEVEL <= REGEXP_COUNT(p_roles || ',USER', '[^,]+')) LOOP
      MERGE INTO emh_employee_roles t USING (SELECT v_id e, r.role_code c FROM dual) s
         ON (t.emp_id = s.e AND t.role_code = s.c)
       WHEN NOT MATCHED THEN INSERT (emp_id, role_code) VALUES (s.e, s.c);
    END LOOP;
  END;
BEGIN
  dept('EXEC',  'Executive Office');
  dept('PMO',   'Project Management Office');
  dept('IT',    'Information Technology');
  dept('FIN',   'Finance');
  dept('PROC',  'Procurement');
  dept('HR',    'Human Resources');
  dept('LEGAL', 'Legal & Compliance');
  dept('OPS',   'Plant Operations');

  emp('SARA.KHALIL',   'Sara Khalil',   'Chief Operating Officer',          'EXEC',  NULL,          'MANAGER');
  emp('OMAR.FAROUK',   'Omar Farouk',   'PMO Director',                     'PMO',   'SARA.KHALIL', 'PMO,MANAGER');
  emp('LINA.MANSOUR',  'Lina Mansour',  'Senior Project Manager',           'PMO',   'OMAR.FAROUK', '');
  emp('YOUSSEF.NABIL', 'Youssef Nabil', 'IT Director',                      'IT',    'SARA.KHALIL', 'MANAGER');
  emp('MAYA.SAID',     'Maya Said',     'Lead Solutions Architect',         'IT',    'YOUSSEF.NABIL', '');
  emp('KARIM.ADEL',    'Karim Adel',    'Finance Manager',                  'FIN',   'SARA.KHALIL', 'MANAGER');
  emp('TAREK.ZAKI',    'Tarek Zaki',    'Head of Procurement',              'PROC',  'SARA.KHALIL', 'MANAGER');
  emp('NOUR.HAMDI',    'Nour Hamdi',    'Procurement Specialist',           'PROC',  'TAREK.ZAKI',  '');
  emp('HALA.RAMZY',    'Hala Ramzy',    'HR Manager',                       'HR',    'SARA.KHALIL', 'MANAGER');
  emp('RAMI.AZIZ',     'Rami Aziz',     'Chief Compliance Officer',         'LEGAL', 'SARA.KHALIL', 'GOV_OFFICER,MANAGER');
  emp('DINA.FOUAD',    'Dina Fouad',    'Internal Auditor',                 'LEGAL', 'RAMI.AZIZ',   'AUDITOR');
  emp('AMIR.SALEH',    'Amir Saleh',    'Operations Manager',               'OPS',   'SARA.KHALIL', 'MANAGER');
  emp('LAYLA.KAMAL',   'Layla Kamal',   'Site Engineer',                    'OPS',   'AMIR.SALEH',  '');
  emp('EMH_ADMIN',     'EMH Administrator', 'System Administrator',         'IT',    'YOUSSEF.NABIL', 'ADMIN');

  UPDATE emh_departments d SET head_emp_id = (SELECT emp_id FROM emh_employees e WHERE e.username =
    DECODE(d.dept_code, 'EXEC','SARA.KHALIL','PMO','OMAR.FAROUK','IT','YOUSSEF.NABIL','FIN','KARIM.ADEL',
                        'PROC','TAREK.ZAKI','HR','HALA.RAMZY','LEGAL','RAMI.AZIZ','OPS','AMIR.SALEH'));
  -- Omar delegates approvals to Lina while travelling (demonstrates delegation)
  UPDATE emh_employees
     SET delegate_emp_id = (SELECT emp_id FROM emh_employees WHERE username = 'LINA.MANSOUR')
   WHERE username = 'OMAR.FAROUK';

  INSERT INTO emh_projects (project_code, project_name, description, dept_id, pm_emp_id, sponsor_emp_id, status, health, priority, start_date, end_date, budget_amount, progress_pct)
  VALUES ('ERP-26', 'Oracle ERP Cloud Migration', 'Migrate finance, procurement and HR from legacy EBS to Oracle Fusion.', emh_seed_dept_id('PMO'), emh_seed_emp_id('LINA.MANSOUR'), emh_seed_emp_id('SARA.KHALIL'), 'ACTIVE', 'AMBER', 'CRITICAL', DATE '2026-03-01', DATE '2027-06-30', 2450000, 46);
  INSERT INTO emh_projects (project_code, project_name, description, dept_id, pm_emp_id, sponsor_emp_id, status, health, priority, start_date, end_date, budget_amount, progress_pct)
  VALUES ('DCR-26', 'Data Center Relocation', 'Move primary data center to the new Tier-III facility.', emh_seed_dept_id('IT'), emh_seed_emp_id('YOUSSEF.NABIL'), emh_seed_emp_id('SARA.KHALIL'), 'ACTIVE', 'GREEN', 'HIGH', DATE '2026-05-15', DATE '2027-01-31', 980000, 71);
  INSERT INTO emh_projects (project_code, project_name, description, dept_id, pm_emp_id, sponsor_emp_id, status, health, priority, start_date, end_date, budget_amount, progress_pct)
  VALUES ('HSE-27', 'Plant Safety Upgrade', 'Fire suppression and gas detection upgrade for lines 1-4.', emh_seed_dept_id('OPS'), emh_seed_emp_id('AMIR.SALEH'), emh_seed_emp_id('SARA.KHALIL'), 'ACTIVE', 'RED', 'HIGH', DATE '2026-08-01', DATE '2027-04-30', 640000, 28);
  INSERT INTO emh_projects (project_code, project_name, description, dept_id, pm_emp_id, sponsor_emp_id, status, health, priority, start_date, end_date, budget_amount, progress_pct)
  VALUES ('ESS-26', 'Employee Self-Service Portal', 'APEX-based portal for leave, letters and payslips.', emh_seed_dept_id('IT'), emh_seed_emp_id('MAYA.SAID'), emh_seed_emp_id('HALA.RAMZY'), 'ACTIVE', 'GREEN', 'MEDIUM', DATE '2026-06-01', DATE '2026-12-20', 180000, 88);
  INSERT INTO emh_projects (project_code, project_name, description, dept_id, pm_emp_id, sponsor_emp_id, status, health, priority, start_date, end_date, budget_amount, progress_pct)
  VALUES ('VND-27', 'Vendor Portal Phase 2', 'Supplier onboarding and e-tendering.', emh_seed_dept_id('PROC'), emh_seed_emp_id('TAREK.ZAKI'), emh_seed_emp_id('KARIM.ADEL'), 'PLANNED', 'GREEN', 'MEDIUM', DATE '2027-01-15', DATE '2027-09-30', 320000, 0);

  -- Project teams
  FOR m IN (SELECT 'ERP-26' p, 'LINA.MANSOUR' u, 'PM' r FROM dual UNION ALL
            SELECT 'ERP-26', 'KARIM.ADEL', 'LEAD' FROM dual UNION ALL
            SELECT 'ERP-26', 'MAYA.SAID', 'MEMBER' FROM dual UNION ALL
            SELECT 'ERP-26', 'NOUR.HAMDI', 'MEMBER' FROM dual UNION ALL
            SELECT 'ERP-26', 'HALA.RAMZY', 'STAKEHOLDER' FROM dual UNION ALL
            SELECT 'ERP-26', 'OMAR.FAROUK', 'OBSERVER' FROM dual UNION ALL
            SELECT 'DCR-26', 'YOUSSEF.NABIL', 'PM' FROM dual UNION ALL
            SELECT 'DCR-26', 'MAYA.SAID', 'LEAD' FROM dual UNION ALL
            SELECT 'DCR-26', 'TAREK.ZAKI', 'STAKEHOLDER' FROM dual UNION ALL
            SELECT 'HSE-27', 'AMIR.SALEH', 'PM' FROM dual UNION ALL
            SELECT 'HSE-27', 'LAYLA.KAMAL', 'LEAD' FROM dual UNION ALL
            SELECT 'HSE-27', 'RAMI.AZIZ', 'STAKEHOLDER' FROM dual UNION ALL
            SELECT 'HSE-27', 'NOUR.HAMDI', 'MEMBER' FROM dual UNION ALL
            SELECT 'ESS-26', 'MAYA.SAID', 'PM' FROM dual UNION ALL
            SELECT 'ESS-26', 'HALA.RAMZY', 'LEAD' FROM dual UNION ALL
            SELECT 'VND-27', 'TAREK.ZAKI', 'PM' FROM dual UNION ALL
            SELECT 'VND-27', 'NOUR.HAMDI', 'LEAD' FROM dual) LOOP
    INSERT INTO emh_project_members (project_id, emp_id, member_role)
    SELECT project_id, emh_seed_emp_id(m.u), m.r FROM emh_projects WHERE project_code = m.p;
  END LOOP;

  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-PO-CYCLE', 'Purchase Order Cycle Q4', 'PROCUREMENT', 'Quarterly PO issuance and vendor follow-up.', emh_seed_dept_id('PROC'), emh_seed_emp_id('NOUR.HAMDI'), NULL, 'IN_PROGRESS', 24);
  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-MCLOSE', 'Monthly Financial Close', 'FINANCE', 'Month-end close, accruals and reconciliations.', emh_seed_dept_id('FIN'), emh_seed_emp_id('KARIM.ADEL'), NULL, 'IN_PROGRESS', 12);
  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-DATAMIG', 'ERP Data Migration Mock-3', 'IT', 'Third mock conversion of master data.', emh_seed_dept_id('IT'), emh_seed_emp_id('MAYA.SAID'), (SELECT project_id FROM emh_projects WHERE project_code = 'ERP-26'), 'IN_PROGRESS', 24);
  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-PLANTMNT', 'Line 2 Preventive Maintenance', 'MAINTENANCE', 'Scheduled shutdown maintenance window.', emh_seed_dept_id('OPS'), emh_seed_emp_id('LAYLA.KAMAL'), NULL, 'OPEN', 8);
  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-RECRUIT', 'Engineering Recruitment Drive', 'HR', 'Hiring 6 engineers for plant operations.', emh_seed_dept_id('HR'), emh_seed_emp_id('HALA.RAMZY'), NULL, 'IN_PROGRESS', 72);
  INSERT INTO emh_operations (operation_code, operation_name, operation_type, description, dept_id, owner_emp_id, project_id, status, sla_hours)
  VALUES ('OP-CONTRACT', 'Fire System Contract Review', 'LEGAL', 'Legal review of the HSE supplier contract.', emh_seed_dept_id('LEGAL'), emh_seed_emp_id('RAMI.AZIZ'), (SELECT project_id FROM emh_projects WHERE project_code = 'HSE-27'), 'BLOCKED', 48);

  INSERT INTO emh_distribution_lists (list_name, description, owner_emp_id, is_public)
  VALUES ('ERP Steering Committee', 'Sponsors and leads of the ERP programme', emh_seed_emp_id('LINA.MANSOUR'), 'Y');
  INSERT INTO emh_distribution_lists (list_name, description, owner_emp_id, is_public)
  VALUES ('All Managers', 'Every line manager', emh_seed_emp_id('SARA.KHALIL'), 'Y');
  INSERT INTO emh_distribution_list_members (list_id, emp_id)
  SELECT l.list_id, e.emp_id FROM emh_distribution_lists l, emh_employees e
   WHERE l.list_name = 'ERP Steering Committee' AND e.username IN ('SARA.KHALIL','OMAR.FAROUK','KARIM.ADEL','MAYA.SAID','HALA.RAMZY');
  INSERT INTO emh_distribution_list_members (list_id, emp_id)
  SELECT l.list_id, er.emp_id FROM emh_distribution_lists l, emh_employee_roles er
   WHERE l.list_name = 'All Managers' AND er.role_code = 'MANAGER';
  COMMIT;
END;
/

-- Demo mail traffic, created through the package API.
DECLARE
  v_id    NUMBER;
  v_res   VARCHAR2(30);
  v_reply NUMBER;
  v_task  NUMBER;
  v_assignee NUMBER;

  FUNCTION ids (p_users VARCHAR2) RETURN VARCHAR2 IS v VARCHAR2(4000);
  BEGIN
    SELECT LISTAGG(emp_id, ':') WITHIN GROUP (ORDER BY emp_id) INTO v
      FROM emh_employees WHERE INSTR(',' || p_users || ',', ',' || username || ',') > 0;
    RETURN v;
  END;
  FUNCTION proj (p_code VARCHAR2) RETURN NUMBER IS v NUMBER;
  BEGIN IF p_code IS NULL THEN RETURN NULL; END IF;
    SELECT project_id INTO v FROM emh_projects WHERE project_code = p_code; RETURN v; END;
  FUNCTION op (p_code VARCHAR2) RETURN NUMBER IS v NUMBER;
  BEGIN IF p_code IS NULL THEN RETURN NULL; END IF;
    SELECT operation_id INTO v FROM emh_operations WHERE operation_code = p_code; RETURN v; END;

  -- A one-page PDF (title band + lines of text), small but valid, for the demo attachments.
  FUNCTION demo_pdf (p_title VARCHAR2, p_lines VARCHAR2) RETURN BLOB IS
    TYPE t_objs IS TABLE OF VARCHAR2(8000) INDEX BY PLS_INTEGER;
    o      t_objs;
    v_doc  VARCHAR2(32767) := '%PDF-1.4' || CHR(10);
    v_xref VARCHAR2(4000);
    v_cs   VARCHAR2(8000);
    v_y    PLS_INTEGER := 740;
    v_line VARCHAR2(400);
    i      PLS_INTEGER := 1;
    FUNCTION esc (p VARCHAR2) RETURN VARCHAR2 IS
    BEGIN RETURN REPLACE(REPLACE(REPLACE(p, '\', '\\'), '(', '\('), ')', '\)'); END;
  BEGIN
    v_cs := '0.141 0.263 0.612 rg 0 772 595 70 re f 0.788 0.635 0.153 rg 0 768 595 4 re f'
         || ' BT 1 1 1 rg /F1 18 Tf 40 800 Td (' || esc(p_title) || ') Tj ET'
         || ' BT 1 1 1 rg /F2 9 Tf 40 782 Td (Enterprise Mail Hub - demo document) Tj ET';
    LOOP
      v_line := REGEXP_SUBSTR(p_lines, '[^|]+', 1, i);
      EXIT WHEN v_line IS NULL;
      v_cs := v_cs || ' BT 0.1 0.1 0.15 rg /F2 11 Tf 40 ' || v_y || ' Td (' || esc(v_line) || ') Tj ET';
      v_y := v_y - 18; i := i + 1;
    END LOOP;
    o(1) := '<< /Type /Catalog /Pages 2 0 R >>';
    o(2) := '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
    o(3) := '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>';
    o(4) := '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>';
    o(5) := '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>';
    o(6) := '<< /Length ' || LENGTHB(v_cs) || ' >>' || CHR(10) || 'stream' || CHR(10) || v_cs || CHR(10) || 'endstream';
    v_xref := 'xref' || CHR(10) || '0 7' || CHR(10) || '0000000000 65535 f ' || CHR(10);
    FOR k IN 1 .. 6 LOOP
      v_xref := v_xref || LPAD(LENGTHB(v_doc), 10, '0') || ' 00000 n ' || CHR(10);
      v_doc  := v_doc || k || ' 0 obj' || CHR(10) || o(k) || CHR(10) || 'endobj' || CHR(10);
    END LOOP;
    v_doc := v_doc || v_xref || 'trailer' || CHR(10) || '<< /Size 7 /Root 1 0 R >>' || CHR(10)
          || 'startxref' || CHR(10) || LENGTHB(v_doc) || CHR(10) || '%%EOF';
    RETURN TO_BLOB(UTL_RAW.cast_to_raw(v_doc));
  END;

  -- Attaches demo files to a draft: p_files is "name.ext|line|line" entries separated by ";".
  -- .pdf files get demo_pdf, .csv files their lines as rows.
  PROCEDURE attach (p_msg NUMBER, p_files VARCHAR2, p_role VARCHAR2) IS
    v_entry VARCHAR2(4000);
    v_name  VARCHAR2(200);
    v_rest  VARCHAR2(4000);
    v_att   NUMBER;
  BEGIN
    FOR k IN 1 .. NVL(REGEXP_COUNT(p_files, '[^;]+'), 0) LOOP
      v_entry := REGEXP_SUBSTR(p_files, '[^;]+', 1, k);
      v_name  := REGEXP_SUBSTR(v_entry, '[^|]+', 1, 1);
      v_rest  := SUBSTR(v_entry, LENGTH(v_name) + 2);
      IF LOWER(v_name) LIKE '%.pdf' THEN
        v_att := emh_mail_pkg.add_attachment(p_msg, v_name, 'application/pdf', demo_pdf(REGEXP_REPLACE(v_name, '\.pdf$', ''), v_rest), p_role);
      ELSE
        v_att := emh_mail_pkg.add_attachment(p_msg, v_name, 'text/csv',
                   TO_BLOB(UTL_RAW.cast_to_raw(REPLACE(v_rest, '|', CHR(13) || CHR(10)) || CHR(13) || CHR(10))), p_role);
      END IF;
    END LOOP;
  END;

  FUNCTION mail (p_from VARCHAR2, p_to VARCHAR2, p_subject VARCHAR2, p_body VARCHAR2,
                 p_class VARCHAR2 DEFAULT 'INTERNAL', p_cat VARCHAR2 DEFAULT 'INFO',
                 p_proj VARCHAR2 DEFAULT NULL, p_op VARCHAR2 DEFAULT NULL,
                 p_prio VARCHAR2 DEFAULT 'NORMAL', p_resp VARCHAR2 DEFAULT 'N',
                 p_cc VARCHAR2 DEFAULT NULL, p_days_ago NUMBER DEFAULT 0,
                 p_main VARCHAR2 DEFAULT NULL, p_extra VARCHAR2 DEFAULT NULL,
                 p_sign VARCHAR2 DEFAULT 'N') RETURN NUMBER IS
    v_msg NUMBER;
  BEGIN
    emh_util_pkg.set_acting_user(p_from);
    v_msg := emh_mail_pkg.create_draft(p_subject, '<p>' || p_body || '</p>', p_prio, p_class, p_cat,
                                       proj(p_proj), op(p_op), p_resp, NULL);
    emh_mail_pkg.set_recipients(v_msg, ids(p_to), ids(p_cc));
    attach(v_msg, p_main, 'MAIN');
    attach(v_msg, p_extra, 'ADDITIONAL');
    IF p_sign = 'Y' THEN emh_mail_pkg.set_sign_on_send(v_msg, 'Y'); END IF;
    v_res := emh_mail_pkg.send_message(v_msg);
    -- Back-date demo traffic so dashboards show a realistic 60-day history.
    IF p_days_ago > 0 THEN
      UPDATE emh_messages
         SET sent_on = sent_on - p_days_ago, response_due_on = response_due_on - p_days_ago,
             created_on = created_on - p_days_ago
       WHERE message_id = v_msg;
      UPDATE emh_message_recipients SET delivered_on = delivered_on - p_days_ago WHERE message_id = v_msg;
      UPDATE emh_approvals SET requested_on = requested_on - p_days_ago WHERE message_id = v_msg;
      -- The sent date is part of what a seal covers: seal the back-dated message again.
      DELETE FROM emh_signatures WHERE message_id = v_msg;
      emh_sign_pkg.seal_on_release(v_msg);
    END IF;
    RETURN v_msg;
  END;
BEGIN
  DBMS_RANDOM.seed(20261203);

  -- 60 days of routine project/operations traffic
  FOR d IN REVERSE 1 .. 60 LOOP
    v_id := mail('LINA.MANSOUR', 'MAYA.SAID,KARIM.ADEL', 'ERP-26 daily stand-up notes - day ' || (61 - d),
                 'Summary of blockers and progress for the data migration and finance workstreams.',
                 'INTERNAL', 'INFO', 'ERP-26', NULL, 'NORMAL', 'N', 'OMAR.FAROUK', d);
    IF MOD(d, 3) = 0 THEN
      v_id := mail('NOUR.HAMDI', 'TAREK.ZAKI', 'PO approval request batch ' || (61 - d),
                   'Please review the attached purchase orders for the Q4 cycle.',
                   'INTERNAL', 'REQUEST', NULL, 'OP-PO-CYCLE', 'NORMAL', 'Y', NULL, d,
                   'PO-batch-' || (61 - d) || '.pdf|Purchase order batch ' || (61 - d) || ' - Q4 cycle|Orders: 12   Total: 418,250.00 AED|Buyer: Procurement Operations|Approval needed from the finance controller.',
                   'PO-batch-' || (61 - d) || '-lines.csv|po_no,vendor,amount_aed|PO-' || (7000 + d) || ',Gulf Industrial Supply,58200.00|PO-' || (7100 + d) || ',Delta Instruments,23950.00|PO-' || (7200 + d) || ',Nile Fasteners,4100.00');
    END IF;
    IF MOD(d, 4) = 0 THEN
      v_id := mail('YOUSSEF.NABIL', 'MAYA.SAID,TAREK.ZAKI', 'DCR-26 cut-over rehearsal ' || (61 - d),
                   'Rehearsal checklist and rollback plan for the next migration wave.',
                   'INTERNAL', 'REQUEST', 'DCR-26', NULL, 'HIGH', 'Y', NULL, d,
                   'Cutover-rehearsal-' || (61 - d) || '.pdf|Cut-over rehearsal ' || (61 - d) || ' - checklist|1. Freeze source tables at 22:00|2. Run delta extract and load|3. Reconcile row counts and balances|4. Go / no-go call at 02:00|Rollback: restore snapshot and reopen the legacy system.',
                   'Cutover-runbook-' || (61 - d) || '.csv|step,owner,start,minutes|Freeze source tables,DBA team,22:00,15|Delta extract and load,Migration team,22:15,120|Reconcile counts and balances,Finance,00:15,60|Go / no-go call,Youssef Nabil,02:00,15',
                   CASE WHEN MOD(d, 8) = 0 THEN 'Y' ELSE 'N' END);
    END IF;
    IF MOD(d, 5) = 0 THEN
      v_id := mail('AMIR.SALEH', 'LAYLA.KAMAL,NOUR.HAMDI', 'HSE-27 site issue log ' || (61 - d),
                   'Gas detector calibration failures reported on line 3; supplier visit required.',
                   'INTERNAL', 'ISSUE', 'HSE-27', 'OP-PLANTMNT', 'URGENT', 'Y', 'RAMI.AZIZ', d,
                   NULL, 'Line3-detector-log-' || (61 - d) || '.csv|detector,reading_ppm,status|GD-301,0,OK|GD-302,41,FAIL|GD-303,0,OK|GD-304,38,FAIL');
    END IF;
    IF MOD(d, 7) = 0 THEN
      v_id := mail('KARIM.ADEL', 'SARA.KHALIL', 'Month-end close status ' || (61 - d),
                   'Accruals posted; intercompany reconciliation pending two entities.',
                   'INTERNAL', 'INFO', NULL, 'OP-MCLOSE', 'NORMAL', 'N', NULL, d);
    END IF;
    IF MOD(d, 6) = 0 THEN
      v_id := mail('HALA.RAMZY', 'AMIR.SALEH', 'Candidate shortlist - plant engineers ' || (61 - d),
                   'Please confirm interview slots for the shortlisted candidates.',
                   'INTERNAL', 'REQUEST', NULL, 'OP-RECRUIT', 'NORMAL', 'Y', NULL, d);
    END IF;
  END LOOP;

  -- Read most delivered mail (realistic open rates), keep the last 3 days unread
  UPDATE emh_message_recipients
     SET read_on = delivered_on + DBMS_RANDOM.value(0.02, 0.8)
   WHERE delivered_on < SYSDATE - 3
     AND DBMS_RANDOM.value < 0.85;

  -- Some recipients replied (closes their pending responses)
  FOR r IN (SELECT r.message_id, e.username
              FROM emh_message_recipients r
              JOIN emh_messages  m ON m.message_id = r.message_id
              JOIN emh_employees e ON e.emp_id = r.emp_id
             WHERE r.response_status = 'PENDING' AND m.sent_on < SYSDATE - 2
               AND MOD(r.message_id, 3) <> 0) LOOP
    emh_util_pkg.set_acting_user(r.username);
    v_reply := emh_mail_pkg.reply(r.message_id);
    emh_mail_pkg.update_draft(v_reply, NULL, '<p>Done - see my comments inline.</p>', 'NORMAL', 'INTERNAL', 'INFO',
                              NULL, NULL, 'N', NULL);
    -- keep the thread's project/operation link
    UPDATE emh_messages SET (project_id, operation_id) = (SELECT project_id, operation_id FROM emh_messages WHERE message_id = r.message_id),
                            subject = (SELECT 'RE: ' || subject FROM emh_messages WHERE message_id = r.message_id)
     WHERE message_id = v_reply;
    v_res := emh_mail_pkg.send_message(v_reply);
    UPDATE emh_message_recipients x
       SET responded_on = (SELECT m.sent_on + DBMS_RANDOM.value(0.1, 3) FROM emh_messages m WHERE m.message_id = x.message_id)
     WHERE x.message_id = r.message_id AND x.response_status = 'RESPONDED';
    UPDATE emh_messages SET sent_on = (SELECT sent_on + 1 FROM emh_messages WHERE message_id = r.message_id)
     WHERE message_id = v_reply AND sent_on > SYSDATE - 1/24;
    UPDATE emh_message_recipients SET delivered_on = (SELECT sent_on FROM emh_messages WHERE message_id = v_reply),
                                      read_on = (SELECT sent_on + 0.1 FROM emh_messages WHERE message_id = v_reply)
     WHERE message_id = v_reply;
  END LOOP;

  -- Governance scenarios (today)
  v_id := mail('KARIM.ADEL', 'SARA.KHALIL,OMAR.FAROUK', 'FY27 budget envelope - board draft',
               'Confidential draft of the FY27 capex envelope for board review.', 'CONFIDENTIAL', 'DECISION', 'ERP-26', NULL, 'HIGH',
               'N', NULL, 0,
               'FY27-capex-envelope-board-draft.pdf|FY27 capex envelope - board draft|Total envelope: 186.4 M AED|ERP-26 programme: 42.0 M AED|Plant maintenance: 61.7 M AED|HSE upgrades: 18.9 M AED|Draft for board review - not for circulation.',
               'FY27-capex-by-department.csv|department,capex_m_aed|Finance,12.4|Operations,96.3|IT,44.1|HSE,18.9|HR,14.7', 'Y');
  v_id := mail('HALA.RAMZY', 'SARA.KHALIL', 'Salary adjustment proposal 2027',
               'Proposed salary bands and payroll impact for the 2027 cycle.', 'INTERNAL', 'APPROVAL', NULL, 'OP-RECRUIT', 'HIGH', 'Y',
               NULL, 0, 'Salary-bands-2027.pdf|Salary bands 2027 - proposal|Band A: 9,000 - 14,000 AED|Band B: 14,000 - 22,000 AED|Band C: 22,000 - 35,000 AED|Payroll impact: +4.6 percent');
  v_id := mail('NOUR.HAMDI', 'TAREK.ZAKI', 'Vendor bank details update',
               'Vendor requested payment to IBAN AE070331234567890123456 from next cycle.', 'INTERNAL', 'REQUEST', NULL, 'OP-PO-CYCLE', 'NORMAL', 'Y',
               p_main => 'Vendor-bank-change-form.pdf|Vendor bank details change form|Vendor: Gulf Industrial Supply|Requested by: vendor finance office|Effective: next payment cycle|Call-back check: pending',
               p_sign => 'Y');
  v_id := mail('MAYA.SAID', 'YOUSSEF.NABIL', 'Temporary access to staging DB',
               'Use user stg_admin, password: Winter2026! until the vault is ready.', 'INTERNAL', 'INFO', 'DCR-26');
  v_id := mail('LAYLA.KAMAL', 'AMIR.SALEH,RAMI.AZIZ', 'Incident report - line 3 gas leak (near miss)',
               'Restricted incident report. Root cause analysis attached for legal review.', 'RESTRICTED', 'RISK', 'HSE-27', 'OP-CONTRACT', 'URGENT', 'Y');

  -- One approval rejected (returns to sender for rework)
  emh_util_pkg.set_acting_user('SARA.KHALIL');
  FOR a IN (SELECT approval_id FROM emh_approvals ap JOIN emh_messages m ON m.message_id = ap.message_id
             WHERE m.subject LIKE 'Salary adjustment%' AND ap.decision = 'PENDING') LOOP
    emh_gov_pkg.reject(a.approval_id, 'Please remove individual figures and share bands only.');
  END LOOP;

  -- Action items raised from mail
  FOR t IN (SELECT m.message_id, e.username, ROWNUM rn
              FROM emh_messages m JOIN emh_employees e ON e.emp_id = m.sender_emp_id
             WHERE m.category_code IN ('ISSUE','REQUEST') AND m.status = 'SENT' AND m.parent_message_id IS NULL
               AND m.sent_on > SYSDATE - 30 AND ROWNUM <= 14) LOOP
    emh_util_pkg.set_acting_user(t.username);
    SELECT MIN(emp_id) INTO v_assignee
      FROM emh_message_recipients WHERE message_id = t.message_id AND recipient_type = 'TO';
    v_task := emh_ops_pkg.create_task_from_message(t.message_id, v_assignee, NULL, TRUNC(SYSDATE) + MOD(t.rn, 9));
    IF MOD(t.rn, 4) = 0 THEN
      UPDATE emh_tasks SET status = 'DONE', completed_on = SYSDATE WHERE task_id = v_task;
    ELSIF MOD(t.rn, 4) = 1 THEN
      UPDATE emh_tasks SET status = 'IN_PROGRESS' WHERE task_id = v_task;
    END IF;
  END LOOP;

  -- Flag overdue responses + escalate (also commits)
  emh_util_pkg.set_acting_user('EMH_ADMIN');
  emh_gov_pkg.escalate_overdue;

  -- Legal hold on the incident thread
  emh_util_pkg.set_acting_user('RAMI.AZIZ');
  FOR h IN (SELECT message_id FROM emh_messages WHERE subject LIKE 'Incident report%') LOOP
    emh_gov_pkg.set_legal_hold(h.message_id, 'Y', 'Potential regulatory investigation (HSE-27)');
  END LOOP;

  emh_util_pkg.set_acting_user(NULL);
  COMMIT;
END;
/

BEGIN
  DBMS_MVIEW.refresh('MV_EMH_DAILY_VOLUME', 'C');
END;
/

DROP FUNCTION emh_seed_dept_id;
DROP FUNCTION emh_seed_emp_id;
