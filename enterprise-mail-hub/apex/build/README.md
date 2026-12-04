# Building the APEX export

The delivered `../f200_enterprise_mail_hub.sql` was produced like this, on APEX 24.1.0:

1. `mkapp.sql "$EMH_DEV_PASSWORD"` (as SYSTEM): creates application 200 with the create-app API: Universal
   Theme 42, login page, APEX Accounts authentication.
2. `python3 apex_io.py export 200 shell.sql`: exports that shell.
3. `python3 gen_app.py shell.sql templates.json gen.sql api_args.json` merges the EMH
   application into the shell. It adds:
   - shared components: items, authorizations, LOVs, the navigation menu, the
     *EMH Mail Row* report template, authentication and static files;
   - 37 pages (40 with the shell's own pages).

   `templates.json` maps template names to the shell's template IDs. `api_args.json`
   lists the parameters of the `wwv_flow_imp_*` APIs. The generator rejects any call
   with an unknown parameter or a wrong boolean type.
   It also writes the English and Arabic Text Messages from `translations_ar.json`
   (`messages`, `codes_en`, `codes`, and `apex` for APEX's own texts) and the `ar`
   language mapping. Texts that have no Arabic yet are printed as `NO ARABIC FOR:`.
4. `python3 apex_io.py import gen.sql 200` imports it.
5. `python3 apex_translate.py apply` seeds the translation repository, fills it from the
   `ui` section of `translations_ar.json`, and publishes the Arabic application (2001,
   right to left). `python3 apex_translate.py dump missing.json` lists repository texts
   that still have no Arabic; add them to `ui` and run `apply` again.
   Report columns listed in `CODE_COLUMNS` in `gen_app.py` (status, priority, type, flags …)
   are shown through their `EMH_C_<CODE>` label; add a code to `codes` and `codes_en` when a
   new value appears. Arabic names of reference data are data, not texts: they live in the
   `*_AR` columns (`database/14_arabic_names.sql`).
6. `python3 apex_io.py export 200 ../f200_enterprise_mail_hub.sql` exports the final file
   with `apex_export`, translations included. The file is plain ASCII: Arabic literals
   are written as `unistr()`.

The scripts expect the test database at `localhost:1522/FREEPDB1`; set `EMH_DSN` for another
database. They read the passwords from `EMH_DB_PASSWORD` (the EMH schema, for `gen_app.py`) and
`EMH_APEX_PASSWORD` (the user that imports and exports, `system` unless `EMH_APEX_USER` is set,
for `apex_io.py` and `apex_translate.py`). See *Test credentials* in the main README.
