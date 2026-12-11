-- =============================================================================
-- CreateViews.sql
-- Внутренние маскированные представления, сводки и материализованное
-- представление (ЛР 6, 7). Прямой доступ ролям к ним не выдаётся.
-- =============================================================================

-- 1. Маскированный список клиентов (без пароля и без открытых контактов)
CREATE or REPLACE View v_clients_masked as
select bu.user_id,
       bu.last_name || ' ' || substr(bu.first_name, 1, 1) || '.'
           || case when bu.father_name is not null then ' ' || substr(bu.father_name, 1, 1) || '.' end as full_name_masked,
       substr(bu.contact_email, 1, 2) || '***' || substr(bu.contact_email, instr(bu.contact_email, '@')) as email_masked,
       substr(bu.contact_phone, 1, 4) || lpad('*', length(bu.contact_phone) - 8, '*') || substr(bu.contact_phone, -4) as phone_masked,
       bu.kyc_verified,
       bu.user_status,
       bu.registered_at
from BankUsers bu;

-- 2. Маскированный список карт (без pan_enc и без pin_hash)
CREATE or REPLACE View v_cards_masked as
select bcd.card_id,
       bcd.account_id,
       ba.account_number,
       ba.currency_code,
       bcd.card_type_code,
       ct.card_type_name,
       ct.daily_limit as card_daily_limit,
       ct.operation_limit as card_operation_limit,
       '**** **** **** ' || bcd.card_last4 as card_masked,
       bcd.card_holder_name,
       bcd.payment_system,
       bcd.expiry_date,
       bcd.card_status,
       bcd.issued_at,
       bcd.closed_at
from BankCards bcd
    join BankAccounts ba on ba.account_id = bcd.account_id
    join CardTypes ct on ct.card_type_code = bcd.card_type_code;

-- 3. История операций по каждому счёту (расход и приход через UNION ALL)
CREATE or REPLACE View v_account_history as
select op.operation_id,
       op.from_account_id as account_id,
       'DEBIT' as direction,
       op.operation_type,
       op.operation_status,
       op.amount,
       ba.currency_code,
       op.to_account_id as counterparty_account_id,
       op.description,
       op.created_at
from Operations op
    join BankAccounts ba on ba.account_id = op.from_account_id
where op.from_account_id is not null
union all
select op.operation_id,
       op.to_account_id as account_id,
       'CREDIT' as direction,
       op.operation_type,
       op.operation_status,
       op.amount,
       ba.currency_code,
       op.from_account_id as counterparty_account_id,
       op.description,
       op.created_at
from Operations op
    join BankAccounts ba on ba.account_id = op.to_account_id
where op.to_account_id is not null;

-- 4. Сводка по счетам, лимитам и количеству активных карт
CREATE or REPLACE View v_account_summary as
select ba.account_id,
       ba.owner_id,
       cm.full_name_masked as owner_name_masked,
       ba.account_number,
       ba.currency_code,
       ba.account_type,
       ba.account_status,
       ba.balance,
       ba.overdraft_limit,
       ba.annual_interest_rate,
       ba.daily_limit,
       ba.operation_limit,
       (
           select count(*)
           from BankCards bcd
           where bcd.account_id = ba.account_id
             and bcd.card_status = 'ACTIVE'
       ) as active_cards_count,
       ba.opened_at,
       ba.closed_at
from BankAccounts ba
    join v_clients_masked cm on cm.user_id = ba.owner_id;

-- 5. Сверка целостности балансов (текущий баланс vs сумма COMPLETED операций)
CREATE or REPLACE View v_balance_control as
with ops_agg as (
    select account_id,
           sum(case when direction = 'CREDIT' then amount else -amount end) as calc_balance
    from v_account_history
    where operation_status = 'COMPLETED'
    group by account_id
)
select ba.account_id,
       ba.account_number,
       ba.currency_code,
       ba.balance as current_balance,
       nvl(oa.calc_balance, 0) as calculated_balance,
       ba.balance - nvl(oa.calc_balance, 0) as balance_diff
from BankAccounts ba
    left join ops_agg oa on oa.account_id = ba.account_id;

-- 6. Представление контроля использования табличных пространств (ЛР 6)
CREATE or REPLACE View v_storage_stats as
select tablespace_name,
       segment_type,
       count(*) as segments_count,
       sum(extents) as total_extents,
       sum(blocks) as total_blocks,
       round(sum(bytes) / 1024, 2) as size_kb
from user_segments
group by tablespace_name, segment_type;

-- 7. Материализованное представление суточной статистики операций (ЛР 7)
CREATE Materialized View mv_daily_operations_stats
    tablespace TS_BANK_TX
    build immediate
    refresh complete on demand
as
select trunc(op.created_at) as operation_day,
       ba.currency_code,
       op.operation_type,
       count(*) as ops_count,
       sum(op.amount) as total_amount
from Operations op
    join BankAccounts ba on ba.account_id = coalesce(op.from_account_id, op.to_account_id)
where op.operation_status = 'COMPLETED'
group by trunc(op.created_at), ba.currency_code, op.operation_type;
