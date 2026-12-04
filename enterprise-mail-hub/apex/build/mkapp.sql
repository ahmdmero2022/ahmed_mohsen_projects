-- Usage: sqlplus system@//host:port/service @mkapp.sql "$EMH_DEV_PASSWORD"
-- The argument is the password for the APEX developer account EMH_DEV it creates.
set serveroutput on lines 200 verify off
alter session set current_schema = APEX_240100;
declare
  l_theme wwv_flow_create_app_v3.t_theme;
begin
  apex_util.set_workspace('EMH');
  begin apex_util.create_user(p_user_name => 'EMH_DEV', p_web_password => '&1', p_developer_privs => 'ADMIN:CREATE:DATA_LOADER:EDIT:HELP:MONITOR:SQL',
                        p_change_password_on_first_use => 'N'); exception when others then null; end;
  apex_session.create_session(p_app_id => 4000, p_page_id => 1, p_username => 'EMH_DEV');
  apex_util.set_workspace('EMH');
  wwv_flow.g_user := 'EMH_DEV';
  l_theme.id := 42; l_theme.theme_type := 'UT'; l_theme.theme_style := 'Vita';
  wwv_flow_create_app_v3.create_app(
    p_app_id => 200, p_app_name => 'Enterprise Mail Hub', p_parsing_schema => 'EMH',
    p_app_language => 'en', p_theme => l_theme,
    p_app_icon_class => 'fa-envelope-arrow-up', p_app_color_class => 'app-color-1', p_app_icon_color_hex => '#1F5F55',
    p_built_with_love => false, p_learn_app_def => false, p_learn_existing_apps => false,
    p_app_version => 'Release 1.0', p_document_direction => 'N');
  commit;
  dbms_output.put_line('created');
end;
/
select application_id, application_name, theme_number from apex_applications where workspace = 'EMH';
select page_id, page_name from apex_application_pages where application_id = 200 order by 1;
exit
