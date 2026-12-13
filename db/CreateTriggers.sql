-- =============================================================================
-- CreateTriggers.sql
-- Триггеры хэширования паролей и защиты финансовой/аудиторской истории (ЛР 12).
-- =============================================================================

-- Автоматическое хэширование пароля клиента (соль + SHA-256)
CREATE or REPLACE Trigger trg_bankuser_user_password
    BEFORE INSERT or UPDATE of user_password on BankUsers
    for each row
    begin
        if (:NEW.user_password is not null) and (length(:NEW.user_password) != 97 or INSTR(:NEW.user_password, '$') != 33) then
            :NEW.user_password := hash_password_sha256(:NEW.user_password);
        end if;
    end;
/

-- Запрет удаления и подмены завершённых финансовых операций
CREATE or REPLACE Trigger trg_operations_immutable
    BEFORE UPDATE or DELETE on Operations
    for each row
    begin
        if deleting then
            RAISE_APPLICATION_ERROR(-20901, 'Удаление записей из таблицы Operations запрещено.');
        end if;

        if :OLD.operation_id <> :NEW.operation_id
           or nvl(:OLD.from_account_id, -1) <> nvl(:NEW.from_account_id, -1)
           or nvl(:OLD.to_account_id, -1) <> nvl(:NEW.to_account_id, -1)
           or :OLD.operation_type <> :NEW.operation_type
           or :OLD.amount <> :NEW.amount
           or :OLD.created_at <> :NEW.created_at
        then
            RAISE_APPLICATION_ERROR(-20902, 'Реквизиты проведённой операции не подлежат изменению.');
        end if;

        if :OLD.operation_status <> 'PENDING' then
            RAISE_APPLICATION_ERROR(-20902, 'Статус можно менять только у операций в состоянии PENDING.');
        end if;
    end;
/

-- Запрет изменения и удаления записей журнала аудита
CREATE or REPLACE Trigger trg_auditlog_immutable
    BEFORE UPDATE or DELETE on AuditLog
    for each row
    begin
        RAISE_APPLICATION_ERROR(-20903, 'Записи журнала аудита AuditLog неизменяемы.');
    end;
/

-- Запрет физического удаления банковских счетов
CREATE or REPLACE Trigger trg_accounts_no_delete
    BEFORE DELETE on BankAccounts
    for each row
    begin
        RAISE_APPLICATION_ERROR(-20904, 'Физическое удаление счетов запрещено; используйте закрытие счёта.');
    end;
/

-- Срок овердрафта сохраняется до полного погашения долга.
CREATE or REPLACE Trigger trg_ba_credit_due_date
    BEFORE INSERT or UPDATE of balance, account_type on BankAccounts
    for each row
BEGIN
    if :NEW.account_type <> 'CREDIT' or :NEW.balance >= 0 then
        :NEW.debt_due_at := null;
    elsif inserting or :OLD.debt_due_at is null then
        :NEW.debt_due_at := ADD_MONTHS(SYSDATE, 2);
    else
        :NEW.debt_due_at := :OLD.debt_due_at;
    end if;
END;
/
