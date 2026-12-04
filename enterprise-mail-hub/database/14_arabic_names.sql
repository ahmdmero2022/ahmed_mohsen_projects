--------------------------------------------------------------------------------
-- EMH - 14_arabic_names.sql   Arabic display values for reference and demo data.
--
-- Fresh install: install.sql runs it after 10_seed_data.sql.
-- Existing installation (upgrade), as EMH: run this script (it adds any missing *_AR
--   columns first), then packages/emh_util_pkg.pks and .pkb, then 05_views.sql. In
--   05_views.sql only the views change: ORA-12006 / ORA-00955 for the materialized
--   view and its index, which already exist, can be ignored.
-- Safe to run again: it only adds missing columns and overwrites the Arabic values.
--
-- The file is UTF-8. Run SQL*Plus / SQLcl with a UTF-8 client character set, e.g.
--   export NLS_LANG=AMERICAN_AMERICA.AL32UTF8
-- The first block stops the script if the Arabic text would arrive garbled.
--------------------------------------------------------------------------------
SET DEFINE OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
  v_literal VARCHAR2(10) := 'ع';
BEGIN
  IF v_literal IS NULL OR v_literal <> UNISTR('\0639') THEN
    RAISE_APPLICATION_ERROR(-20999, 'Client character set is not UTF-8: set NLS_LANG=AMERICAN_AMERICA.AL32UTF8 and run again.');
  END IF;
END;
/

-- 1. Columns (only those missing)
DECLARE
  PROCEDURE add_col (p_table VARCHAR2, p_column VARCHAR2, p_type VARCHAR2) IS
    v_count PLS_INTEGER;
  BEGIN
    SELECT COUNT(*) INTO v_count FROM user_tab_columns
     WHERE table_name = UPPER(p_table) AND column_name = UPPER(p_column);
    IF v_count = 0 THEN
      EXECUTE IMMEDIATE 'ALTER TABLE ' || p_table || ' ADD (' || p_column || ' ' || p_type || ')';
    END IF;
  END;
BEGIN
  add_col('emh_roles', 'role_name_ar', 'VARCHAR2(100)');
  add_col('emh_roles', 'description_ar', 'VARCHAR2(400)');
  add_col('emh_classifications', 'class_name_ar', 'VARCHAR2(100)');
  add_col('emh_mail_categories', 'category_name_ar', 'VARCHAR2(100)');
  add_col('emh_settings', 'description_ar', 'VARCHAR2(400)');
  add_col('emh_departments', 'dept_name_ar', 'VARCHAR2(150)');
  add_col('emh_employees', 'full_name_ar', 'VARCHAR2(200)');
  add_col('emh_employees', 'job_title_ar', 'VARCHAR2(150)');
  add_col('emh_distribution_lists', 'list_name_ar', 'VARCHAR2(150)');
  add_col('emh_distribution_lists', 'description_ar', 'VARCHAR2(400)');
  add_col('emh_projects', 'project_name_ar', 'VARCHAR2(200)');
  add_col('emh_projects', 'description_ar', 'VARCHAR2(4000)');
  add_col('emh_operations', 'operation_name_ar', 'VARCHAR2(200)');
  add_col('emh_operations', 'description_ar', 'VARCHAR2(4000)');
  add_col('emh_dlp_rules', 'rule_name_ar', 'VARCHAR2(150)');
  add_col('emh_dlp_rules', 'description_ar', 'VARCHAR2(400)');
END;
/

