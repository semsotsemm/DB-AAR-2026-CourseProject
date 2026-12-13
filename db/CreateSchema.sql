SELECT SYS_CONTEXT('USERENV', 'CON_NAME') AS current_pdb 
    FROM dual;

ALTER SESSION 
    SET CONTAINER = AAR_BANK_PDB;



WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    v_con_name varchar2(128);
BEGIN
    v_con_name := SYS_CONTEXT('USERENV', 'CON_NAME');
    if v_con_name = 'CDB$ROOT' then
        RAISE_APPLICATION_ERROR(-20000, 'Запустите скрипт внутри PDB (ALTER SESSION SET CONTAINER = ...), а не в CDB$ROOT.');
    end if;
END;
/



CREATE Profile pf_bank_owner limit
    sessions_per_user 2
    failed_login_attempts 3
    password_lock_time 1
    password_life_time 90
    password_reuse_time 365
    password_reuse_max 5
    idle_time 15;

CREATE Profile pf_bank_staff limit
    sessions_per_user 5
    failed_login_attempts 5
    password_lock_time 1/24
    password_life_time 90
    password_reuse_time 180
    password_reuse_max 5
    idle_time 30;

CREATE Profile pf_bank_client limit
    sessions_per_user 10
    failed_login_attempts 7
    password_lock_time 1/24
    password_life_time 180
    idle_time 15;



CREATE Role rl_bank_admin;
CREATE Role rl_bank_senior_emp;
CREATE Role rl_bank_emp;
CREATE Role rl_bank_client;

GRANT CREATE Session to rl_bank_admin;
GRANT CREATE Session to rl_bank_senior_emp;
GRANT CREATE Session to rl_bank_emp;
GRANT CREATE Session to rl_bank_client;



CREATE User bank_owner
    identified by "HycAe^!65n!7"
    default tablespace TS_BANK_CORE
    temporary tablespace TS_BANK_TEMP
    quota 50m  on TS_BANK_REF
    quota 200m on TS_BANK_CORE
    quota 400m on TS_BANK_TX
    quota 250m on TS_BANK_AUDIT
    quota 400m on TS_BANK_IDX
    profile pf_bank_owner
    account unlock;

GRANT CREATE Session to bank_owner;
GRANT CREATE Table to bank_owner;
GRANT CREATE Sequence to bank_owner;
GRANT CREATE View to bank_owner;
GRANT CREATE Materialized View to bank_owner;
GRANT CREATE Procedure to bank_owner;
GRANT CREATE Trigger to bank_owner;
GRANT CREATE Job to bank_owner;
GRANT Execute on sys.dbms_crypto to bank_owner;
GRANT Execute on sys.utl_file to bank_owner;



GRANT rl_bank_admin, rl_bank_senior_emp, rl_bank_emp, rl_bank_client to bank_owner with admin option;
ALTER User bank_owner default role none;



-- квота 0 всем чтобы работали толькочерез апи --
CREATE User bank_admin
    identified by "BankAdmin#2026!"
    default tablespace TS_BANK_REF
    temporary tablespace TS_BANK_TEMP
    quota 0m on TS_BANK_REF
    profile pf_bank_staff
    account unlock;

CREATE User bank_senior_emp
    identified by "BankSenior#2026!"
    default tablespace TS_BANK_REF
    temporary tablespace TS_BANK_TEMP
    quota 0m on TS_BANK_REF
    profile pf_bank_staff
    account unlock;

CREATE User bank_emp
    identified by "BankEmp#2026!"
    default tablespace TS_BANK_REF
    temporary tablespace TS_BANK_TEMP
    quota 0m on TS_BANK_REF
    profile pf_bank_staff
    account unlock;

CREATE User bank_client
    identified by "BankClient#2026!"
    default tablespace TS_BANK_CORE
    temporary tablespace TS_BANK_TEMP
    quota 0m on TS_BANK_CORE
    profile pf_bank_client
    account unlock;

GRANT rl_bank_admin to bank_admin;
GRANT rl_bank_senior_emp to bank_senior_emp;
GRANT rl_bank_emp to bank_emp;
GRANT rl_bank_client to bank_client;



-- Псевдоним на путь к папке с json --
DECLARE
    v_dir_path varchar2(512);
BEGIN
    SELECT directory_path       
        into v_dir_path
        FROM dba_directories
        WHERE directory_name = 'DATA_PUMP_DIR';

    execute immediate 'CREATE or REPLACE Directory bank_json_dir as ''' || v_dir_path || '''';
    execute immediate 'GRANT Read, Write on directory bank_json_dir to bank_owner';
END;
/
