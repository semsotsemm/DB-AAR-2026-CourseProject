create table CardRequests (
    request_id number generated always as identity primary key,
    account_id number not null references BankAccounts(account_id),
    card_type_code varchar2(20 char) not null references CardTypes(card_type_code),
    holder varchar2(40 char) not null,
    payment_system varchar2(20 char) not null,
    design blob,
    pan_enc raw(128), pin_hash raw(32),
    status varchar2(12 char) default 'PENDING' not null check(status in ('PENDING','APPROVED','REJECTED')),
    created_at timestamp default systimestamp not null,
    reviewed_at timestamp, reviewed_by number references Employees(employee_id),
    card_id number unique references BankCards(card_id), reason varchar2(250 char),
    constraint chk_card_decision check(
        (status='PENDING' and reviewed_by is null and card_id is null and pan_enc is not null and pin_hash is not null)
        or (status='APPROVED' and reviewed_by is not null and card_id is not null and pin_hash is null and pan_enc is null)
        or (status='REJECTED' and reviewed_by is not null and reason is not null and card_id is null and pin_hash is null and pan_enc is null))
) tablespace ts_bank_tx;
create unique index uq_pending_card on CardRequests(
    case when status='PENDING' then account_id end,
    case when status='PENDING' then card_type_code end
) tablespace ts_bank_idx;
create index ix_card_request_account on CardRequests(account_id) tablespace ts_bank_idx;

@@CardPricing.sql
