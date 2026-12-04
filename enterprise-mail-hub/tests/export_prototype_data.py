"""Exports the seeded EMH schema into prototype/data.js so the browser
prototype renders data produced by the real PL/SQL business logic."""
import json, datetime, decimal, sys, base64
import oracledb
import os
def env(name, default=None):
    """Connection settings come from the environment, so no password is kept in the code."""
    v = os.environ.get(name, default)
    if not v:
        raise SystemExit(f"Set {name} (see README, 'Test credentials').")
    return v

dsn = sys.argv[1] if len(sys.argv) > 1 else env("EMH_DSN", "localhost/FREEPDB1")
con = oracledb.connect(user=env("EMH_DB_USER", "emh"), password=env("EMH_DB_PASSWORD"), dsn=dsn)
cur = con.cursor()

def rows(sql):
    cur.execute(sql)
    cols = [c[0].lower() for c in cur.description]
    out = []
    for r in cur:
        d = {}
        for c, v in zip(cols, r):
            if isinstance(v, datetime.datetime): v = v.isoformat(timespec="minutes")
            elif isinstance(v, decimal.Decimal): v = float(v)
            elif hasattr(v, "read"): v = v.read()
            if isinstance(v, bytes): v = base64.b64encode(v).decode()
            d[c] = v
        out.append(d)
    return out

data = {
  "employees": rows("""select e.emp_id, e.username, e.full_name, e.job_title, e.email, d.dept_name, e.dept_id,
                       e.manager_emp_id, (select listagg(role_code, ',') within group (order by role_code)
                       from emh_employee_roles r where r.emp_id = e.emp_id) roles
                       from emh_employees e join emh_departments d on d.dept_id = e.dept_id order by e.full_name"""),
  "departments": rows("select dept_id, dept_code, dept_name from emh_departments order by dept_name"),
  "classifications": rows("select * from emh_classifications order by sort_order"),
  "categories": rows("select * from emh_mail_categories order by category_name"),
  "projects": rows("select * from v_emh_project_comm order by project_code"),
  "operations": rows("select * from v_emh_operation_comm order by operation_code"),
  "project_members": rows("select project_id, emp_id, member_role from emh_project_members order by project_id, emp_id"),
  "messages": rows("""select m.message_id, m.ref_no, m.thread_id, m.parent_message_id, m.subject, m.body_html,
                      m.sender_emp_id, m.status, m.priority, m.class_code, m.category_code, m.project_id,
                      m.operation_id, m.response_required, m.response_due_on, m.sent_on, m.legal_hold,
                      m.created_on from emh_messages m order by nvl(m.sent_on, m.created_on) desc"""),
  # Attachments with their content (the demo files are small PDFs and CSVs, about 55 KB in all)
  # so the prototype's viewer shows the real files the seed made.
  "attachments": rows("""select attachment_id, message_id, file_name, mime_type, file_size, sha256_hash,
                         attachment_role, created_on, file_content content_b64 from emh_attachments
                         order by message_id, decode(attachment_role,'MAIN',0,1), attachment_id"""),
  # Signatures with their manifest and their status as emh_sign_pkg verifies it now
  "signatures": rows("""select s.signature_id, s.message_id, s.signer_emp_id, s.sign_reason, s.sig_type,
                        json_serialize(s.manifest returning clob) manifest, s.manifest_sha256,
                        substr(s.signature_value, 1, 16) seal_prefix, s.signed_on,
                        emh_sign_pkg.verify_status(s.signature_id) status
                        from emh_signatures s order by s.signed_on"""),
  "recipients": rows("""select recipient_id, message_id, emp_id, recipient_type, folder, delivered_on, read_on,
                        flagged, response_status, responded_on from emh_message_recipients"""),
  "approvals": rows("select * from v_emh_approval_queue order by requested_on desc"),
  "violations": rows("select * from v_emh_policy_violations order by detected_on desc"),
  "dlp_rules": rows("select rule_id, rule_name, match_pattern, applies_to, rule_action, severity, active_flag from emh_dlp_rules"),
  "tasks": rows("select * from v_emh_tasks order by due_date nulls last"),
  "audit": rows("""select audit_id, to_char(event_ts,'YYYY-MM-DD\"T\"HH24:MI') event_ts, username, event_type,
                   entity_type, entity_id, details from emh_audit_log order by audit_id desc fetch first 300 rows only"""),
  "daily_volume": rows("""select to_char(mail_day,'YYYY-MM-DD') mail_day, sum(mail_count) mail_count,
                          sum(high_priority_count) high_count from mv_emh_daily_volume group by mail_day order by 1"""),
  "volume_by_dept": rows("""select d.dept_name, sum(v.mail_count) mail_count from mv_emh_daily_volume v
                            join emh_departments d on d.dept_id = v.dept_id group by d.dept_name order by 2 desc"""),
  "volume_by_class": rows("select class_code, sum(mail_count) mail_count from mv_emh_daily_volume group by class_code"),
  "sla": rows("select sla_result, count(*) cnt from v_emh_response_tracking group by sla_result"),
  "sla_by_dept": rows("""select recipient_dept dept_name,
        round(100*sum(case when sla_result='MET' then 1 else 0 end)/nullif(sum(case when sla_result<>'OPEN' then 1 else 0 end),0)) met_pct,
        count(*) total, round(avg(elapsed_hours),1) avg_hours
        from v_emh_response_tracking group by recipient_dept order by 1"""),
  # English -> Arabic display names of the reference data (the *_ar columns, see database/14_arabic_names.sql);
  # the prototype's Arabic interface shows these, as emh_util_pkg.loc does in the APEX views
  "ar_names": {r["en"]: r["ar"] for r in rows("""select distinct en, ar from (
        select full_name en, full_name_ar ar from emh_employees union all
        select job_title, job_title_ar from emh_employees union all
        select dept_name, dept_name_ar from emh_departments union all
        select project_name, project_name_ar from emh_projects union all
        select description, description_ar from emh_projects union all
        select operation_name, operation_name_ar from emh_operations union all
        select description, description_ar from emh_operations union all
        select list_name, list_name_ar from emh_distribution_lists union all
        select description, description_ar from emh_distribution_lists union all
        select rule_name, rule_name_ar from emh_dlp_rules union all
        select description, description_ar from emh_dlp_rules union all
        select role_name, role_name_ar from emh_roles union all
        select description, description_ar from emh_roles union all
        select class_name, class_name_ar from emh_classifications union all
        select category_name, category_name_ar from emh_mail_categories union all
        select description, description_ar from emh_settings)
        where en is not null and ar is not null""")},
  "generated_on": datetime.datetime.now().isoformat(timespec="minutes"),
}
for sgn in data["signatures"]:
    sgn["manifest"] = json.loads(sgn["manifest"])
with open("prototype/data.js", "w") as f:
    f.write("// Generated by tests/export_prototype_data.py from the seeded EMH schema - do not edit.\n")
    f.write("window.EMH_DATA = " + json.dumps(data, indent=1) + ";\n")
print({k: len(v) for k, v in data.items() if isinstance(v, list)})
