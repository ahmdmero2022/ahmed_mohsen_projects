"""Generate the ERD (from the live schema) and process-flow diagrams with Graphviz.
Usage: python3 tests/gen_diagrams.py   -> docs/diagrams/*.svg + *.png"""
import subprocess, oracledb, pathlib, html
OUT = pathlib.Path(__file__).resolve().parent.parent / 'docs' / 'diagrams'
# royal blue and gold, as in apex/static/emh-theme.css
INK, GREEN, BRASS, PAPER, RED, LINE = '#1C2733', '#24439c', '#c9a227', '#f3f5fa', '#b3362f', '#9aa5ad'
FONT = 'IBM Plex Sans'

def render(name, dot):
    (OUT / f'{name}.dot').write_text(dot)
    for fmt in ('svg', 'png'):
        args = ['dot', f'-T{fmt}', '-o', str(OUT / f'{name}.{fmt}')] + (['-Gdpi=170'] if fmt == 'png' else [])
        subprocess.run(args, input=dot.encode(), check=True)
    print('rendered', name)

# ---------------------------------------------------------------- ERD
GROUPS = {
  'Organisation':        ['EMH_DEPARTMENTS','EMH_EMPLOYEES','EMH_ROLES','EMH_EMPLOYEE_ROLES','EMH_DISTRIBUTION_LISTS','EMH_DISTRIBUTION_LIST_MEMBERS'],
  'Projects & operations':['EMH_PROJECTS','EMH_PROJECT_MEMBERS','EMH_OPERATIONS','EMH_TASKS'],
  'Mail':                ['EMH_MESSAGES','EMH_MESSAGE_RECIPIENTS','EMH_ATTACHMENTS','EMH_NOTIFICATIONS','EMH_SIGNATURES','EMH_SIGN_KEYS'],
  'Governance':          ['EMH_CLASSIFICATIONS','EMH_MAIL_CATEGORIES','EMH_APPROVALS','EMH_DLP_RULES','EMH_POLICY_VIOLATIONS','EMH_AUDIT_LOG','EMH_SETTINGS'],
}
COLORS = {'Organisation': '#eef0f5', 'Projects & operations': '#e7ecf9', 'Mail': '#f3f5fa', 'Governance': '#f8f0d6'}
import os
def env(name, default=None):
    """Connection settings come from the environment, so no password is kept in the code."""
    v = os.environ.get(name, default)
    if not v:
        raise SystemExit(f"Set {name} (see README, 'Test credentials').")
    return v
c = oracledb.connect(user=env('EMH_DB_USER', 'emh'), password=env('EMH_DB_PASSWORD'), dsn=env('EMH_DSN', 'localhost/FREEPDB1')).cursor()
cols = {}
for t, col, dt, ln, nul in c.execute("""select table_name, column_name, data_type, data_length, nullable
      from user_tab_columns where table_name like 'EMH\\_%' escape '\\' order by table_name, column_id"""):
    cols.setdefault(t, []).append((col, dt, nul))
pk = {(t, col) for t, col in c.execute("""select c.table_name, cc.column_name from user_constraints c
      join user_cons_columns cc on cc.constraint_name = c.constraint_name where c.constraint_type='P'""")}
fks = c.execute("""select c.table_name, cc.column_name, r.table_name from user_constraints c
      join user_cons_columns cc on cc.constraint_name = c.constraint_name
      join user_constraints r on r.constraint_name = c.r_constraint_name
      where c.constraint_type='R' and c.table_name like 'EMH\\_%' escape '\\'""").fetchall()
fkcols = {(t, col) for t, col, _ in fks}
AUDIT = {'CREATED_BY','CREATED_ON','UPDATED_BY','UPDATED_ON'}

def table_node(t, fill):
    rows = [f'<tr><td bgcolor="{INK}" align="left" colspan="2"><font color="white"><b>{t.lower()}</b></font></td></tr>']
    for col, dt, nul in cols[t]:
        if col in AUDIT: continue
        key = 'PK' if (t, col) in pk else ('FK' if (t, col) in fkcols else '')
        name = f'<b>{col.lower()}</b>' if key == 'PK' else (col.lower() if nul == 'Y' else f'{col.lower()} *')
        rows.append(f'<tr><td align="left">{name}</td><td align="left"><font color="#5b6770">{key} {dt.lower()}</font></td></tr>')
    return (f'"{t}" [shape=plaintext label=<<table border="0" cellborder="0" cellspacing="0" cellpadding="3" '
            f'bgcolor="{fill}" style="rounded">{"".join(rows)}</table>>];')

