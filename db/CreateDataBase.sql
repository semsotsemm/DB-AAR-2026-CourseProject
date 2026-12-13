-- =============================================================================
-- CreateDataBase.sql
-- Главный сценарий развёртывания объектов схемы BANK_OWNER.
--
-- Порядок полной установки с нуля:
--   Шаг 1 (под SYS в CDB$ROOT, опционально): @@CreatePDB.sql
--   Шаг 2 (под SYS в целевой PDB):           @@CreateTablespaces.sql
--                                            @@CreateSchema.sql
--   Шаг 3 (под BANK_OWNER в целевой PDB):    @@CreateDataBase.sql  <-- этот файл
--   Шаг 4 (под SYS в целевой PDB):           @@CreateSynonyms.sql
--
-- Для полного удаления и сброса (под SYS в целевой PDB): @@CleanupDataBase.sql
-- =============================================================================

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SQLBLANKLINES ON
SET DEFINE OFF
SET SERVEROUTPUT ON SIZE UNLIMITED

@@CreateSequences.sql
@@CreateFunctions.sql
@@CreateTable.sql
@@CreateInterestSchema.sql
@@CreateIndexes.sql
@@CreateTriggers.sql
@@CreateViews.sql
@@CreatePackages.sql
@@CreateJobs.sql

DECLARE
    v_invalid number;
BEGIN
    select count(*) into v_invalid
    from user_objects
    where status = 'INVALID';

    if v_invalid > 0 then
        for e in (select name, type, line, text from user_errors where attribute = 'ERROR' order by name, type, sequence) loop
            DBMS_OUTPUT.PUT_LINE(e.name || ' (' || e.type || '), строка ' || e.line || ': ' || e.text);
        end loop;
        RAISE_APPLICATION_ERROR(-20001, 'Установка прервана: есть невалидные объекты схемы.');
    end if;
END;
/

@@Grants.sql
@@InsertValues.sql
@@SelectAll.sql
