--------------------------------------------------------------------------------
-- EMH - 17_jobs_to_automations.sql   Upgrade: scheduler jobs -> APEX Automations.
--
-- Run as EMH once, on an installation made before the scheduled work moved into the
-- APEX application, right after importing the new application export. It drops the
-- three DBMS_SCHEDULER jobs so the work does not run twice. Safe to run again.
--
-- The automations need APEX's own job ORACLE_APEX_AUTOMATIONS to be enabled
-- (it is by default). Check as a DBA:
--   select enabled from dba_scheduler_jobs where job_name = 'ORACLE_APEX_AUTOMATIONS';
--------------------------------------------------------------------------------
SET SERVEROUTPUT ON
BEGIN
  FOR j IN (SELECT job_name FROM user_scheduler_jobs
             WHERE job_name IN ('EMH_SLA_ESCALATION_JOB', 'EMH_RETENTION_JOB', 'EMH_MV_REFRESH_JOB')) LOOP
    DBMS_SCHEDULER.drop_job(j.job_name, force => TRUE);
    DBMS_OUTPUT.put_line('Dropped ' || j.job_name);
  END LOOP;
END;
/
PROMPT Scheduled work now runs as APEX Automations (Administration -> Automations, page 79).
