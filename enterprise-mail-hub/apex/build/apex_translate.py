"""Arabic translation of the EMH APEX application (app 200 -> translated app 2001, language ar, right to left).

   python3 apex_translate.py dump  <out.json>   seed the repository and list the English UI texts not yet in translations_ar.json
   python3 apex_translate.py apply             seed, fill the repository from translations_ar.json ("ui") and publish

Only user-visible attributes are translated (titles, labels, headings, buttons, messages). SQL, PL/SQL, HTML
templates and plug-in settings stay as they are, so the translated application runs exactly the same code.
Texts produced by code (tr()/trc() in gen_app.py) are Text Messages and need no publishing."""
import json, os, sys, oracledb

APP, LANG, TRANS_APP = 200, 'ar', 2001
HERE = os.path.dirname(os.path.abspath(__file__))
UI_ATTRIBUTES = (
    'Worksheet report label', 'Worksheet column label', 'Report column heading', 'Page Item Prompt.', 'Region name',
    'Page Button Text.', 'Page Title.', 'Page Name.', 'List of values display value', 'List Item Display Text',
    'Message displayed when no data found in a worksheet', 'Page Process Success Message.',
    'Value displayed when null selected in LOV', 'Confirmation dialog message', 'No Data Found Message For Regions',
    'Error message of an authorization scheme', 'Page Help Text.', 'JET chart series name', 'Page Validation ErrMsg.',
    'Text Attribute 4', 'Page Item Placeholder.', 'Text that appears on the search button',
    'Text that appears on the previous button', 'Text that appears on the next button', 'Text that appears on the close button',
    'Application substitution string 01', 'Logo Text', 'Title of page', 'Attribute 13.')
DSN = os.environ.get('EMH_DSN', 'localhost:1522/FREEPDB1')


def _need(name):
    v = os.environ.get(name)
    if not v:
        raise SystemExit(f"Set {name} (see README, 'Test credentials').")
    return v


def connect():
    cx = oracledb.connect(user=os.environ.get('EMH_APEX_USER', 'system'), password=_need('EMH_APEX_PASSWORD'), dsn=DSN)
    cx.cursor().execute("begin apex_util.set_workspace('EMH'); end;")
    return cx


def seed(c):
    c.execute("""declare n number; begin
        select count(*) into n from apex_application_trans_map where primary_application_id = :a and translated_app_language = :l;
        if n = 0 then   -- normally created by the application import (gen_app.py), right to left
          apex_lang.create_language_mapping(p_application_id => :a, p_language => :l, p_translation_application_id => :t);
        end if;
        apex_lang.update_language_mapping(p_application_id => :a, p_language => :l, p_new_trans_application_id => :t);
        apex_lang.seed_translations(p_application_id => :a, p_language => :l);
      end;""", a=APP, l=LANG, t=TRANS_APP)


def ui_rows(c):
    binds = {f'd{i}': d for i, d in enumerate(UI_ATTRIBUTES)}
    c.execute(f"""select id, dbms_lob.substr(from_string, 4000, 1) from apex_application_trans_repos
                   where application_id = :a and language_code = :l and attribute_description in ({','.join(':' + k for k in binds)})""",
              a=APP, l=LANG, **binds)
    return [(i, s) for i, s in c.fetchall() if s and s.strip()]


def main(cmd, out=None):
    tr = json.load(open(os.path.join(HERE, 'translations_ar.json'), encoding='utf-8'))
    ui = tr.get('ui', {})
    cx = connect(); c = cx.cursor()
    seed(c)
    rows = ui_rows(c)
    if cmd == 'dump':
        todo = sorted({s for _, s in rows if s not in ui and not s.startswith(('&', '#')) and any(ch.isalpha() for ch in s)})
        json.dump({s: '' for s in todo}, open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        print(len(rows), 'UI texts,', len(todo), 'without Arabic ->', out); cx.commit(); return
    done = 0
    for rid, s in rows:
        if ui.get(s):
            c.callproc('apex_lang.update_translated_string', keyword_parameters=dict(p_id=rid, p_language=LANG, p_string=ui[s]))
            done += 1
    c.execute("begin apex_lang.publish_application(p_application_id => :a, p_language => :l); end;", a=APP, l=LANG)
    cx.commit()
    print(f'translated {done} of {len(rows)} UI texts; published app {APP} as {TRANS_APP} ({LANG}, right to left)')


if __name__ == '__main__':
    main(*sys.argv[1:])
