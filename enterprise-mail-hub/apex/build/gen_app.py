"""Generate the Enterprise Mail Hub APEX 24.1 application.

Input : a shell export of the app created by the APEX create-app wizard API
        (Universal Theme 42, login page, authentication) - see build_app.sh.
Output: the shell export with the EMH shared components and pages merged in,
        written in the wwv_flow_imp / wwv_flow_imp_page format of APEX 24.1.
        That file is imported into APEX and re-exported with apex_export, so the
        delivered f200.sql is produced by APEX itself.

Usage: python3 gen_app.py <shell_export.sql> <templates.json> <out.sql> [api_args.json]
"""
import json, re, sys, oracledb
import os
def env(name, default=None):
    """Connection settings come from the environment, so no password is kept in the code."""
    v = os.environ.get(name, default)
    if not v:
        raise SystemExit(f"Set {name} (see README, 'Test credentials').")
    return v

SHELL, TPL, OUT = sys.argv[1:4]
T = json.load(open(TPL))
DB = dict(user=env('EMH_DB_USER', 'emh'), password=env('EMH_DB_PASSWORD'), dsn=env('EMH_DSN', 'localhost:1522/FREEPDB1'))

# ----------------------------------------------------------------- helpers
class Raw(str):
    """A value written as-is (not quoted)."""

_next = [9100000000000000]
def nid():
    _next[0] += 7
    return _next[0]

def ID(n):
    return Raw(f'wwv_flow_imp.id({n})')

# ---- translation markers (Arabic interface)
# In SQL or PL/SQL source:  tr('English text')  ->  apex_lang.message('EMH_<KEY>')
#                           trc(code_expression)  ->  apex_lang.message('EMH_C_' || code_expression)
# The English and Arabic texts are written as Text Messages (shared components); Arabic comes from
# translations_ar.json. Declarative text (labels, headings, region titles) is translated through
# the APEX translation repository instead - see apex_translate.py.
import hashlib
I18N = {}                                  # message key -> English text
JS_MESSAGES = set()                        # message keys the browser needs (apex.lang.getMessage)
def _key(en):
    slug = re.sub(r'[^A-Z0-9]+', '_', en.upper()).strip('_')[:40].rstrip('_')
    key = 'EMH_' + slug
    if I18N.get(key, en) != en:            # same slug, different text
        key += '_' + hashlib.md5(en.encode()).hexdigest()[:4].upper()
    I18N[key] = en
    return key
_TR, _TRC = re.compile(r"(?<![\w.])tr\('((?:[^']|'')*)'"), re.compile(r"(?<![\w.])trc\(")
def i18n(s):
    s = _TR.sub(lambda m: "apex_lang.message('" + _key(m.group(1).replace("''", "'")) + "'", s)
    return _TRC.sub("apex_lang.message('EMH_C_' || ", s)

def uni(s):
    """A non-ASCII (Arabic) literal as unistr(), so the export stays ASCII and imports the same under any NLS_LANG."""
    return "unistr('" + ''.join(c if 32 <= ord(c) < 127 and c not in "\\'" else
                                 "''" if c == "'" else '\\%04X' % ord(c) for c in s) + "')"

def lit(s):
    s = i18n(str(s))
    if not s.isascii() and '\n' not in s:
        return uni(s)
    if '\n' not in s and len(s) < 3500:
        return "'" + s.replace("'", "''") + "'"
    lines = s.strip('\n').split('\n')
    out = []
    for l in lines:
        while len(l) > 3000:              # keep each array element well below 4000 bytes
            out.append(l[:3000]); l = l[3000:]
        out.append(l)
    return 'wwv_flow_string.join(wwv_flow_t_varchar2(\n' + ',\n'.join("'" + l.replace("'", "''") + "'" for l in out) + '))'

def val(v):
    if isinstance(v, Raw): return str(v)
    if isinstance(v, bool): return 'true' if v else 'false'
    if isinstance(v, (int, float)): return str(v)
    return lit(v)

API = json.load(open(sys.argv[4])) if len(sys.argv) > 4 else {}
BAD = []
def call(api, **p):
    if api in API:
        A = API[api]
        bad = [k for k, v in p.items() if v is not None and (k.lower() not in A
               or (isinstance(v, bool) != (A[k.lower()] in ('PL/SQL BOOLEAN', 'BOOLEAN'))))]
        if bad: BAD.append((api, bad))
    parts = [f"{k}=>{val(v)}" for k, v in p.items() if v is not None]
    return api + '(\n ' + '\n,'.join(parts) + '\n);'

def attrs(**kv):
    """Region plug-in attributes as APEX 24.1 exports them."""
    pairs = ',\n'.join(f"  '{k}', {lit(v)}" for k, v in sorted(kv.items()))
    return Raw('wwv_flow_t_plugin_attributes(wwv_flow_t_varchar2(\n' + pairs + ')).to_clob')

def tpl(kind, name):
    return ID(T[kind][name])

_cx = oracledb.connect(**DB)
def describe(sql):
    """Column names and APEX column types of a query (binds -> NULL, no rows fetched)."""
    c = _cx.cursor()
    sql = i18n(sql)
    nolit = re.sub(r"'[^']*'", "''", sql)
    binds = {}
    for b in re.findall(r'(?<![\w:]):([A-Za-z]\w*)', nolit):
        binds.setdefault(b.upper(), None)
    c.execute(f'select * from ({sql}) where 1 = 0', binds)
    res = []
    for d in c.description:
        t = d[1]
        typ = ('NUMBER' if t in (oracledb.DB_TYPE_NUMBER, oracledb.DB_TYPE_BINARY_DOUBLE) else
               'DATE' if t in (oracledb.DB_TYPE_DATE, oracledb.DB_TYPE_TIMESTAMP, oracledb.DB_TYPE_TIMESTAMP_TZ, oracledb.DB_TYPE_TIMESTAMP_LTZ) else
               'CLOB' if t == oracledb.DB_TYPE_CLOB else 'STRING')
        res.append((d[0], typ))
    return res

# Columns that hold stored codes: reports show their label in the session language (see Page.chip_labels)
CODE_COLUMNS = {'PRIORITY', 'CLASS_CODE', 'CATEGORY_CODE', 'STATUS', 'MESSAGE_STATUS', 'ACTION_TAKEN', 'RULE_ACTION',
                'SEVERITY', 'APPLIES_TO', 'EVENT_TYPE', 'ENTITY_TYPE', 'OPERATION_TYPE', 'MEMBER_ROLE', 'HEALTH',
                'DECISION', 'REVIEW_STATUS', 'RESPONSE_STATUS', 'SLA_RESULT', 'ACTIVE_FLAG', 'REQUIRES_APPROVAL',
                'ALLOW_FORWARD', 'ALLOW_ATTACHMENTS', 'OUT_OF_OFFICE', 'IS_OVERDUE', 'LEGAL_HOLD', 'RECIPIENT_TYPE',
                'ENABLED', 'STATE', 'REASON_CODE', 'MAIN_DOCUMENT_REQUIRED'}

def heading(col):
    special = {'REF_NO': 'Reference', 'CLASS_CODE': 'Classification', 'PCT': '%', 'SLA_RESULT': 'SLA result',
               'DEPT_NAME': 'Department', 'EMP_ID': 'Employee ID', 'IS_OVERDUE': 'Overdue', 'MAIL_30D': 'Mail (30 days)',
               'PM_NAME': 'Project manager', 'ON_TIME_PCT': 'On time %', 'AVG_HOURS': 'Average hours',
               'DEFAULT_SLA_HOURS': 'Standard reply time (hours)'}
    return special.get(col, col.replace('_', ' ').capitalize().replace(' id', ' ID'))

# template shortcuts
P_STD, P_LEFT, P_MODAL = tpl('Page', 'Standard'), tpl('Page', 'Left Side Column'), tpl('Page', 'Modal Dialog')
R_STD, R_BLANK, R_IR, R_CARDS, R_BTN, R_HERO = (tpl('Region', n) for n in
    ('Standard', 'Blank with Attributes', 'Interactive Report', 'Cards Container', 'Buttons Container', 'Hero'))
RPT_STD, RPT_TIMELINE = tpl('Report', 'Standard'), tpl('Report', 'Timeline')
B_TEXT, B_ICON = tpl('Button', 'Text'), tpl('Button', 'Text with Icon')
L_OPT, L_REQ = tpl('Item Label', 'Optional - Above'), tpl('Item Label', 'Required - Above')
LT_LINKS = tpl('List', 'Links List')

# ================================================================= SHARED
shared = []          # (prompt, body) blocks inserted before the pages
def block(prompt, *calls):
    shared.append(f'prompt --application/{prompt}\nbegin\n' + '\n'.join(calls) + '\nend;\n/')

# ---- application items
items = []
for name, prot, comment in [('G_EMP_ID', 'I', 'Employee id of the signed-in user. Set only by emh_security_pkg.post_auth.'),
                            ('G_EMP_NAME', 'I', 'Display name of the signed-in user.'),
                            ('G_DEPT_ID', 'I', 'Department of the signed-in user.'),
                            ('G_ATTACHMENT_ID', 'S', 'Attachment requested by the EMH_DOWNLOAD process.'),
                            ('G_INLINE', 'S', 'Y = EMH_DOWNLOAD shows the file in the browser (PDF and images only) instead of downloading it.'),
                            ('G_LANG_CHOSEN', 'I', 'Language picked on the sign-in page (ar or en); saved as the preference after sign-in.'),
                            ('G_NOTIF_UNREAD', 'I', 'Unread notifications of the signed-in user (navigation bar badge); empty when none.')]:
    items.append(call('wwv_flow_imp_shared.create_flow_item', p_id=ID(nid()), p_name=name, p_protection_level=prot,
                      p_item_comment=comment))
block('shared_components/logic/application_items', *items)
block('shared_components/logic/application_computations/g_notif_unread',
      call('wwv_flow_imp_shared.create_flow_computation', p_id=ID(nid()), p_computation_sequence=10,
           p_computation_item='G_NOTIF_UNREAD', p_computation_point='BEFORE_HEADER', p_computation_type='QUERY',
           p_computation_processed='REPLACE_EXISTING',
           p_computation="""select nullif(count(*), 0)
  from emh_notifications
 where emp_id = :G_EMP_ID
   and is_read = 'N'""",
           p_compute_when_type='ITEM_IS_NOT_NULL', p_compute_when='G_EMP_ID'))

# ---- authorization schemes
AUTHZ = {}
def authz(name, plsql, msg="You don't have access to this page."):
    i = nid(); AUTHZ[name] = i
    block(f'shared_components/security/authorizations/{name.lower()}',
          call('wwv_flow_imp_shared.create_security_scheme', p_id=ID(i), p_name=name, p_scheme_type='NATIVE_FUNCTION_BODY',
               p_attribute_01=plsql, p_error_message=msg, p_caching='BY_USER_BY_SESSION'))
authz('IS_ADMIN', "return emh_security_pkg.is_authorized('ADMIN');")
authz('IS_GOV_OFFICER', "return emh_security_pkg.is_authorized('GOV_OFFICER');")
authz('IS_AUDITOR_OR_GOV', "return emh_security_pkg.is_authorized('AUDITOR') or emh_security_pkg.is_authorized('GOV_OFFICER');")
authz('IS_PMO', "return emh_security_pkg.is_authorized('PMO');")
authz('IS_MANAGER', "return emh_security_pkg.is_authorized('MANAGER');")

# ---- lists of values
def lov_sql(name, sql):
    block(f'shared_components/user_interface/lovs/{name.lower()}',
          call('wwv_flow_imp_shared.create_list_of_values', p_id=ID(nid()), p_lov_name=name, p_lov_query=sql,
               p_source_type='LEGACY_SQL', p_location='LOCAL'))
STATIC_LOVS = set()
def lov_static(name, pairs):
    c = [call('wwv_flow_imp_shared.create_list_of_values', p_id=ID(nid()), p_lov_name=name, p_location='STATIC')]
    for i, (d, r) in enumerate(pairs, 1):
        c.append(call('wwv_flow_imp_shared.create_static_lov_data', p_id=ID(nid()), p_lov_disp_sequence=i,
                      p_lov_disp_value=d, p_lov_return_value=r))
    block(f'shared_components/user_interface/lovs/{name.lower()}', *c)

lov_sql('LOV_EMPLOYEES', """select emh_util_pkg.loc(e.full_name, e.full_name_ar) || ' - ' || emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as d, e.emp_id as r
  from emh_employees e join emh_departments d on d.dept_id = e.dept_id
 where e.status = 'ACTIVE'
 order by 1""")
lov_sql('LOV_DISTRIBUTION_LISTS', """select emh_util_pkg.loc(list_name, list_name_ar) as d, list_id as r
  from emh_distribution_lists
 where is_public = 'Y' or owner_emp_id = :G_EMP_ID
 order by 1""")
lov_sql('LOV_CLASSIFICATIONS', 'select trc(class_code) as d, class_code as r from emh_classifications order by sort_order')
lov_sql('LOV_CATEGORIES', 'select trc(category_code) as d, category_code as r from emh_mail_categories order by 1')
lov_sql('LOV_DEPARTMENTS', 'select emh_util_pkg.loc(dept_name, dept_name_ar) as d, dept_id as r from emh_departments order by 1')
lov_sql('LOV_ROLES', 'select emh_util_pkg.loc(role_name, role_name_ar) as d, role_code as r from emh_roles order by 1')
lov_sql('LOV_MY_PROJECTS', """select p.project_code || ' - ' || emh_util_pkg.loc(p.project_name, p.project_name_ar) as d, p.project_id as r
  from emh_projects p
 where p.status in ('PLANNED','ACTIVE','ON_HOLD')
   and (   exists (select 1 from emh_project_members m where m.project_id = p.project_id and m.emp_id = :G_EMP_ID)
        or emh_util_pkg.has_role('PMO') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')
 order by p.project_code""")
lov_sql('LOV_ALL_PROJECTS', "select project_code || ' - ' || emh_util_pkg.loc(project_name, project_name_ar) as d, project_id as r from emh_projects order by project_code")
lov_sql('LOV_OPERATIONS', """select o.operation_code || ' - ' || emh_util_pkg.loc(o.operation_name, o.operation_name_ar) as d, o.operation_id as r
  from emh_operations o
 where o.status not in ('COMPLETED','CANCELLED')
 order by o.operation_code""")
lov_static('LOV_PRIORITY', [('Low', 'LOW'), ('Normal', 'NORMAL'), ('High', 'HIGH'), ('Urgent', 'URGENT')])
lov_static('LOV_TASK_STATUS', [('Open', 'OPEN'), ('In progress', 'IN_PROGRESS'), ('Blocked', 'BLOCKED'), ('Done', 'DONE'), ('Cancelled', 'CANCELLED')])
lov_static('LOV_REVIEW_STATUS', [('Open', 'OPEN'), ('Confirmed', 'CONFIRMED'), ('False positive', 'FALSE_POSITIVE'), ('Waived', 'WAIVED')])
lov_static('LOV_YES_NO', [('Yes', 'Y'), ('No', 'N')])
lov_static('LOV_DLP_ACTION', [('Warn', 'WARN'), ('Require approval', 'REQUIRE_APPROVAL'), ('Block', 'BLOCK')])
lov_static('LOV_SEVERITY', [('Low', 'LOW'), ('Medium', 'MEDIUM'), ('High', 'HIGH'), ('Critical', 'CRITICAL')])
lov_static('LOV_DLP_SCOPE', [('Subject and body', 'BOTH'), ('Subject', 'SUBJECT'), ('Body', 'BODY')])

# ---- report template: EMH Mail Row (named-column row template)
MAIL_ROW_TPL = nid()
block('shared_components/user_interface/templates/report/emh_mail_row',
      call('wwv_flow_imp_shared.create_row_template', p_id=ID(MAIL_ROW_TPL), p_row_template_name='EMH Mail Row',
           p_internal_name='EMH_MAIL_ROW',
           p_row_template1="""<li class="emh-mail-row #ROW_CSS#" data-class="#CLASS_CODE#" data-id="#MESSAGE_ID#" tabindex="0" role="button" aria-label="#SENDER_NAME#: #SUBJECT#">
  <span class="emh-mail-row__from">#SENDER_NAME#</span><span class="emh-mail-row__time">#DELIVERED_ON#</span>
  <span class="emh-mail-row__subject">#SUBJECT#</span>
  <span class="emh-mail-row__snippet">#SNIPPET#</span>
  <span class="emh-mail-row__meta">#CHIPS#</span>
</li>""",
           p_row_template_before_rows='<ul class="emh-mail-list" id="#REGION_STATIC_ID#_rows">',
           p_row_template_after_rows='</ul><div class="emh-mail-list__pager">#PAGINATION#</div>',
           p_row_template_type='NAMED_COLUMNS',
           p_row_template_display_cond1='0', p_row_template_display_cond2='0', p_row_template_display_cond3='0',
           p_row_template_display_cond4='0',
           p_next_page_template='<a href="#LINK#" class="t-Report-paginationLink">Next</a>',
           p_previous_page_template='<a href="#LINK#" class="t-Report-paginationLink">Previous</a>',
           p_theme_id=42, p_translate_this_template='N'))

# ---- custom authentication scheme for the house package (not current; see build guide)
block('shared_components/security/authentications/emh_custom_auth_pkg_security',
      call('wwv_flow_imp_shared.create_authentication', p_id=ID(nid()), p_name='EMH Custom (AUTH.Pkg_Security)',
           p_scheme_type='NATIVE_CUSTOM', p_attribute_03='auth.pkg_security.authenticate', p_attribute_05='N',
           p_invalid_session_type='LOGIN', p_post_auth_process='emh_security_pkg.post_auth',
           p_use_secure_cookie_yn='N', p_ras_mode=0,
           p_comments='Production scheme: requires the hardened AUTH.Pkg_Security.authenticate(p_username, p_password) function. Make it current after installing the package.'))

# ---- application process: attachment download with access check
block('shared_components/logic/application_processes/emh_download',
      call('wwv_flow_imp_shared.create_flow_process', p_id=ID(nid()), p_process_sequence=10, p_process_point='ON_DEMAND',
           p_process_type='NATIVE_PLSQL', p_process_name='EMH_DOWNLOAD', p_process_clob_language='PLSQL',
           p_process_sql_clob="""declare
  r        emh_attachments%rowtype;
  l_type   varchar2(100);
  l_inline boolean := false;
begin
  select * into r from emh_attachments where attachment_id = :G_ATTACHMENT_ID;
  if emh_security_pkg.can_view_message(r.message_id) = 'N' then
    emh_util_pkg.log_event('DOWNLOAD_DENIED', 'ATTACHMENT', r.attachment_id);
    raise_application_error(-20911, tr('Access denied.'));
  end if;
  -- In the viewer only PDF and images are shown in the browser, with a type taken from the
  -- extension (never the uploaded MIME type): an uploaded HTML or SVG file is never rendered.
  if :G_INLINE = 'Y' then
    l_type := case lower(regexp_substr(r.file_name, '\\.([[:alnum:]]+)$', 1, 1, null, 1))
                when 'pdf' then 'application/pdf' when 'png' then 'image/png'
                when 'jpg' then 'image/jpeg' when 'jpeg' then 'image/jpeg' end;
    l_inline := l_type is not null;
  end if;
  :G_INLINE := null;
  emh_util_pkg.log_event(case when l_inline then 'ATTACHMENT_PREVIEW' else 'ATTACHMENT_DOWNLOAD' end,
                         'ATTACHMENT', r.attachment_id, r.file_name);
  apex_http.download(p_blob => r.file_content, p_content_type => nvl(l_type, r.mime_type), p_filename => r.file_name,
                     p_is_inline => l_inline);
end;""", p_security_scheme='MUST_NOT_BE_PUBLIC_USER'))

# ---- language and theme (Arabic interface, dark theme)
block('shared_components/logic/application_processes/emh_set_language',
      call('wwv_flow_imp_shared.create_flow_process', p_id=ID(nid()), p_process_sequence=1, p_process_point='BEFORE_HEADER',
           p_process_type='NATIVE_PLSQL', p_process_name='EMH_SET_LANGUAGE', p_process_clob_language='PLSQL',
           p_process_sql_clob="""declare
  l_lang varchar2(2) := case :REQUEST when 'EMH_LANG_AR' then 'ar' else 'en' end;
begin
  apex_util.set_session_lang(l_lang);
  if :APP_USER <> 'nobody' then
    apex_util.set_preference(p_preference => 'EMH_LANGUAGE', p_value => l_lang);   -- remembered for the next sign-in
  else
    apex_util.set_session_state('G_LANG_CHOSEN', l_lang);                          -- saved by EMH_RESTORE_LANGUAGE
  end if;
  apex_util.redirect_url(apex_page.get_url(p_page => :APP_PAGE_ID));                 -- reload in the new language
end;""", p_process_when_type='REQUEST_IN_CONDITION', p_process_when='EMH_LANG_AR,EMH_LANG_EN'))
block('shared_components/logic/application_processes/emh_restore_language',
      call('wwv_flow_imp_shared.create_flow_process', p_id=ID(nid()), p_process_sequence=2, p_process_point='AFTER_LOGIN',
           p_process_type='NATIVE_PLSQL', p_process_name='EMH_RESTORE_LANGUAGE', p_process_clob_language='PLSQL',
           p_process_sql_clob="""declare
  l_chosen varchar2(10) := :G_LANG_CHOSEN;                            -- picked on the sign-in page, if any
  l_saved  varchar2(10) := apex_util.get_preference('EMH_LANGUAGE');
begin
  if l_chosen in ('ar', 'en') then
    apex_util.set_preference(p_preference => 'EMH_LANGUAGE', p_value => l_chosen);
  elsif l_saved in ('ar', 'en') then
    apex_util.set_session_lang(l_saved);
  end if;
end;"""))
block('shared_components/logic/application_processes/emh_set_theme',
      call('wwv_flow_imp_shared.create_flow_process', p_id=ID(nid()), p_process_sequence=3, p_process_point='ON_DEMAND',
           p_process_type='NATIVE_PLSQL', p_process_name='EMH_SET_THEME', p_process_clob_language='PLSQL',
           p_process_sql_clob="""declare
  l_name varchar2(30) := case apex_application.g_x01 when 'DARK' then 'Vita - Dark' else 'Vita' end;
  l_id   number;
begin
  select theme_style_id into l_id
    from apex_application_theme_styles
   where application_id = :APP_ID and theme_number = 42 and name = l_name;
  apex_theme.set_user_style(p_application_id => :APP_ID, p_user => :APP_USER, p_theme_number => 42, p_id => l_id);
  apex_theme.set_session_style(p_theme_number => 42, p_name => l_name);
  apex_json.open_object; apex_json.write('style', l_name); apex_json.close_object;
end;""", p_security_scheme='MUST_NOT_BE_PUBLIC_USER'))

# ---- static application files (theme CSS, JS, fonts) embedded as hex, as APEX exports them
import os, binascii
STATIC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'static')
for rel, mime in [('emh-theme.css', 'text/css'), ('emh-app.js', 'application/javascript')] + \
        [('fonts/' + f, 'font/woff2') for f in sorted(os.listdir(os.path.join(STATIC, 'fonts'))) if f.endswith('.woff2')] + \
        [('icons/' + f, 'image/png') for f in sorted(os.listdir(os.path.join(STATIC, 'icons'))) if f.endswith('.png')]:
    data = binascii.hexlify(open(os.path.join(STATIC, rel), 'rb').read()).decode().upper()
    chunks = [data[i:i + 200] for i in range(0, len(data), 200)]
    lines = ['wwv_flow_imp.g_varchar2_table := wwv_flow_imp.empty_varchar2_table;']
    lines += [f"wwv_flow_imp.g_varchar2_table({i}) := '{c}';" for i, c in enumerate(chunks, 1)]
    lines.append(call('wwv_flow_imp_shared.create_app_static_file', p_id=ID(nid()), p_file_name=rel, p_mime_type=mime,
                      p_file_charset='utf-8' if mime.startswith(('text', 'application')) else None,
                      p_file_content=Raw('wwv_flow_imp.varchar2_to_blob(wwv_flow_imp.g_varchar2_table)')))
    block('shared_components/files/' + rel.replace('/', '_').replace('-', '_').replace('.', '_'), *lines)