-- 2. Reference data (every environment)
UPDATE emh_roles SET role_name_ar = 'مدير النظام', description_ar = 'صلاحية كاملة على الإعدادات، ويملك ضمنياً جميع الأدوار' WHERE role_code = 'ADMIN';
UPDATE emh_roles SET role_name_ar = 'مسؤول الحوكمة', description_ar = 'يعتمد البريد المصنّف، ويراجع نتائج منع تسرّب البيانات، ويدير الحجز القانوني' WHERE role_code = 'GOV_OFFICER';
UPDATE emh_roles SET role_name_ar = 'مدقّق', description_ar = 'اطلاع فقط على بيانات البريد وسجل التدقيق والتقارير' WHERE role_code = 'AUDITOR';
UPDATE emh_roles SET role_name_ar = 'محلل مكتب إدارة المشاريع', description_ar = 'يدير جميع المشاريع وتقارير مراسلات المحفظة' WHERE role_code = 'PMO';
UPDATE emh_roles SET role_name_ar = 'مدير مباشر', description_ar = 'يتابع لوحات مهل الفريق والتصعيدات' WHERE role_code = 'MANAGER';
UPDATE emh_roles SET role_name_ar = 'موظف', description_ar = 'مستخدم بريد عادي' WHERE role_code = 'USER';
UPDATE emh_classifications SET class_name_ar = 'عام' WHERE class_code = 'PUBLIC';
UPDATE emh_classifications SET class_name_ar = 'داخلي' WHERE class_code = 'INTERNAL';
UPDATE emh_classifications SET class_name_ar = 'سري' WHERE class_code = 'CONFIDENTIAL';
UPDATE emh_classifications SET class_name_ar = 'مقيَّد' WHERE class_code = 'RESTRICTED';
UPDATE emh_mail_categories SET category_name_ar = 'للعلم' WHERE category_code = 'INFO';
UPDATE emh_mail_categories SET category_name_ar = 'طلب' WHERE category_code = 'REQUEST';
UPDATE emh_mail_categories SET category_name_ar = 'طلب موافقة' WHERE category_code = 'APPROVAL';
UPDATE emh_mail_categories SET category_name_ar = 'سجل قرار' WHERE category_code = 'DECISION';
UPDATE emh_mail_categories SET category_name_ar = 'مشكلة' WHERE category_code = 'ISSUE';
UPDATE emh_mail_categories SET category_name_ar = 'مخاطرة' WHERE category_code = 'RISK';
UPDATE emh_mail_categories SET category_name_ar = 'طلب تغيير' WHERE category_code = 'CHANGE_REQUEST';
UPDATE emh_settings SET description_ar = 'الرابط المستخدم في تنبيهات البريد الإلكتروني' WHERE setting_key = 'APP_URL';
UPDATE emh_settings SET description_ar = 'Y = إرسال تنبيهات البريد الإلكتروني عبر APEX_MAIL' WHERE setting_key = 'SMTP_ENABLED';
UPDATE emh_settings SET description_ar = 'عنوان مرسل تنبيهات البريد الإلكتروني' WHERE setting_key = 'SMTP_FROM';
UPDATE emh_settings SET description_ar = 'عدد المستلمين الذي يُشترط عنده الاعتماد' WHERE setting_key = 'BROADCAST_THRESHOLD';
UPDATE emh_settings SET description_ar = 'الحد الأقصى لحجم المرفق' WHERE setting_key = 'MAX_ATTACHMENT_MB';
UPDATE emh_settings SET description_ar = 'امتدادات المرفقات المسموح بها' WHERE setting_key = 'ALLOWED_FILE_EXT';
UPDATE emh_settings SET description_ar = 'Y = إجراء ما بعد تسجيل الدخول يستدعي أيضاً حزمة المصادقة المؤسسية' WHERE setting_key = 'USE_AUTH_PKG';
UPDATE emh_dlp_rules SET rule_name_ar = 'رقم بطاقة دفع', description_ar = 'أرقام من 13 إلى 16 خانة بنمط فيزا وماستركارد وأمريكان إكسبريس' WHERE rule_name = 'Payment card number';
UPDATE emh_dlp_rules SET rule_name_ar = 'رقم الحساب المصرفي الدولي (IBAN)', description_ar = 'أرقام الحسابات المصرفية الدولية' WHERE rule_name = 'IBAN';
UPDATE emh_dlp_rules SET rule_name_ar = 'إفشاء كلمة مرور', description_ar = 'بيانات دخول مكتوبة بنص واضح' WHERE rule_name = 'Password disclosure';
UPDATE emh_dlp_rules SET rule_name_ar = 'معلومات الرواتب', description_ar = 'تفاصيل التعويضات' WHERE rule_name = 'Salary information';
UPDATE emh_dlp_rules SET rule_name_ar = 'سعر مناقصة أو عطاء', description_ar = 'قيم عطاءات حساسة تجارياً' WHERE rule_name = 'Tender / bid price';
COMMIT;