lines = [f'digraph ERD {{ graph [rankdir=LR splines=ortho nodesep=.35 ranksep=1.1 fontname="{FONT}" bgcolor="white" '
         f'label="Enterprise Mail Hub — entity relationship diagram   (* = mandatory, audit columns omitted)" labelloc=t fontsize=20];',
         f'node [fontname="{FONT}" fontsize=10]; edge [color="{LINE}" arrowhead=crow arrowtail=tee dir=both penwidth=1.1];']
for i, (g, ts) in enumerate(GROUPS.items()):
    lines.append(f'subgraph cluster_{i} {{ label="{g}" fontsize=14 fontcolor="{GREEN}" style="rounded,dashed" color="{LINE}";')
    lines += [table_node(t, COLORS[g]) for t in ts if t in cols]
    lines.append('}')
seen = set()
for t, col, r in fks:
    if (t, r, col) in seen: continue
    seen.add((t, r, col))
    lines.append(f'"{r}" -> "{t}" [tooltip="{t}.{col}"];')
lines.append('}')
render('erd', '\n'.join(lines))

# ----------------------------------------------------------- flowcharts
def flow(name, title, body):
    return (f'digraph {name} {{ graph [rankdir=TB fontname="{FONT}" label="{title}" labelloc=t fontsize=18 nodesep=.4 ranksep=.45 bgcolor="white"];\n'
            f'node [fontname="{FONT}" fontsize=11 shape=box style="rounded,filled" fillcolor="{PAPER}" color="{LINE}" margin=".18,.08"];\n'
            f'edge [fontname="{FONT}" fontsize=10 color="{INK}" fontcolor="#5b6770"];\n'
            f'node [shape=box]; {body} }}')
start = f'shape=oval fillcolor="{GREEN}" fontcolor=white color="{GREEN}"'
end_ok = f'shape=oval fillcolor="{GREEN}" fontcolor=white color="{GREEN}"'
end_bad = f'shape=oval fillcolor="{RED}" fontcolor=white color="{RED}"'
wait = f'fillcolor="#f8f0d6" color="{BRASS}"'
dec = f'shape=diamond style=filled fillcolor="white" color="{INK}" margin="0.05,0.03"'

render('flow_send', flow('send', 'Process 1 — compose and send (emh_mail_pkg.send_message)', f'''
 s [label="User presses Send" {start}];
 v [label="Validate: owner, DRAFT/REJECTED,\\nat least one recipient"];
 md [label="Category needs a main document\\n(Decision, Change request)\\nand none attached?" {dec}];
 mdx [label="Refused: attach the main document\\n(message stays a draft)" {end_bad}];
 dlp [label="DLP scan subject + body\\n(emh_gov_pkg.scan_dlp)\\nlogs masked findings"];
 blk [label="Any rule with action BLOCK?" {dec}];
 b [label="Status BLOCKED\\nnotify governance officers\\naudit MESSAGE_BLOCKED" {end_bad}];
 ap [label="Approval needed?\\n• classification requires approval\\n• DLP REQUIRE_APPROVAL\\n• recipients ≥ broadcast threshold" {dec}];
 sub [label="submit_for_approval\\nresolve approver → PENDING_APPROVAL" {wait}];
 flowa [label="→ Process 2 (approval)" shape=note fillcolor="#f8f0d6" color="{BRASS}"];
 rel [label="release_message\\n• reference number EMH-YYYY-nnnnnn\\n• retention date from classification\\n• response due date (explicit › operation SLA ›\\n  category default › 48 h)"];
 del [label="Deliver to TO / CC / BCC inboxes\\n(set-based insert)"];
 rep [label="Reply? close the sender's own\\npending response on the parent"];
 n [label="In-app notifications (+ optional\\ncontent-free e-mail alert) · audit MESSAGE_SENT"];
 sg [label="Sign when sent = Y?\\nseal_on_release: EMH seal as the sender" {wait}];
 e [label="SENT" {end_ok}];
 s -> v -> md; md -> mdx [label="yes"]; md -> dlp [label="no"]; dlp -> blk; blk -> b [label="yes"]; blk -> ap [label="no"];
 ap -> sub [label="yes"]; sub -> flowa; ap -> rel [label="no"]; rel -> del -> rep -> n -> sg -> e;'''))

