-- Removes every EMH object. DESTRUCTIVE - for DEV/TEST environments only.
-- The APEX Automations go with the application: delete application 200 in App Builder first,
-- otherwise they keep running and fail once the packages are gone.
BEGIN
  FOR j IN (SELECT job_name FROM user_scheduler_jobs WHERE job_name LIKE 'EMH%') LOOP
    DBMS_SCHEDULER.drop_job(j.job_name, force => TRUE);
  END LOOP;
  FOR p IN (SELECT object_name, policy_name FROM user_policies WHERE policy_name LIKE 'EMH%') LOOP
    -- dynamic: DBMS_RLS is granted only with the optional 12_vpd_optional.sql
    EXECUTE IMMEDIATE 'BEGIN DBMS_RLS.drop_policy(USER, :o, :p); END;' USING p.object_name, p.policy_name;
  END LOOP;
END;
/
BEGIN
  FOR o IN (SELECT object_name, object_type FROM user_objects
             WHERE (object_name LIKE 'EMH%' OR object_name LIKE 'V_EMH%' OR object_name LIKE 'MV_EMH%')
               AND object_type IN ('MATERIALIZED VIEW','VIEW','PACKAGE','FUNCTION','SEQUENCE')
             ORDER BY DECODE(object_type,'MATERIALIZED VIEW',1,'VIEW',2,3)) LOOP
    EXECUTE IMMEDIATE 'DROP ' || o.object_type || ' ' || o.object_name;
  END LOOP;
  FOR t IN (SELECT table_name FROM user_tables WHERE table_name LIKE 'EMH%') LOOP
    EXECUTE IMMEDIATE 'DROP TABLE ' || t.table_name || ' CASCADE CONSTRAINTS PURGE';
  END LOOP;
END;
/