# ---- navigation menu (replaces the wizard's empty list)
NAV_MENU_ID = T['_nav_menu']; NAV_BAR_ID = T['_nav_bar']
nav = [call('wwv_flow_imp_shared.create_list', p_id=ID(NAV_MENU_ID), p_name='Navigation Menu', p_list_status='PUBLIC')]
for seq, (label, page, icon, scheme, current) in enumerate([
        ('Dashboard', 1, 'fa-dashboard', None, '1'),
        ('Mailbox', 2, 'fa-inbox', None, '2,3'),
        ('Compose', 4, 'fa-pencil-square-o', None, '4'),
        ('Approvals', 30, 'fa-check-square-o', None, '30,31'),
        ('Tasks', 20, 'fa-tasks', None, '20,21,22'),
        ('Projects', 10, 'fa-folder-open-o', None, '10,11'),
        ('Operations', 15, 'fa-cogs', None, '15,16'),
        ('Governance', 40, 'fa-shield', 'IS_GOV_OFFICER', '40,41,42,43,44,45,46,47,48'),
        ('Audit trail', 50, 'fa-history', 'IS_AUDITOR_OR_GOV', '50'),
        ('Reports', 60, 'fa-bar-chart', None, '60,61,62'),
        ('Administration', 70, 'fa-wrench', 'IS_ADMIN', '70,71,72,73,74,75,76,77,78,79')], start=1):
    nav.append(call('wwv_flow_imp_shared.create_list_item', p_id=ID(item_id := nid()), p_list_item_display_sequence=seq * 10,
                    p_list_item_link_text=label, p_list_item_link_target=f'f?p=&APP_ID.:{page}:&APP_SESSION.::&DEBUG.:{"RP,4" if page == 4 else ""}::',
                    p_list_item_icon=icon, p_security_scheme=ID(AUTHZ[scheme]) if scheme else None,
                    p_list_item_current_type='COLON_DELIMITED_PAGE_LIST', p_list_item_current_for_pages=current))
    SUBMENU = {   # sub-entries, so each page of the section can be reached from the menu
        'Governance': [('Policy findings', 40, '40,44'), ('DLP rules', 41, '41,45'), ('Classifications', 42, '42,46'),
                       ('Mail categories', 47, '47,48'), ('Legal holds', 43, '43')],
        'Administration': [('Employees', 70, '70,71'), ('Departments', 72, '72,73'), ('Settings', 74, '74,75'),
                           ('Projects', 76, '76,77'), ('Roles', 78, '78'), ('Automations', 79, '79')]}
    for sseq, (slabel, spage, scurrent) in enumerate(SUBMENU.get(label, []), start=1):
        nav.append(call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=seq * 10 + sseq,
                        p_list_item_link_text=slabel, p_list_item_link_target=f'f?p=&APP_ID.:{spage}:&APP_SESSION.::&DEBUG.:::',
                        p_parent_list_item_id=ID(item_id), p_security_scheme=ID(AUTHZ[scheme]),
                        p_list_item_current_type='COLON_DELIMITED_PAGE_LIST', p_list_item_current_for_pages=scurrent))

NAV_BAR_ITEMS = [
    # language: one link is shown at a time; EMH_LANG_AR / EMH_LANG_EN are handled by the EMH_SET_LANGUAGE process
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=1,
         p_list_item_link_text='\u0627\u0644\u0639\u0631\u0628\u064a\u0629', p_list_item_link_target='f?p=&APP_ID.:&APP_PAGE_ID.:&APP_SESSION.:EMH_LANG_AR:&DEBUG.:::',
         p_list_item_icon='fa-language', p_list_text_02='emh-nav-lang',
         p_list_item_disp_cond_type='EXPRESSION', p_list_item_disp_condition="nvl(apex_util.get_session_lang, 'en') <> 'ar'", p_list_item_disp_condition2='PLSQL'),
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=2,
         p_list_item_link_text='English', p_list_item_link_target='f?p=&APP_ID.:&APP_PAGE_ID.:&APP_SESSION.:EMH_LANG_EN:&DEBUG.:::',
         p_list_item_icon='fa-language', p_list_text_02='emh-nav-lang',
         p_list_item_disp_cond_type='EXPRESSION', p_list_item_disp_condition="apex_util.get_session_lang = 'ar'", p_list_item_disp_condition2='PLSQL'),
    # theme: both buttons are rendered; CSS shows the one that switches away from the current theme
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=4,
         p_list_item_link_text='Dark theme', p_list_item_link_target="javascript:emh.toggleTheme('DARK');", p_list_item_icon='fa-moon-o',
         p_list_text_02='icon-only emh-nav-theme emh-nav-theme--dark', p_list_text_04='Dark theme'),
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=4,
         p_list_item_link_text='Light theme', p_list_item_link_target="javascript:emh.toggleTheme('LIGHT');", p_list_item_icon='fa-sun-o',
         p_list_text_02='icon-only emh-nav-theme emh-nav-theme--light', p_list_text_04='Light theme'),
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=3,
         p_list_item_link_text='Compose', p_list_item_link_target='f?p=&APP_ID.:4:&APP_SESSION.::&DEBUG.:RP,4::',
         p_list_item_icon='fa-pencil', p_list_text_02='emh-nav-compose',
         p_list_item_current_type='COLON_DELIMITED_PAGE_LIST', p_list_item_current_for_pages='4'),
    call('wwv_flow_imp_shared.create_list_item', p_id=ID(nid()), p_list_item_display_sequence=5,
         p_list_item_link_text='Notifications', p_list_item_link_target='f?p=&APP_ID.:5:&APP_SESSION.::&DEBUG.:RP,5::',
         p_list_item_icon='fa-bell-o', p_list_text_01='&G_NOTIF_UNREAD.', p_list_text_02='icon-only emh-nav-notif',
         p_list_text_04='Notifications',
         p_list_item_current_type='COLON_DELIMITED_PAGE_LIST', p_list_item_current_for_pages='5'),
]

# =================================================================== PAGES
pages = {}

class Page:
    def __init__(self, pid, name, title=None, template=None, mode=None, authz_name=None, alias=None,
                 css=None, js_onload=None, dialog_width=None, protection='C', help_text=None, dialog_height=None):
        self.id, self.calls = pid, []
        self.calls.append(call('wwv_flow_imp_page.create_page', p_id=pid, p_name=name, p_alias=alias or name.upper().replace(' ', '-'),
            p_page_mode=mode, p_step_title=title or name, p_autocomplete_on_off='OFF',
            p_step_template=template, p_page_template_options='#DEFAULT#',
            p_dialog_width=dialog_width, p_dialog_height=dialog_height, p_inline_css=css, p_javascript_code_onload=js_onload,
            p_required_role=ID(AUTHZ[authz_name]) if authz_name else None,
            p_protection_level=protection, p_help_text=help_text))
        pages[pid] = self

    # --- regions
    def static(self, name, html, seq, template=R_BLANK, position='BODY', **kw):
        rid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name,
            p_region_template_options=kw.pop('options', '#DEFAULT#'), p_plug_template=template, p_plug_display_sequence=seq,
            p_plug_display_point=position, p_plug_source=html,
            p_attributes=attrs(expand_shortcuts='N', output_as='HTML'), **kw))
        return rid

    def dynamic(self, name, plsql, seq, template=R_BLANK, position='BODY', static_id=None, submit=None, **kw):
        rid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name, p_region_name=static_id,
            p_region_template_options=kw.pop('options', '#DEFAULT#'), p_plug_template=template, p_plug_display_sequence=seq,
            p_plug_display_point=position, p_function_body_language='PLSQL', p_plug_source=plsql,
            p_ajax_items_to_submit=submit, p_lazy_loading=False, p_plug_source_type='NATIVE_DYNAMIC_CONTENT', **kw))
        return rid

    @staticmethod
    def chip_labels(sql, html, hidden):
        """Stored codes are shown as labels in the session language.
        - Status chips: <span ..>#CODE#</span> becomes #CODE_L# with CODE_L = trc(CODE), a hidden column;
          the code itself still drives the chip colour.
        - Plain code columns (CODE_COLUMNS): the code column is hidden and CODE_L, its label, is shown in
          its place with the same heading. Returns the label map {CODE: CODE_L} as fourth value."""
        chip = [c for c, h in html.items() if f'>#{c}#</span>' in h]
        names = [c for c, _ in describe(sql)]
        plain = [c for c in names if c in CODE_COLUMNS and c not in chip and c not in html and c not in hidden
                 and c + '_L' not in names]
        if not chip and not plain: return sql, html, hidden, {}
        html = {c: h.replace(f'>#{c}#</span>', f'>#{c}_L#</span>') if c in chip else h for c, h in html.items()}
        sql = ('select q.*, ' + ', '.join(f'case when q.{c.lower()} is not null then trc(q.{c.lower()}) end as {c.lower()}_l'
                                          for c in chip + plain) + '\n  from (\n' + sql + '\n) q')
        return sql, html, tuple(hidden) + tuple(c + '_L' for c in chip) + tuple(plain), {c: c + '_L' for c in plain}

    @staticmethod
    def label_order(cols, labels):
        """Column order with each label column moved next to (in place of) its code column."""
        out = [c for c, _ in cols if c not in labels.values()]
        for code, lab in labels.items():
            out.insert(out.index(code) + 1, lab)
        typ = dict(cols)
        return [(c, typ[c]) for c in out]

    def classic(self, name, sql, seq, template=R_STD, row_template=RPT_STD, links=None, html=None, hidden=(),
                fmt=None, static_id=None, rows=15, no_data='No data found.', position='BODY', raw=(), **kw):
        rid = nid(); links = links or {}; html = html or {}; fmt = fmt or {}
        sql, html, hidden, labels = self.chip_labels(sql, html, hidden)
        self.calls.append(call('wwv_flow_imp_page.create_report_region', p_id=ID(rid), p_name=name, p_region_name=static_id,
            p_template=template, p_display_sequence=seq, p_region_template_options=kw.pop('options', '#DEFAULT#'),
            p_component_template_options=kw.pop('component_options', '#DEFAULT#:t-Report--stretch:t-Report--rowHighlight'),
            p_display_point=position, p_source_type='NATIVE_SQL_REPORT', p_query_type='SQL', p_source=sql,
            p_ajax_enabled='Y', p_lazy_loading=False, p_query_row_template=row_template, p_query_num_rows=rows,
            p_query_options='DERIVED_REPORT_COLUMNS', p_query_no_data_found=no_data,
            p_query_num_rows_type='NEXT_PREVIOUS_LINKS', p_pagination_display_position='BOTTOM_RIGHT',
            p_csv_output='N', p_prn_output='N', p_sort_null='L', p_plug_query_strip_html='N', **kw))
        rev = {v: k for k, v in labels.items()}
        dcols = describe(sql); order = [c for c, _ in self.label_order(dcols, labels)]
        for i, (col, typ) in enumerate(dcols, 1):
            self.calls.append(call('wwv_flow_imp_page.create_report_columns', p_id=ID(nid()), p_query_column_id=i,
                p_column_alias=col, p_column_display_sequence=(order.index(col) + 1) * 10, p_column_heading=heading(rev.get(col, col)),
                p_column_format=fmt.get(col), p_column_link=links.get(col, (None, None))[0],
                p_column_linktext=links.get(col, (None, None))[1], p_column_html_expression=html.get(col),
                p_column_alignment='RIGHT' if typ == 'NUMBER' and col not in hidden and not col.endswith('_ID') else None,
                p_hidden_column='Y' if col in hidden else None,
                p_display_as='WITHOUT_MODIFICATION' if (col in hidden or col in raw) else None,
                p_heading_alignment='LEFT', p_disable_sort_column='N', p_derived_column='N', p_include_in_export='Y'))
        return rid

    def ir(self, name, sql, seq, link=None, hidden=(), html=None, fmt=None, static_id=None, default_cols=None,
           sort=None, ctrl_break=None, highlight=None, position='BODY', template=None, **kw):
        rid, wid = nid(), nid(); html = html or {}; fmt = fmt or {}
        sql, html, hidden, labels = self.chip_labels(sql, html, hidden)
        rev = {v: k for k, v in labels.items()}
        if ctrl_break: ctrl_break = labels.get(ctrl_break, ctrl_break)
        if default_cols: default_cols = [labels.get(c, c) for c in default_cols]
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name, p_region_name=static_id,
            p_region_template_options='#DEFAULT#', p_component_template_options='#DEFAULT#', p_plug_template=template or R_IR,
            p_plug_display_sequence=seq, p_plug_display_point=position, p_query_type='SQL', p_plug_source=sql,
            p_plug_source_type='NATIVE_IR', p_prn_content_disposition='ATTACHMENT', p_prn_units='MILLIMETERS',
            p_prn_paper_size='A4', p_prn_width=297, p_prn_height=210, p_prn_orientation='HORIZONTAL', **kw))
        self.calls.append(call('wwv_flow_imp_page.create_worksheet', p_id=ID(wid), p_max_row_count='1000000',
            p_no_data_found_message='No data found.', p_pagination_type='ROWS_X_TO_Y', p_pagination_display_pos='BOTTOM_RIGHT',
            p_report_list_mode='TABS', p_lazy_loading=False,
            p_show_detail_link='C' if link else 'N', p_detail_link=link[0] if link else None,
            p_detail_link_text=link[1] if link else None,
            p_show_notify='Y', p_download_formats='CSV:HTML:XLSX:PDF', p_enable_mail_download='Y',
            p_owner='EMH', p_internal_uid=wid))
        cols = describe(sql); letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
        cols_in_order = self.label_order(cols, labels); order = [c for c, _ in cols_in_order]
        for i, (col, typ) in enumerate(cols):
            ident = letters[i] if i < 26 else 'A' + letters[i - 26]
            self.calls.append(call('wwv_flow_imp_page.create_worksheet_column', p_id=ID(nid()), p_db_column_name=col,
                p_display_order=(order.index(col) + 1) * 10, p_column_identifier=ident, p_column_label=heading(rev.get(col, col)),
                p_column_type='CLOB' if typ == 'CLOB' else typ, p_display_text_as='HIDDEN_ESCAPE_SC' if col in hidden else
                    ('WITHOUT_MODIFICATION' if col in html else None),
                p_column_html_expression=html.get(col), p_format_mask=fmt.get(col),
                p_column_alignment='RIGHT' if typ == 'NUMBER' and col not in hidden else None,
                p_tz_dependent='N' if typ == 'DATE' else None, p_use_as_row_header='N'))
        visible = [c for c, _ in cols_in_order if c not in hidden]
        report_cols = ':'.join(default_cols or visible)
        rpt = dict(p_id=ID(nid()), p_application_user='APXWS_DEFAULT', p_report_seq=10, p_report_alias=str(wid)[-9:],
                   p_status='PUBLIC', p_is_default='Y', p_report_columns=report_cols)
        if sort:
            rpt.update(p_sort_column_1=sort[0], p_sort_direction_1=sort[1])
        if ctrl_break:
            rpt.update(p_break_on=ctrl_break, p_break_enabled_on=ctrl_break)
        self.calls.append(call('wwv_flow_imp_page.create_worksheet_rpt', **rpt))
        return rid

    def chart(self, name, sql, seq, ctype, label_col, value_col, grid=None, orientation='vertical', series_name=None,
              extra_series=None, submit=None, color=None, **kw):
        rid, cid = nid(), nid()
        if submit: kw['p_ajax_items_to_submit'] = submit
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name,
            p_region_template_options='#DEFAULT#:t-Region--scrollBody', p_escape_on_http_output='Y',
            p_plug_template=R_STD, p_plug_display_sequence=seq, p_plug_new_grid_row=(grid or {}).get('new_row'),
            p_plug_grid_column_span=(grid or {}).get('span'), p_plug_source_type='NATIVE_JET_CHART', **kw))
        self.calls.append(call('wwv_flow_imp_page.create_jet_chart', p_id=ID(cid), p_region_id=ID(rid), p_chart_type=ctype,
            p_height='300', p_animation_on_display='auto', p_animation_on_data_change='auto',
            p_orientation=orientation if ctype in ('bar', 'line', 'area', 'lineWithArea') else None,
            p_data_cursor='auto', p_data_cursor_behavior='auto', p_hover_behavior='dim', p_stack='off', p_stack_label='off',
            p_connect_nulls='Y', p_value_position='auto', p_sorting='label-asc' if ctype in ('line', 'area', 'lineWithArea') else None,
            p_fill_multi_series_gaps=True, p_zoom_and_scroll='off', p_tooltip_rendered='Y',
            p_show_series_name=True, p_show_group_name=True, p_show_value=True, p_show_label=True,
            p_legend_rendered='on' if ctype in ('donut', 'pie') or extra_series else 'off', p_legend_position='bottom',
            p_overview_rendered='off', p_pie_other_threshold=0 if ctype in ('donut', 'pie') else None,
            p_pie_selection_effect='highlight' if ctype in ('donut', 'pie') else None,
            p_horizontal_grid='auto', p_vertical_grid='auto',
            p_javascript_code='function(options) { return emh.chartOptions(options); }'))   # colours per light / dark theme
        for s_seq, (s_name, s_sql, s_val, s_lbl, color) in enumerate([(series_name or name, sql, value_col, label_col, color)] + (extra_series or []), 1):
            self.calls.append(call('wwv_flow_imp_page.create_jet_chart_series', p_id=ID(nid()), p_chart_id=ID(cid),
                p_seq=s_seq * 10, p_name=s_name, p_data_source_type='SQL', p_data_source=s_sql, p_ajax_items_to_submit=submit,
                p_items_value_column_name=s_val, p_items_label_column_name=s_lbl, p_color=color,
                p_line_style='solid' if ctype in ('line', 'area', 'lineWithArea') else None, p_line_type='auto' if ctype in ('line', 'area', 'lineWithArea') else None,
                p_marker_rendered='auto' if ctype in ('line', 'area', 'lineWithArea') else None, p_marker_shape='auto' if ctype in ('line', 'area', 'lineWithArea') else None,
                p_assigned_to_y2='off', p_items_label_rendered=ctype in ('donut', 'pie'),
                p_items_label_position='outsideSlice' if ctype in ('donut', 'pie') else None,
                p_items_label_display_as='PERCENT' if ctype in ('donut', 'pie') else None, p_threshold_display='onIndicator'))
        if ctype not in ('donut', 'pie'):
            for axis in ('x', 'y'):
                self.calls.append(call('wwv_flow_imp_page.create_jet_chart_axis', p_id=ID(nid()), p_chart_id=ID(cid), p_axis=axis,
                    p_is_rendered='on', p_format_scaling='auto', p_scaling='linear', p_baseline_scaling='zero',
                    p_major_tick_rendered='on', p_minor_tick_rendered='off', p_tick_label_rendered='on',
                    p_tick_label_rotation='auto' if axis == 'x' else None, p_tick_label_position='outside' if axis == 'x' else None,
                    p_position='auto' if axis == 'y' else None))
        return rid

    def cards(self, name, sql, seq, title, subtitle=None, body_html=None, badge=None, pk='ID', link=None, icon=None, badge_css='emh-card-badge', **kw):
        rid, cid = nid(), nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name,
            p_region_template_options='#DEFAULT#', p_plug_template=R_CARDS, p_plug_display_sequence=seq,
            p_query_type='SQL', p_plug_source=sql, p_lazy_loading=False, p_plug_source_type='NATIVE_CARDS',
            p_plug_query_num_rows_type='SCROLL', p_show_total_row_count=False, **kw))
        self.calls.append(call('wwv_flow_imp_page.create_card', p_id=ID(cid), p_region_id=ID(rid), p_layout_type='GRID',
            p_grid_column_count=3, p_title_adv_formatting=False, p_title_column_name=title,
            p_sub_title_adv_formatting=False, p_sub_title_column_name=subtitle,
            p_body_adv_formatting=bool(body_html), p_body_html_expr=body_html,
            p_second_body_adv_formatting=False, p_badge_column_name=badge, p_badge_css_classes=badge_css,
            p_icon_source_type='INITIALS' if icon else None, p_icon_class_column_name=None,
            p_icon_position='START' if icon else None, p_media_adv_formatting=False, p_pk1_column_name=pk))
        if link:
            self.calls.append(call('wwv_flow_imp_page.create_card_action', p_id=ID(nid()), p_card_id=ID(cid),
                p_action_type='FULL_CARD', p_display_sequence=10, p_link_target_type='REDIRECT_PAGE', p_link_target=link))
        return rid

    def form_region(self, name, table, seq, pk, template=R_STD, where=None, ops='i:u:d'):
        rid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(rid), p_plug_name=name,
            p_region_template_options='#DEFAULT#', p_plug_template=template, p_plug_display_sequence=seq,
            p_query_type='TABLE', p_query_table=table, p_query_where=where, p_include_rowid_column=False,
            p_is_editable=True, p_edit_operations=ops, p_lost_update_check_type='VALUES', p_plug_source_type='NATIVE_FORM'))
        return rid

    # --- items, buttons, processes
    def item(self, name, seq, region, display='NATIVE_TEXT_FIELD', prompt=None, required=False, lov=None, named_lov=None,
             source=None, source_region=None, pk=False, data_type=None, default=None, span=None, new_row=None, **kw):
        a = ITEM_DEFAULTS.get(display, {}).copy(); a.update({k: v for k, v in kw.items() if k.startswith('p_attribute')})
        kw = {k: v for k, v in kw.items() if not k.startswith('p_attribute')}
        if source_region is not None:
            src = dict(p_item_source_plug_id=ID(source_region), p_source=source or name.split('_', 1)[1],
                       p_source_type='REGION_SOURCE_COLUMN', p_source_data_type=data_type or 'VARCHAR2',
                       p_is_primary_key=pk or None, p_is_query_only=None)
        elif source:
            src = dict(p_source=source[1], p_source_type=source[0])
        else:
            src = {}
        lovkw = {}
        if lov and lov.startswith('STATIC2:'):      # shared static LOV, so its display values can be translated
            if 'LOV_' + name not in STATIC_LOVS:
                STATIC_LOVS.add('LOV_' + name)
                lov_static('LOV_' + name, [tuple(e.rsplit(';', 1)) for e in lov[8:].split(',')])
            named_lov, lov = 'LOV_' + name, None
        if named_lov or lov:
            lovkw = dict(p_named_lov=named_lov, p_lov=lov,
                         p_lov_display_null='YES' if display in ('NATIVE_SELECT_LIST',) else None,
                         p_lov_null_text='- Select -' if display == 'NATIVE_SELECT_LIST' else None)
        self.calls.append(call('wwv_flow_imp_page.create_page_item', p_id=ID(nid()), p_name=name, p_item_sequence=seq,
            p_item_plug_id=ID(region), p_item_default=default, p_prompt=prompt, p_display_as=display,
            p_cSize=kw.pop('size', 30 if display == 'NATIVE_TEXT_FIELD' else None),
            p_cMaxlength=kw.pop('maxlength', None), p_cHeight=kw.pop('height', None),
            p_begin_on_new_line=None if new_row is None else ('Y' if new_row else 'N'), p_colspan=span,
            p_field_template=None if display == 'NATIVE_HIDDEN' else (L_REQ if required else L_OPT),
            p_item_template_options=None if display == 'NATIVE_HIDDEN' else kw.pop('options', '#DEFAULT#:t-Form-fieldContainer--stretchInputs'),
            p_is_required=True if required is True else None,   # required='label': marked required, checked by a page validation
            p_protection_level=kw.pop('protection', None),
            **{**src, **lovkw, **kw, **a}))

    def button(self, name, label, seq, region, action='SUBMIT', hot=False, position='NEXT', url=None, icon=None,
               condition=None, cond_type=None, confirm=None, css=None, confirm_style='danger'):
        bid = nid()
        self.__dict__.setdefault('button_ids', {})[name] = bid
        self.calls.append(call('wwv_flow_imp_page.create_page_button', p_id=ID(bid), p_button_sequence=seq,
            p_button_plug_id=ID(region), p_button_name=name, p_button_action=action,
            p_button_template_options='#DEFAULT#:t-Button--iconLeft' if icon else '#DEFAULT#',
            p_button_template_id=B_ICON if icon else B_TEXT,
            p_button_is_hot='Y' if hot else None, p_button_image_alt=label, p_button_position=position,
            p_button_redirect_url=url, p_button_condition=condition, p_button_condition2='PLSQL' if cond_type == 'EXPRESSION' else None,
            p_button_condition_type=cond_type, p_confirm_message=confirm, p_confirm_style=confirm_style if confirm else None,
            p_icon_css_classes=icon, p_button_css_classes=css))
        return bid

    def process(self, name, plsql, seq, point='AFTER_SUBMIT', when_button=None, when=None, success=None,
                region=None, ptype='NATIVE_PLSQL', **kw):
        pid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_process', p_id=ID(pid), p_process_sequence=seq,
            p_process_point=point, p_region_id=ID(region) if region else None, p_process_type=ptype, p_process_name=name,
            p_process_sql_clob=plsql if ptype == 'NATIVE_PLSQL' else None,
            p_process_clob_language='PLSQL' if ptype == 'NATIVE_PLSQL' else None,
            p_error_display_location='INLINE_IN_NOTIFICATION',
            p_process_when_button_id=None,
            p_process_when=when or (when_button and f":REQUEST = '{when_button}'"),
            p_process_when_type='EXPRESSION' if (when or when_button) else None,
            p_process_when2='PLSQL' if (when or when_button) else None,
            p_process_success_message=success, p_internal_uid=pid, **kw))

    def branch(self, name, url, seq, when=None):
        self.calls.append(call('wwv_flow_imp_page.create_page_branch', p_id=ID(nid()), p_branch_name=name,
            p_branch_action=url, p_branch_point='AFTER_PROCESSING', p_branch_type='REDIRECT_URL',
            p_branch_sequence=seq, p_branch_condition_type='EXPRESSION' if when else None,
            p_branch_condition=when, p_branch_condition_text='PLSQL' if when else None))

    def validation(self, name, plsql_bool, msg, seq, item=None, when=None, vtype='EXPRESSION'):
        self.calls.append(call('wwv_flow_imp_page.create_page_validation', p_id=ID(nid()), p_validation_name=name,
            p_validation_sequence=seq, p_validation=plsql_bool, p_validation2='PLSQL', p_validation_type=vtype,
            p_error_message=msg, p_associated_item=None, p_when_button_pressed=None,
            p_validation_condition=when, p_validation_condition2='PLSQL' if when else None,
            p_validation_condition_type='EXPRESSION' if when else None,
            p_error_display_location='INLINE_WITH_FIELD_AND_NOTIFICATION' if item else 'INLINE_IN_NOTIFICATION'))

    def da_server(self, name, trigger_items, plsql, submit, ret, seq, event='change'):
        eid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_da_event', p_id=ID(eid), p_name=name, p_event_sequence=seq,
            p_triggering_element_type='ITEM', p_triggering_element=trigger_items, p_bind_type='bind',
            p_execution_type='DEBOUNCE', p_execution_time=600, p_bind_event_type=event))
        self.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(eid),
            p_event_result='TRUE', p_action_sequence=10, p_execute_on_page_init='N', p_action='NATIVE_EXECUTE_PLSQL_CODE',
            p_attribute_01=plsql, p_attribute_02=submit, p_attribute_03=ret, p_attribute_04='N', p_attribute_05='PLSQL',
            p_wait_for_result='Y'))

    def da_refresh(self, name, trigger_item, regions, seq, event='change', js=None):
        eid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_da_event', p_id=ID(eid), p_name=name, p_event_sequence=seq,
            p_triggering_element_type='ITEM', p_triggering_element=trigger_item, p_bind_type='bind', p_bind_event_type=event))
        if js:
            self.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(eid),
                p_event_result='TRUE', p_action_sequence=5, p_execute_on_page_init='N', p_action='NATIVE_JAVASCRIPT_CODE',
                p_attribute_01=js))
        for i, rid in enumerate(regions, 1):
            self.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(eid),
                p_event_result='TRUE', p_action_sequence=i * 10, p_execute_on_page_init='N', p_action='NATIVE_REFRESH',
                p_affected_elements_type='REGION', p_affected_region_id=ID(rid)))

    def cancel_dialog(self, seq=10):
        """Click on the CANCEL button closes the modal dialog without saving."""
        eid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_da_event', p_id=ID(eid), p_name='Cancel dialog', p_event_sequence=seq,
            p_triggering_element_type='BUTTON', p_triggering_button_id=ID(self.button_ids['CANCEL']), p_bind_type='bind', p_execution_type='IMMEDIATE',
            p_bind_event_type='click'))
        self.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(eid),
            p_event_result='TRUE', p_action_sequence=10, p_execute_on_page_init='N', p_action='NATIVE_DIALOG_CANCEL'))

    def refresh_after_dialog(self, region, seq=20):
        """Refreshes a region when a dialog opened from it closes."""
        eid = nid()
        self.calls.append(call('wwv_flow_imp_page.create_page_da_event', p_id=ID(eid), p_name='Refresh after dialog',
            p_event_sequence=seq, p_triggering_element_type='REGION', p_triggering_region_id=ID(region), p_bind_type='bind',
            p_execution_type='IMMEDIATE', p_bind_event_type='apexafterclosedialog'))
        self.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(eid), p_event_result='TRUE',
            p_action_sequence=10, p_execute_on_page_init='N', p_action='NATIVE_REFRESH', p_affected_elements_type='REGION',
            p_affected_region_id=ID(region)))

    def render(self):
        return (f'prompt --application/pages/page_{self.id:05d}\nbegin\n' + '\n'.join(self.calls) + '\nend;\n/')

