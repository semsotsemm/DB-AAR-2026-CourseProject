WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SQLBLANKLINES ON
SET DEFINE OFF
SET SERVEROUTPUT ON SIZE UNLIMITED

@@04_CreateSequences.sql
@@05_CreateFunctions.sql
@@06_CreateTable.sql
@@07_CreateInterestSchema.sql
@@AccountRequests.sql
@@08_CreateIndexes.sql
@@09_CreateTriggers.sql
@@10_CreateViews.sql
@@11_CreatePackages.sql
@@RequestApi.sql
@@CardRequests.sql
@@RegistrationReview.sql
@@WebOfficeLookup.sql
@@WebStaffRoles.sql
@@WebClientActivity.sql
@@WebCashAndImport.sql
@@WebDemoData.sql
@@12_CreateJobs.sql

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

@@13_Grants.sql
@@WebLogin.sql
@@WebReports.sql
@@14_InsertValues.sql
@@16_SelectAll.sql
