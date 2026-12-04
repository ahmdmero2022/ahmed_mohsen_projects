"""Export / import APEX applications in the local test database (python-oracledb).
   python3 apex_io.py export <app_id> <file>
   python3 apex_io.py import <file> <app_id>        (replaces the app, as workspace EMH)"""
import sys, oracledb
import os
def env(name, default=None):
    """Connection settings come from the environment, so no password is kept in the code."""
    v = os.environ.get(name, default)
    if not v:
        raise SystemExit(f"Set {name} (see README, 'Test credentials').")
    return v
DSN = env('EMH_DSN', 'localhost:1522/FREEPDB1')
def conn(): return oracledb.connect(user=env('EMH_APEX_USER', 'system'), password=env('EMH_APEX_PASSWORD'), dsn=DSN)

def export(app_id, path):
    c = conn().cursor(); out = c.var(oracledb.DB_TYPE_CLOB)
    c.execute("""declare f apex_t_export_files; begin
        apex_util.set_workspace('EMH');
        f := apex_export.get_application(p_application_id => :a, p_with_translations => true);
        :o := f(1).contents; end;""", a=int(app_id), o=out)
    open(path, 'w', encoding='utf-8').write(out.getvalue().read())
    print('exported', app_id, '->', path)

def import_(path, app_id):
    src = open(path, encoding='utf-8').read()
    cx = conn(); c = cx.cursor()
    c.execute("""begin apex_util.set_workspace('EMH');
        apex_application_install.set_workspace('EMH');
        apex_application_install.set_application_id(:a);
        apex_application_install.generate_offset;
        apex_application_install.set_schema('EMH');
        apex_application_install.set_application_alias('EMH' || :a); end;""", a=int(app_id))
    # run the export script statement by statement (PL/SQL blocks end with a line "/")
    blocks, cur = [], []
    for line in src.split('\n'):
        if line.strip() == '/':
            blocks.append('\n'.join(cur)); cur = []
        else:
            cur.append(line)
    n = 0
    for b in blocks:
        b = '\n'.join(l for l in b.split('\n') if not l.lower().startswith(('prompt', 'set ', 'whenever ')))
        if not b.strip() or b.strip().startswith('--') and 'begin' not in b.lower(): continue
        try:
            c.execute(b); n += 1
        except Exception as e:
            import re as _re
            print('ERROR in block', n, ':', str(e))
            m = _re.search(r'line (\d+)', str(e)); ls = b.split('\n')
            if m:
                k = int(m.group(1)); print('\n'.join(f'{i+1}: {ls[i]}' for i in range(max(0, k-8), min(len(ls), k+3))))
            else:
                print('\n'.join(ls[:8]))
            cx.rollback(); sys.exit(1)
    cx.commit(); print('imported', path, 'as app', app_id, f'({n} blocks)')
    # APEX imports automations as Disabled: turn the EMH ones on again (same as ../enable_automations.sql)
    c.execute("""begin apex_util.set_security_group_id(apex_util.find_security_group_id('EMH'));
        for a in (select static_id from apex_appl_automations
                   where application_id = :a and static_id like 'emh-%' and polling_status_code <> 'ACTIVE') loop
          apex_automation.enable(p_application_id => :a, p_static_id => a.static_id);
        end loop; end;""", a=int(app_id))
    cx.commit(); print('automations enabled')

if __name__ == '__main__':
    {'export': lambda: export(sys.argv[2], sys.argv[3]), 'import': lambda: import_(sys.argv[2], sys.argv[3])}[sys.argv[1]]()