render('flow_signature', flow('signature', 'Process 5 — sign and verify (emh_sign_pkg)', f'''
 s [label="User presses Sign on a sent message\\n(or Sign when sent at release)" {start}];
 w [label="Part in the message?\\nsender → AUTHOR · approver → APPROVAL\\nrecipient → RECEIPT" {dec}];
 no [label="Refused: no part in it,\\nor already signed in that part" {end_bad}];
 m [label="Build the manifest (canonical JSON)\\nref no, sender, recipients, classification,\\ncategory, priority, project, sent date,\\nSHA-256 of the text,\\nrole + name + size + SHA-256 of every file"];
 h [label="HMAC-SHA256 with the active key (EMH_SIGN_KEYS)\\nover manifest hash, signer, reason, time"];
 st [label="Insert EMH_SIGNATURES (read-only row)\\naudit SIGNATURE_ADDED" {end_ok}];
 v [label="Verify (button, or any view of the message)" {start}];
 r [label="Recompute the seal from the stored row" {dec}];
 t [label="TAMPERED — record altered\\naudit SIGNATURE_BROKEN" {end_bad}];
 c [label="Rebuild the manifest from the message now;\\nsame as signed?" {dec}];
 ch [label="CHANGED — names what changed\\n(text, subject, file changed / added / removed)" {end_bad}];
 ok [label="VALID · audit SIGNATURE_VERIFIED" {end_ok}];
 s -> w; w -> no [label="none"]; w -> m [label="yes"]; m -> h -> st;
 v -> r; r -> t [label="differs"]; r -> c [label="matches"]; c -> ch [label="no"]; c -> ok [label="yes"];'''))

render('flow_approval', flow('approval', 'Process 2 — governance approval (emh_gov_pkg)', f'''
 s [label="Message submitted for approval" {start}];
 r1 [label="Approver = sender's manager"];
 r2 [label="No manager → department head"];
 r3 [label="No head → governance officer"];
 oo [label="Approver out of office?" {dec}];
 dg [label="Route to delegate\\n(unless delegate is the sender)"];
 q [label="Approval queue — PENDING\\nnotify approver" {wait}];
 who [label="Who acts?" {dec}];
 deny [label="Refused: sender cannot approve own mail;\\nonly approver, delegate or governance officer" {end_bad}];
 d [label="Decision" {dec}];
 ok [label="APPROVED → release_message\\n(→ Process 1, delivery)" {end_ok}];
 rj [label="REJECTED (comment mandatory)\\nmessage back to sender's Drafts\\nsender notified" {end_bad}];
 s -> r1 -> r2 -> r3 [style=dashed]; r1 -> oo; r2 -> oo; r3 -> oo;
 oo -> dg [label="yes"]; oo -> q [label="no"]; dg -> q; q -> who;
 who -> deny [label="sender / anyone else"]; who -> d [label="approver, delegate,\\ngovernance officer"];
 d -> ok [label="approve"]; d -> rj [label="reject"];'''))

render('flow_sla', flow('sla', 'Process 3 — response SLA and escalation (APEX automation emh-sla-escalation, hourly)', f'''
 s [label="Mail sent with\\n“response required”" {start}];
 p [label="Recipient line: response PENDING\\ndue date set" {wait}];
 a [label="Recipient acts before due date?" {dec}];
 ack [label="Acknowledge → ACKNOWLEDGED"];
 rep [label="Reply → RESPONDED"];
 met [label="SLA result MET" {end_ok}];
 job [label="Hourly automation: due date passed\\nand not escalated" {dec}];
 ov [label="Mark OVERDUE · set escalated_on\\nnotify recipient, recipient's manager\\nand the sender · audit RESPONSE_ESCALATED"];
 late [label="Answered later → SLA result LATE"];
 br [label="Never answered → BREACHED\\n(reports 61 / 62, dashboard)" {end_bad}];
 s -> p -> a; a -> ack [label="yes"]; a -> rep [label="yes"]; ack -> met; rep -> met;
 a -> job [label="no"]; job -> ov [label="yes"]; ov -> late [label="answer"]; ov -> br [label="no answer"];'''))

