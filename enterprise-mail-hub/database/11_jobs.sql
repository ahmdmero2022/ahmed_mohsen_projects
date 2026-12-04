--------------------------------------------------------------------------------
-- EMH - 11_jobs.sql   DBMS_SCHEDULER jobs (times are server time zone).
--
-- NOT run by install.sql. The same work runs as APEX Automations defined in the application
-- (Shared Components -> Automations: EMH_SLA_ESCALATION, EMH_RETENTION_PURGE, EMH_VOLUME_REFRESH).
-- Run this script only for a database used WITHOUT the APEX application (for example a
-- back-end-only test system). Never run both: the work would run twice.
--------------------------------------------------------------------------------
BEGIN
  DBMS_SCHEDULER.create_job(
    job_name        => 'EMH_SLA_ESCALATION_JOB',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'EMH_GOV_PKG.ESCALATE_OVERDUE',
    repeat_interval => 'FREQ=HOURLY;BYMINUTE=5',
    enabled         => TRUE,
    comments        => 'EMH: mark overdue responses and escalate to line managers');

  DBMS_SCHEDULER.create_job(
    job_name        => 'EMH_RETENTION_JOB',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'EMH_GOV_PKG.PURGE_EXPIRED',
    repeat_interval => 'FREQ=DAILY;BYHOUR=2;BYMINUTE=15',
    enabled         => TRUE,
    comments        => 'EMH: purge mail past retention (legal holds are skipped)');

  DBMS_SCHEDULER.create_job(
    job_name        => 'EMH_MV_REFRESH_JOB',
    job_type        => 'PLSQL_BLOCK',
    job_action      => 'BEGIN DBMS_MVIEW.refresh(''MV_EMH_DAILY_VOLUME'', ''C''); END;',
    repeat_interval => 'FREQ=DAILY;BYHOUR=1;BYMINUTE=0',
    enabled         => TRUE,
    comments        => 'EMH: refresh dashboard volume materialized view');
END;
/
-- Optional: push the APEX mail queue more often than the APEX default (when SMTP_ENABLED=Y)
-- BEGIN DBMS_SCHEDULER.create_job('EMH_MAIL_PUSH_JOB','PLSQL_BLOCK','BEGIN apex_mail.push_queue; END;',
--   repeat_interval => 'FREQ=MINUTELY;INTERVAL=5', enabled => TRUE); END;
-- /
