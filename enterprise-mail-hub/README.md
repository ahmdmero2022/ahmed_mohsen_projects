# Enterprise Mail Hub (EMH)

A governed internal mail system for Oracle APEX 24.1 on Oracle Database 19c. Every
message can be linked to a project and an operation. On top of that you get:

- response deadlines with escalation;
- classification and DLP rules;
- approval routing;
- legal hold and retention;
- a full audit trail;
- a main document and additional attachments on each message, with a viewer for PDF,
  images, CSV and text files inside the app;
- signatures that cover the message text, its details and every attachment, and show
  when anything changed after signing.

The interface is in English and Arabic (right to left), with a light and a dark theme.
Each user picks a language and a theme, and EMH remembers both at the next sign-in.
In Arabic, names from the reference data (people, job titles, departments, projects,
operations, roles, DLP rules) come from Arabic columns filled by
`database/14_arabic_names.sql`, and stored codes show as Arabic labels. Text people type and
identifiers such as reference numbers stay as written. Each theme has its own colour set,
including the chart colours, so charts read clearly on light and dark backgrounds.

## Contents

| Path | What |
|---|---|
| `database/` | Install scripts: tables, indexes, triggers, views, packages and seed data. `install.sql` runs them all. The scheduled work (response-deadline escalation, retention purge, dashboard refresh) runs as APEX Automations in the application; `11_jobs.sql` is only for a database without APEX. |
| `database/packages/` | PL/SQL package specs (`.pks`) and bodies (`.pkb`) |
| `database/tests/run_tests.sql` | 63 database test cases, including main documents, signatures and tasks without a message (last run: 63 passed) |
| `apex/f200_enterprise_mail_hub.sql` | **APEX 24.1 application export** (40 pages; theme CSS, JavaScript, fonts and icons embedded as 16 static files), produced by `apex_export`. Includes the Arabic translation (published as app 2001, right to left) and the Arabic Text Messages. Last regenerated 4 December 2026 and checked by installing it as a second application. |
| `apex/install_f200_as.sql` | Installs the export into a workspace with a chosen application ID |
| `apex/build/` | Generator that builds the application through the APEX import API (`gen_app.py`, `apex_io.py`). Arabic texts are in `translations_ar.json`; `apex_translate.py` loads them into the translation repository and publishes the Arabic app. Steps in `apex/build/README.md` |
| `apex/APEX_BUILD_GUIDE.md` | Page-by-page description of the application, to change or rebuild it by hand |
| `apex/page_sql/region_queries.sql` | Region SQL, LOVs and processes for every page |
| `apex/static/` | Theme CSS, JavaScript helpers and fonts to upload as Static Application Files |
| `prototype/` | Clickable HTML prototype running on data exported from the seeded database |
| `prototype/docs/` | Online copy of the design document, linked from the prototype. Internal names of the house authentication package and its security findings are left out. Rebuild it with `python3 docs/design/build_web_copy.py` after `build_docs.sh`. |
| `prototype/screens/` | Screenshots of the real APEX application (11 WebP files), shown on the prototype's Screens page |
| `tests/` | UI tests (Playwright; prototype last run: 72 passed), the prototype data export and the diagram generator |
| `tests/apex/` | Browser tests of the APEX application through ORDS (last run: 43 smoke + 51 flows + 13 Arabic and theme, all passed) |
| `docs/design/` | Design document: `EMH_Design_Document.pdf` / `.docx` / `.html`, in royal blue and gold, with the APEX build guide as Appendix C. Rebuild it with `build_docs.sh`. |
| `docs/diagrams/` | ERD and process flows (SVG, PNG and DOT) |
| `docs/screens/` | UI screenshots |

## Install

1. As a DBA, create the schema owner and grant it privileges:

   ```sql
   CREATE USER emh IDENTIFIED BY "<password>";
   @database/00_grants_as_dba.sql
   ```

2. As `EMH`, install the database layer. The script ends by listing invalid objects; that list must be empty.

   ```bash
   sqlplus emh@//host:1521/service @database/install.sql
   ```

3. After APEX is installed, as `EMH`, create the application's error handler:

   ```bash
   sqlplus emh@//host:1521/service @database/13_apex_error_handler.sql
   ```

4. Import the application into the workspace mapped to schema `EMH`, either with
   *App Builder → Import* using `apex/f200_enterprise_mail_hub.sql`, or in SQL*Plus:

   ```bash
   cd apex && sqlplus emh@//host:1521/service @install_f200_as.sql EMH 200
   ```

   APEX imports automations as *Disabled*. `install_f200_as.sql` turns the three EMH
   automations on at the end. If you imported with *App Builder → Import*, run
   `@enable_automations.sql EMH 200` afterwards, or open **Administration → Automations**
   in the app and select *Resume* for each one. Automations run through the APEX job
   `ORACLE_APEX_AUTOMATIONS`; check that it is enabled (`dba_scheduler_jobs`).

   The export arrives with *Oracle APEX Accounts* authentication for DEV/TEST. For
   production, make *EMH Custom (AUTH.Pkg_Security)* the current scheme after installing the
   hardened package. Usernames must match `EMH_EMPLOYEES.USERNAME`.

   **Upgrading an installation made before main documents and signatures:** as SYS grant
   `EXECUTE ON SYS.DBMS_CRYPTO TO emh` if missing, then as `EMH` run
   `database/15_main_attachment.sql`, `database/16_signatures.sql`, the `emh_sign_pkg` and
   `emh_mail_pkg` specs, their bodies, and `database/05_views.sql`. Then import the new export.

   **Upgrading an installation that used scheduler jobs:** as `EMH` run
   `database/17_jobs_to_automations.sql`. It drops `EMH_SLA_ESCALATION_JOB`,
   `EMH_RETENTION_JOB` and `EMH_MV_REFRESH_JOB`, so the work does not run twice once the
   automations are on.