-- 3. Demo organisation (DEV / TEST / TRAINING); rows that do not exist are skipped
UPDATE emh_departments SET dept_name_ar = 'المكتب التنفيذي' WHERE dept_code = 'EXEC';
UPDATE emh_departments SET dept_name_ar = 'مكتب إدارة المشاريع' WHERE dept_code = 'PMO';
UPDATE emh_departments SET dept_name_ar = 'تقنية المعلومات' WHERE dept_code = 'IT';
UPDATE emh_departments SET dept_name_ar = 'المالية' WHERE dept_code = 'FIN';
UPDATE emh_departments SET dept_name_ar = 'المشتريات' WHERE dept_code = 'PROC';
UPDATE emh_departments SET dept_name_ar = 'الموارد البشرية' WHERE dept_code = 'HR';
UPDATE emh_departments SET dept_name_ar = 'الشؤون القانونية والامتثال' WHERE dept_code = 'LEGAL';
UPDATE emh_departments SET dept_name_ar = 'عمليات المصنع' WHERE dept_code = 'OPS';
UPDATE emh_employees SET full_name_ar = 'سارة خليل', job_title_ar = 'الرئيس التنفيذي للعمليات' WHERE username = 'SARA.KHALIL';
UPDATE emh_employees SET full_name_ar = 'عمر فاروق', job_title_ar = 'مدير مكتب إدارة المشاريع' WHERE username = 'OMAR.FAROUK';
UPDATE emh_employees SET full_name_ar = 'لينا منصور', job_title_ar = 'مدير مشاريع أول' WHERE username = 'LINA.MANSOUR';
UPDATE emh_employees SET full_name_ar = 'يوسف نبيل', job_title_ar = 'مدير تقنية المعلومات' WHERE username = 'YOUSSEF.NABIL';
UPDATE emh_employees SET full_name_ar = 'مايا سعيد', job_title_ar = 'كبير مهندسي الحلول' WHERE username = 'MAYA.SAID';
UPDATE emh_employees SET full_name_ar = 'كريم عادل', job_title_ar = 'المدير المالي' WHERE username = 'KARIM.ADEL';
UPDATE emh_employees SET full_name_ar = 'طارق زكي', job_title_ar = 'رئيس المشتريات' WHERE username = 'TAREK.ZAKI';
UPDATE emh_employees SET full_name_ar = 'نور حمدي', job_title_ar = 'أخصائي مشتريات' WHERE username = 'NOUR.HAMDI';
UPDATE emh_employees SET full_name_ar = 'هالة رمزي', job_title_ar = 'مدير الموارد البشرية' WHERE username = 'HALA.RAMZY';
UPDATE emh_employees SET full_name_ar = 'رامي عزيز', job_title_ar = 'رئيس الامتثال' WHERE username = 'RAMI.AZIZ';
UPDATE emh_employees SET full_name_ar = 'دينا فؤاد', job_title_ar = 'مدقق داخلي' WHERE username = 'DINA.FOUAD';
UPDATE emh_employees SET full_name_ar = 'أمير صالح', job_title_ar = 'مدير العمليات' WHERE username = 'AMIR.SALEH';
UPDATE emh_employees SET full_name_ar = 'ليلى كمال', job_title_ar = 'مهندس موقع' WHERE username = 'LAYLA.KAMAL';
UPDATE emh_employees SET full_name_ar = 'مسؤول نظام البريد', job_title_ar = 'مدير النظام' WHERE username = 'EMH_ADMIN';
UPDATE emh_projects SET project_name_ar = 'الانتقال إلى Oracle ERP السحابي', description_ar = 'نقل المالية والمشتريات والموارد البشرية من نظام EBS القديم إلى Oracle Fusion.' WHERE project_code = 'ERP-26';
UPDATE emh_projects SET project_name_ar = 'نقل مركز البيانات', description_ar = 'نقل مركز البيانات الرئيسي إلى المنشأة الجديدة من الفئة الثالثة (Tier-III).' WHERE project_code = 'DCR-26';
UPDATE emh_projects SET project_name_ar = 'تطوير السلامة في المصنع', description_ar = 'تطوير أنظمة إطفاء الحريق وكشف الغاز للخطوط من 1 إلى 4.' WHERE project_code = 'HSE-27';
UPDATE emh_projects SET project_name_ar = 'بوابة الخدمة الذاتية للموظفين', description_ar = 'بوابة مبنية على APEX للإجازات والخطابات وكشوف الرواتب.' WHERE project_code = 'ESS-26';
UPDATE emh_projects SET project_name_ar = 'بوابة الموردين - المرحلة الثانية', description_ar = 'تسجيل الموردين والمناقصات الإلكترونية.' WHERE project_code = 'VND-27';
UPDATE emh_operations SET operation_name_ar = 'دورة أوامر الشراء للربع الرابع', description_ar = 'إصدار أوامر الشراء الفصلية ومتابعة الموردين.' WHERE operation_code = 'OP-PO-CYCLE';
UPDATE emh_operations SET operation_name_ar = 'الإقفال المالي الشهري', description_ar = 'إقفال نهاية الشهر والمستحقات والتسويات.' WHERE operation_code = 'OP-MCLOSE';
UPDATE emh_operations SET operation_name_ar = 'التجربة الثالثة لترحيل بيانات ERP', description_ar = 'التجربة الثالثة لتحويل البيانات الرئيسية.' WHERE operation_code = 'OP-DATAMIG';
UPDATE emh_operations SET operation_name_ar = 'الصيانة الوقائية للخط 2', description_ar = 'نافذة صيانة مجدولة أثناء التوقف.' WHERE operation_code = 'OP-PLANTMNT';
UPDATE emh_operations SET operation_name_ar = 'حملة توظيف المهندسين', description_ar = 'توظيف 6 مهندسين لعمليات المصنع.' WHERE operation_code = 'OP-RECRUIT';
UPDATE emh_operations SET operation_name_ar = 'مراجعة عقد نظام الإطفاء', description_ar = 'مراجعة قانونية لعقد مورّد الصحة والسلامة.' WHERE operation_code = 'OP-CONTRACT';
UPDATE emh_distribution_lists SET list_name_ar = 'اللجنة التوجيهية لنظام ERP', description_ar = 'رعاة وقادة برنامج ERP' WHERE list_name = 'ERP Steering Committee';
UPDATE emh_distribution_lists SET list_name_ar = 'جميع المديرين', description_ar = 'جميع المديرين المباشرين' WHERE list_name = 'All Managers';
COMMIT;
