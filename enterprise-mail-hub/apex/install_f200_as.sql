-- Install the Enterprise Mail Hub application into a workspace with a chosen application id.
-- Run in SQL*Plus / SQLcl as a user that may install into the workspace (e.g. the workspace schema EMH):
--   @install_f200_as.sql EMH 200
-- After an upgrade from a release with DBMS_SCHEDULER jobs, also run database/17_jobs_to_automations.sql.
-- &1 = workspace name, &2 = application id
set define '&' verify off
begin
  apex_application_install.set_workspace(upper('&1'));
  apex_application_install.set_application_id(&2);
  apex_application_install.generate_offset;
  apex_application_install.set_schema('EMH');
  apex_application_install.set_application_alias('EMH' || &2);
end;
/
@@f200_enterprise_mail_hub.sql
-- Arabic interface (right to left): give the translation its own application id (&2 * 10 + 1)
-- and publish it, so English and Arabic both run straight after the install.
begin
  apex_util.set_security_group_id(apex_util.find_security_group_id(upper('&1')));
  apex_lang.update_language_mapping(p_application_id => &2, p_language => 'ar', p_new_trans_application_id => &2 * 10 + 1);
  apex_lang.publish_application(p_application_id => &2, p_language => 'ar');
  commit;
end;
/
-- Scheduled work (SLA escalation, retention purge, dashboard refresh): APEX imports automations
-- as Disabled, so turn them on. They need APEX's job ORACLE_APEX_AUTOMATIONS (enabled by default).
@@enable_automations.sql &1 &2