ITEM_DEFAULTS = {
    'NATIVE_TEXT_FIELD': dict(p_attribute_01='N', p_attribute_02='N', p_attribute_04='TEXT', p_attribute_05='BOTH'),
    'NATIVE_TEXTAREA': dict(p_attribute_01='Y', p_attribute_02='N', p_attribute_03='N', p_attribute_04='BOTH'),
    'NATIVE_SELECT_LIST': dict(p_attribute_01='NONE'),
    'NATIVE_HIDDEN': dict(p_attribute_01='Y'),
    'NATIVE_DISPLAY_ONLY': dict(p_attribute_01='N', p_attribute_02='VALUE', p_attribute_04='Y', p_attribute_05='PLAIN'),
    'NATIVE_NUMBER_FIELD': dict(p_attribute_03='right', p_attribute_04='decimal'),
    'NATIVE_YES_NO': dict(p_attribute_01='APPLICATION'),
    'NATIVE_DATE_PICKER_APEX': dict(p_attribute_01='N', p_attribute_02='POPUP', p_attribute_03='NONE', p_attribute_06='NONE',
                                    p_attribute_09='N', p_attribute_11='Y'),
    'NATIVE_FILE': dict(p_attribute_01='APEX_APPLICATION_TEMP_FILES', p_attribute_09='SESSION', p_attribute_10='N',
                        p_attribute_12='INLINE', p_attribute_15='N'),
    'NATIVE_POPUP_LOV': dict(p_attribute_01='POPUP', p_attribute_02='FIRST_ROWSET', p_attribute_04='N', p_attribute_05='Y',
                             p_attribute_06='0'),
    'NATIVE_RADIOGROUP': dict(p_attribute_01='4', p_attribute_02='NONE'),
}

# chips HTML for the mail row (built in SQL, values escaped with apex_escape)
CHIPS = """'<span class="emh-chip emh-chip--' || mb.class_code || '">' || trc(mb.class_code) || '</span>'
       || case when mb.priority in ('HIGH','URGENT') then '<span class="emh-chip emh-chip--' || mb.priority || '">' || trc(mb.priority) || '</span>' end
       || case when mb.project_code is not null then '<span class="emh-chip emh-chip--plain">' || apex_escape.html(mb.project_code) || '</span>' end
       || case when mb.response_status in ('PENDING','OVERDUE') then '<span class="emh-chip emh-chip--' || mb.response_status || '">' ||
               case mb.response_status when 'OVERDUE' then tr('Overdue') else tr('Reply by %0', to_char(mb.response_due_on, 'DD Mon')) end || '</span>' end
       || case when mb.main_document is not null then '<span class="emh-chip emh-chip--doc" title="' || tr('Main document') || '"><span class="fa fa-file-text-o" aria-hidden="true"></span> ' || apex_escape.html(case when length(mb.main_document) > 34 then substr(mb.main_document, 1, 32) || '...' else mb.main_document end) || '</span>' end
       || case when mb.attachment_count > case when mb.main_document is not null then 1 else 0 end then '<span class="emh-chip emh-chip--plain" title="' || tr('Attachments') || '"><span class="fa fa-paperclip" aria-hidden="true"></span> ' || (mb.attachment_count - case when mb.main_document is not null then 1 else 0 end) || '</span>' end
       || case when mb.signature_count > 0 then '<span class="emh-chip emh-chip--signed"><span class="fa fa-certificate" aria-hidden="true"></span> ' || tr('Signed') || '</span>' end"""

def msg_url(col='MESSAGE_ID'):
    return f'f?p=&APP_ID.:3:&APP_SESSION.::&DEBUG.:RP,3:P3_MESSAGE_ID:#{col}#'

# ------------------------------------------------------------- page 1
p = Page(1, 'Dashboard', 'Dashboard', template=P_STD, alias='HOME',
         help_text='Your workload at a glance: unread mail, requests waiting for your answer, approvals and tasks.')
p.dynamic('Status', """declare
  v_unread number; v_await number; v_overdue number; v_appr number; v_tasks number; v_name emh_employees.full_name_ar%type;
  function item (p_val number, p_label varchar2, p_url varchar2, p_mod varchar2) return varchar2 is
  begin
    return '<a class="emh-strip__item ' || p_mod || '" href="' || p_url || '"><div class="emh-strip__value">'
        || p_val || '</div><div class="emh-strip__label">' || apex_escape.html(p_label) || '</div></a>';
  end;
begin
  select count(case when folder = 'INBOX' and is_unread = 'Y' then 1 end),
         count(case when response_status in ('PENDING','OVERDUE') then 1 end),
         count(case when response_status = 'OVERDUE' then 1 end)
    into v_unread, v_await, v_overdue
    from v_emh_mailbox where owner_emp_id = :G_EMP_ID;
  select count(*) into v_appr from v_emh_approval_queue
   where decision = 'PENDING' and sender_emp_id <> :G_EMP_ID
     and (approver_emp_id = :G_EMP_ID or delegate_emp_id = :G_EMP_ID or emh_util_pkg.has_role('GOV_OFFICER') = 'Y');
  select count(*) into v_tasks from emh_tasks
   where assignee_emp_id = :G_EMP_ID and status not in ('DONE','CANCELLED');
  select emh_util_pkg.loc(full_name, full_name_ar) into v_name from emh_employees where emp_id = :G_EMP_ID;
  return '<h1 class="emh-greeting">' || tr('Good day, %0', apex_escape.html(v_name)) || '</h1><div class="emh-strip">'
      || item(v_unread,  tr('Unread in inbox'),         apex_page.get_url(p_page => 2, p_clear_cache => '2,RP', p_items => 'P2_FOLDER', p_values => 'INBOX'), 'emh-strip__item--lead')
      || item(v_await,   tr('Awaiting my response'),    apex_page.get_url(p_page => 2, p_clear_cache => '2,RP', p_items => 'P2_FOLDER', p_values => 'AWAITING'), null)
      || item(v_overdue, tr('Overdue responses'),       apex_page.get_url(p_page => 2, p_clear_cache => '2,RP', p_items => 'P2_FOLDER', p_values => 'AWAITING'), case when v_overdue > 0 then 'emh-strip__item--alert' end)
      || item(v_appr,    tr('Waiting for my approval'), apex_page.get_url(p_page => 30), case when v_appr > 0 then 'emh-strip__item--wait' end)
      || item(v_tasks,   tr('Open tasks'),              apex_page.get_url(p_page => 20), null)
      || '</div>';
end;""", 10)
# P1_SCOPE: ME (default) = my own mail; ORG = whole organisation, honoured only for managers, auditors and admins.
# The role check is repeated in every query, so a forged ORG value from another user returns their own data.
ORG_ROLE = "(emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y')"
ORG = f"(nvl(:P1_SCOPE, 'ME') = 'ORG' and {ORG_ROLE})"
SCOPE_NOTE = {'ME': 'Showing mail you sent or received and the projects you belong to.',
              'ORG': 'Showing all mail across the organisation. Volume and department figures refresh daily at 01:00.'}
scope = p.dynamic('Scope', f"""begin
  return '<p class="emh-scope__note" id="emh-scope-note">'
      || case when {ORG} then tr('{SCOPE_NOTE['ORG']}') else tr('{SCOPE_NOTE['ME']}') end || '</p>';
end;""", 15, static_id='emh-scope', p_region_css_classes='emh-scope')
p.item('P1_SCOPE', 10, scope, display='NATIVE_RADIOGROUP', prompt='Show figures for', default='ME',
       lov="STATIC2:Me;ME,Organisation;ORG", options='#DEFAULT#:t-Form-fieldContainer--radioButtonGroup',
       p_attribute_01='2', p_display_when=ORG_ROLE, p_display_when2='PLSQL', p_display_when_type='EXPRESSION')

def volume_sql(col):
    return f"""select to_char(mail_day, 'YYYY-MM-DD') as label, sum(n) as value
  from (select mail_day, {col} as n
          from mv_emh_daily_volume
         where {ORG} and mail_day >= trunc(sysdate) - 60
        union all
        select trunc(m.sent_on), {'1' if col == 'mail_count' else "case when m.priority in ('HIGH','URGENT') then 1 else 0 end"}
          from emh_messages m
         where not {ORG} and m.status = 'SENT' and m.sent_on >= trunc(sysdate) - 60
           and (   m.sender_emp_id = :G_EMP_ID
                or exists (select 1 from emh_message_recipients r
                            where r.message_id = m.message_id and r.emp_id = :G_EMP_ID and r.delivered_on is not null)))
 group by mail_day
 order by mail_day"""

r_vol = p.chart('Mail volume, last 60 days', volume_sql('mail_count'), 20, 'lineWithArea', 'LABEL', 'VALUE', grid={'span': 8},
        series_name='All mail', submit='P1_SCOPE',
        extra_series=[('High priority', volume_sql('high_priority_count'), 'VALUE', 'LABEL', '#C9A227')], color='#2F56C4')
r_sla = p.chart('Response SLA, last 3 months', f"""select decode(sla_result, 'MET',tr('Answered on time'), 'LATE',tr('Answered late'),
                          'BREACHED',tr('Overdue, no answer'), tr('Within deadline')) as label,
       count(*) as value,
       decode(sla_result, 'MET','#24439C', 'LATE','#C9A227', 'BREACHED','#B3362F', '#9DB1E8') as color
  from v_emh_response_tracking
 where sent_on >= add_months(trunc(sysdate), -3)
   and ({ORG} or sender_emp_id = :G_EMP_ID or recipient_emp_id = :G_EMP_ID)
 group by sla_result
 order by 1""", 30, 'donut', 'LABEL', 'VALUE', grid={'span': 4, 'new_row': False}, submit='P1_SCOPE', color='&COLOR.')
r_prj = p.classic('Project communication health', f"""select project_id, project_code, project_name, health, mail_30d, open_responses,
       overdue_responses, open_tasks, pending_approvals
  from v_emh_project_comm v
 where status in ('ACTIVE','ON_HOLD','PLANNED')
   and ({ORG} or exists (select 1 from emh_project_members pm where pm.project_id = v.project_id and pm.emp_id = :G_EMP_ID))
 order by overdue_responses desc, project_code""", 40, hidden=('PROJECT_ID',),
          links={'PROJECT_CODE': ('f?p=&APP_ID.:11:&APP_SESSION.::&DEBUG.:RP,11:P11_PROJECT_ID:#PROJECT_ID#', '#PROJECT_CODE#')},
          html={'HEALTH': '<span class="emh-chip emh-chip--#HEALTH#">#HEALTH#</span>'},
          no_data='You are not a member of an active project.',
          p_grid_column_span=8, p_ajax_items_to_submit='P1_SCOPE')
r_dept = p.chart('Mail by department, last 30 days', f"""select emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as label, sum(x.n) as value
  from (select v.dept_id, v.mail_count as n
          from mv_emh_daily_volume v
         where {ORG} and v.mail_day >= trunc(sysdate) - 30
        union all
        select e.dept_id, 1
          from emh_message_recipients r
          join emh_messages  m on m.message_id = r.message_id
          join emh_employees e on e.emp_id = m.sender_emp_id
         where not {ORG} and r.emp_id = :G_EMP_ID and r.delivered_on >= trunc(sysdate) - 30) x
  join emh_departments d on d.dept_id = x.dept_id
 group by d.dept_name, d.dept_name_ar
 order by 2 desc""", 50, 'bar', 'LABEL', 'VALUE', grid={'span': 4, 'new_row': False}, orientation='horizontal',
        submit='P1_SCOPE', color='#24439C')
p.da_refresh('Refresh dashboard on scope change', 'P1_SCOPE', [r_vol, r_sla, r_prj, r_dept], 10,
             js=f"$('#emh-scope-note').text(apex.lang.getMessage($v('P1_SCOPE') === 'ORG' ? '{_key(SCOPE_NOTE['ORG'])}' : '{_key(SCOPE_NOTE['ME'])}'));")
JS_MESSAGES.update({_key(SCOPE_NOTE['ORG']), _key(SCOPE_NOTE['ME'])})

# ------------------------------------------------------------- page 2
p = Page(2, 'Mailbox', 'Mailbox', template=P_LEFT, protection='C',
         js_onload='emh.initMailbox(); emh.initShortcuts(\'f?p=&APP_ID.:4:&APP_SESSION.::&DEBUG.:RP,4::\');')
folders = p.dynamic('Folders', """declare
  v_unread number; v_await number; v_flag number; v_drafts number;
  function f (p_code varchar2, p_label varchar2, p_icon varchar2, p_count number) return varchar2 is
  begin
    return '<li class="emh-folder' || case when nvl(:P2_FOLDER, 'INBOX') = p_code then ' is-current' end || '">'
        || '<a href="' || apex_page.get_url(p_page => 2, p_clear_cache => '2,RP', p_items => 'P2_FOLDER,P2_MESSAGE_ID', p_values => p_code || ',') || '">'
        || '<span class="fa ' || p_icon || '" aria-hidden="true"></span><span class="emh-folder__label">' || p_label || '</span>'
        || case when p_count > 0 then '<span class="emh-folder__count">' || p_count || '</span>' end || '</a></li>';
  end;
begin
  select count(case when folder = 'INBOX' and is_unread = 'Y' then 1 end),
         count(case when response_status in ('PENDING','OVERDUE') then 1 end),
         count(case when flagged = 'Y' and folder <> 'TRASH' then 1 end)
    into v_unread, v_await, v_flag
    from v_emh_mailbox where owner_emp_id = :G_EMP_ID;
  select count(*) into v_drafts from v_emh_outbox where owner_emp_id = :G_EMP_ID and status in ('DRAFT','REJECTED');
  return '<a class="t-Button t-Button--hot t-Button--stretch emh-compose-btn" href="'
      || apex_page.get_url(p_page => 4, p_clear_cache => '4') || '"><span class="t-Icon fa fa-pencil" aria-hidden="true"></span> ' || tr('Compose') || '</a>'
      || '<ul class="emh-folders">'
      || f('INBOX', tr('Inbox'), 'fa-inbox', v_unread)
      || f('AWAITING', tr('Awaiting my response'), 'fa-hourglass-half', v_await)
      || f('FLAGGED', tr('Flagged'), 'fa-flag', v_flag)
      || f('SENT', tr('Sent'), 'fa-send', 0)
      || f('DRAFTS', tr('Drafts and returned'), 'fa-file-o', v_drafts)
      || f('ARCHIVE', tr('Archive'), 'fa-archive', 0)
      || f('TRASH', tr('Trash'), 'fa-trash-o', 0)
      || '</ul>';
end;""", 10, position='REGION_POSITION_02')
MAILBOX_SQL = f"""select mb.message_id,
       mb.ref_no,
       apex_escape.html(mb.subject)     as subject,
       apex_escape.html(mb.snippet)     as snippet,
       apex_escape.html(mb.sender_name) as sender_name,
       mb.class_code,
       mb.priority,
       mb.project_code,
       trc(mb.category_code) as category_name,
       mb.response_status,
       mb.is_unread,
       mb.flagged,
       mb.delivered_on,
       case when mb.is_unread = 'Y' then 'is-unread' end as row_css,
       {CHIPS} as chips
  from v_emh_mailbox mb
 where mb.owner_emp_id = :G_EMP_ID
   and (   (nvl(:P2_FOLDER, 'INBOX') in ('INBOX','ARCHIVE','TRASH') and mb.folder = nvl(:P2_FOLDER, 'INBOX'))
        or (:P2_FOLDER = 'AWAITING' and mb.response_status in ('PENDING','OVERDUE'))
        or (:P2_FOLDER = 'FLAGGED'  and mb.flagged = 'Y' and mb.folder <> 'TRASH'))
 order by mb.delivered_on desc"""
not_out = "nvl(:P2_FOLDER, 'INBOX') not in ('SENT','DRAFTS')"
# list column (inbox or outbox) on the left, reading pane on the right
list_col = nid()
p.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(list_col), p_plug_name='Message list',
    p_region_template_options='#DEFAULT#', p_plug_template=R_BLANK, p_plug_display_sequence=15,
    p_plug_grid_column_span=5, p_plug_display_point='BODY'))
msgs = p.classic('Messages', MAILBOX_SQL, 20, template=R_STD, row_template=ID(MAIL_ROW_TPL), static_id='messages', rows=50,
                 fmt={'DELIVERED_ON': 'SINCE'}, no_data='No messages in this folder.', raw=('SUBJECT', 'SNIPPET', 'SENDER_NAME', 'CHIPS'),
                 options='#DEFAULT#:t-Region--noPadding:t-Region--scrollBody:t-Region--hideHeader js-addHiddenHeadingRoleDesc',
                 p_display_condition_type='EXPRESSION', p_display_when_condition=not_out, p_display_when_cond2='PLSQL',
                 p_parent_plug_id=ID(list_col))
fs = nid()
p.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(fs), p_plug_name='Filters', p_region_name='filters',
    p_region_template_options='#DEFAULT#:t-Region--noPadding:t-Region--hideHeader js-addHiddenHeadingRoleDesc:t-Region--noBorder',
    p_plug_template=R_STD, p_plug_display_sequence=20, p_plug_display_point='REGION_POSITION_02',
    p_plug_source_type='NATIVE_FACETED_SEARCH', p_filtered_region_id=ID(msgs),
    p_plug_display_condition_type='EXPRESSION', p_plug_display_when_condition=not_out, p_plug_display_when_cond2='PLSQL',
    p_attributes=attrs(batch_facet_search='N', compact_numbers_threshold='10000', display_chart_for_top_n_values='10',
                       show_charts='N', show_current_facets='N', show_total_row_count='N')))
FACET = dict(p_fc_show_label=True, p_fc_collapsible=True, p_fc_initial_collapsed=False, p_fc_compute_counts=True,
             p_fc_show_counts=True, p_fc_zero_count_entries='H', p_fc_show_more_count=6, p_fc_filter_values=False,
             p_fc_sort_by_top_counts=True, p_fc_show_selected_first=False, p_fc_show_chart=False, p_fc_actions_filter=True,
             p_fc_toggleable=False)
