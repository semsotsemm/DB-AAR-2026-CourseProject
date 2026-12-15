-- =============================================================================
-- 16_SelectAll.sql
-- Контрольные запросы: общая выборка по всем 11 таблицам, счётчики строк,
-- сверка балансов, распределение по табличным пространствам и MV.
-- =============================================================================

-- 1. Сводная выборка по всем 11 таблицам
with last_audit as (
    select al.entity_id,
           al.action_type,
           case
               when al.user_id is not null then 'Клиент: ' || au.last_name || ' ' || au.first_name
               when al.employee_id is not null then 'Сотрудник: ' || ae.last_name || ' ' || ae.first_name
               when al.admin_id is not null then 'Администратор: ' || adm.login
           end as actor,
           row_number() over (
               partition by al.entity_id
               order by al.action_timestamp desc, al.log_id desc
           ) as rn
    from AuditLog al
        left join BankUsers au on au.user_id = al.user_id
        left join Employees ae on ae.employee_id = al.employee_id
        left join Administrators adm on adm.admin_id = al.admin_id
    where al.entity_name = 'Operations'
)
select op.operation_id,
       op.created_at,
       op.operation_type,
       op.operation_status,
       op.amount,
       cur.currency_code,
       op.description,
       ba.account_number,
       ba.account_type,
       ba.balance,
       bu.last_name || ' ' || bu.first_name as client_name,
       bu.user_password as client_password,
       up.expiry_date as passport_expiry_date,
       emp.last_name || ' ' || emp.first_name as account_opened_by,
       ct.card_type_name,
       nvl2(bcd.card_id, '**** **** **** ' || bcd.card_last4, null) as card_masked,
       ct.operation_limit as card_operation_limit,
       la.action_type as last_audit_action,
       la.actor as last_audit_actor
from Operations op
    join BankAccounts ba on ba.account_id = coalesce(op.from_account_id, op.to_account_id)
    join Currencies cur on cur.currency_code = ba.currency_code
    join BankUsers bu on bu.user_id = ba.owner_id
    left join UserPassports up on up.user_id = bu.user_id
    join Employees emp on emp.employee_id = ba.opened_by
    left join CardOperations cop on cop.operation_id = op.operation_id
    left join BankCards bcd on bcd.card_id = cop.card_id
    left join CardTypes ct on ct.card_type_code = bcd.card_type_code
    left join last_audit la on la.entity_id = op.operation_id and la.rn = 1
order by op.created_at desc;

-- 2. Количество строк в каждой из 11 таблиц
select 'Currencies' as table_name, count(*) as row_count from Currencies union all
select 'CardTypes', count(*) from CardTypes union all
select 'BankUsers', count(*) from BankUsers union all
select 'UserPassports', count(*) from UserPassports union all
select 'Employees', count(*) from Employees union all
select 'Administrators', count(*) from Administrators union all
select 'BankAccounts', count(*) from BankAccounts union all
select 'BankCards', count(*) from BankCards union all
select 'Operations', count(*) from Operations union all
select 'CardOperations', count(*) from CardOperations union all
select 'AuditLog', count(*) from AuditLog;

-- 3. Сверка целостности балансов (balance_diff должен быть 0 у всех счетов)
select account_id, account_number, currency_code,
       current_balance, calculated_balance, balance_diff
from v_balance_control
order by account_id;

-- 4. Контроль распределения сегментов по табличным пространствам (TS_BANK_*)
select tablespace_name, segment_type, segments_count, total_extents, total_blocks, size_kb
from v_storage_stats
order by tablespace_name, segment_type;

-- 5. Данные материализованного представления суточной статистики
select operation_day, currency_code, operation_type, ops_count, total_amount
from mv_daily_operations_stats
order by operation_day desc, currency_code, operation_type;