render('flow_retention', flow('retention', 'Process 4 — retention and legal hold (APEX automation emh-retention-purge, daily 02:15)', f'''
 s [label="Daily automation starts" {start}];
 f [label="Find sent messages with\\nretention_until < today"];
 h [label="Legal hold on message?" {dec}];
 k [label="Keep — skipped\\n(delete trigger also refuses:\\nORA-20901)" {wait}];
 d [label="Delete recipients, attachments,\\nnotifications, approvals,\\nfindings, message"];
 a [label="Audit RETENTION_PURGE\\nwith count" {end_ok}];
 g [label="Governance officer places /\\nlifts legal hold (audited)" shape=note fillcolor="#f8f0d6" color="{BRASS}"];
 s -> f -> h; h -> k [label="yes"]; h -> d [label="no"]; d -> a; g -> h [style=dashed];'''))

# ---------------------------------------------------------- architecture
render('architecture', f'''digraph arch {{ graph [rankdir=LR fontname="{FONT}" label="Architecture" labelloc=t fontsize=18 nodesep=.5 ranksep=.8 bgcolor="white"];
 node [fontname="{FONT}" fontsize=11 shape=box style="rounded,filled" fillcolor="{PAPER}" color="{LINE}" margin=".2,.1"];
 edge [fontname="{FONT}" fontsize=10 color="{INK}" fontcolor="#5b6770"];
 u [label="Browser\\n(desktop / mobile)" shape=oval fillcolor="{GREEN}" fontcolor=white color="{GREEN}"];
 subgraph cluster_mid {{ label="Middle tier" style="rounded,dashed" color="{LINE}" fontcolor="{GREEN}";
   ords [label="ORDS 24.x\\n(Tomcat / standalone, TLS)"]; }}
 subgraph cluster_db {{ label="Oracle Database 19c" style="rounded,dashed" color="{LINE}" fontcolor="{GREEN}";
   apex [label="APEX 24.1 engine\\nEMH application\\n(pages, auth/authorization schemes)" fillcolor="#e5edf6"];
   auth [label="AUTH.Pkg_Security\\n(house authentication)" fillcolor="#f8f0d6" color="{BRASS}"];
   pk [label="EMH packages\\nmail · gov · security\\nops · notify · sign · util" fillcolor="#e7ecf9"];
   tb [label="EMH schema\\n23 tables · 8 views · 1 MV\\ntriggers · audit log" fillcolor="#e7ecf9"];
   jobs [label="APEX Automations\\n(job ORACLE_APEX_AUTOMATIONS)\\nSLA escalation (hourly)\\nretention (daily) · MV refresh" fillcolor="#e5edf6"];
   vpd [label="Optional VPD policy\\n(DBMS_RLS)" style="rounded,dashed"]; }}
 smtp [label="Corporate SMTP relay\\n(optional, content-free alerts)" style="rounded,dashed"];
 u -> ords [label="HTTPS"]; ords -> apex; apex -> auth [label="authenticate"]; apex -> jobs [style=dashed]; apex -> pk [label="processes,\\nregion SQL"];
 pk -> tb; jobs -> pk; vpd -> tb [style=dashed]; pk -> smtp [label="apex_mail" style=dashed]; }}''')

# ------------------------------------------------- compact overview ERD
ov = [f'digraph ov {{ graph [rankdir=LR fontname="{FONT}" label="Entity overview (crow\'s foot = many)" labelloc=t fontsize=18 nodesep=.3 ranksep=.7 bgcolor="white"];',
      f'node [fontname="{FONT}" fontsize=11 shape=box style="rounded,filled" color="{LINE}"]; edge [color="{LINE}" arrowhead=crow arrowtail=tee dir=both];']
for i, (g, ts) in enumerate(GROUPS.items()):
    ov.append(f'subgraph cluster_{i} {{ label="{g}" style="rounded,dashed" color="{LINE}" fontcolor="{GREEN}";')
    ov += [f'"{t}" [label="{t.lower().replace("emh_", "")}" fillcolor="{COLORS[g]}"];' for t in ts if t in cols]
    ov.append('}')
ov += [f'"{r}" -> "{t}";' for (t, r) in sorted({(t, r) for t, _, r in fks if t != r})]
ov.append('}')
render('erd_overview', '\n'.join(ov))
