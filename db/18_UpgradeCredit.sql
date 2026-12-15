-- Обновление существующей схемы BANK_OWNER. Запускать в целевой PDB
-- под BANK_OWNER через SQL*Plus в паузе между операциями.
-- Уже существующим долгам отводится два месяца с даты обновления.

WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SQLBLANKLINES ON
SET DEFINE OFF
SET SERVEROUTPUT ON SIZE UNLIMITED

DECLARE
    v_count number;
BEGIN
    select count(*) into v_count
    from user_tab_columns
    where table_name = 'BANKACCOUNTS' and column_name = 'DEBT_DUE_AT';

    if v_count = 0 then
        execute immediate 'ALTER TABLE BankAccounts ADD (debt_due_at DATE)';
    end if;
END;
/

update BankAccounts
set debt_due_at = ADD_MONTHS(SYSDATE, 2)
where account_type = 'CREDIT' and balance < 0 and debt_due_at is null;

DECLARE
    v_count number;
BEGIN
    select count(*) into v_count
    from user_constraints
    where table_name = 'BANKACCOUNTS' and constraint_name = 'CHK_BA_DEBT_DUE_AT';

    if v_count = 0 then
        execute immediate q'[
            ALTER TABLE BankAccounts ADD CONSTRAINT chk_ba_debt_due_at CHECK (
                (account_type = 'CREDIT' and balance < 0 and debt_due_at is not null)
                or ((account_type <> 'CREDIT' or balance >= 0) and debt_due_at is null)
            )
        ]';
    end if;
END;
/

@@07_CreateInterestSchema.sql
@@15_InitInterestProducts.sql
@@09_CreateTriggers.sql
@@11_CreatePackages.sql

ALTER MATERIALIZED VIEW mv_daily_operations_stats COMPILE;

DECLARE
    v_count number;
BEGIN
    select count(*) into v_count from user_objects where status = 'INVALID';
    if v_count > 0 then
        for e in (select name, line, text from user_errors where attribute = 'ERROR' order by name, sequence) loop
            DBMS_OUTPUT.PUT_LINE(e.name || ', строка ' || e.line || ': ' || e.text);
        end loop;
        RAISE_APPLICATION_ERROR(-20001, 'Обновление прервано: есть невалидные объекты схемы.');
    end if;
END;
/

COMMIT;
