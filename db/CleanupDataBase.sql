-- =============================================================================
-- CleanupDataBase.sql
-- Полная очистка объектов проекта: пользователи, роли, профили, синонимы,
-- директория и табличные пространства.
-- Выполнять под SYS AS SYSDBA внутри целевой PDB.
-- =============================================================================

DECLARE
    procedure drop_user_force(p_username varchar2) is
        v_username varchar2(128) := upper(p_username);
        v_count    number;
    begin
        select count(*) into v_count from dba_users where username = v_username;
        if v_count = 0 then
            return;
        end if;

        execute immediate 'alter user ' || DBMS_ASSERT.ENQUOTE_NAME(v_username) || ' account lock';

        for s in (select sid, serial# as serial_no from v$session where username = v_username) loop
            begin
                execute immediate 'alter system kill session ''' || s.sid || ',' || s.serial_no || ''' immediate';
            exception
                when others then
                    if sqlcode not in (-30, -31) then
                        raise;
                    end if;
            end;
        end loop;

        for i in 1 .. 30 loop
            select count(*) into v_count from v$session where username = v_username;
            exit when v_count = 0;
            DBMS_SESSION.SLEEP(1);
        end loop;

        execute immediate 'drop user ' || DBMS_ASSERT.ENQUOTE_NAME(v_username) || ' cascade';
    end;

    procedure drop_role_if_exists(p_role varchar2) is
        v_count number;
    begin
        select count(*) into v_count from dba_roles where role = upper(p_role);
        if v_count > 0 then
            execute immediate 'drop role ' || DBMS_ASSERT.ENQUOTE_NAME(upper(p_role));
        end if;
    end;

    procedure drop_profile_if_exists(p_profile varchar2) is
        v_count number;
    begin
        select count(*) into v_count from dba_profiles where profile = upper(p_profile);
        if v_count > 0 then
            execute immediate 'drop profile ' || DBMS_ASSERT.ENQUOTE_NAME(upper(p_profile)) || ' cascade';
        end if;
    end;

    procedure drop_synonym_if_exists(p_synonym varchar2) is
        v_count number;
    begin
        select count(*) into v_count
        from dba_synonyms
        where owner = 'PUBLIC' and synonym_name = upper(p_synonym);
        if v_count > 0 then
            execute immediate 'drop public synonym ' || DBMS_ASSERT.ENQUOTE_NAME(upper(p_synonym));
        end if;
    end;

    procedure drop_ts_if_exists(p_ts varchar2) is
        v_count number;
    begin
        select count(*) into v_count from dba_tablespaces where tablespace_name = upper(p_ts);
        if v_count > 0 then
            execute immediate 'drop tablespace ' || DBMS_ASSERT.ENQUOTE_NAME(upper(p_ts)) || ' including contents and datafiles';
        end if;
    end;
BEGIN
    drop_synonym_if_exists('pkg_bank_auth');
    drop_synonym_if_exists('pkg_bank_client_api');
    drop_synonym_if_exists('pkg_bank_employee_api');
    drop_synonym_if_exists('pkg_bank_senior_emp_api');
    drop_synonym_if_exists('pkg_bank_admin_api');
    drop_synonym_if_exists('pkg_bank_json_api');
    drop_synonym_if_exists('pkg_bank_jobs');

    drop_user_force('bank_client');
    drop_user_force('bank_emp');
    drop_user_force('bank_senior_emp');
    drop_user_force('bank_admin');
    drop_user_force('bank_reg_service');
    drop_user_force('bank_owner');

    drop_role_if_exists('rl_bank_admin');
    drop_role_if_exists('rl_bank_senior_emp');
    drop_role_if_exists('rl_bank_emp');
    drop_role_if_exists('rl_bank_client');
    drop_role_if_exists('r_bank_admin');
    drop_role_if_exists('r_bank_employee');
    drop_role_if_exists('r_bank_client');
    drop_role_if_exists('r_bank_reg_service');

    drop_profile_if_exists('pf_bank_owner');
    drop_profile_if_exists('pf_bank_staff');
    drop_profile_if_exists('pf_bank_client');

    begin
        execute immediate 'drop directory bank_json_dir';
    exception
        when others then
            if sqlcode <> -4043 then
                raise;
            end if;
    end;

    drop_ts_if_exists('TS_BANK_REF');
    drop_ts_if_exists('TS_BANK_CORE');
    drop_ts_if_exists('TS_BANK_TX');
    drop_ts_if_exists('TS_BANK_AUDIT');
    drop_ts_if_exists('TS_BANK_IDX');
    drop_ts_if_exists('TS_BANK_TEMP');
END;
/
