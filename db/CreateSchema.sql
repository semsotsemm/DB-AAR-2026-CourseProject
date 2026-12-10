whenever sqlerror exit sql.sqlcode rollback


declare 
    v_con_name varchar2(128);
begin
    v_con_name := SYS_CONTEXT('USERENV', 'CON_NAME');
    
    if v_con_name = 'CDB$ROOT' then
        raise_application_error( -20000, 'Запустите скрипт внутри PDB, а не в CDB$ROOT');
end;
/