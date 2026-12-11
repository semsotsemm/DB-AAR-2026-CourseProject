-- =============================================================================
-- CreateSchema.sql
-- Создание профилей безопасности, ролей, пользователей, квот, привилегий и
-- каталога JSON-обмена (ЛР 2, 3).
-- Выполнять под SYS AS SYSDBA (или админом PDB) внутри PDB ПОСЛЕ CreateTablespaces.sql.
-- =============================================================================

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

-- -----------------------------------------------------------------------------
-- 1. Профили безопасности (ЛР 2)
-- -----------------------------------------------------------------------------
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

-- -----------------------------------------------------------------------------
-- 2. Роли Oracle (только CREATE Session; доступ к API выдаётся в Grants.sql)
-- -----------------------------------------------------------------------------
CREATE Role rl_bank_admin;
CREATE Role rl_bank_senior_emp;
CREATE Role rl_bank_emp;
CREATE Role rl_bank_client;

GRANT CREATE Session to rl_bank_admin;
GRANT CREATE Session to rl_bank_senior_emp;
GRANT CREATE Session to rl_bank_emp;
GRANT CREATE Session to rl_bank_client;

-- -----------------------------------------------------------------------------
-- 3. Владелец схемы BANK_OWNER и его квоты по табличным пространствам
-- -----------------------------------------------------------------------------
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

-- Прямые системные привилегии (обязательны для DDL и AUTHID DEFINER пакетов)
GRANT CREATE Session           to bank_owner;
GRANT CREATE Table             to bank_owner;
GRANT CREATE Sequence          to bank_owner;
GRANT CREATE View              to bank_owner;
GRANT CREATE Materialized View to bank_owner;
GRANT CREATE Procedure         to bank_owner;
GRANT CREATE Trigger           to bank_owner;
GRANT CREATE Job               to bank_owner;

GRANT Execute on sys.dbms_crypto to bank_owner;
GRANT Execute on sys.utl_file    to bank_owner;

-- -----------------------------------------------------------------------------
-- 4. Прикладные пользователи (нулевая квота — работают только через пакеты API)
-- -----------------------------------------------------------------------------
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

GRANT rl_bank_admin      to bank_admin;
GRANT rl_bank_senior_emp to bank_senior_emp;
GRANT rl_bank_emp        to bank_emp;
GRANT rl_bank_client     to bank_client;

-- -----------------------------------------------------------------------------
-- 5. Каталог Oracle для экспорта/импорта JSON-файлов (на базе DATA_PUMP_DIR)
-- -----------------------------------------------------------------------------
DECLARE
    v_dir_path varchar2(512);
BEGIN
    select directory_path into v_dir_path
    from dba_directories
    where directory_name = 'DATA_PUMP_DIR';

    execute immediate 'CREATE or REPLACE Directory bank_json_dir as ''' || v_dir_path || '''';
    execute immediate 'GRANT Read, Write on directory bank_json_dir to bank_owner';
END;
/