5. Optionally, run the database test suite. Run it only in DEV or TEST:

   ```bash
   sqlplus emh@//host:1521/service @database/tests/run_tests.sql
   ```

## Run the prototype locally

```bash
cd prototype && python3 -m http.server 8765
```

Open `http://localhost:8765` and sign in as any of the demo users. Use these to see the different roles:

| User | Role |
|---|---|
| MAYA.SAID | Employee |
| YOUSSEF.NABIL | Manager / approver |
| RAMI.AZIZ | Governance officer |
| DINA.FOUAD | Auditor |
| EMH_ADMIN | Administrator |

### Screens page

The prototype also shows screenshots of the real APEX application, so you can compare the
two. Open it in either of these ways:

- On the sign-in page, select *See screens of the real APEX app*. You do not need to sign in.
- After sign-in, select **About → APEX screens** in the navigation menu.

Select a screen to see it full size. Use *Previous* and *Next* or the arrow keys to move
between screens, and *Close* or Esc to go back. The page covers sign-in, the dashboard,
mailbox, message, compose, confidential mail, approval review, notifications, a DLP rule
check, the communication register and the automations. Section 6.2 of the design document
lists the APEX page behind each screen.

To refresh the images after the APEX tests capture new screenshots, convert the matching
files in `docs/screens/apex/` to WebP and put them in `prototype/screens/` with the same names.

## Rebuild the deliverables

Run these in DEV or TEST, in this order, after changing the application, the theme or the
documents. The scripts expect the test database at `localhost:1522/FREEPDB1` and ORDS at
`http://localhost:8181/ords`; change them for your environment.

### Test credentials

The scripts keep no passwords. They read them from environment variables and stop with a
message naming the variable if one is missing. Set them in your shell, or in a `.env` file
that you load with `set -a; . ./.env; set +a`. Never commit that file: `.gitignore` already
excludes it.

| Variable | Used by | What |
|---|---|---|
| `EMH_DB_PASSWORD` | `gen_app.py`, `export_prototype_data.py`, `gen_diagrams.py` | Password of the `EMH` schema |
| `EMH_DB_USER` | same | Schema user (default `emh`) |
| `EMH_APEX_PASSWORD` | `apex_io.py`, `apex_translate.py` | Password of the user that imports and exports the APEX application |
| `EMH_APEX_USER` | same | That user (default `system`) |
| `EMH_DEMO_PASSWORD` | `tests/apex/*.js` | APEX password of the demo users (MAYA.SAID, YOUSSEF.NABIL, ...) |
| `EMH_DEV_PASSWORD` | `mkapp.sql`, passed as its argument | Password for the APEX developer account `EMH_DEV` that it creates |
| `EMH_DSN` | the Python scripts | Database connect string (default `localhost:1522/FREEPDB1`) |

1. Regenerate the APEX export (details in `apex/build/README.md`):

   ```bash
   cd apex/build
   sqlplus system@//host:1521/service @mkapp.sql "$EMH_DEV_PASSWORD"   # once, before app 200 exists: creates the empty shell
   python3 apex_io.py export 200 shell.sql           # once: exports that shell
   python3 gen_app.py shell.sql templates.json gen.sql api_args.json
   python3 apex_io.py import gen.sql 200
   python3 apex_translate.py apply                   # Arabic: seed, translate, publish 200 as 2001
   python3 apex_io.py export 200 ../f200_enterprise_mail_hub.sql
   ```

2. Check that the new export installs, as a spare application ID, then remove that copy
   (*App Builder → Application 201 → Delete*). The script also publishes the Arabic
   translation of the copy (201 as 2011):

   ```bash
   cd apex && sqlplus emh@//host:1521/service @install_f200_as.sql EMH 201
   ```

3. Run the APEX browser tests. They also refresh the screenshots in `docs/screens/apex/`:

   ```bash
   node tests/apex/apex_smoke.js http://localhost:8181/ords emh200
   node tests/apex/apex_flows.js http://localhost:8181/ords emh200
   node tests/apex/apex_i18n.js http://localhost:8181/ords emh200
   ```

   `apex_i18n.js` saves the language and theme as preferences of the demo user and puts
   them back to English and light at the end. If a run stops half way, sign in as that
   user and switch back, or remove the `EMH_LANGUAGE` preference.

   The flow tests send mail, which leaves the materialized view `MV_EMH_DAILY_VOLUME`
   stale until the nightly *Dashboard volume refresh* automation runs (or select *Run now* for it on **Administration → Automations**). To refresh it now, as `EMH`:
   `exec dbms_mview.refresh('MV_EMH_DAILY_VOLUME','C')`.

4. Regenerate the diagrams (ERD and process flows) from the live schema:

   ```bash
   EMH_DSN=localhost:1522/FREEPDB1 python3 tests/gen_diagrams.py
   ```

5. Rebuild the design document, then its online copy for the prototype:

   ```bash
   docs/design/build_docs.sh
   python3 docs/design/build_web_copy.py
   ```

6. Run the prototype tests:

   ```bash
   node tests/e2e_prototype.js file://$PWD/prototype/index.html docs/screens
   ```

## Notes

- The SQL uses only features available in Oracle 19c. It was compiled and tested on Oracle Database 23ai Free, so repeat the test run on your 19c database.
- The application export was built and tested on APEX 24.1.0 with ORDS. The database there was Oracle 23ai Free, not 19c, so repeat the tests on your 19c database.
- Never run `database/tests/apex_stubs_for_validation.sql` or `database/uninstall.sql` in an APEX database.
- Login uses the house package `AUTH.Pkg_Security`. Section 9.2 of the design document lists its security issues; fix them before go-live.
