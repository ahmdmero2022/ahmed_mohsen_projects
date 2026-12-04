--------------------------------------------------------------------------------
-- Enterprise Mail & Governance Hub - master install script
-- Run as the APEX parsing schema (e.g. EMH) in SQL*Plus / SQLcl / SQL Developer
-- after 00_grants_as_dba.sql has been run by a DBA.
--   @install.sql
--------------------------------------------------------------------------------
SET DEFINE OFF
SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
PROMPT == 01 tables          ==
@@01_tables.sql
PROMPT == 02 indexes         ==
@@02_indexes.sql
PROMPT == 03 package specs   ==
@@packages/emh_util_pkg.pks
PROMPT == 04 triggers        ==
@@04_triggers.sql
@@packages/emh_util_pkg.pkb
PROMPT == 05 views           ==
@@05_views.sql
PROMPT == 06 package specs   ==
@@packages/emh_security_pkg.pks
@@packages/emh_notify_pkg.pks
@@packages/emh_mail_pkg.pks
@@packages/emh_gov_pkg.pks
@@packages/emh_ops_pkg.pks
@@packages/emh_sign_pkg.pks
PROMPT == 07 package bodies  ==
@@packages/emh_security_pkg.pkb
@@packages/emh_notify_pkg.pkb
@@packages/emh_mail_pkg.pkb
@@packages/emh_gov_pkg.pkb
@@packages/emh_ops_pkg.pkb
@@packages/emh_sign_pkg.pkb
PROMPT == 10 seed data       ==
@@10_seed_data.sql

PROMPT == 14 Arabic names     ==
@@14_arabic_names.sql
-- Scheduled work (SLA escalation, retention purge, dashboard refresh) runs as APEX Automations
-- defined in the application (apex/f200_enterprise_mail_hub.sql). Without APEX, run @11_jobs.sql instead.
PROMPT == invalid objects (expect none) ==
SELECT object_name, object_type FROM user_objects WHERE status <> 'VALID' AND object_name LIKE 'EMH%';
PROMPT Install complete. Optional: @12_vpd_optional.sql; without APEX: @11_jobs.sql