p.calls.append(call('wwv_flow_imp_page.create_page_item', p_id=ID(nid()), p_name='P2_SEARCH', p_item_sequence=10,
    p_item_plug_id=ID(fs), p_prompt='Search', p_source='SUBJECT,SNIPPET,SENDER_NAME,REF_NO', p_source_type='FACET_COLUMN',
    p_display_as='NATIVE_SEARCH', p_encrypt_session_state_yn='N', p_attribute_01='ROW', p_attribute_02='FACET',
    p_fc_show_label=True, p_fc_collapsible=False, p_fc_initial_collapsed=False, p_fc_filter_values=False,
    p_fc_show_chart=False, p_fc_actions_filter=False))
for seq, (col, label, lov) in enumerate([('CLASS_CODE', 'Classification', ('named', 'LOV_CLASSIFICATIONS')),
                                         ('PROJECT_CODE', 'Project', ('sql', 'select project_code d, project_code r from emh_projects order by 1')),
                                         ('PRIORITY', 'Priority', ('named', 'LOV_PRIORITY')),
                                         ('CATEGORY_NAME', 'Category', ('sql', 'select trc(category_code) d, trc(category_code) r from emh_mail_categories order by 1'))], start=2):
    p.calls.append(call('wwv_flow_imp_page.create_page_item', p_id=ID(nid()), p_name=f'P2_{col}', p_source_data_type='VARCHAR2',
        p_item_sequence=seq * 10, p_item_plug_id=ID(fs), p_prompt=label, p_source=col, p_source_type='FACET_COLUMN',
        p_display_as='NATIVE_CHECKBOX', p_named_lov=lov[1] if lov[0] == 'named' else None,
        p_lov=lov[1] if lov[0] == 'sql' else None, p_lov_sort_direction='ASC', p_item_template_options='#DEFAULT#',
        p_encrypt_session_state_yn='N', **FACET))
p.classic('Outbox', """select o.message_id,
       o.ref_no,
       apex_escape.html(o.subject) as subject,
       apex_escape.html(o.snippet) as snippet,
       tr('To: %0', apex_escape.html(o.recipients)) as sender_name,
       o.class_code,
       nvl(o.sent_on, o.last_change_on) as delivered_on,
       null as row_css,
       '<span class="emh-chip emh-chip--' || o.status || '">' || trc(o.status) || '</span>'
       || case when o.status = 'SENT' then '<span class="emh-chip emh-chip--plain">' || tr('Read %0/%1', o.read_count, o.recipient_count) || '</span>' end
       || case when o.project_code is not null then '<span class="emh-chip emh-chip--plain">' || apex_escape.html(o.project_code) || '</span>' end as chips
  from v_emh_outbox o
 where o.owner_emp_id = :G_EMP_ID
   and (   (:P2_FOLDER = 'SENT'   and o.status in ('SENT','PENDING_APPROVAL','BLOCKED','RECALLED') and o.sender_folder = 'SENT')
        or (:P2_FOLDER = 'DRAFTS' and o.status in ('DRAFT','REJECTED')))
 order by nvl(o.sent_on, o.last_change_on) desc""", 30, template=R_STD, row_template=ID(MAIL_ROW_TPL), static_id='outbox',
          rows=50, fmt={'DELIVERED_ON': 'SINCE'}, no_data='Nothing here yet.', raw=('SUBJECT', 'SNIPPET', 'SENDER_NAME', 'CHIPS'),
          options='#DEFAULT#:t-Region--noPadding:t-Region--scrollBody:t-Region--hideHeader js-addHiddenHeadingRoleDesc',
          p_display_condition_type='EXPRESSION', p_display_when_condition=f"nvl(:P2_FOLDER, 'INBOX') in ('SENT','DRAFTS')",
          p_display_when_cond2='PLSQL', p_parent_plug_id=ID(list_col))
reading = p.dynamic('Reading pane', """declare
  r emh_messages%rowtype;
  v_sender emh_employees.full_name%type;
  v_to varchar2(4000);
  v_own_status varchar2(20);
begin
  if :P2_MESSAGE_ID is null then
    return '<div class="emh-empty"><span class="fa fa-envelope-open-o" aria-hidden="true"></span><b>' || tr('Select a message to read it') || '</b>'
        || '<p>' || tr('Use the filters to narrow the list.') || '</p></div>';
  end if;
  if emh_security_pkg.can_view_message(:P2_MESSAGE_ID) = 'N' then
    emh_util_pkg.log_event('ACCESS_DENIED', 'MESSAGE', :P2_MESSAGE_ID);
    return '<div class="emh-banner emh-banner--danger">' || tr('You do not have access to this message.') || '</div>';
  end if;
  select * into r from emh_messages where message_id = :P2_MESSAGE_ID;
  if r.sender_emp_id <> :G_EMP_ID then
    emh_mail_pkg.mark_read(r.message_id);
  end if;
  select emh_util_pkg.loc(full_name, full_name_ar) into v_sender from emh_employees where emp_id = r.sender_emp_id;
  select listagg(emh_util_pkg.loc(e.full_name, e.full_name_ar), ', ') within group (order by e.full_name), max(case when x.emp_id = :G_EMP_ID then x.response_status end)
    into v_to, v_own_status
    from emh_message_recipients x join emh_employees e on e.emp_id = x.emp_id
   where x.message_id = r.message_id and (x.recipient_type <> 'BCC' or x.emp_id = :G_EMP_ID or r.sender_emp_id = :G_EMP_ID);
  return '<article class="emh-reading" data-class="' || r.class_code || '">'
      || '<div class="emh-reading__head">'
      || '<div class="emh-stamp" data-class="' || r.class_code || '"><span class="emh-stamp__ref">'
      || nvl(apex_escape.html(r.ref_no), tr('Not yet registered')) || '</span><span class="emh-stamp__meta">'
      || trc(r.class_code) || ' &middot; ' || trc(r.priority) || '</span></div>'
      || '<h2 class="emh-reading__subject">' || apex_escape.html(r.subject) || '</h2>'
      || '<dl class="emh-reading__people"><dt>' || tr('From') || '</dt><dd>' || apex_escape.html(v_sender) || '</dd>'
      || '<dt>' || tr('To') || '</dt><dd>' || apex_escape.html(v_to) || '</dd>'
      || '<dt>' || tr('Sent') || '</dt><dd>' || to_char(r.sent_on, 'DD Mon YYYY HH24:MI') || '</dd></dl></div>'
      || case when v_own_status in ('PENDING','OVERDUE') then
           '<div class="emh-banner emh-banner--warn">' || tr('%0 asked for your answer by %1.', apex_escape.html(v_sender), to_char(r.response_due_on, 'DD Mon HH24:MI')) || '</div>' end
      || case when r.status = 'PENDING_APPROVAL' then '<div class="emh-banner emh-banner--warn">' || tr('Waiting for approval. Recipients get it once it is approved.') || '</div>' end
      || '<div class="emh-reading__actions"><a class="t-Button t-Button--hot t-Button--small" href="'
      || apex_page.get_url(p_page => 3, p_clear_cache => '3', p_items => 'P3_MESSAGE_ID', p_values => r.message_id)
      || '">' || tr('Open and reply') || '</a></div>'
      || '<div class="emh-reading__body">' || apex_escape.html_allowlist(r.body_html) || '</div></article>';
end;""", 40, template=R_STD, static_id='reading', submit='P2_MESSAGE_ID',
           options='#DEFAULT#:t-Region--noPadding:t-Region--hideHeader js-addHiddenHeadingRoleDesc',
           p_plug_new_grid_row=False, p_plug_grid_column_span=7)
p.item('P2_FOLDER', 10, folders, 'NATIVE_HIDDEN', protection='N', p_attribute_01='N')
p.item('P2_MESSAGE_ID', 20, folders, 'NATIVE_HIDDEN', protection='N', p_attribute_01='N')

# ------------------------------------------------------------- page 3
p = Page(3, 'Message', 'Message &P3_REF_NO.', template=P_STD, protection='C')
hdr = p.dynamic('Message', """declare
  r emh_messages%rowtype;
  v_sender emh_employees%rowtype;
  v_to varchar2(4000); v_cc varchar2(4000); v_own_status varchar2(20); v_ctx varchar2(4000);
begin
  begin
    select * into r from emh_messages where message_id = :P3_MESSAGE_ID;
  exception
    when no_data_found then return null;      -- the page process already shows why
  end;
  select * into v_sender from emh_employees where emp_id = r.sender_emp_id;
  select listagg(case when x.recipient_type = 'TO' then emh_util_pkg.loc(e.full_name, e.full_name_ar) end, ', ') within group (order by e.full_name),
         listagg(case when x.recipient_type = 'CC' then emh_util_pkg.loc(e.full_name, e.full_name_ar) end, ', ') within group (order by e.full_name),
         max(case when x.emp_id = :G_EMP_ID then x.response_status end)
    into v_to, v_cc, v_own_status
    from emh_message_recipients x join emh_employees e on e.emp_id = x.emp_id
   where x.message_id = r.message_id;
  select max(trim(both ' ' from p.project_code || ' ' || emh_util_pkg.loc(p.project_name, p.project_name_ar) || case when o.operation_code is not null then ' / ' || o.operation_code || ' ' || emh_util_pkg.loc(o.operation_name, o.operation_name_ar) end))
    into v_ctx
    from emh_messages m left join emh_projects p on p.project_id = m.project_id left join emh_operations o on o.operation_id = m.operation_id
   where m.message_id = r.message_id;
  return '<article class="emh-reading emh-reading--page">'
      || '<div class="emh-reading__head">'
      || '<div class="emh-stamp" data-class="' || r.class_code || '"><span class="emh-stamp__ref">'
      || nvl(apex_escape.html(r.ref_no), tr('Not yet registered')) || '</span><span class="emh-stamp__meta">'
      || trc(r.class_code) || ' &middot; ' || trc(r.priority) || ' &middot; ' || trc(r.category_code) || '</span></div>'
      || '<h1 class="emh-reading__subject">' || apex_escape.html(r.subject) || '</h1>'
      || '<dl class="emh-reading__people"><dt>' || tr('From') || '</dt><dd>' || apex_escape.html(emh_util_pkg.loc(v_sender.full_name, v_sender.full_name_ar)) || ', ' || apex_escape.html(emh_util_pkg.loc(v_sender.job_title, v_sender.job_title_ar)) || '</dd>'
      || '<dt>' || tr('To') || '</dt><dd>' || apex_escape.html(v_to) || '</dd>'
      || case when v_cc is not null then '<dt>' || tr('Cc') || '</dt><dd>' || apex_escape.html(v_cc) || '</dd>' end
      || case when v_ctx is not null then '<dt>' || tr('Linked to') || '</dt><dd>' || apex_escape.html(v_ctx) || '</dd>' end
      || '<dt>' || tr('Sent') || '</dt><dd>' || nvl(to_char(r.sent_on, 'DD Mon YYYY HH24:MI'), trc(r.status)) || '</dd></dl></div>'
      || case when v_own_status in ('PENDING','OVERDUE') then
           '<div class="emh-banner emh-banner--' || case v_own_status when 'OVERDUE' then 'danger' else 'warn' end || '">'
           || case v_own_status
                when 'OVERDUE' then tr('%0 asked for your answer by %1 - this is overdue.', apex_escape.html(emh_util_pkg.loc(v_sender.full_name, v_sender.full_name_ar)), to_char(r.response_due_on, 'DD Mon YYYY HH24:MI'))
                else tr('%0 asked for your answer by %1.', apex_escape.html(emh_util_pkg.loc(v_sender.full_name, v_sender.full_name_ar)), to_char(r.response_due_on, 'DD Mon YYYY HH24:MI')) end
           || '</div>' end
      || case when r.legal_hold = 'Y' then '<div class="emh-banner emh-banner--info">' || tr('On legal hold - it will not be deleted.') || '</div>' end
      || case when r.status = 'PENDING_APPROVAL' then '<div class="emh-banner emh-banner--warn">' || tr('Waiting for approval. Recipients get it once it is approved.') || '</div>' end
      || '<div class="emh-reading__body">' || apex_escape.html_allowlist(r.body_html) || '</div></article>';
end;""", 10, template=R_STD, options='#DEFAULT#:t-Region--noPadding:t-Region--hideHeader js-addHiddenHeadingRoleDesc')
acts = p.static('Actions', '', 5, template=R_BTN, options='#DEFAULT#:t-ButtonRegion--noUI')
p.item('P3_MESSAGE_ID', 10, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_REF_NO', 20, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_IS_SENDER', 30, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_IS_RECIPIENT', 40, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_STATUS', 50, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_RESPONSE_STATUS', 60, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_ALLOW_FORWARD', 70, acts, 'NATIVE_HIDDEN', protection='S')
p.item('P3_CAN_SIGN', 80, acts, 'NATIVE_HIDDEN', protection='S')
p.button('BACK', 'Back to mailbox', 10, acts, action='REDIRECT_PAGE', position='PREVIOUS',
         url='f?p=&APP_ID.:2:&APP_SESSION.::&DEBUG.:::', icon='fa-arrow-left')
recv = ":P3_IS_RECIPIENT = 'Y' and :P3_STATUS = 'SENT'"
for seq, (name, label, hot, icon, cond, confirm) in enumerate([
        ('REPLY', 'Reply', True, 'fa-reply', recv, None),
        ('REPLY_ALL', 'Reply all', False, 'fa-reply-all', recv, None),
        ('FORWARD', 'Forward', False, 'fa-share', ":P3_STATUS = 'SENT' and :P3_ALLOW_FORWARD = 'Y'", None),
        ('ACKNOWLEDGE', 'Acknowledge', False, 'fa-check', ":P3_RESPONSE_STATUS in ('PENDING','OVERDUE')", None),
        ('FLAG', 'Flag', False, 'fa-flag-o', ":P3_IS_RECIPIENT = 'Y'", None),
        ('CREATE_TASK', 'Create task', False, 'fa-tasks', ":P3_STATUS = 'SENT'", None),
        ('ARCHIVE', 'Archive', False, 'fa-archive', ":P3_IS_RECIPIENT = 'Y'", None),
        ('DELETE', 'Delete', False, 'fa-trash-o', ":P3_IS_RECIPIENT = 'Y'", 'Move this message to Trash?'),
        ('RECALL', 'Recall', False, 'fa-undo', ":P3_IS_SENDER = 'Y' and :P3_STATUS = 'SENT'", 'Recall this message? It only works while nobody has opened it.'),
        ('EDIT_DRAFT', 'Edit draft', True, 'fa-pencil', ":P3_IS_SENDER = 'Y' and :P3_STATUS in ('DRAFT','REJECTED')", None)], start=1):
    p.button(name, label, (seq + 1) * 10, acts, hot=hot, icon=icon, condition=cond, cond_type='EXPRESSION', confirm=confirm,
             action='SUBMIT')
p.process('Check access and load', """declare
  r emh_messages%rowtype;
begin
  if emh_security_pkg.can_view_message(:P3_MESSAGE_ID) = 'N' then
    emh_util_pkg.log_event('ACCESS_DENIED', 'MESSAGE', :P3_MESSAGE_ID);
    raise_application_error(-20911, tr('You do not have access to this message.'));
  end if;
  begin
    select * into r from emh_messages where message_id = :P3_MESSAGE_ID;
  exception
    when no_data_found then
      raise_application_error(-20911, tr('This message does not exist. Open it from your mailbox.'));
  end;
  :P3_REF_NO    := nvl(r.ref_no, tr('draft'));
  :P3_STATUS    := r.status;
  :P3_IS_SENDER := case when r.sender_emp_id = :G_EMP_ID then 'Y' else 'N' end;
  select case when count(*) > 0 then 'Y' else 'N' end, max(response_status)
    into :P3_IS_RECIPIENT, :P3_RESPONSE_STATUS
    from emh_message_recipients where message_id = r.message_id and emp_id = :G_EMP_ID;
  select allow_forward into :P3_ALLOW_FORWARD from emh_classifications where class_code = r.class_code;
  :P3_CAN_SIGN := emh_sign_pkg.can_sign(r.message_id);
  if :P3_IS_RECIPIENT = 'Y' then
    emh_mail_pkg.mark_read(r.message_id);
  end if;
end;""", 10, point='BEFORE_HEADER')
for seq, (req, code, msg, target) in enumerate([
        ('REPLY', ":P4_MESSAGE_ID := emh_mail_pkg.reply(:P3_MESSAGE_ID, 'N');", None, 4),
        ('REPLY_ALL', ":P4_MESSAGE_ID := emh_mail_pkg.reply(:P3_MESSAGE_ID, 'Y');", None, 4),
        ('FORWARD', ':P4_MESSAGE_ID := emh_mail_pkg.forward(:P3_MESSAGE_ID);', None, 4),
        ('EDIT_DRAFT', ':P4_MESSAGE_ID := :P3_MESSAGE_ID;', None, 4),
        ('ACKNOWLEDGE', 'emh_mail_pkg.acknowledge(:P3_MESSAGE_ID);', 'Acknowledged. The sender has been told you received it.', 3),
        ('FLAG', 'emh_mail_pkg.toggle_flag(:P3_MESSAGE_ID);', 'Flag changed.', 3),
        ('CREATE_TASK', ':P21_TASK_ID := emh_ops_pkg.create_task_from_message(:P3_MESSAGE_ID, :G_EMP_ID);', 'Task created from this message.', 20),
        ('ARCHIVE', "emh_mail_pkg.move_to_folder(:P3_MESSAGE_ID, 'ARCHIVE');", 'Moved to Archive.', 2),
        ('DELETE', "emh_mail_pkg.move_to_folder(:P3_MESSAGE_ID, 'TRASH');", 'Moved to Trash.', 2),
        ('RECALL', 'emh_mail_pkg.recall(:P3_MESSAGE_ID);', 'Recalled. Recipients no longer see it.', 3)], start=1):
    p.process(req.replace('_', ' ').capitalize(), 'begin\n  ' + code + '\nend;', seq * 10, when_button=req, success=msg)
p.branch('To compose', 'f?p=&APP_ID.:4:&APP_SESSION.::&DEBUG.:RP,4:P4_MESSAGE_ID:&P4_MESSAGE_ID.', 10,
         when=":REQUEST in ('REPLY','REPLY_ALL','FORWARD','EDIT_DRAFT')")
p.branch('To tasks', 'f?p=&APP_ID.:20:&APP_SESSION.::&DEBUG.:::&success_msg=#SUCCESS_MSG#', 20, when=":REQUEST = 'CREATE_TASK'")
p.branch('To mailbox', 'f?p=&APP_ID.:2:&APP_SESSION.::&DEBUG.:::&success_msg=#SUCCESS_MSG#', 30, when=":REQUEST in ('ARCHIVE','DELETE')")
p.branch('Stay', 'f?p=&APP_ID.:3:&APP_SESSION.::&DEBUG.::P3_MESSAGE_ID:&P3_MESSAGE_ID.&success_msg=#SUCCESS_MSG#', 40)
p.classic('Conversation', """select m.message_id,
       emh_util_pkg.loc(e.full_name, e.full_name_ar) as user_name,
       to_char(m.sent_on, 'DD Mon YYYY HH24:MI') as event_date,
       m.ref_no || ' - ' || m.subject  as event_title,
       dbms_lob.substr(m.body_text, 300, 1) as event_desc,
       case when m.message_id = :P3_MESSAGE_ID then 'is-new' end as event_status,
       tr('Message')                   as event_type,
       'fa fa-envelope-o'              as event_icon,
       null                            as event_modifiers,
       'u-color-' || (mod(e.emp_id, 45) + 1) as user_color,
       substr(emh_util_pkg.loc(e.full_name, e.full_name_ar), 1, 1) as user_avatar,
       null                            as event_attributes,
       case when m.message_id <> :P3_MESSAGE_ID then apex_page.get_url(p_page => 3, p_items => 'P3_MESSAGE_ID', p_values => m.message_id) end as event_link
  from emh_messages m join emh_employees e on e.emp_id = m.sender_emp_id
 where m.thread_id = (select thread_id from emh_messages where message_id = :P3_MESSAGE_ID)
   and m.status = 'SENT'
   and emh_security_pkg.can_view_message(m.message_id) = 'Y'
 order by m.sent_on""", 30, row_template=RPT_TIMELINE, no_data='This is the only message in the conversation.')
# Attachments: the main document as a card, then the additional files; each opens in the viewer (page 6).
ATT_HELPERS = """  function size_label (n number) return varchar2 is
  begin
    return case when n < 1024 then n || ' B' when n < 1048576 then round(n / 1024, 1) || ' KB'
                else round(n / 1048576, 1) || ' MB' end;
  end;
  function file_icon (p_name varchar2) return varchar2 is
  begin
    return case lower(regexp_substr(p_name, '\\.([[:alnum:]]+)$', 1, 1, null, 1))
             when 'pdf' then 'fa-file-pdf-o' when 'csv' then 'fa-file-excel-o' when 'xlsx' then 'fa-file-excel-o'
             when 'docx' then 'fa-file-word-o' when 'pptx' then 'fa-file-powerpoint-o' when 'zip' then 'fa-file-archive-o'
             when 'png' then 'fa-file-image-o' when 'jpg' then 'fa-file-image-o' when 'txt' then 'fa-file-text-o'
             else 'fa-file-o' end;
  end;
  function sig_badge (p_status varchar2) return varchar2 is
  begin
    return case p_status
      when 'SIGNED'  then '<span class="emh-sig emh-sig--valid"><span class="fa fa-certificate" aria-hidden="true"></span> ' || tr('Signed') || '</span>'
      when 'CHANGED' then '<span class="emh-sig emh-sig--changed"><span class="fa fa-exclamation-triangle" aria-hidden="true"></span> ' || tr('Changed since signing') || '</span>'
    end;
  end;
  function dl_url (p_id number) return varchar2 is
  begin
    return apex_page.get_url(p_page => :APP_PAGE_ID, p_request => 'APPLICATION_PROCESS=EMH_DOWNLOAD',
                             p_items => 'G_ATTACHMENT_ID,G_INLINE', p_values => p_id || ',N', p_plain_url => true);
  end;
"""
p.dynamic('Attachments', """declare
  v_out clob;
  v_n   pls_integer := 0;
""" + ATT_HELPERS + """begin
  if emh_security_pkg.can_view_message(:P3_MESSAGE_ID) = 'N' then
    return null;
  end if;
  for a in (select attachment_id, file_name, file_size, attachment_role, emh_sign_pkg.attachment_status(attachment_id) as sig
              from emh_attachments where message_id = :P3_MESSAGE_ID
             order by case attachment_role when 'MAIN' then 0 else 1 end, file_name, attachment_id) loop
    v_n := v_n + 1;
    if a.attachment_role = 'MAIN' then
      v_out := v_out || '<section class="emh-maindoc" aria-label="' || tr('Main document') || '">'
        || '<span class="emh-maindoc__icon fa ' || file_icon(a.file_name) || '" aria-hidden="true"></span>'
        || '<div class="emh-maindoc__text"><span class="emh-maindoc__label">' || tr('Main document') || '</span>'
        || '<span class="emh-maindoc__name">' || apex_escape.html(a.file_name) || '</span>'
        || '<span class="emh-maindoc__meta">' || size_label(a.file_size) || ' ' || sig_badge(a.sig) || '</span></div>'
        || '<div class="emh-maindoc__actions">'
        || '<a class="t-Button t-Button--hot t-Button--small emh-preview" href="' || apex_page.get_url(p_page => 6, p_items => 'P6_ATTACHMENT_ID', p_values => a.attachment_id) || '">'
        || '<span class="fa fa-eye" aria-hidden="true"></span> ' || tr('Preview') || '</a>'
        || '<a class="t-Button t-Button--small" href="' || dl_url(a.attachment_id) || '"><span class="fa fa-download" aria-hidden="true"></span> ' || tr('Download') || '</a>'
        || '</div></section>';
    else
      if v_n = 1 or v_out not like '%emh-attlist%' then
        v_out := v_out || '<h3 class="emh-attlist__title">' || tr('Additional attachments') || '</h3><ul class="emh-attlist">';
      end if;
      v_out := v_out || '<li class="emh-attlist__item"><span class="fa ' || file_icon(a.file_name) || '" aria-hidden="true"></span>'
        || '<a class="emh-attlist__name emh-preview" href="' || apex_page.get_url(p_page => 6, p_items => 'P6_ATTACHMENT_ID', p_values => a.attachment_id) || '">'
        || apex_escape.html(a.file_name) || '</a><span class="emh-attlist__meta">' || size_label(a.file_size) || '</span>'
        || sig_badge(a.sig)
        || '<a class="emh-attlist__dl" href="' || dl_url(a.attachment_id) || '" title="' || tr('Download') || '" aria-label="' || tr('Download') || ' ' || apex_escape.html(a.file_name) || '"><span class="fa fa-download" aria-hidden="true"></span></a></li>';
    end if;
  end loop;
  if v_out like '%emh-attlist%' then v_out := v_out || '</ul>'; end if;
  return v_out;
end;""", 40, template=R_STD, static_id='attachments', p_plug_display_condition_type='EXISTS',
          p_plug_display_when_condition='select 1 from emh_attachments where message_id = :P3_MESSAGE_ID')
