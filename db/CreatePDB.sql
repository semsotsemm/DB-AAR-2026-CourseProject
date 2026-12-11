-- =============================================================================
-- CreatePDB.sql
-- Опциональное создание подключаемой базы данных (PDB) AAR_BANK_PDB (ЛР 3).
-- Выполнять под SYS AS SYSDBA в корневом контейнере CDB$ROOT.
-- Если используете уже готовую PDB (например, FREEPDB1 / ORCLPDB1), этот
-- скрипт можно не запускать и сразу перейти к CreateTablespaces.sql.
-- =============================================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    v_con_name        varchar2(128);
    v_exists          number;
    v_omf_dest        varchar2(512);
    v_seed_file       varchar2(512);
    v_seed_dir        varchar2(512);
    v_pdb_dir         varchar2(512);
    v_sql             varchar2(2000);
BEGIN
    v_con_name := SYS_CONTEXT('USERENV', 'CON_NAME');
    if v_con_name <> 'CDB$ROOT' then
        RAISE_APPLICATION_ERROR(-20000, 'CreatePDB.sql необходимо запускать в CDB$ROOT.');
    end if;

    select count(*) into v_exists from dba_pdbs where pdb_name = 'AAR_BANK_PDB';
    if v_exists > 0 then
        DBMS_OUTPUT.PUT_LINE('PDB AAR_BANK_PDB уже существует.');
        return;
    end if;

    select value into v_omf_dest
    from v$parameter
    where name = 'db_create_file_dest';

    if v_omf_dest is not null then
        v_sql := 'CREATE Pluggable Database aar_bank_pdb '
              || 'admin user pdb_admin identified by "PdbAdmin#2026!" '
              || 'roles = (dba)';
    else
        select name into v_seed_file
        from v$datafile
        where con_id = 2
          and rownum = 1;

        v_seed_dir := regexp_substr(v_seed_file, '^.*[/\\]');
        v_pdb_dir  := regexp_replace(v_seed_dir, 'pdbseed', 'aar_bank_pdb', 1, 1, 'i');

        if v_pdb_dir = v_seed_dir then
            v_pdb_dir := v_seed_dir || 'aar_bank_pdb' || substr(v_seed_dir, -1);
        end if;

        v_sql := 'CREATE Pluggable Database aar_bank_pdb '
              || 'admin user pdb_admin identified by "PdbAdmin#2026!" '
              || 'roles = (dba) '
              || 'file_name_convert = (''' || v_seed_dir || ''', ''' || v_pdb_dir || ''')';
    end if;

    execute immediate v_sql;
    execute immediate 'alter pluggable database aar_bank_pdb open read write';
    execute immediate 'alter pluggable database aar_bank_pdb save state';
END;
/

-- Проверка списка PDB и их состояния
select con_id, name, open_mode
from v$pdbs
order by con_id;
