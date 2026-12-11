-- =============================================================================
-- CreateIndexes.sql
-- Индексы внешних ключей и рабочих выборок в отдельном пространстве TS_BANK_IDX.
-- Индексы PK и UNIQUE уже размещены в TS_BANK_IDX на уровне CreateTable.sql.
-- =============================================================================

-- Счета и карты
CREATE Index ix_ba_owner_id
    on BankAccounts(owner_id)
    tablespace TS_BANK_IDX;

CREATE Index ix_ba_opened_by
    on BankAccounts(opened_by)
    tablespace TS_BANK_IDX;

CREATE Index ix_bcd_account_id
    on BankCards(account_id)
    tablespace TS_BANK_IDX;

CREATE Index ix_bcd_issued_by
    on BankCards(issued_by)
    tablespace TS_BANK_IDX;

-- Операции (локальные секционированные индексы для расчёта лимитов и выписок)
CREATE Index ix_op_from_account_created
    on Operations(from_account_id, created_at)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_op_to_account_created
    on Operations(to_account_id, created_at)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_op_created_type
    on Operations(created_at, operation_type)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_cop_card_id
    on CardOperations(card_id)
    tablespace TS_BANK_IDX;

-- Журнал аудита (локальные секционированные индексы)
CREATE Index ix_al_user_id
    on AuditLog(user_id)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_al_employee_id
    on AuditLog(employee_id)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_al_admin_id
    on AuditLog(admin_id)
    local
    tablespace TS_BANK_IDX;

CREATE Index ix_al_entity
    on AuditLog(entity_name, entity_id, action_timestamp)
    local
    tablespace TS_BANK_IDX;
