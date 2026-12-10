CREATE User bank_owner
    identified by "HycAe^!65n!7"  
    default tablespace users
    temporary tablespace temp
    quota 500m on users
    account unlock;



DROP User bank_owner;
    
    

GRANT CREATE Session to bank_owner;



CREATE Table BankUser(
    user_id number generated always as identity,
    username varchar(20),
    email varchar(20),
    phone_number varchar(30),
    
    
    constraint pk_bu_user_id primary key (user_id)
);



CREATE Table BankAccount(
    account_id number generated always as identity,
    owner_id number not null,
    
    account_number varchar2(34 char) not null,
    
    -- До квадрилиона (больше денег чем в мире) --
    balance number(17, 2) not null, 
    currency_code char(3 char) not null,
    opened_at timestamp(6) default SYSTIMESTAMP not null,
    closed_at timestamp(6) default SYSTIMESTAMP not null,
    opening_by number not null,
    status varchar2(20 char),
    opening_balance number(17, 2) not null, 
    
    
    constraint pk_ba_account_id primary key (account_id),
    constraint fk_ba_owner_id foreign key (owner_id) references BankUser(user_id)
);

    

CREATE Table BankCard(
    card_id number generated always as identity,
    card_number varchar2(19 char) not null,
    cvv char(3 char),
    status varchar2(20),
    owner_id number,
    issue_date timestamp(6) default SYSTIMESTAMP not null,
    closing_date timestamp(6) default SYSTIMESTAMP not null
);



INSERT into BankAccount (owner_id, account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values('BY20OLMP30120000000000000001', 15400.50, 'BYN', TIMESTAMP '2024-01-15 09:30:00.000000', TIMESTAMP '2029-01-15 09:30:00.000000', 101, 'ACTIVE', 1000.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY86AKBB30140000000000000002', 2500.00, 'USD', TIMESTAMP '2024-03-20 14:15:10.123456', TIMESTAMP '2027-03-20 14:15:10.123456', 102, 'ACTIVE', 2500.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance)
    values ('BY11PJCB30120000000000000003', 0.00, 'EUR', TIMESTAMP '2023-05-10 11:00:00.000000', TIMESTAMP '2025-11-01 16:45:00.000000', 101, 'CLOSED', 500.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY45BLBB30140000000000000004', 980450.75, 'RUB', TIMESTAMP '2025-02-01 10:05:30.000000', TIMESTAMP '2030-02-01 10:05:30.000000', 105, 'ACTIVE', 100000.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY90UNBS30120000000000000005', 120.10, 'BYN', TIMESTAMP '2025-06-12 17:20:00.000000', TIMESTAMP '2028-06-12 17:20:00.000000', 103, 'FROZEN', 120.10);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance)
    values ('BY33MTBK30140000000000000006', 45000.00, 'USD', TIMESTAMP '2022-08-19 08:45:12.000000', TIMESTAMP '2026-08-19 08:45:12.000000', 104, 'ACTIVE', 10000.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance)
    values ('BY77ALFA30120000000000000007', 0.00, 'BYN', TIMESTAMP '2021-12-01 12:00:00.000000', TIMESTAMP '2024-12-01 12:00:00.000000', 102, 'CLOSED', 300.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY52MMBN30140000000000000008', 8340.99, 'EUR', TIMESTAMP '2026-01-10 13:10:05.000000', TIMESTAMP '2031-01-10 13:10:05.000000', 106, 'ACTIVE', 5000.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY64BAPB30120000000000000009', 150.00, 'USD', TIMESTAMP '2026-04-05 15:50:00.000000', TIMESTAMP '2029-04-05 15:50:00.000000', 101, 'BLOCKED', 150.00);

INSERT into BankAccount (account_number, balance, currency_code, opened_at, closed_at, opening_by, status, opening_balance) 
    values ('BY19TECN30140000000000000010', 320000.00, 'BYN', TIMESTAMP '2026-09-01 09:00:00.000000', TIMESTAMP '2031-09-01 09:00:00.000000', 103, 'ACTIVE', 50000.00);
COMMIT;



SELECT account_id as "ID cчёта", account_number as "Номер счёта", balance as "Баланс", currency_code as "Код валюты",  opened_at as "Открыт в", closed_at as "Закрыт в", opening_by as "Открыт (кем)", status as "Статус", opening_balance as "Баланс при открытии"
    FROM BankAccount;

SELECT *
    FROM BankCard;

SELECT *
    FROM BankUser;
    
    
DROP Table BankAccount purge;
DROP Table BankCard purge;
DROP Table BankUser purge;