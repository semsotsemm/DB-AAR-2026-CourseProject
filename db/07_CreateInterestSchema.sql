DECLARE
    v_count number;

    procedure ensure_object(p_kind varchar2, p_name varchar2, p_ddl varchar2) is
        v_count number;
    begin
        if p_kind = 'TABLE'
           then
            SELECT count(*)
                into v_count
                FROM user_tables
                WHERE table_name = p_name;
        else
            SELECT count(*)
                into v_count
                FROM user_tab_columns
                WHERE table_name = 'BANKACCOUNTS' and column_name = p_name;
        end if;
        if v_count = 0 then
            execute immediate p_ddl;
        end if;
    end;

BEGIN
    ensure_object('TABLE', 'INTERESTPRODUCTS', q'[
        CREATE TABLE InterestProducts (
            product_code varchar2(24 char),
            product_name varchar2(100 char) not null,
            account_type varchar2(20 char) not null,
            currency_code char(3 char) not null,
            term_months number(3),
            min_amount number(17,2) default 0 not null,
            constraint pk_ip_product_code primary key (product_code) using index tablespace TS_BANK_IDX,
            constraint fk_ip_currency foreign key (currency_code) references Currencies(currency_code),
            constraint chk_ip_terms check (
                (account_type = 'SAVINGS' and term_months is null and min_amount = 0)
                or (account_type = 'DEPOSIT' and term_months is not null
                    and term_months between 1 and 120 and min_amount > 0)
            )
        ) tablespace TS_BANK_REF
    ]');
    ensure_object('TABLE', 'INTERESTRATES', q'[
        CREATE TABLE InterestRates (
            product_code varchar2(24 char),
            effective_on date,
            annual_rate number(5,2) not null,
            constraint pk_ir_product_day primary key (product_code, effective_on) using index tablespace TS_BANK_IDX,
            constraint fk_ir_product foreign key (product_code) references InterestProducts(product_code),
            constraint chk_ir_rate check (annual_rate between 0 and 100),
            constraint chk_ir_day check (effective_on = trunc(effective_on))
        ) tablespace TS_BANK_REF
    ]');
    ensure_object('COLUMN', 'INTEREST_PRODUCT_CODE',
        'ALTER TABLE BankAccounts ADD (interest_product_code varchar2(24 char) REFERENCES InterestProducts(product_code))');
    ensure_object('COLUMN', 'INTEREST_THROUGH',
        'ALTER TABLE BankAccounts ADD (interest_through date)');
    ensure_object('COLUMN', 'INTEREST_REMAINDER',
        'ALTER TABLE BankAccounts ADD (interest_remainder number(12,10) DEFAULT 0 NOT NULL)');
    ensure_object('COLUMN', 'DEPOSIT_FUNDED_ON',
        'ALTER TABLE BankAccounts ADD (deposit_funded_on date)');
    ensure_object('COLUMN', 'DEPOSIT_DUE_ON',
        'ALTER TABLE BankAccounts ADD (deposit_due_on date)');
    ensure_object('COLUMN', 'DEPOSIT_PAID_ON',
        'ALTER TABLE BankAccounts ADD (deposit_paid_on date)');

    select count(*) into v_count from user_constraints
    where table_name = 'OPERATIONS' and constraint_name = 'CHK_OP_OPERATION_TYPE'
      and instr(search_condition_vc, 'INTEREST') > 0;
    if v_count = 0 then
        select count(*) into v_count from user_constraints
        where table_name = 'OPERATIONS' and constraint_name = 'CHK_OP_OPERATION_TYPE';
        if v_count > 0 then
            execute immediate 'ALTER TABLE Operations DROP CONSTRAINT chk_op_operation_type';
        end if;
        execute immediate q'[
            ALTER TABLE Operations ADD CONSTRAINT chk_op_operation_type
                CHECK (operation_type in ('TRANSFER', 'PAYMENT', 'DEPOSIT', 'WITHDRAWAL', 'INTEREST'))
        ]';
    end if;

    select count(*) into v_count from user_constraints
    where table_name = 'OPERATIONS' and constraint_name = 'CHK_OP_ACCOUNTS'
      and instr(search_condition_vc, 'INTEREST') > 0;
    if v_count = 0 then
        select count(*) into v_count from user_constraints
        where table_name = 'OPERATIONS' and constraint_name = 'CHK_OP_ACCOUNTS';
        if v_count > 0 then
            execute immediate 'ALTER TABLE Operations DROP CONSTRAINT chk_op_accounts';
        end if;
        execute immediate q'[
            ALTER TABLE Operations ADD CONSTRAINT chk_op_accounts CHECK (
                (operation_type = 'TRANSFER' and from_account_id is not null and to_account_id is not null
                    and from_account_id <> to_account_id)
                or (operation_type = 'PAYMENT' and from_account_id is not null and trim(description) is not null)
                or (operation_type in ('DEPOSIT','INTEREST') and from_account_id is null and to_account_id is not null)
                or (operation_type = 'WITHDRAWAL' and from_account_id is not null and to_account_id is null)
            )
        ]';
    end if;
END;
/