sigs = p.dynamic('Signatures', """declare
  v_out clob;
  v_det varchar2(4000);
  v_st  varchar2(20);
begin
  if emh_security_pkg.can_view_message(:P3_MESSAGE_ID) = 'N' then
    return null;
  end if;
  for g in (select s.signature_id, s.sign_reason, s.sig_type, s.signed_on,
                   emh_util_pkg.loc(e.full_name, e.full_name_ar) as signer, emh_util_pkg.loc(e.job_title, e.job_title_ar) as job
              from emh_signatures s join emh_employees e on e.emp_id = s.signer_emp_id
             where s.message_id = :P3_MESSAGE_ID order by s.signed_on, s.signature_id) loop
    v_st := emh_sign_pkg.verify_status(g.signature_id);
    v_det := case when v_st <> 'VALID' then emh_sign_pkg.verify_detail(g.signature_id) end;
    v_out := v_out || '<li class="emh-signature emh-signature--' || lower(v_st) || '">'
      || '<span class="emh-signature__seal fa ' || case v_st when 'VALID' then 'fa-certificate' when 'UNVERIFIED' then 'fa-question-circle' else 'fa-exclamation-triangle' end || '" aria-hidden="true"></span>'
      || '<div class="emh-signature__text"><span class="emh-signature__who">' || apex_escape.html(g.signer) || '</span>'
      || '<span class="emh-signature__role">' || apex_escape.html(g.job) || ' &middot; '
      || case g.sign_reason when 'AUTHOR' then tr('Signed as the sender') when 'APPROVAL' then tr('Signed as the approver') else tr('Signed as a recipient (receipt)') end
      || '</span><span class="emh-signature__when">' || to_char(g.signed_on, 'DD Mon YYYY HH24:MI') || ' &middot; '
      || case g.sig_type when 'SEAL' then tr('EMH seal') else tr('Personal certificate') end || '</span>'
      || case when v_det is not null then '<span class="emh-signature__detail">' || apex_escape.html(v_det) || '</span>' end
      || '</div><span class="emh-signature__status">'
      || case v_st when 'VALID' then tr('Valid') when 'CHANGED' then tr('Changed since signing') when 'TAMPERED' then tr('Signature record altered')
                   else tr('Not verified') end
      || '</span></li>';
  end loop;
  if v_out is null then
    return '<p class="emh-signatures__empty">' || tr('Nobody has signed this message yet. A signature covers the text, the details (sender, recipients, classification, dates) and every attachment.') || '</p>';
  end if;
  return '<ul class="emh-signatures">' || v_out || '</ul>';
end;""", 45, template=R_STD, static_id='signatures',
               p_plug_display_condition_type='EXPRESSION',
               p_plug_display_when_condition=":P3_STATUS = 'SENT' or exists (select 1 from emh_signatures where message_id = :P3_MESSAGE_ID)",
               p_plug_display_when_cond2='SQL')
p.button('SIGN', 'Sign', 10, sigs, hot=True, icon='fa-pencil-square-o', condition=":P3_CAN_SIGN = 'Y'", cond_type='EXPRESSION',
         confirm='Sign this message? Your signature covers the text, the details and every attachment as they are now.',
         confirm_style='information')
p.button('VERIFY', 'Verify signatures', 20, sigs, icon='fa-shield', cond_type='EXISTS',
         condition='select 1 from emh_signatures where message_id = :P3_MESSAGE_ID')
p.process('Sign', """declare
  v_id number;
begin
  v_id := emh_sign_pkg.sign(:P3_MESSAGE_ID);
end;""", 110, when_button='SIGN', success='Signed. Your signature covers the text, the details and every attachment.')
p.process('Verify signatures', """declare
  v_res varchar2(20);
begin
  v_res := emh_sign_pkg.verify_message(:P3_MESSAGE_ID);
  apex_application.g_print_success_message := case v_res
    when 'VALID' then tr('All signatures are valid: nothing has changed since signing.')
    when 'CHANGED' then tr('Warning: the message, its details or an attachment changed after signing. See the signatures below.')
    when 'TAMPERED' then tr('Warning: a signature record was altered. The governance office has been told.')
    else tr('There is no signature to verify.') end;
end;""", 120, when_button='VERIFY')
hold = p.static('Legal hold', '<p>Governance officers can place this message on legal hold so the retention purge keeps it.</p>', 50,
                template=R_STD, p_plug_display_condition_type='EXPRESSION',
                p_plug_display_when_condition="emh_util_pkg.has_role('GOV_OFFICER') = 'Y' and :P3_STATUS = 'SENT'",
                p_plug_display_when_cond2='PLSQL')
p.item('P3_HOLD_REASON', 10, hold, 'NATIVE_TEXT_FIELD', prompt='Reason', size=60, maxlength=400)
p.button('PLACE_HOLD', 'Place legal hold', 10, hold, position='NEXT', icon='fa-lock')
p.button('LIFT_HOLD', 'Lift legal hold', 20, hold, position='NEXT', icon='fa-unlock')
p.process('Legal hold', "begin\n  emh_gov_pkg.set_legal_hold(:P3_MESSAGE_ID, case :REQUEST when 'PLACE_HOLD' then 'Y' else 'N' end, :P3_HOLD_REASON);\nend;",
          200, when=":REQUEST in ('PLACE_HOLD','LIFT_HOLD')", success='Legal hold updated.')

# ------------------------------------------------------------- page 4
p = Page(4, 'Compose', 'Compose', template=P_STD, protection='C',
         help_text='Write a message. Confidential and Restricted messages go to your manager for approval before delivery.')
f = p.static('New message', '', 10, template=R_STD)
p.item('P4_MESSAGE_ID', 5, f, 'NATIVE_HIDDEN', protection='S')
p.item('P4_TO', 10, f, 'NATIVE_POPUP_LOV', prompt='To', named_lov='LOV_EMPLOYEES', p_multi_value_type='SEPARATED',
       p_multi_value_separator=':', p_lov_display_extra='NO')
p.item('P4_CC', 20, f, 'NATIVE_POPUP_LOV', prompt='Cc', named_lov='LOV_EMPLOYEES', p_multi_value_type='SEPARATED',
       p_multi_value_separator=':', p_lov_display_extra='NO')
p.item('P4_BCC', 30, f, 'NATIVE_POPUP_LOV', prompt='Bcc', named_lov='LOV_EMPLOYEES', p_multi_value_type='SEPARATED',
       p_multi_value_separator=':', p_lov_display_extra='NO')
p.item('P4_LISTS', 40, f, 'NATIVE_POPUP_LOV', prompt='Distribution lists', named_lov='LOV_DISTRIBUTION_LISTS',
       p_multi_value_type='SEPARATED', p_multi_value_separator=':', p_lov_display_extra='NO')
p.item('P4_SUBJECT', 50, f, 'NATIVE_TEXT_FIELD', prompt='Subject', required=True, size=80, maxlength=400)
p.item('P4_CLASS_CODE', 60, f, 'NATIVE_SELECT_LIST', prompt='Classification', named_lov='LOV_CLASSIFICATIONS', default='INTERNAL',
       span=3, p_lov_display_null='NO')
p.item('P4_CATEGORY_CODE', 70, f, 'NATIVE_SELECT_LIST', prompt='Category', named_lov='LOV_CATEGORIES', default='INFO', span=3,
       new_row=False, p_lov_display_null='NO')
p.item('P4_PRIORITY', 80, f, 'NATIVE_SELECT_LIST', prompt='Priority', named_lov='LOV_PRIORITY', default='NORMAL', span=3,
       new_row=False, p_lov_display_null='NO')
p.item('P4_RESPONSE_REQUIRED', 90, f, 'NATIVE_SELECT_LIST', prompt='Response required', named_lov='LOV_YES_NO', default='N',
       span=3, new_row=False, p_lov_display_null='NO')
p.item('P4_PROJECT_ID', 100, f, 'NATIVE_SELECT_LIST', prompt='Project', named_lov='LOV_MY_PROJECTS', span=4)
p.item('P4_OPERATION_ID', 110, f, 'NATIVE_SELECT_LIST', prompt='Operation', named_lov='LOV_OPERATIONS', span=4, new_row=False)
p.item('P4_RESPONSE_DUE_ON', 120, f, 'NATIVE_DATE_PICKER_APEX', prompt='Reply needed by (leave empty for the standard deadline)',
       span=4, new_row=False, p_format_mask='DD-MON-YYYY HH24:MI', p_attribute_01='Y',
       p_display_when="P4_RESPONSE_REQUIRED", p_display_when_type=None)
p.item('P4_POLICY_HINT', 130, f, 'NATIVE_DISPLAY_ONLY', prompt='Policy check', p_tag_css_classes='emh-policy-hint',
       p_escape_on_http_output='Y')
p.item('P4_BODY', 140, f, 'NATIVE_TEXTAREA', prompt='Message', required=True, height=14, size=80)
p.item('P4_MAIN_ATTACHMENT', 145, f, 'NATIVE_FILE', prompt='Main document', p_attribute_01='APEX_APPLICATION_TEMP_FILES',
       p_attribute_09='REQUEST', p_attribute_10='N', p_attribute_12='INLINE', p_attribute_13='Drag the main document here or choose it',
       p_attribute_15='20480', p_attribute_18='N', span=6,
       p_inline_help_text='The document this message is about, such as the decision or the change form. Decision records and change requests need one. A new main document replaces the current one, which stays as an additional attachment.')
p.item('P4_ATTACHMENTS', 150, f, 'NATIVE_FILE', prompt='Additional attachments', p_attribute_01='APEX_APPLICATION_TEMP_FILES',
       p_attribute_09='REQUEST', p_attribute_10='N', p_attribute_12='INLINE', p_attribute_13='Drag files here or choose files',
       p_attribute_15='20480', p_attribute_18='Y', span=6, new_row=False)
p.item('P4_SIGN_ON_SEND', 160, f, 'NATIVE_YES_NO', prompt='Sign when sent', default='N',
       p_inline_help_text='Adds your EMH signature when the message is delivered (after approval, if it needs one). It covers the text, the details and every attachment.')
p.item('P4_ATT_ID', 170, f, 'NATIVE_HIDDEN', protection='S')
p.dynamic('Attachments of this draft', """declare
  v_out clob;
""" + ATT_HELPERS + """  function act (p_req varchar2, p_id number, p_label varchar2, p_icon varchar2) return varchar2 is
  begin
    return '<a class="emh-attlist__act" href="' || apex_page.get_url(p_page => 4, p_request => p_req,
             p_items => 'P4_MESSAGE_ID,P4_ATT_ID', p_values => :P4_MESSAGE_ID || ',' || p_id) || '">'
        || '<span class="fa ' || p_icon || '" aria-hidden="true"></span> ' || p_label || '</a>';
  end;
begin
  for a in (select attachment_id, file_name, file_size, attachment_role from emh_attachments
             where message_id = :P4_MESSAGE_ID
             order by case attachment_role when 'MAIN' then 0 else 1 end, file_name, attachment_id) loop
    v_out := v_out || '<li class="emh-attlist__item' || case when a.attachment_role = 'MAIN' then ' is-main' end || '">'
      || '<span class="fa ' || file_icon(a.file_name) || '" aria-hidden="true"></span>'
      || '<span class="emh-attlist__name">' || apex_escape.html(a.file_name) || '</span>'
      || '<span class="emh-attlist__meta">' || size_label(a.file_size) || '</span>'
      || case when a.attachment_role = 'MAIN' then '<span class="emh-chip emh-chip--doc">' || tr('Main document') || '</span>'
              else act('MAKE_MAIN', a.attachment_id, tr('Make main'), 'fa-star-o') end
      || act('REMOVE_ATT', a.attachment_id, tr('Remove'), 'fa-times')
      || '</li>';
  end loop;
  return case when v_out is not null then
    '<p class="emh-attlist__hint">' || tr('Saved with this draft. Save your changes before you use these links.') || '</p><ul class="emh-attlist">' || v_out || '</ul>' end;
end;""", 20, template=R_STD, static_id='draft-attachments', p_plug_display_condition_type='EXISTS',
          p_plug_display_when_condition='select 1 from emh_attachments where message_id = :P4_MESSAGE_ID')
p.button('CANCEL', 'Cancel', 10, f, action='REDIRECT_PAGE', position='PREVIOUS', url='f?p=&APP_ID.:2:&APP_SESSION.::&DEBUG.:::')
p.button('SAVE', 'Save draft', 20, f, position='NEXT')
p.button('SEND', 'Send', 30, f, hot=True, position='NEXT', icon='fa-send')
p.process('Load draft', """begin
  if :P4_MESSAGE_ID is not null then
    select subject, emh_util_pkg.html_to_text(body_html), class_code, category_code, priority, project_id, operation_id,
           response_required, to_char(response_due_on, 'DD-MON-YYYY HH24:MI'), sign_on_send
      into :P4_SUBJECT, :P4_BODY, :P4_CLASS_CODE, :P4_CATEGORY_CODE, :P4_PRIORITY,
           :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED, :P4_RESPONSE_DUE_ON, :P4_SIGN_ON_SEND
      from emh_messages
     where message_id = :P4_MESSAGE_ID
       and sender_emp_id = :G_EMP_ID
       and status in ('DRAFT','REJECTED');
    select listagg(case when recipient_type = 'TO'  then emp_id end, ':') within group (order by emp_id),
           listagg(case when recipient_type = 'CC'  then emp_id end, ':') within group (order by emp_id),
           listagg(case when recipient_type = 'BCC' then emp_id end, ':') within group (order by emp_id)
      into :P4_TO, :P4_CC, :P4_BCC
      from emh_message_recipients where message_id = :P4_MESSAGE_ID;
  end if;
exception
  when no_data_found then
    raise_application_error(-20911, tr('This draft does not exist or is not yours.'));
end;""", 10, point='BEFORE_HEADER')
p.process('Draft attachment action', """begin
  if :REQUEST = 'MAKE_MAIN' then
    emh_mail_pkg.set_main_attachment(:P4_ATT_ID);
  else
    emh_mail_pkg.remove_attachment(:P4_ATT_ID);
  end if;
  :P4_ATT_ID := null;
  -- reload without the request, so a browser refresh does not repeat the action
  apex_util.redirect_url(apex_page.get_url(p_page => 4, p_items => 'P4_MESSAGE_ID', p_values => :P4_MESSAGE_ID));
end;""", 5, point='BEFORE_HEADER', when=":REQUEST in ('MAKE_MAIN','REMOVE_ATT')")
p.da_server('Policy hint', 'P4_SUBJECT,P4_BODY', ':P4_POLICY_HINT := emh_gov_pkg.preview_dlp(:P4_SUBJECT, :P4_BODY);',
            'P4_SUBJECT,P4_BODY', 'P4_POLICY_HINT', 10, event='keyup')
p.validation('At least one recipient', ':P4_TO is not null or :P4_CC is not null or :P4_BCC is not null or :P4_LISTS is not null',
             'Add at least one recipient.', 10, when=":REQUEST = 'SEND'")
p.validation('Due date in the future', ":P4_RESPONSE_DUE_ON is null or to_date(:P4_RESPONSE_DUE_ON, 'DD-MON-YYYY HH24:MI') > sysdate",
             'The reply date must be in the future.', 20)
p.validation('Main document attached', ":P4_MAIN_ATTACHMENT is not null or emh_mail_pkg.needs_main_document(:P4_CATEGORY_CODE, :P4_MESSAGE_ID) = 'N'",
             'This category needs a main document. Attach it as the main document before sending.', 30,
             item='P4_MAIN_ATTACHMENT', when=":REQUEST = 'SEND'")
p.process('Save or send', """declare
  v_outcome varchar2(30);
  v_att     number;
  v_html    clob := '<p>' || replace(apex_escape.html(:P4_BODY), chr(10), '<br>') || '</p>';
  v_due     date := to_date(:P4_RESPONSE_DUE_ON, 'DD-MON-YYYY HH24:MI');
  v_ref     emh_messages.ref_no%type;
begin
  if :P4_MESSAGE_ID is null then
    :P4_MESSAGE_ID := emh_mail_pkg.create_draft(:P4_SUBJECT, v_html, :P4_PRIORITY, :P4_CLASS_CODE, :P4_CATEGORY_CODE,
                        :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED, v_due);
  else
    emh_mail_pkg.update_draft(:P4_MESSAGE_ID, :P4_SUBJECT, v_html, :P4_PRIORITY, :P4_CLASS_CODE, :P4_CATEGORY_CODE,
                        :P4_PROJECT_ID, :P4_OPERATION_ID, :P4_RESPONSE_REQUIRED, v_due);
  end if;
  emh_mail_pkg.set_recipients(:P4_MESSAGE_ID, :P4_TO, :P4_CC, :P4_BCC, :P4_LISTS);
  emh_mail_pkg.set_sign_on_send(:P4_MESSAGE_ID, nvl(:P4_SIGN_ON_SEND, 'N'));
  for f in (select filename, mime_type, blob_content from apex_application_temp_files
             where name in (select column_value from apex_string.split(:P4_MAIN_ATTACHMENT, ':'))) loop
    v_att := emh_mail_pkg.add_attachment(:P4_MESSAGE_ID, f.filename, f.mime_type, f.blob_content, 'MAIN');
  end loop;
  for f in (select filename, mime_type, blob_content from apex_application_temp_files
             where name in (select column_value from apex_string.split(:P4_ATTACHMENTS, ':'))) loop
    v_att := emh_mail_pkg.add_attachment(:P4_MESSAGE_ID, f.filename, f.mime_type, f.blob_content);
  end loop;
  if :REQUEST = 'SEND' then
    v_outcome := emh_mail_pkg.send_message(:P4_MESSAGE_ID);
    select ref_no into v_ref from emh_messages where message_id = :P4_MESSAGE_ID;
    apex_application.g_print_success_message := case v_outcome
      when 'SENT' then tr('Sent as %0.', v_ref)
      when 'PENDING_APPROVAL' then tr('Sent for approval. Recipients get it once it is approved.')
      when 'BLOCKED' then tr('Not sent: the message contains information that policy does not allow. The governance office has been told.')
    end;
  else
    apex_application.g_print_success_message := tr('Draft saved.');
  end if;
end;""", 10, when=":REQUEST in ('SAVE','SEND')")
p.branch('To message', 'f?p=&APP_ID.:3:&APP_SESSION.::&DEBUG.:RP,3:P3_MESSAGE_ID:&P4_MESSAGE_ID.&success_msg=#SUCCESS_MSG#', 10)

# ------------------------------------------------------------- page 6: attachment viewer
p = Page(6, 'Attachment', 'Attachment', template=P_MODAL, mode='MODAL', dialog_width='1000', dialog_height='auto', protection='C',
         help_text='Shows an attachment without leaving EMH. PDF files and images are shown as they are, text and CSV files as text or a table; other files can be downloaded.')
p.dynamic('Viewer', """declare
  r       emh_attachments%rowtype;
  v_ext   varchar2(10);
  v_inl   varchar2(4000);
  v_prev  number;
  v_next  number;
  v_pos   number;
  v_cnt   number;
  v_body  clob;
  v_txt   varchar2(32767);
  v_rows  apex_t_varchar2;
  v_cells apex_t_varchar2;
  c_max   constant pls_integer := 30000;
""" + ATT_HELPERS + """  function nav (p_id number, p_label varchar2, p_icon varchar2, p_rel varchar2) return varchar2 is
  begin
    if p_id is null then
      return '<span class="emh-viewer__nav is-disabled" aria-disabled="true"><span class="fa ' || p_icon || '" aria-hidden="true"></span> ' || p_label || '</span>';
    end if;
    return '<a class="emh-viewer__nav" rel="' || p_rel || '" data-key="' || p_rel || '" href="'
        || apex_page.get_url(p_page => 6, p_items => 'P6_ATTACHMENT_ID', p_values => p_id, p_plain_url => true) || '">'
        || '<span class="fa ' || p_icon || '" aria-hidden="true"></span> ' || p_label || '</a>';
  end;
begin
  begin
    select * into r from emh_attachments where attachment_id = :P6_ATTACHMENT_ID;
  exception when no_data_found then
    return '<p class="emh-viewer__none">' || tr('This file does not exist.') || '</p>';
  end;
  if emh_security_pkg.can_view_message(r.message_id) = 'N' then
    emh_util_pkg.log_event('DOWNLOAD_DENIED', 'ATTACHMENT', r.attachment_id);
    return '<p class="emh-viewer__none">' || tr('Access denied.') || '</p>';
  end if;
  select prev_id, next_id, pos, cnt into v_prev, v_next, v_pos, v_cnt
    from (select attachment_id,
                 lag(attachment_id)  over (order by case attachment_role when 'MAIN' then 0 else 1 end, file_name, attachment_id) as prev_id,
                 lead(attachment_id) over (order by case attachment_role when 'MAIN' then 0 else 1 end, file_name, attachment_id) as next_id,
                 row_number() over (order by case attachment_role when 'MAIN' then 0 else 1 end, file_name, attachment_id) as pos,
                 count(*) over () as cnt
            from emh_attachments where message_id = r.message_id)
   where attachment_id = r.attachment_id;
  v_ext := lower(regexp_substr(r.file_name, '\\.([[:alnum:]]+)$', 1, 1, null, 1));
  v_inl := apex_page.get_url(p_page => 6, p_request => 'APPLICATION_PROCESS=EMH_DOWNLOAD',
                             p_items => 'G_ATTACHMENT_ID,G_INLINE', p_values => r.attachment_id || ',Y', p_plain_url => true);

  if v_ext = 'pdf' then
    v_body := '<iframe class="emh-viewer__frame" title="' || apex_escape.html_attribute(r.file_name) || '" src="' || v_inl || '"></iframe>';
  elsif v_ext in ('png', 'jpg', 'jpeg') then
    v_body := '<div class="emh-viewer__image"><img src="' || v_inl || '" alt="' || apex_escape.html_attribute(r.file_name) || '"></div>';
  elsif v_ext in ('txt', 'csv') then
    emh_util_pkg.log_event('ATTACHMENT_PREVIEW', 'ATTACHMENT', r.attachment_id, r.file_name);
    v_txt := utl_i18n.raw_to_char(dbms_lob.substr(r.file_content, c_max, 1), 'AL32UTF8');
    if v_ext = 'csv' then
      v_rows := apex_string.split(replace(v_txt, chr(13)), chr(10));
      v_body := '<div class="emh-viewer__sheet"><table class="emh-viewer__table">';
      for i in 1 .. least(v_rows.count, 500) loop
        continue when trim(v_rows(i)) is null;
        v_cells := apex_string.split(v_rows(i), ',');
        v_body := v_body || '<tr>';
        for j in 1 .. v_cells.count loop
          v_body := v_body || case when i = 1 then '<th scope="col">' else '<td>' end
                  || apex_escape.html(trim(both '"' from v_cells(j))) || case when i = 1 then '</th>' else '</td>' end;
        end loop;
        v_body := v_body || '</tr>';
      end loop;
      v_body := v_body || '</table></div>';
    else
      v_body := '<pre class="emh-viewer__text">' || apex_escape.html(v_txt) || '</pre>';
    end if;
    if r.file_size > c_max then
      v_body := v_body || '<p class="emh-viewer__more">' || tr('Showing the first part of the file. Download it to see all of it.') || '</p>';
    end if;
  else
    v_body := '<div class="emh-viewer__none"><span class="fa ' || file_icon(r.file_name) || '" aria-hidden="true"></span>'
           || '<p>' || tr('This type of file cannot be shown here. Download it to open it in its own program.') || '</p>'
           || '<a class="t-Button t-Button--hot" href="' || dl_url(r.attachment_id) || '"><span class="fa fa-download" aria-hidden="true"></span> ' || tr('Download') || '</a></div>';
  end if;

  return '<div class="emh-viewer">'
    || '<header class="emh-viewer__head"><span class="emh-viewer__icon fa ' || file_icon(r.file_name) || '" aria-hidden="true"></span>'
    || '<div class="emh-viewer__title"><h2 class="emh-viewer__name">' || apex_escape.html(r.file_name) || '</h2>'
    || '<span class="emh-viewer__meta"><span class="emh-chip emh-chip--' || case r.attachment_role when 'MAIN' then 'doc' else 'plain' end || '">'
    || case r.attachment_role when 'MAIN' then tr('Main document') else tr('Additional attachment') end || '</span> '
    || size_label(r.file_size) || ' &middot; ' || apex_escape.html(r.mime_type) || ' ' || sig_badge(emh_sign_pkg.attachment_status(r.attachment_id))
    || '</span></div>'
    || '<nav class="emh-viewer__navs" aria-label="' || tr('Attachments') || '">' || nav(v_prev, tr('Previous'), 'fa-chevron-left', 'prev')
    || '<span class="emh-viewer__pos">' || tr('%0 of %1', v_pos, v_cnt) || '</span>' || nav(v_next, tr('Next'), 'fa-chevron-right', 'next')
    || '<a class="t-Button t-Button--small" href="' || dl_url(r.attachment_id) || '"><span class="fa fa-download" aria-hidden="true"></span> ' || tr('Download') || '</a>'
    || '</nav></header>'
    || '<div class="emh-viewer__body">' || v_body || '</div>'
    || '<footer class="emh-viewer__foot"><span class="fa fa-key" aria-hidden="true"></span> SHA-256 <code>' || r.sha256_hash || '</code></footer>'
    || '</div>';
end;""", 10, template=R_BLANK, static_id='viewer')
vw = p.static('Viewer items', '', 20, template=R_BLANK)
p.item('P6_ATTACHMENT_ID', 10, vw, 'NATIVE_HIDDEN', protection='S')

