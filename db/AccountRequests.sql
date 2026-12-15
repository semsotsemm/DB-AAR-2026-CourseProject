create table AccountRequests (
    request_id number generated always as identity primary key,
    user_id number not null references BankUsers(user_id),
    account_type varchar2(20 char) not null check(account_type in ('CURRENT','SAVINGS','DEPOSIT','CREDIT')),
    currency_code char(3 char) not null references Currencies(currency_code),
    product_code varchar2(24 char) references InterestProducts(product_code),
    status varchar2(12 char) default 'PENDING' not null check(status in ('PENDING','APPROVED','REJECTED')),
    created_at timestamp default systimestamp not null,
    reviewed_at timestamp,
    reviewed_by number references Employees(employee_id),
    account_id number unique references BankAccounts(account_id),
    reason varchar2(250 char),
    constraint chk_request_result check (
        (status='PENDING' and reviewed_by is null and reviewed_at is null and account_id is null)
        or (status='APPROVED' and reviewed_by is not null and reviewed_at is not null and account_id is not null)
        or (status='REJECTED' and reviewed_by is not null and reviewed_at is not null and account_id is null and reason is not null)
    )
) tablespace ts_bank_tx;

create unique index uq_pending_request on AccountRequests (
    case when status='PENDING' then user_id end,
    case when status='PENDING' then account_type end,
    case when status='PENDING' then currency_code end,
    case when status='PENDING' then product_code end
) tablespace ts_bank_idx;
create index ix_request_user on AccountRequests(user_id,created_at) tablespace ts_bank_idx;
