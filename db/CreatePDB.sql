WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK


DECLARE
    v_con_name  varchar2(128);
    v_exists    number;
    v_seed_file varchar2(512);
    v_seed_dir  varchar2(512);
    v_pdb_dir   varchar2(512);
    v_sql       varchar2(2000);
BEGIN
    v_con_name := SYS_CONTEXT('USERENV', 'CON_NAME');
    if v_con_name <> 'CDB$ROOT' then
        RAISE_APPLICATION_ERROR(
            -20000,
            'CreatePDB.sql необходимо запускать в CDB$ROOT.'
        );
    end if;


    SELECT count(*)
        into v_exists
        FROM dba_pdbs
        WHERE pdb_name = 'AAR_BANK_PDB';
    if v_exists > 0 then
        DBMS_OUTPUT.PUT_LINE('PDB AAR_BANK_PDB уже существует.');
        return;
    end if;


    SELECT name
        into v_seed_file
        FROM v$datafile
        WHERE con_id = 2 and rownum = 1;
    
    -- Путь к PDB$SEED --
    v_seed_dir := regexp_substr(v_seed_file, '^.*[/\\]'); 
    -- Туда же размещаем aar_bank_pdb --
    v_pdb_dir  := regexp_replace(v_seed_dir, 'pdbseed', 'aar_bank_pdb', 1, 1, 'i');
    if v_pdb_dir = v_seed_dir then
        v_pdb_dir := v_seed_dir || 'aar_bank_pdb' || substr(v_seed_dir, -1);
    end if;


    -- Создаем PDB и копируем файлы из PDB$SEED --
    v_sql := 'CREATE Pluggable Database aar_bank_pdb admin user pdb_admin identified by "PdbAdmin#2026!" roles = (dba) file_name_convert = (''' || v_seed_dir || ''', ''' || v_pdb_dir || ''')';

    execute immediate v_sql;
    execute immediate 'alter pluggable database aar_bank_pdb open read write';
    execute immediate 'alter pluggable database aar_bank_pdb save state';
END;
/


SELECT con_id, name, open_mode
    FROM v$pdbs;
    
    
ALTER SESSION 
    SET CONTAINER = CDB$ROOT;