# ------------------------------------------------------------- page 0 (global page: regions only)
p0 = Page.__new__(Page); p0.id, p0.calls = 0, []
p0.dynamic('Classification banner', """declare
  v_class emh_messages.class_code%type;
  v_ref   emh_messages.ref_no%type;
begin
  if :APP_PAGE_ID = 3 and emh_security_pkg.can_view_message(:P3_MESSAGE_ID) = 'Y' then
    select class_code, ref_no into v_class, v_ref from emh_messages where message_id = :P3_MESSAGE_ID;
  elsif :APP_PAGE_ID = 4 then
    v_class := :P4_CLASS_CODE;
  end if;
  if v_class in ('CONFIDENTIAL','RESTRICTED') then
    return '<div class="emh-class-banner emh-class-banner--' || v_class || '" role="note">'
        || '<span class="fa ' || case v_class when 'RESTRICTED' then 'fa-lock' else 'fa-eye-slash' end || '" aria-hidden="true"></span>'
        || '<b>' || trc(v_class) || '</b><span>'
        || case v_class
             when 'RESTRICTED' then tr('Named recipients only. Do not forward, print or copy outside EMH.')
             else tr('Internal circulation on a need-to-know basis. Forwarding is logged.') end
        || case when v_ref is not null then ' &middot; ' || apex_escape.html(v_ref) end
        || '</span></div>';
  end if;
  return null;
exception
  when no_data_found then return null;
end;""", 1, position='REGION_POSITION_01',
   options='#DEFAULT#',
   p_plug_display_condition_type='EXPRESSION', p_plug_display_when_condition=':APP_PAGE_ID in (3, 4)',
   p_plug_display_when_cond2='PLSQL')

# ------------------------------------------------------------- page 5 notifications (dialog)
p = Page(5, 'Notifications', 'Notifications', template=P_MODAL, mode='MODAL', dialog_width='560', protection='C',
         help_text='Your latest notifications. Opening one marks it as read and takes you to the item.')
nl = p.dynamic('Notifications', """declare
  v_html  clob;
  v_count pls_integer := 0;
begin
  for n in (select notification_id, notif_type, title, link_page, link_id, is_read, created_on
              from emh_notifications
             where emp_id = :G_EMP_ID
               and (:P5_SHOW = 'ALL' or is_read = 'N' or created_on > sysdate - 7)
             order by created_on desc
             fetch first 50 rows only) loop
    v_count := v_count + 1;
    v_html := v_html
      || '<li class="emh-notif' || case when n.is_read = 'N' then ' is-unread' end || '">'
      || '<a href="javascript:apex.page.submit({request:''OPEN'',set:{P5_NOTIFICATION_ID:''' || n.notification_id || '''},showWait:true});">'
      || '<span class="emh-notif__icon fa ' || case n.notif_type
            when 'NEW_MAIL'          then 'fa-envelope-o'
            when 'APPROVAL_REQUEST'  then 'fa-check-square-o'
            when 'APPROVAL_DECISION' then 'fa-gavel'
            when 'TASK_ASSIGNED'     then 'fa-tasks'
            when 'RESPONSE_OVERDUE'  then 'fa-clock-o'
            when 'ESCALATION'        then 'fa-level-up'
            when 'POLICY_VIOLATION'  then 'fa-shield'
            else 'fa-undo' end || '" aria-hidden="true"></span>'
      || '<span class="emh-notif__text"><span class="emh-notif__title">' || apex_escape.html(n.title) || '</span>'
      || '<span class="emh-notif__meta">' || trc(n.notif_type) || ' &middot; '
      || apex_util.get_since(n.created_on) || '</span></span></a></li>';
  end loop;
  if v_count = 0 then
    return '<div class="emh-empty emh-empty--small"><span class="fa fa-bell-slash-o" aria-hidden="true"></span>'
        || '<b>' || tr('You are all caught up') || '</b><p>' || tr('New mail, approvals and tasks will show up here.') || '</p></div>';
  end if;
  return '<ul class="emh-notifs">' || v_html || '</ul>';
end;""", 10, template=R_BLANK, static_id='notifications')
p.item('P5_NOTIFICATION_ID', 10, nl, 'NATIVE_HIDDEN', protection='N', p_attribute_01='N')
p.item('P5_TARGET_URL', 30, nl, 'NATIVE_HIDDEN', protection='I', p_attribute_01='Y')
p.item('P5_SHOW', 20, nl, 'NATIVE_HIDDEN', protection='N', p_attribute_01='N')
bt = p.static('Buttons', '', 20, template=R_BTN, position='REGION_POSITION_03', options='#DEFAULT#:t-ButtonRegion--noUI')
p.button('SHOW_ALL', 'Show older', 10, bt, position='PREVIOUS', condition="nvl(:P5_SHOW, 'RECENT') <> 'ALL'",
         cond_type='EXPRESSION')
p.button('MARK_ALL', 'Mark all as read', 20, bt, hot=True, position='NEXT', icon='fa-check',
         condition="select 1 from emh_notifications where emp_id = :G_EMP_ID and is_read = 'N'", cond_type='EXISTS')
p.process('Open notification', """declare
  r emh_notifications%rowtype;
begin
  -- the row must belong to the signed-in user: the id comes from the browser
  select * into r from emh_notifications where notification_id = :P5_NOTIFICATION_ID and emp_id = :G_EMP_ID;
  emh_notify_pkg.mark_read(r.notification_id);
  :P5_TARGET_URL := case
    when r.link_page in (3, 4) and r.link_id is not null
                                     then apex_page.get_url(p_page => 3, p_clear_cache => '3', p_items => 'P3_MESSAGE_ID', p_values => r.link_id)
    when r.link_page in (30, 31)     then apex_page.get_url(p_page => 30)
    when r.link_page in (40, 41, 44) then apex_page.get_url(p_page => 40)
    when r.link_page = 20            then apex_page.get_url(p_page => 20)
    when r.link_page = 60            then apex_page.get_url(p_page => 61)
    else apex_page.get_url(p_page => 2)
  end;
exception
  when no_data_found then
    raise_application_error(-20911, tr('This notification does not exist or is not yours.'));
end;""", 20, when=":REQUEST = 'OPEN'")
p.process('Show older', "begin\n  :P5_SHOW := 'ALL';\nend;", 5, when_button='SHOW_ALL')
p.process('Mark all as read', "begin\n  emh_notify_pkg.mark_all_read;\nend;", 10, when_button='MARK_ALL',
          success='All notifications marked as read.')
p.calls.append(call('wwv_flow_imp_page.create_page_branch', p_id=ID(nid()), p_branch_name='To the notified item',
    p_branch_action='return :P5_TARGET_URL;', p_branch_point='AFTER_PROCESSING',
    p_branch_type='BRANCH_TO_FUNCTION_RETURNING_URL', p_branch_language='PLSQL', p_branch_sequence=5,
    p_branch_condition_type='EXPRESSION', p_branch_condition=":REQUEST = 'OPEN'", p_branch_condition_text='PLSQL'))
p.branch('Back to notifications', 'f?p=&APP_ID.:5:&APP_SESSION.::&DEBUG.:::', 10)

# --------------------------------------------------------- pages 10/11
p = Page(10, 'Projects', 'Projects', template=P_STD)
p.cards('Projects', """select project_id, project_code, project_name, health, trc(health) as health_l, status, pm_name, dept_name, progress_pct,
       mail_30d, open_responses, overdue_responses, open_tasks,
       tr('Mail, 30 days') as l_mail, tr('Open responses') as l_open, tr('Overdue') as l_overdue, tr('Open tasks') as l_tasks
  from v_emh_project_comm
 where status <> 'CANCELLED'
   and (   emh_util_pkg.has_role('PMO') = 'Y' or emh_util_pkg.has_role('ADMIN') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y'
        or exists (select 1 from emh_project_members m where m.project_id = v_emh_project_comm.project_id and m.emp_id = :G_EMP_ID))
 order by project_code""", 10, 'PROJECT_NAME', 'PROJECT_CODE',
        body_html="""<div class="emh-tile__facts"><span>&PM_NAME!HTML.</span><span>&DEPT_NAME!HTML.</span></div>
<div class="emh-progress" role="progressbar" aria-valuenow="&PROGRESS_PCT." aria-valuemin="0" aria-valuemax="100"><span style="width:&PROGRESS_PCT.%"></span></div>
<dl class="emh-tile__kpis"><div><dt>&L_MAIL.</dt><dd>&MAIL_30D.</dd></div><div><dt>&L_OPEN.</dt><dd>&OPEN_RESPONSES.</dd></div><div><dt>&L_OVERDUE.</dt><dd>&OVERDUE_RESPONSES.</dd></div><div><dt>&L_TASKS.</dt><dd>&OPEN_TASKS.</dd></div></dl>""",
        badge='HEALTH_L', badge_css='emh-card-badge emh-chip emh-chip--&HEALTH.', pk='PROJECT_ID', link='f?p=&APP_ID.:11:&APP_SESSION.::&DEBUG.:RP,11:P11_PROJECT_ID:&PROJECT_ID.')

p = Page(11, 'Project', 'Project &P11_PROJECT_CODE.', template=P_STD)
hd = p.dynamic('Project summary', """declare r v_emh_project_comm%rowtype;
begin
  begin
    select * into r from v_emh_project_comm where project_id = :P11_PROJECT_ID;
  exception
    when no_data_found then return null;      -- the page process already shows why
  end;
  return '<div class="emh-hero"><div class="emh-hero__code">' || apex_escape.html(r.project_code) || '</div>'
      || '<h1>' || apex_escape.html(r.project_name) || '</h1><p>' || apex_escape.html(r.pm_name) || ' &middot; '
      || apex_escape.html(r.dept_name) || ' &middot; <span class="emh-chip emh-chip--' || r.health || '">' || trc(r.health) || '</span></p></div>'
      || '<div class="emh-strip">'
      || '<div class="emh-strip__item"><div class="emh-strip__value">' || r.mail_total || '</div><div class="emh-strip__label">' || tr('Messages') || '</div></div>'
      || '<div class="emh-strip__item"><div class="emh-strip__value">' || r.open_responses || '</div><div class="emh-strip__label">' || tr('Open responses') || '</div></div>'
      || '<div class="emh-strip__item' || case when r.overdue_responses > 0 then ' emh-strip__item--alert' end || '"><div class="emh-strip__value">' || r.overdue_responses || '</div><div class="emh-strip__label">' || tr('Overdue') || '</div></div>'
      || '<div class="emh-strip__item"><div class="emh-strip__value">' || r.open_tasks || '</div><div class="emh-strip__label">' || tr('Open tasks') || '</div></div>'
      || '<div class="emh-strip__item"><div class="emh-strip__value">' || r.progress_pct || '%</div><div class="emh-strip__label">' || tr('Progress') || '</div></div></div>';
end;""", 10)
p.item('P11_PROJECT_ID', 10, hd, 'NATIVE_HIDDEN', protection='S')
p.item('P11_PROJECT_CODE', 20, hd, 'NATIVE_HIDDEN', protection='S')
p.process('Check access', """declare
  l_member pls_integer;
begin
  select count(*) into l_member from emh_projects where project_id = :P11_PROJECT_ID;
  if l_member = 0 then
    raise_application_error(-20911, tr('This project does not exist. Open it from the Projects page.'));
  end if;
  select count(*) into l_member from emh_project_members where project_id = :P11_PROJECT_ID and emp_id = :G_EMP_ID;
  if emh_security_pkg.can_manage_project(:P11_PROJECT_ID) = 'N'
     and emh_util_pkg.has_role('AUDITOR') = 'N'
     and l_member = 0 then
    raise_application_error(-20911, tr('You are not a member of this project.'));
  end if;
  select project_code into :P11_PROJECT_CODE from emh_projects where project_id = :P11_PROJECT_ID;
end;""", 10, point='BEFORE_HEADER')
tabs = nid()
p.calls.append(call('wwv_flow_imp_page.create_page_plug', p_id=ID(tabs), p_plug_name='Sections',
    p_region_template_options='#DEFAULT#', p_plug_template=R_BLANK, p_plug_display_sequence=15,
    p_plug_source_type='NATIVE_DISPLAY_SELECTOR',
    p_attributes=attrs(display_region_icons='N', include_show_all='N', rds_mode='STANDARD', remember_selection='SESSION')))
p.ir('Correspondence', """select m.message_id, m.ref_no, m.subject, emh_util_pkg.loc(e.full_name, e.full_name_ar) as sender, m.class_code, m.category_code,
       m.priority, m.sent_on, m.response_due_on,
       (select count(*) from emh_message_recipients r where r.message_id = m.message_id and r.response_status = 'OVERDUE') as overdue
  from emh_messages m join emh_employees e on e.emp_id = m.sender_emp_id
 where m.project_id = :P11_PROJECT_ID
   and m.status = 'SENT'
   and emh_security_pkg.can_view_message(m.message_id) = 'Y'""", 20,
     link=(msg_url(), '<span class="fa fa-envelope-o" aria-label="Open"></span>'), hidden=('MESSAGE_ID',),
     fmt={'SENT_ON': 'DD-MON-YYYY HH24:MI', 'RESPONSE_DUE_ON': 'DD-MON-YYYY HH24:MI'}, sort=('SENT_ON', 'DESC'),
     p_include_in_reg_disp_sel_yn='Y', template=R_STD)
p.ir('Open responses', """select message_id, ref_no, subject, recipient_name, recipient_dept, response_status, response_due_on, elapsed_hours
  from v_emh_response_tracking
 where project_id = :P11_PROJECT_ID and response_status in ('PENDING','OVERDUE')""", 30, hidden=('MESSAGE_ID',),
     html={'RESPONSE_STATUS': '<span class="emh-chip emh-chip--#RESPONSE_STATUS#">#RESPONSE_STATUS#</span>'},
     fmt={'RESPONSE_DUE_ON': 'DD-MON-YYYY HH24:MI'}, sort=('RESPONSE_DUE_ON', 'ASC'), p_include_in_reg_disp_sel_yn='Y', template=R_STD)
tk = p.ir('Tasks', """select task_id, title, assignee_name, status, priority, due_date, is_overdue, operation_code, source_ref_no
  from v_emh_tasks where project_id = :P11_PROJECT_ID""", 40, hidden=('TASK_ID',),
     html={'STATUS': '<span class="emh-chip emh-chip--#STATUS#">#STATUS#</span>'}, fmt={'DUE_DATE': 'DD-MON-YYYY'},
     p_include_in_reg_disp_sel_yn='Y', template=R_STD)
p.button('ADD_TASK', 'Add task', 10, tk, action='REDIRECT_PAGE', hot=True, position='RIGHT_OF_IR_SEARCH_BAR', icon='fa-plus',
         url='f?p=&APP_ID.:22:&APP_SESSION.::&DEBUG.:RP,22:P22_PROJECT_ID:&P11_PROJECT_ID.',
         condition="emh_security_pkg.can_add_task(:P11_PROJECT_ID, null) = 'Y'", cond_type='EXPRESSION')
p.refresh_after_dialog(tk)
p.ir('Team', """select emh_util_pkg.loc(e.full_name, e.full_name_ar) as full_name, emh_util_pkg.loc(e.job_title, e.job_title_ar) as job_title, emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as dept_name, m.member_role, m.added_on
  from emh_project_members m join emh_employees e on e.emp_id = m.emp_id join emh_departments d on d.dept_id = e.dept_id
 where m.project_id = :P11_PROJECT_ID""", 50, p_include_in_reg_disp_sel_yn='Y', template=R_STD)

# --------------------------------------------------------- pages 15/16
p = Page(15, 'Operations', 'Operations', template=P_STD)
p.cards('Operations', """select operation_id, operation_code, operation_name, trc(operation_type) as operation_type_l, status, trc(status) as status_l,
       sla_hours, dept_name, owner_name, nvl(project_code, tr('No project')) as project_code, mail_total, overdue_responses, open_tasks,
       tr('Response SLA %0 hours', sla_hours) as l_sla, tr('Messages') as l_messages, tr('Overdue') as l_overdue, tr('Open tasks') as l_tasks
  from v_emh_operation_comm
 where status not in ('CANCELLED')
 order by operation_code""", 10, 'OPERATION_NAME', 'OPERATION_CODE',
        body_html="""<div class="emh-tile__facts"><span>&OPERATION_TYPE_L.</span><span>&DEPT_NAME!HTML.</span><span>&PROJECT_CODE!HTML.</span></div>
<p class="emh-tile__sla">&L_SLA.</p>
<dl class="emh-tile__kpis"><div><dt>&L_MESSAGES.</dt><dd>&MAIL_TOTAL.</dd></div><div><dt>&L_OVERDUE.</dt><dd>&OVERDUE_RESPONSES.</dd></div><div><dt>&L_TASKS.</dt><dd>&OPEN_TASKS.</dd></div></dl>""",
        badge='STATUS_L', badge_css='emh-card-badge emh-chip emh-chip--&STATUS.', pk='OPERATION_ID', link='f?p=&APP_ID.:16:&APP_SESSION.::&DEBUG.:RP,16:P16_OPERATION_ID:&OPERATION_ID.')
p = Page(16, 'Operation', 'Operation', template=P_STD)
hd = p.dynamic('Operation summary', """declare r v_emh_operation_comm%rowtype;
begin
  begin
    select * into r from v_emh_operation_comm where operation_id = :P16_OPERATION_ID;
  exception
    when no_data_found then return null;      -- the page process already shows why
  end;
  return '<div class="emh-hero"><div class="emh-hero__code">' || apex_escape.html(r.operation_code) || '</div>'
      || '<h1>' || apex_escape.html(r.operation_name) || '</h1><p>' || apex_escape.html(r.owner_name) || ' &middot; '
      || apex_escape.html(r.dept_name) || ' &middot; ' || tr('Response SLA %0 hours', r.sla_hours) || '</p></div>';
end;""", 10)
p.item('P16_OPERATION_ID', 10, hd, 'NATIVE_HIDDEN', protection='S')
p.process('Check operation', """declare
  l_count pls_integer;
begin
  select count(*) into l_count from emh_operations where operation_id = :P16_OPERATION_ID;
  if l_count = 0 then
    raise_application_error(-20911, tr('This operation does not exist. Open it from the Operations page.'));
  end if;
end;""", 10, point='BEFORE_HEADER')
p.ir('Correspondence', """select m.message_id, m.ref_no, m.subject, emh_util_pkg.loc(e.full_name, e.full_name_ar) as sender, m.class_code, m.priority, m.sent_on, m.response_due_on
  from emh_messages m join emh_employees e on e.emp_id = m.sender_emp_id
 where m.operation_id = :P16_OPERATION_ID and m.status = 'SENT'
   and emh_security_pkg.can_view_message(m.message_id) = 'Y'""", 20,
     link=(msg_url(), '<span class="fa fa-envelope-o" aria-label="Open"></span>'), hidden=('MESSAGE_ID',),
     fmt={'SENT_ON': 'DD-MON-YYYY HH24:MI', 'RESPONSE_DUE_ON': 'DD-MON-YYYY HH24:MI'}, sort=('SENT_ON', 'DESC'))
tk = p.ir('Tasks', """select task_id, title, assignee_name, status, priority, due_date, is_overdue, source_ref_no
  from v_emh_tasks where operation_id = :P16_OPERATION_ID""", 30, hidden=('TASK_ID',),
     html={'STATUS': '<span class="emh-chip emh-chip--#STATUS#">#STATUS#</span>'}, fmt={'DUE_DATE': 'DD-MON-YYYY'},
     sort=('DUE_DATE', 'ASC'))
p.button('ADD_TASK', 'Add task', 10, tk, action='REDIRECT_PAGE', hot=True, position='RIGHT_OF_IR_SEARCH_BAR', icon='fa-plus',
         url='f?p=&APP_ID.:22:&APP_SESSION.::&DEBUG.:RP,22:P22_OPERATION_ID:&P16_OPERATION_ID.',
         condition="emh_security_pkg.can_add_task(null, :P16_OPERATION_ID) = 'Y'", cond_type='EXPRESSION')
p.refresh_after_dialog(tk)

# --------------------------------------------------------- pages 20/21/22
p = Page(20, 'Tasks', 'Tasks', template=P_STD)
mt = p.ir('My tasks', """select task_id, title, status, priority, due_date, is_overdue, project_code, operation_code,
       assigned_by_name, assignee_name, source_message_id, source_ref_no
  from v_emh_tasks
 where assignee_emp_id = :G_EMP_ID or assigned_by_emp_id = :G_EMP_ID""", 10,
     link=('f?p=&APP_ID.:21:&APP_SESSION.::&DEBUG.:RP,21:P21_TASK_ID:#TASK_ID#', '<span class="fa fa-edit" aria-label="Edit"></span>'),
     hidden=('TASK_ID', 'SOURCE_MESSAGE_ID'),
     html={'STATUS': '<span class="emh-chip emh-chip--#STATUS#">#STATUS#</span>',
           'SOURCE_REF_NO': '<a href="f?p=&APP_ID.:3:&APP_SESSION.::NO::P3_MESSAGE_ID:#SOURCE_MESSAGE_ID#">#SOURCE_REF_NO#</a>'},
     ctrl_break='STATUS', fmt={'DUE_DATE': 'DD-MON-YYYY'}, sort=('DUE_DATE', 'ASC'))
p.button('ADD_TASK', 'New task', 10, mt, action='REDIRECT_PAGE', hot=True, position='RIGHT_OF_IR_SEARCH_BAR', icon='fa-plus',
         url='f?p=&APP_ID.:22:&APP_SESSION.::&DEBUG.:RP,22::')
