--------------------------------------------------------------------------------
-- EMH - 00_grants_as_dba.sql   (run as a DBA / SYS before installing)
-- Replace EMH with your parsing schema (the APEX workspace schema).
--------------------------------------------------------------------------------
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SEQUENCE,
      CREATE PROCEDURE, CREATE TRIGGER, CREATE MATERIALIZED VIEW,
      CREATE JOB TO emh;
-- attachment SHA-256 fingerprint
GRANT EXECUTE ON SYS.DBMS_CRYPTO TO emh;
-- Optional (12_vpd_optional.sql):  GRANT EXECUTE ON SYS.DBMS_RLS TO emh;
-- Optional (Oracle Text search) :  GRANT CTXAPP TO emh;
-- adjust the tablespace name to your environment
ALTER USER emh QUOTA UNLIMITED ON users;
