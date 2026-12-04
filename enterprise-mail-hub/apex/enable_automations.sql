-- Turn on the scheduled work of Enterprise Mail Hub (APEX Automations).
-- APEX imports every automation as Disabled, so run this after each import of the application
-- (install_f200_as.sql already does). Run in SQL*Plus / SQLcl as the workspace schema (EMH):
--   @enable_automations.sql EMH 200
-- &1 = workspace name, &2 = application id
set define '&' verify off serveroutput on
begin
  apex_util.set_security_group_id(apex_util.find_security_group_id(upper('&1')));
  for a in (select static_id, name from apex_appl_automations
             where application_id = &2 and static_id like 'emh-%' and polling_status_code <> 'ACTIVE') loop
    apex_automation.enable(p_application_id => &2, p_static_id => a.static_id);
    dbms_output.put_line('Enabled: ' || a.name);
  end loop;
  commit;
end;
/