p.refresh_after_dialog(mt)
p = Page(21, 'Task', 'Task', template=P_MODAL, mode='MODAL', dialog_width='640')
fr = p.form_region('Task', 'EMH_TASKS', 10, 'TASK_ID', ops='u')
p.item('P21_TASK_ID', 10, fr, 'NATIVE_HIDDEN', source_region=fr, source='TASK_ID', pk=True, data_type='NUMBER', protection='S')
p.item('P21_TITLE', 20, fr, 'NATIVE_DISPLAY_ONLY', prompt='Task', source_region=fr, source='TITLE')
p.item('P21_DESCRIPTION', 30, fr, 'NATIVE_DISPLAY_ONLY', prompt='Details', source_region=fr, source='DESCRIPTION')
p.item('P21_DUE_DATE', 40, fr, 'NATIVE_DISPLAY_ONLY', prompt='Due', source_region=fr, source='DUE_DATE', data_type='DATE',
       p_format_mask='DD-MON-YYYY')
p.item('P21_STATUS', 50, fr, 'NATIVE_SELECT_LIST', prompt='Status', named_lov='LOV_TASK_STATUS', source_region=fr, source='STATUS',
       required=True, p_lov_display_null='NO')
ft = p.static('Buttons', '', 90, template=R_BTN, position='REGION_POSITION_03', options='#DEFAULT#:t-ButtonRegion--noUI')
p.button('CANCEL', 'Cancel', 10, ft, action='DEFINED_BY_DA', position='CLOSE')
p.button('SAVE', 'Update status', 20, ft, hot=True, position='NEXT')
p.process('Initialize task', None, 10, point='BEFORE_HEADER', region=fr, ptype='NATIVE_FORM_INIT')
p.process('Set status', "begin\n  emh_ops_pkg.set_task_status(:P21_TASK_ID, :P21_STATUS);\nend;", 10, when_button='SAVE',
          success='Task updated.')
p.process('Close dialog', None, 20, ptype='NATIVE_CLOSE_WINDOW', p_attribute_02='N', when_button='SAVE')
p.cancel_dialog()

# A task without a message, in a project or an operation. emh_ops_pkg.create_task enforces the rules;
# the lists only offer what the user may choose, and the validations explain the common mistakes.
p = Page(22, 'New task', 'New task', template=P_MODAL, mode='MODAL', dialog_width='720',
         help_text='Add a task to a project or an operation without writing a message. Only the people who work on it can take it.')
nt = p.static('Task', '', 10, template=R_STD)
p.item('P22_PROJECT_ID', 10, nt, 'NATIVE_SELECT_LIST', prompt='Project', span=6, lov="""select p.project_code || ' - ' || emh_util_pkg.loc(p.project_name, p.project_name_ar) as d, p.project_id as r
  from emh_projects p
 where p.status in ('PLANNED','ACTIVE','ON_HOLD')
   and emh_security_pkg.can_add_task(p.project_id, null) = 'Y'
 order by p.project_code""", p_lov_null_text='- No project -')
p.item('P22_OPERATION_ID', 20, nt, 'NATIVE_SELECT_LIST', prompt='Operation', span=6, new_row=False, lov="""select o.operation_code || ' - ' || emh_util_pkg.loc(o.operation_name, o.operation_name_ar) as d, o.operation_id as r
  from emh_operations o
 where o.status not in ('COMPLETED','CANCELLED')
   and (:P22_PROJECT_ID is null or o.project_id = :P22_PROJECT_ID)
   and emh_security_pkg.can_add_task(o.project_id, o.operation_id) = 'Y'
 order by o.operation_code""", p_lov_null_text='- No operation -',
       p_lov_cascade_parent_items='P22_PROJECT_ID', p_ajax_items_to_submit='P22_PROJECT_ID', p_ajax_optimize_refresh='N')
p.item('P22_TITLE', 30, nt, 'NATIVE_TEXT_FIELD', prompt='Task', required=True, maxlength=300, size=80)
p.item('P22_DESCRIPTION', 40, nt, 'NATIVE_TEXTAREA', prompt='Details', height=4, size=80, maxlength=4000)
p.item('P22_ASSIGNEE_ID', 50, nt, 'NATIVE_SELECT_LIST', prompt='Assign to', required='label', span=6, lov="""select emh_util_pkg.loc(e.full_name, e.full_name_ar) || ' - ' || emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as d, e.emp_id as r
  from emh_employees e join emh_departments d on d.dept_id = e.dept_id
 where e.status = 'ACTIVE'
   and emh_security_pkg.works_on((select nvl(o.project_id, :P22_PROJECT_ID) from dual
                                  left join emh_operations o on o.operation_id = :P22_OPERATION_ID),
                                 :P22_OPERATION_ID, e.emp_id) = 'Y'
 order by 1""", p_lov_cascade_parent_items='P22_PROJECT_ID,P22_OPERATION_ID',
       p_ajax_items_to_submit='P22_PROJECT_ID,P22_OPERATION_ID', p_ajax_optimize_refresh='N')
p.item('P22_PRIORITY', 60, nt, 'NATIVE_SELECT_LIST', prompt='Priority', named_lov='LOV_PRIORITY', default='NORMAL', span=3,
       new_row=False, p_lov_display_null='NO')
p.item('P22_DUE_DATE', 70, nt, 'NATIVE_DATE_PICKER_APEX', prompt='Due', span=3, new_row=False, p_format_mask='DD-MON-YYYY')
p.item('P22_TASK_ID', 80, nt, 'NATIVE_HIDDEN', protection='S')
ft = p.static('Buttons', '', 90, template=R_BTN, position='REGION_POSITION_03', options='#DEFAULT#:t-ButtonRegion--noUI')
p.button('CANCEL', 'Cancel', 10, ft, action='DEFINED_BY_DA', position='CLOSE')
p.button('CREATE', 'Add task', 20, ft, hot=True, position='NEXT')
p.validation('Project or operation', ":P22_PROJECT_ID is not null or :P22_OPERATION_ID is not null",
             'Choose the project or the operation the task belongs to.', 10, item='P22_PROJECT_ID')
p.validation('Due date not in the past', ":P22_DUE_DATE is null or to_date(:P22_DUE_DATE, 'DD-MON-YYYY') >= trunc(sysdate)",
             'The due date cannot be in the past.', 20, item='P22_DUE_DATE')
# Who does the task is asked only once the project or operation is known: until then the list of people is empty.
p.validation('Assignee', ":P22_ASSIGNEE_ID is not null", 'Choose who does the task.', 30, item='P22_ASSIGNEE_ID',
             when=":P22_PROJECT_ID is not null or :P22_OPERATION_ID is not null")
p.process('Add task', """begin
  :P22_TASK_ID := emh_ops_pkg.create_task(
    p_title        => :P22_TITLE,
    p_assignee_id  => :P22_ASSIGNEE_ID,
    p_project_id   => :P22_PROJECT_ID,
    p_operation_id => :P22_OPERATION_ID,
    p_due_date     => to_date(:P22_DUE_DATE, 'DD-MON-YYYY'),
    p_priority     => :P22_PRIORITY,
    p_description  => :P22_DESCRIPTION);
end;""", 10, when_button='CREATE', success='Task added. The assignee has been told.')
p.process('Close dialog', None, 20, ptype='NATIVE_CLOSE_WINDOW', p_attribute_02='N', when_button='CREATE')
p.cancel_dialog()

# --------------------------------------------------------- pages 30/31
def reason_label(x):
    """The approval reason is stored in English by emh_mail_pkg (three fixed patterns): show it in the session language."""
    return (f"case when regexp_like({x}, '^Classification [A-Z_]+ requires approval$') "
            f"then tr('Classification %0 requires approval', trc(regexp_substr({x}, '^Classification ([A-Z_]+)', 1, 1, null, 1))) "
            f"when {x} = 'Content matched a DLP rule that requires approval' then tr('Content matched a DLP rule that requires approval') "
            f"when regexp_like({x}, '^Broadcast to [0-9]+ recipients \\(threshold [0-9]+\\)$') "
            f"then tr('Broadcast to %0 recipients (threshold %1)', regexp_substr({x}, '[0-9]+', 1, 1), regexp_substr({x}, '[0-9]+', 1, 2)) "
            f"else {x} end")

p = Page(30, 'Approvals', 'Approvals', template=P_STD,
         help_text='Messages waiting for your decision. You never see your own messages here.')
p.ir('Waiting for my decision', f"""select approval_id, message_id, subject, class_code, priority, {reason_label('reason')} as reason, sender_name, sender_dept,
       recipient_count, violation_count, requested_on, round(waiting_hours, 1) as waiting_hours
  from v_emh_approval_queue
 where decision = 'PENDING'
   and sender_emp_id <> :G_EMP_ID
   and (approver_emp_id = :G_EMP_ID or delegate_emp_id = :G_EMP_ID or emh_util_pkg.has_role('GOV_OFFICER') = 'Y')""", 10,
     link=('f?p=&APP_ID.:31:&APP_SESSION.::&DEBUG.:RP,31:P31_APPROVAL_ID:#APPROVAL_ID#', '<span class="t-Button t-Button--small">&APP_TEXT$EMH_REVIEW.</span>'),
     hidden=('APPROVAL_ID', 'MESSAGE_ID'),
     html={'CLASS_CODE': '<span class="emh-chip emh-chip--#CLASS_CODE#">#CLASS_CODE#</span>'},
     fmt={'REQUESTED_ON': 'DD-MON-YYYY HH24:MI'}, sort=('REQUESTED_ON', 'ASC'), template=R_STD)
p.ir('Decided', """select subject, sender_name, decision, decision_comment, decided_on
  from v_emh_approval_queue
 where decision <> 'PENDING' and decided_on > sysdate - 30
   and (approver_emp_id = :G_EMP_ID or delegate_emp_id = :G_EMP_ID or emh_util_pkg.has_role('GOV_OFFICER') = 'Y')""", 20,
     html={'DECISION': '<span class="emh-chip emh-chip--#DECISION#">#DECISION#</span>'}, fmt={'DECIDED_ON': 'DD-MON-YYYY HH24:MI'},
     sort=('DECIDED_ON', 'DESC'), template=R_STD)
p = Page(31, 'Review approval', 'Review approval', template=P_MODAL, mode='MODAL', dialog_width='800')
rv = p.dynamic('Message', f"""declare r v_emh_approval_queue%rowtype; m emh_messages%rowtype;
begin
  select * into r from v_emh_approval_queue where approval_id = :P31_APPROVAL_ID;
  select * into m from emh_messages where message_id = r.message_id;
  return '<div class="emh-stamp" data-class="' || m.class_code || '"><span class="emh-stamp__ref">' || tr('Approval request') || '</span>'
      || '<span class="emh-stamp__meta">' || trc(m.class_code) || ' &middot; ' || tr('%0 recipients', r.recipient_count) || '</span></div>'
      || '<h2 class="emh-reading__subject">' || apex_escape.html(m.subject) || '</h2>'
      || '<p><b>' || tr('From') || '</b> ' || apex_escape.html(r.sender_name) || ', ' || apex_escape.html(r.sender_dept) || '</p>'
      || '<div class="emh-banner emh-banner--warn">' || tr('Reason: %0', apex_escape.html({reason_label('r.reason')})) || '</div>'
      || '<div class="emh-reading__body">' || apex_escape.html_allowlist(m.body_html) || '</div>';
end;""", 10, template=R_STD, options='#DEFAULT#:t-Region--hideHeader js-addHiddenHeadingRoleDesc')
p.item('P31_APPROVAL_ID', 10, rv, 'NATIVE_HIDDEN', protection='S')
dc = p.static('Your decision', '', 20, template=R_STD)
p.item('P31_COMMENT', 10, dc, 'NATIVE_TEXTAREA', prompt='Comment (required when you reject)', height=3, size=80)
p.button('CANCEL', 'Cancel', 10, dc, action='DEFINED_BY_DA', position='PREVIOUS')
p.button('REJECT', 'Reject', 20, dc, position='NEXT', css='t-Button--danger')
p.button('APPROVE', 'Approve and deliver', 30, dc, hot=True, position='NEXT')
p.validation('Comment when rejecting', ":REQUEST <> 'REJECT' or :P31_COMMENT is not null", 'Explain why you reject it - the sender sees your comment.', 10, item='P31_COMMENT')
p.process('Approve', "begin\n  emh_gov_pkg.approve(:P31_APPROVAL_ID, :P31_COMMENT);\nend;", 10, when_button='APPROVE', success='Approved and delivered.')
p.process('Reject', "begin\n  emh_gov_pkg.reject(:P31_APPROVAL_ID, :P31_COMMENT);\nend;", 20, when_button='REJECT', success='Rejected. The message is back in the sender\'s drafts.')
p.process('Close dialog', None, 30, ptype='NATIVE_CLOSE_WINDOW', p_attribute_02='N', when=":REQUEST in ('APPROVE','REJECT')")
p.cancel_dialog()

# --------------------------------------------------------- pages 40-44 (governance)
p = Page(40, 'Policy findings', 'Governance - policy findings', template=P_STD, authz_name='IS_GOV_OFFICER')
p.ir('Policy findings', """select violation_id, ref_no, subject, message_status, sender_name, sender_dept, rule_name, severity,
       action_taken, matched_text, detected_on, review_status, reviewed_by, review_comment
  from v_emh_policy_violations""", 10,
     link=('f?p=&APP_ID.:44:&APP_SESSION.::&DEBUG.:RP,44:P44_VIOLATION_ID:#VIOLATION_ID#', '<span class="fa fa-gavel" aria-label="Review"></span>'),
     hidden=('VIOLATION_ID',),
     html={'SEVERITY': '<span class="emh-chip emh-chip--#SEVERITY#">#SEVERITY#</span>',
           'REVIEW_STATUS': '<span class="emh-chip emh-chip--#REVIEW_STATUS#">#REVIEW_STATUS#</span>'},
     fmt={'DETECTED_ON': 'DD-MON-YYYY HH24:MI'}, sort=('DETECTED_ON', 'DESC'))
p = Page(44, 'Review finding', 'Review finding', template=P_MODAL, mode='MODAL', authz_name='IS_GOV_OFFICER', dialog_width='640')
rf = p.dynamic('Finding', """declare r v_emh_policy_violations%rowtype;
begin
  select * into r from v_emh_policy_violations where violation_id = :P44_VIOLATION_ID;
  return '<p>' || tr('%0 (%1) in "%2" from %3.', '<b>' || apex_escape.html(r.rule_name) || '</b>', trc(r.severity), apex_escape.html(r.subject), apex_escape.html(r.sender_name))
      || '</p><p>' || tr('Matched text (masked):') || ' <code>' || apex_escape.html(r.matched_text)
      || '</code></p><p>' || tr('Action taken: %0', trc(r.action_taken)) || '</p>';
end;""", 10, template=R_STD, options='#DEFAULT#:t-Region--hideHeader js-addHiddenHeadingRoleDesc')
p.item('P44_VIOLATION_ID', 10, rf, 'NATIVE_HIDDEN', protection='S')
p.item('P44_STATUS', 20, rf, 'NATIVE_SELECT_LIST', prompt='Decision', named_lov='LOV_REVIEW_STATUS', required=True, p_lov_display_null='NO')
p.item('P44_COMMENT', 30, rf, 'NATIVE_TEXTAREA', prompt='Comment', height=3, size=70)
p.button('CANCEL', 'Cancel', 10, rf, action='DEFINED_BY_DA', position='CLOSE')
p.button('SAVE', 'Record decision', 20, rf, hot=True, position='NEXT')
p.process('Review', "begin\n  emh_gov_pkg.review_violation(:P44_VIOLATION_ID, :P44_STATUS, :P44_COMMENT);\nend;", 10, when_button='SAVE', success='Decision recorded.')
p.process('Close dialog', None, 20, ptype='NATIVE_CLOSE_WINDOW', p_attribute_02='N', when_button='SAVE')
p.cancel_dialog()

p = Page(43, 'Legal holds', 'Governance - legal holds', template=P_STD, authz_name='IS_GOV_OFFICER')
p.ir('Messages on legal hold', """select m.message_id, m.ref_no, m.subject, m.class_code, emh_util_pkg.loc(s.full_name, s.full_name_ar) as sender, m.sent_on, m.retention_until
  from emh_messages m join emh_employees s on s.emp_id = m.sender_emp_id
 where m.legal_hold = 'Y'""", 10, link=(msg_url(), '<span class="fa fa-envelope-o" aria-label="Open"></span>'),
     hidden=('MESSAGE_ID',), fmt={'SENT_ON': 'DD-MON-YYYY', 'RETENTION_UNTIL': 'DD-MON-YYYY'})

# --------------------------------------------------------- generic report + form pages
def report_form(rpt_id, form_id, title, table, pk, report_sql, fields, authz_name, help_text=None, validations=()):
    """Interactive report (rpt_id) with edit link to a modal form (form_id) on `table`."""
    rp = Page(rpt_id, title, title, template=P_STD, authz_name=authz_name, help_text=help_text)
    reg = rp.ir(title, report_sql, 10,
                link=(f'f?p=&APP_ID.:{form_id}:&APP_SESSION.::&DEBUG.:RP,{form_id}:P{form_id}_{pk}:#{pk}#',
                      '<span class="fa fa-edit" aria-label="Edit"></span>'), hidden=(pk,))
    rp.button('CREATE', 'Create', 10, reg, action='REDIRECT_PAGE', hot=True, position='RIGHT_OF_IR_SEARCH_BAR',
              url=f'f?p=&APP_ID.:{form_id}:&APP_SESSION.::&DEBUG.:RP,{form_id}::')
    rp.calls.append(call('wwv_flow_imp_page.create_page_da_event', p_id=ID(nid()), p_name='Refresh after dialog',
        p_event_sequence=10, p_triggering_element_type='REGION', p_triggering_region_id=ID(reg), p_bind_type='bind',
        p_execution_type='IMMEDIATE', p_bind_event_type='apexafterclosedialog'))
    ev = nid()
    rp.calls[-1] = call('wwv_flow_imp_page.create_page_da_event', p_id=ID(ev), p_name='Refresh after dialog',
        p_event_sequence=10, p_triggering_element_type='REGION', p_triggering_region_id=ID(reg), p_bind_type='bind',
        p_execution_type='IMMEDIATE', p_bind_event_type='apexafterclosedialog')
    rp.calls.append(call('wwv_flow_imp_page.create_page_da_action', p_id=ID(nid()), p_event_id=ID(ev), p_event_result='TRUE',
        p_action_sequence=10, p_execute_on_page_init='N', p_action='NATIVE_REFRESH', p_affected_elements_type='REGION',
        p_affected_region_id=ID(reg)))
    fp = Page(form_id, f'{title} - edit', title, template=P_MODAL, mode='MODAL', authz_name=authz_name, dialog_width='720')
    fr = fp.form_region(title, table, 10, pk)
    fp.item(f'P{form_id}_{pk}', 10, fr, 'NATIVE_HIDDEN', source_region=fr, source=pk, pk=True, data_type='NUMBER' if pk.endswith('_ID') else 'VARCHAR2', protection='S')
    for i, fd in enumerate(fields, 2):
        col, label, disp = fd[0], fd[1], fd[2]
        extra = fd[3] if len(fd) > 3 else {}
        fp.item(f'P{form_id}_{col}', i * 10, fr, disp, prompt=label, source_region=fr, source=col, **extra)
    fp.button('CANCEL', 'Cancel', 10, fr, action='DEFINED_BY_DA', position='CLOSE')
    fp.button('DELETE', 'Delete', 20, fr, position='DELETE', confirm='Delete this record?',
              condition=f'P{form_id}_{pk}', cond_type='ITEM_IS_NOT_NULL')
    fp.button('SAVE', 'Apply changes', 30, fr, hot=True, position='NEXT', condition=f'P{form_id}_{pk}', cond_type='ITEM_IS_NOT_NULL')
    fp.button('CREATE', 'Create', 40, fr, hot=True, position='NEXT', condition=f'P{form_id}_{pk}', cond_type='ITEM_IS_NULL')
    for vi, (vname, expr, msg) in enumerate(validations, 1):
        fp.validation(vname, expr, msg, vi * 10, vtype='FUNC_BODY_RETURNING_BOOLEAN' if expr.lstrip().startswith('declare') else 'EXPRESSION')
    fp.process('Initialize form', None, 10, point='BEFORE_HEADER', region=fr, ptype='NATIVE_FORM_INIT')
    fp.process('Process form', None, 10, region=fr, ptype='NATIVE_FORM_DML', p_attribute_01='REGION_SOURCE',
               p_attribute_05='Y', p_attribute_06='Y', p_attribute_08='Y', success='Saved.')
    fp.process('Close dialog', None, 20, ptype='NATIVE_CLOSE_WINDOW', p_attribute_02='N',
               when=":REQUEST in ('CREATE','SAVE','DELETE')")
    fp.cancel_dialog()

SEL = 'NATIVE_SELECT_LIST'; TXT = 'NATIVE_TEXT_FIELD'; NUM = 'NATIVE_NUMBER_FIELD'; TA = 'NATIVE_TEXTAREA'
REQ = {'required': True}
# Arabic value fields: typed and shown right to left whatever the interface language
AR = {'p_tag_attributes': 'dir="rtl" lang="ar"'}
report_form(41, 45, 'DLP rules', 'EMH_DLP_RULES', 'RULE_ID',
            'select rule_id, emh_util_pkg.loc(rule_name, rule_name_ar) as rule_name, emh_util_pkg.loc(description, description_ar) as description, match_pattern, applies_to, rule_action, severity, active_flag from emh_dlp_rules',
            [('RULE_NAME', 'Rule name', TXT, REQ), ('RULE_NAME_AR', 'Rule name in Arabic', TXT, AR),
             ('DESCRIPTION', 'Description', TXT, {'size': 80}), ('DESCRIPTION_AR', 'Description in Arabic', TXT, dict(AR, size=80)),
             ('MATCH_PATTERN', 'Pattern (Oracle POSIX regular expression)', TA, dict(required=True, height=3, size=80)),
             ('APPLIES_TO', 'Checks', SEL, dict(named_lov='LOV_DLP_SCOPE', required=True, p_lov_display_null='NO')),
             ('RULE_ACTION', 'Action', SEL, dict(named_lov='LOV_DLP_ACTION', required=True, p_lov_display_null='NO')),
             ('SEVERITY', 'Severity', SEL, dict(named_lov='LOV_SEVERITY', required=True, p_lov_display_null='NO')),
             ('ACTIVE_FLAG', 'Active', SEL, dict(named_lov='LOV_YES_NO', required=True, p_lov_display_null='NO'))],
            'IS_GOV_OFFICER', validations=[('Pattern compiles', """declare
  l_dummy number;
begin
  select count(*) into l_dummy from dual where regexp_like('x', :P45_MATCH_PATTERN);
  return true;
exception
  when others then return false;
end;""",
                                            'Oracle cannot compile this pattern. Use POSIX syntax; \\b is not supported, use (^|[^[:alnum:]]) instead.')])
report_form(47, 48, 'Mail categories', 'EMH_MAIL_CATEGORIES', 'CATEGORY_CODE',
            'select category_code, emh_util_pkg.loc(category_name, category_name_ar) as category_name, default_sla_hours, main_document_required from emh_mail_categories',
            [('CATEGORY_NAME', 'Name', TXT, REQ), ('CATEGORY_NAME_AR', 'Name in Arabic', TXT, AR),
             ('DEFAULT_SLA_HOURS', 'Standard reply time (hours, empty = no reply expected)', NUM, {}),
             ('ICON_CSS', 'Icon (Font APEX class)', TXT, REQ),
             ('MAIN_DOCUMENT_REQUIRED', 'Main document required', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO',
                                                                              p_inline_help_text='Y = mail of this category cannot be sent until a main document is attached.'))],
            'IS_GOV_OFFICER', help_text='Mail categories, their standard reply time and whether they need a main document.')
