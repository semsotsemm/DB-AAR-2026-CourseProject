SELECT SYS_CONTEXT('USERENV', 'CON_NAME') as current_pdb
    FROM dual;


ALTER SESSION 
    SET CONTAINER = AAR_BANK_PDB;



WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    v_con_name varchar2(128);
    v_data_dir varchar2(512);
    v_temp_dir varchar2(512);
    v_sample varchar2(512);


    procedure ensure_perm_ts(p_ts_name varchar2, p_file_name varchar2, p_init_size varchar2, p_next_size varchar2, p_max_size varchar2) 
        is
            v_cnt number;
        begin
            SELECT count(*)
                into v_cnt
                FROM dba_tablespaces
                WHERE tablespace_name = upper(p_ts_name);
            if v_cnt = 0 then
                execute immediate 'CREATE Tablespace ' || p_ts_name || ' datafile ''' || v_data_dir || p_file_name || '''' || ' size ' || p_init_size || ' autoextend on next ' || p_next_size || ' maxsize ' || p_max_size || ' extent management local';
            end if;
        end;


    procedure ensure_temp_ts(p_ts_name varchar2, p_file_name varchar2, p_init_size varchar2, p_next_size varchar2, p_max_size varchar2) 
        is
            v_cnt number;
        begin
            SELECT count(*)
                into v_cnt
                FROM dba_tablespaces
                WHERE tablespace_name = upper(p_ts_name);
            if v_cnt = 0 then
                execute immediate 'CREATE Temporary Tablespace ' || p_ts_name || ' tempfile ''' || v_temp_dir || p_file_name || '''' || ' size ' || p_init_size || ' autoextend on next ' || p_next_size || ' maxsize ' || p_max_size || ' extent management local';
            end if;
        end;
    
    
BEGIN
    v_con_name := SYS_CONTEXT('USERENV', 'CON_NAME');
    if v_con_name = 'CDB$ROOT' then
        RAISE_APPLICATION_ERROR(-20000, 'Запустите скрипт внутри PDB, а не в CDB$ROOT.');
    end if;


    begin
        SELECT file_name 
            into v_sample
            FROM dba_data_files
            WHERE tablespace_name = 'USERS' and rownum = 1;
        exception WHEN no_data_found then
                SELECT file_name
                    into v_sample
                    FROM dba_data_files
                    WHERE rownum = 1;
    end;
    v_data_dir := regexp_substr(v_sample, '^.*[/\\]');


    begin
        SELECT file_name
            into v_sample
            FROM dba_temp_files
            WHERE tablespace_name = 'TEMP' and rownum = 1;
        exception WHEN no_data_found THEN
                v_sample := v_data_dir;
    end;
    v_temp_dir := regexp_substr(v_sample, '^.*[/\\]');

    -- Маленькие таблицы для чтения --
    ensure_perm_ts('TS_BANK_REF',   'ts_bank_ref.dbf',   '10M', '5M',  '100M');
    -- Основные таблицы с частыми обновлениями --
    ensure_perm_ts('TS_BANK_CORE',  'ts_bank_core.dbf',  '20M', '10M', '250M');
    -- Быстрорастущие таблицы с транзакциями --
    ensure_perm_ts('TS_BANK_TX',    'ts_bank_tx.dbf',    '50M', '20M', '500M');
    -- Аудит --
    ensure_perm_ts('TS_BANK_AUDIT', 'ts_bank_audit.dbf', '30M', '10M', '300M');
    -- Индексы --
    ensure_perm_ts('TS_BANK_IDX',   'ts_bank_idx.dbf',   '50M', '20M', '500M');
    -- Сортировки и джоины --
    ensure_temp_ts('TS_BANK_TEMP',  'ts_bank_temp.dbf',  '20M', '10M', '200M');
END;
/


select tablespace_name, contents, extent_management, status
    from dba_tablespaces
    where tablespace_name like 'TS_BANK_%';
    

select tablespace_name, file_name, round(bytes / 1024 / 1024, 2) as size_mb, autoextensible
    from dba_data_files
    where tablespace_name like 'TS_BANK_%'
    union all
    select tablespace_name, file_name, round(bytes / 1024 / 1024, 2) as size_mb, autoextensible
        from dba_temp_files
        where tablespace_name like 'TS_BANK_%'
        order by tablespace_name;