report_form(42, 46, 'Classifications', 'EMH_CLASSIFICATIONS', 'CLASS_CODE',
            'select class_code, emh_util_pkg.loc(class_name, class_name_ar) as class_name, sort_order, requires_approval, retention_days, allow_forward, allow_attachments from emh_classifications',
            [('CLASS_NAME', 'Name', TXT, REQ), ('CLASS_NAME_AR', 'Name in Arabic', TXT, AR), ('SORT_ORDER', 'Order', NUM, REQ),
             ('REQUIRES_APPROVAL', 'Requires approval', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO')),
             ('RETENTION_DAYS', 'Retention (days)', NUM, REQ),
             ('ALLOW_FORWARD', 'Forwarding allowed', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO')),
             ('ALLOW_ATTACHMENTS', 'Attachments allowed', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO'))],
            'IS_GOV_OFFICER')

# --------------------------------------------------------- page 50 audit
p = Page(50, 'Audit trail', 'Audit trail', template=P_STD, authz_name='IS_AUDITOR_OR_GOV',
         help_text='Every important event. The trail cannot be changed.')
p.ir('Audit trail', """select audit_id, cast(event_ts as date) as event_date, username, event_type, entity_type, entity_id, details, client_ip
  from emh_audit_log
 where event_ts >= systimestamp - numtodsinterval(90, 'DAY')""", 10, hidden=('AUDIT_ID',),
     fmt={'EVENT_DATE': 'DD-MON-YYYY HH24:MI:SS'}, sort=('EVENT_DATE', 'DESC'))

# --------------------------------------------------------- pages 60-62 reports
p = Page(60, 'Communication register', 'Communication register', template=P_STD)
p.ir('Communication register', """select m.message_id, m.ref_no, m.subject, emh_util_pkg.loc(s.full_name, s.full_name_ar) as sender, emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as dept_name, m.class_code, m.category_code,
       m.priority, p.project_code, o.operation_code, m.sent_on,
       (select count(*) from emh_message_recipients r where r.message_id = m.message_id) as recipients
  from emh_messages m
  join emh_employees s on s.emp_id = m.sender_emp_id
  join emh_departments d on d.dept_id = s.dept_id
  left join emh_projects p on p.project_id = m.project_id
  left join emh_operations o on o.operation_id = m.operation_id
 where m.status = 'SENT'
   and (emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('GOV_OFFICER') = 'Y'
        or m.class_code in ('PUBLIC','INTERNAL'))""", 10, link=(msg_url(), '<span class="fa fa-envelope-o" aria-label="Open"></span>'),
     hidden=('MESSAGE_ID',), fmt={'SENT_ON': 'DD-MON-YYYY HH24:MI'}, sort=('SENT_ON', 'DESC'))
p = Page(61, 'Response SLA', 'Response SLA', template=P_STD)
p.ir('Response SLA', """select ref_no, subject, sender_name, recipient_name, recipient_dept, project_code, operation_code,
       sent_on, response_due_on, responded_on, round(elapsed_hours, 1) as elapsed_hours, sla_result
  from v_emh_response_tracking
 where sender_emp_id = :G_EMP_ID or recipient_emp_id = :G_EMP_ID or recipient_manager_id = :G_EMP_ID
    or emh_util_pkg.has_role('MANAGER') = 'Y' or emh_util_pkg.has_role('AUDITOR') = 'Y' or emh_util_pkg.has_role('PMO') = 'Y'""", 10,
     html={'SLA_RESULT': '<span class="emh-chip emh-chip--#SLA_RESULT#">#SLA_RESULT#</span>'},
     fmt={'SENT_ON': 'DD-MON-YYYY HH24:MI', 'RESPONSE_DUE_ON': 'DD-MON-YYYY HH24:MI', 'RESPONDED_ON': 'DD-MON-YYYY HH24:MI'},
     sort=('SENT_ON', 'DESC'))
p = Page(62, 'SLA by department', 'SLA by department', template=P_STD)
SLA_DEPT = """select recipient_dept as dept_name,
       count(*) as requests,
       round(100 * sum(case when sla_result = 'MET' then 1 else 0 end)
                 / nullif(sum(case when sla_result <> 'OPEN' then 1 else 0 end), 0)) as on_time_pct,
       round(avg(elapsed_hours), 1) as avg_hours,
       sum(case when sla_result = 'BREACHED' then 1 else 0 end) as breached
  from v_emh_response_tracking
 where sent_on >= add_months(trunc(sysdate), -3)
 group by recipient_dept"""
p.chart('On-time responses by department (%)', SLA_DEPT + '\n order by on_time_pct nulls last', 10, 'bar', 'DEPT_NAME', 'ON_TIME_PCT',
        orientation='horizontal')
p.classic('SLA by department', SLA_DEPT + '\n order by on_time_pct nulls last', 20)

# --------------------------------------------------------- pages 70-79 administration
report_form(70, 71, 'Employees', 'EMH_EMPLOYEES', 'EMP_ID',
            """select e.emp_id, e.username, emh_util_pkg.loc(e.full_name, e.full_name_ar) as full_name, e.email, emh_util_pkg.loc(e.job_title, e.job_title_ar) as job_title, emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as dept_name,
       emh_util_pkg.loc(m.full_name, m.full_name_ar) as manager, e.out_of_office, emh_util_pkg.loc(g.full_name, g.full_name_ar) as delegate, e.status
  from emh_employees e join emh_departments d on d.dept_id = e.dept_id
  left join emh_employees m on m.emp_id = e.manager_emp_id
  left join emh_employees g on g.emp_id = e.delegate_emp_id""",
            [('USERNAME', 'Username (as in AUTH.USERS)', TXT, REQ), ('FULL_NAME', 'Full name', TXT, REQ),
             ('FULL_NAME_AR', 'Full name in Arabic', TXT, AR),
             ('EMAIL', 'E-mail', TXT, {'size': 60}), ('JOB_TITLE', 'Job title', TXT, {}), ('JOB_TITLE_AR', 'Job title in Arabic', TXT, AR),
             ('DEPT_ID', 'Department', SEL, dict(named_lov='LOV_DEPARTMENTS', required=True, data_type='NUMBER')),
             ('MANAGER_EMP_ID', 'Manager', SEL, dict(named_lov='LOV_EMPLOYEES', data_type='NUMBER')),
             ('OUT_OF_OFFICE', 'Out of office', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO')),
             ('DELEGATE_EMP_ID', 'Delegate while out of office', SEL, dict(named_lov='LOV_EMPLOYEES', data_type='NUMBER')),
             ('STATUS', 'Status', SEL, dict(lov="STATIC2:Active;ACTIVE,Suspended;SUSPENDED,Left;LEFT", p_lov_display_null='NO'))],
            'IS_ADMIN')
report_form(72, 73, 'Departments', 'EMH_DEPARTMENTS', 'DEPT_ID',
            """select d.dept_id, d.dept_code, emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as dept_name, emh_util_pkg.loc(p.dept_name, p.dept_name_ar) as parent, emh_util_pkg.loc(h.full_name, h.full_name_ar) as head, d.active_flag
  from emh_departments d left join emh_departments p on p.dept_id = d.parent_dept_id
  left join emh_employees h on h.emp_id = d.head_emp_id""",
            [('DEPT_CODE', 'Code', TXT, REQ), ('DEPT_NAME', 'Name', TXT, REQ), ('DEPT_NAME_AR', 'Name in Arabic', TXT, AR),
             ('PARENT_DEPT_ID', 'Parent department', SEL, dict(named_lov='LOV_DEPARTMENTS', data_type='NUMBER')),
             ('HEAD_EMP_ID', 'Head', SEL, dict(named_lov='LOV_EMPLOYEES', data_type='NUMBER')),
             ('ACTIVE_FLAG', 'Active', SEL, dict(named_lov='LOV_YES_NO', p_lov_display_null='NO'))], 'IS_ADMIN')
report_form(74, 75, 'Settings', 'EMH_SETTINGS', 'SETTING_KEY',
            'select setting_key, setting_value, emh_util_pkg.loc(description, description_ar) as description from emh_settings',
            [('SETTING_VALUE', 'Value', TXT, dict(size=80)), ('DESCRIPTION', 'Description', TXT, dict(size=80)),
             ('DESCRIPTION_AR', 'Description in Arabic', TXT, dict(AR, size=80))], 'IS_ADMIN')
report_form(76, 77, 'Projects (maintain)', 'EMH_PROJECTS', 'PROJECT_ID',
            'select project_id, project_code, emh_util_pkg.loc(project_name, project_name_ar) as project_name, status, health, priority, progress_pct, start_date, end_date from emh_projects',
            [('PROJECT_CODE', 'Code', TXT, REQ), ('PROJECT_NAME', 'Name', TXT, dict(required=True, size=60)),
             ('PROJECT_NAME_AR', 'Name in Arabic', TXT, dict(AR, size=60)),
             ('DEPT_ID', 'Department', SEL, dict(named_lov='LOV_DEPARTMENTS', required=True, data_type='NUMBER')),
             ('PM_EMP_ID', 'Project manager', SEL, dict(named_lov='LOV_EMPLOYEES', required=True, data_type='NUMBER')),
             ('STATUS', 'Status', SEL, dict(lov='STATIC2:Planned;PLANNED,Active;ACTIVE,On hold;ON_HOLD,Closed;CLOSED,Cancelled;CANCELLED', p_lov_display_null='NO')),
             ('HEALTH', 'Health', SEL, dict(lov='STATIC2:Green;GREEN,Amber;AMBER,Red;RED', p_lov_display_null='NO')),
             ('PRIORITY', 'Priority', SEL, dict(named_lov='LOV_PRIORITY', p_lov_display_null='NO')),
             ('PROGRESS_PCT', 'Progress %', NUM, {})], 'IS_PMO')
p = Page(78, 'Roles', 'Administration - roles', template=P_STD, authz_name='IS_ADMIN')
p.ir('Role assignments', """select emh_util_pkg.loc(e.full_name, e.full_name_ar) as full_name, e.username, emh_util_pkg.loc(d.dept_name, d.dept_name_ar) as dept_name, emh_util_pkg.loc(r.role_name, r.role_name_ar) as role_name, er.granted_by, er.granted_on
  from emh_employee_roles er join emh_employees e on e.emp_id = er.emp_id join emh_roles r on r.role_code = er.role_code
  join emh_departments d on d.dept_id = e.dept_id""", 10, ctrl_break=None)
# ---- automations (replace the DBMS_SCHEDULER jobs of database/11_jobs.sql)
# APEX runs them through its own scheduler job ORACLE_APEX_AUTOMATIONS, as the parsing schema (EMH),
# logs every run (apex_automation_log) and ships them in the application export. APEX stores static IDs in
# lower case with hyphens, and imports automations as Disabled: apex_io.py and ../enable_automations.sql turn them on.
AUTOMATIONS = [
    ('emh-sla-escalation', 'Response deadline escalation', 'FREQ=HOURLY;BYMINUTE=5', 'emh_gov_pkg.escalate_overdue;',
     'Marks overdue responses and notifies the recipient, the sender and the line manager.'),
    ('emh-retention-purge', 'Retention purge', 'FREQ=DAILY;BYHOUR=2;BYMINUTE=15', 'emh_gov_pkg.purge_expired;',
     'Deletes mail past its retention date; messages on legal hold are skipped.'),
    ('emh-volume-refresh', 'Dashboard volume refresh', 'FREQ=DAILY;BYHOUR=1;BYMINUTE=0',
     "dbms_mview.refresh('MV_EMH_DAILY_VOLUME', 'C');", 'Refreshes MV_EMH_DAILY_VOLUME for the dashboard charts.'),
]
for sid, name, interval, code, comment in AUTOMATIONS:
    aid = nid()
    block(f'shared_components/automations/{sid.replace("-", "_")}',
          call('wwv_flow_imp_shared.create_automation', p_id=ID(aid), p_name=name, p_static_id=sid,
               p_trigger_type='POLLING', p_polling_interval=interval, p_polling_status='ACTIVE', p_result_type='ALWAYS',
               p_use_local_sync_table=False, p_include_rowid_column=False, p_commit_each_row=False,
               p_error_handling_type='IGNORE', p_comment=comment),
          call('wwv_flow_imp_shared.create_automation_action', p_id=ID(nid()), p_automation_id=ID(aid), p_name=name,
               p_execution_sequence=10, p_action_type='NATIVE_PLSQL', p_action_clob='begin\n  ' + code + '\nend;',
               p_action_clob_language='PLSQL', p_location='LOCAL', p_stop_execution_on_error=True))

# automation name in the session language (the names in the export stay English)
AUTO_NAME = ("case a.static_id " + ' '.join(f"when '{sid}' then tr('{name}')" for sid, name, *_ in AUTOMATIONS)
             + " else a.name end")
# readable schedule for the shipped calendar rules; a rule changed later in the Builder is shown as it is
SCHEDULES = {'FREQ=HOURLY;BYMINUTE=5': 'Every hour at minute 05', 'FREQ=DAILY;BYHOUR=2;BYMINUTE=15': 'Every day at 02:15',
             'FREQ=DAILY;BYHOUR=1;BYMINUTE=0': 'Every day at 01:00'}
AUTO_SCHEDULE = ("case a.polling_interval " + ' '.join(f"when '{k}' then tr('{v}')" for k, v in SCHEDULES.items())
                 + " else a.polling_interval end")
CHIP = lambda c: f'<span class="emh-chip emh-chip--#{c}#">#{c}#</span>'

p = Page(79, 'Automations', 'Administration - automations', template=P_STD, authz_name='IS_ADMIN')
p.classic('Automations', f"""select a.static_id, {AUTO_NAME} as automation, a.polling_status_code as status,
       {AUTO_SCHEDULE} as schedule,
       (select cast(max(l.start_timestamp) as date) from apex_automation_log l where l.automation_id = a.automation_id) as last_run,
       cast(a.polling_next_run_timestamp as date) as next_run,
       nvl((select l.status_code from apex_automation_log l
         where l.automation_id = a.automation_id order by l.start_timestamp desc fetch first 1 row only), 'NOT_RUN') as last_result
  from apex_appl_automations a
 where a.application_id = :APP_ID
 order by a.name""", 10, hidden=('STATIC_ID',), html={'STATUS': CHIP('STATUS'), 'LAST_RESULT': CHIP('LAST_RESULT')},
          fmt={'LAST_RUN': 'DD-MON-YYYY HH24:MI', 'NEXT_RUN': 'DD-MON-YYYY HH24:MI'})
ar = p.static('Run or pause an automation', '', 20, template=R_STD)
p.item('P79_AUTOMATION', 10, ar, 'NATIVE_SELECT_LIST', prompt='Automation', required=True, span=6,
       lov=f"select {AUTO_NAME} as d, a.static_id as r from apex_appl_automations a where a.application_id = :APP_ID order by a.name")
p.button('RUN', 'Run now', 10, ar, hot=True, icon='fa-play')
p.button('DISABLE', 'Pause', 20, ar, icon='fa-pause')
p.button('ENABLE', 'Resume', 30, ar, icon='fa-repeat')
for seq, (req, call_, msg) in enumerate([
        ('RUN', 'execute', 'The automation ran. See its result under Recent runs.'),
        ('DISABLE', 'disable', 'The automation is paused. It will not run until you resume it.'),
        ('ENABLE', 'enable', 'The automation is active again.')], 1):
    p.process(f'{call_.title()} automation', f"""begin
  apex_automation.{call_}(p_application_id => :APP_ID, p_static_id => :P79_AUTOMATION);
  emh_util_pkg.log_event('AUTOMATION_{req}', 'AUTOMATION', null, :P79_AUTOMATION);
end;""", seq * 10, when_button=req, success=msg)
p.branch('Stay', 'f?p=&APP_ID.:79:&APP_SESSION.::&DEBUG.:::&success_msg=#SUCCESS_MSG#', 10)
p.classic('Recent runs', f"""select {AUTO_NAME} as automation, l.status_code as last_result,
       cast(l.start_timestamp as date) as started,
       round((cast(l.end_timestamp as date) - cast(l.start_timestamp as date)) * 86400) as seconds,
       (select substr(m.message, 1, 300) from apex_automation_msg_log m
         where m.automation_log_id = l.id and m.message_type_code = 'ERROR'
         order by m.message_timestamp fetch first 1 row only) as error_message
  from apex_automation_log l join apex_appl_automations a on a.automation_id = l.automation_id
 where l.application_id = :APP_ID
 order by l.start_timestamp desc
 fetch first 30 rows only""", 30, html={'LAST_RESULT': CHIP('LAST_RESULT')}, fmt={'STARTED': 'DD-MON-YYYY HH24:MI:SS'},
          no_data='No automation has run yet.')

# ================================================================== MERGE
src = open(SHELL, encoding='utf-8').read()
# navigation menu: replace the wizard's empty list with ours
src = re.sub(r"prompt --application/shared_components/navigation/lists/navigation_menu\nbegin\n.*?\nend;\n/",
             'prompt --application/shared_components/navigation/lists/navigation_menu\nbegin\n' + '\n'.join(nav) + '\nend;\n/',
             src, count=1, flags=re.S)
# application attributes: error handler, app-level authorization, session limits
src = src.replace(",p_rejoin_existing_sessions=>'N'",
                  ",p_rejoin_existing_sessions=>'N'\n,p_error_handling_function=>'emh_apex_error_handler'\n"
                  ",p_security_scheme=>'MUST_NOT_BE_PUBLIC_USER'\n,p_max_session_idle_sec=>1800\n"
                  ",p_max_session_length_sec=>28800\n,p_session_timeout_warning_sec=>120", 1)
# user interface: theme CSS and JS
src = src.replace(",p_global_page_id=>0", ",p_global_page_id=>0\n,p_css_file_urls=>'#APP_FILES#emh-theme.css'\n"
                  ",p_javascript_file_urls=>'#APP_FILES#emh-app.js'", 1)
# APEX accounts scheme: same post-authentication as the custom scheme (used for DEV/TEST sign-in)
src = src.replace(",p_scheme_type=>'NATIVE_APEX_ACCOUNTS'", ",p_scheme_type=>'NATIVE_APEX_ACCOUNTS'\n"
                  ",p_post_auth_process=>'emh_security_pkg.post_auth'", 1)
# login page: EMH branding class
src = src.replace(",p_name=>'Login Page'", ",p_name=>'Login Page'\n,p_page_css_classes=>'emh-login'", 1)
# login page: one-line hint under the title (no internal package names on a public page)
_n = src.count(",p_plug_name=>'Enterprise Mail Hub'\n,p_region_template_options=>'#DEFAULT#'")
assert _n == 1, f'login region not found exactly once ({_n})'
src = src.replace(",p_plug_name=>'Enterprise Mail Hub'\n,p_region_template_options=>'#DEFAULT#'",
                  ",p_plug_name=>'Enterprise Mail Hub'\n,p_region_template_options=>'#DEFAULT#'\n"
                  ",p_plug_source=>" + lit('<p class="emh-login__hint">&APP_TEXT$EMH_LOGIN_HINT.</p>'
                      '<p class="emh-login__lang"><a class="emh-lang-ar" lang="ar" href="f?p=&APP_ID.:9999:&APP_SESSION.:EMH_LANG_AR">العربية</a>'
                      '<a class="emh-lang-en" lang="en" href="f?p=&APP_ID.:9999:&APP_SESSION.:EMH_LANG_EN">English</a></p>'), 1)
I18N['EMH_LOGIN_HINT'] = 'Use your company account.'
I18N['EMH_REVIEW'] = 'Review'
I18N['EMH_RELEASE'] = 'Release 1.0'                      # application version, shown in the footer
I18N['EMH_ERROR_REF'] = 'Something went wrong. Reference: %0'   # used by emh_apex_error_handler
src = src.replace(",p_name=>'Navigation Bar'\n,p_list_status=>'PUBLIC'", ",p_name=>'Navigation Bar'\n,p_list_status=>'PUBLIC'", 1)
m = re.search(r"prompt --application/shared_components/navigation/lists/navigation_bar\nbegin\nwwv_flow_imp_shared.create_list\(.*?\n\);\n", src, flags=re.S)
assert m, 'navigation bar list not found'
src = src[:m.end()] + '\n'.join(NAV_BAR_ITEMS) + '\n' + src[m.end():]
m = re.search(r"prompt --application/pages/page_00000\nbegin\n.*?\n(end;\n/)", src, flags=re.S)
assert m, 'page 0 not found'
src = src[:m.start(1)] + '\n'.join(p0.calls) + '\n' + src[m.start(1):]
# language: taken from the user's preference (FSP_LANGUAGE_PREFERENCE / apex_util.set_session_lang)
R1 = lambda a, b: (src.count(a) == 1 or sys.exit(f'not found once: {a}'), src.replace(a, b, 1))[1]
src = R1(",p_flow_language_derived_from=>'FLOW_PRIMARY_LANGUAGE'", ",p_flow_language_derived_from=>'SESSION'")
# theme: users may pick their own style; only Vita (light) and Vita - Dark are offered
src = R1(",p_theme_style_by_user_pref=>false", ",p_theme_style_by_user_pref=>true")
# version label in the footer: a Text Message, so it follows the session language
src = R1(",p_flow_version=>'Release 1.0'", ",p_flow_version=>'&APP_TEXT$EMH_RELEASE.'")
for style in ('Vita - Red', 'Redwood Light', 'Vita - Slate'):
    src = re.sub(r"(,p_name=>'" + re.escape(style) + r"'\n(?:[^\n]*\n)*?,p_is_public=>)true", r"\1false", src, count=1)
src = re.sub(r"(,p_name=>'Vita - Dark'\n)", r"\1,p_css_classes=>'emh-dark'\n", src, count=1)

# Arabic translation (app 2001, right to left); its texts are filled and published by apex_translate.py
src = R1('prompt --application/shared_components/globalization/language\nbegin\nnull;\nend;\n/',
         'prompt --application/shared_components/globalization/language\nbegin\n'
         + call('wwv_flow_imp_shared.create_language_map', p_id=ID(nid()), p_translation_flow_id=2001,
                p_translation_flow_language_cd='ar', p_direction_right_to_left='Y') + '\nend;\n/')
rendered = '\n'.join(pg.render() for _, pg in sorted(pages.items()))   # fills I18N
# ---- text messages: English and Arabic for every tr()/trc() text in the generated SQL
AR = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'translations_ar.json'), encoding='utf-8'))
msgs, missing = [], []
for key, en in sorted(I18N.items()) + sorted(('EMH_C_' + c, en) for c, en in AR['codes_en'].items()):
    ar = AR['codes'].get(key[6:]) if key.startswith('EMH_C_') else AR['messages'].get(en)
    if not ar: missing.append(en)
    for lang, text in (('en', en), ('ar', ar or en)):
        msgs.append(call('wwv_flow_imp_shared.create_message', p_id=ID(nid()), p_name=key, p_message_language=lang,
                         p_message_text=text, p_is_js_message=True if key in JS_MESSAGES else None))
# APEX's own runtime messages (report search, pagination, dialogs ...) have no Arabic pack here: override them
for key, ar in sorted(AR['apex'].items()):
    msgs.append(call('wwv_flow_imp_shared.create_message', p_id=ID(nid()), p_name=key, p_message_language='ar',
                     p_message_text=ar))
if missing: print('NO ARABIC FOR:', *missing, sep='\n  ')
src = R1('prompt --application/shared_components/globalization/messages\nbegin\nnull;\nend;\n/',
         'prompt --application/shared_components/globalization/messages\nbegin\n' + '\n'.join(msgs) + '\nend;\n/')
json.dump(I18N, open(os.path.join(os.path.dirname(OUT), 'i18n_en.json'), 'w'), indent=1, ensure_ascii=False)

marker = 'prompt --application/user_interfaces/combined_files'
assert marker in src and 'prompt --application/end_environment' in src
src = src.replace(marker, '\n'.join(shared) + '\n' + marker, 1)
src = src.replace('prompt --application/end_environment', rendered + '\nprompt --application/end_environment', 1)
open(OUT, 'w', encoding='utf-8').write(src)
for b in sorted(set((a, tuple(x)) for a, x in BAD)): print('BAD PARAM', b)
print(f'{OUT}: {len(pages)} pages, {len(shared)} shared component blocks')
