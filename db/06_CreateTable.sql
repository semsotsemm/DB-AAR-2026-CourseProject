CREATE Table Currencies(
    currency_code char(3 char) not null,
    currency_name varchar2(50 char) not null,


    constraint pk_cur_currency_code primary key (currency_code) using index tablespace TS_BANK_IDX,
    constraint chk_cur_currency_code check (regexp_like(currency_code, '^[A-Z]{3}$'))
)
    tablespace TS_BANK_REF
    storage (buffer_pool keep);



CREATE Table CardTypes(
    card_type_code varchar2(20 char) not null,
    card_type_name varchar2(50 char) not null,
    daily_limit number(17, 2) not null,
    operation_limit number(17, 2) not null,


    constraint pk_ct_card_type_code primary key (card_type_code) using index tablespace TS_BANK_IDX,
    constraint chk_ct_card_type_code check (card_type_code = upper(card_type_code)),
    constraint chk_ct_operation_limit check (operation_limit > 0),
    constraint chk_ct_daily_limit check (daily_limit >= operation_limit)
)
    tablespace TS_BANK_REF
    storage (buffer_pool keep);



CREATE Table InterestProducts(
    product_code varchar2(24 char),
    product_name varchar2(100 char) not null,
    account_type varchar2(20 char) not null,
    currency_code char(3 char) not null,
    term_months number(3),
    min_amount number(17, 2) default 0 not null,


    constraint pk_ip_product_code primary key (product_code) using index tablespace TS_BANK_IDX,
    constraint fk_ip_currency foreign key (currency_code) references Currencies(currency_code),
    constraint chk_ip_terms check (
        (account_type = 'SAVINGS' and term_months is null and min_amount = 0)
        or (account_type = 'DEPOSIT' and term_months is not null and term_months between 1 and 120 and min_amount > 0)
    )
)
    tablespace TS_BANK_REF;



CREATE Table InterestRates(
    product_code varchar2(24 char),
    effective_on date,
    annual_rate number(5, 2) not null,


    constraint pk_ir_product_day primary key (product_code, effective_on) using index tablespace TS_BANK_IDX,
    constraint fk_ir_product foreign key (product_code) references InterestProducts(product_code),
    constraint chk_ir_rate check (annual_rate between 0 and 100),
    constraint chk_ir_day check (effective_on = trunc(effective_on))
)
    tablespace TS_BANK_REF;



CREATE Table BankUsers(
    user_id number generated always as identity,

    first_name varchar2(70 char) not null,
    last_name varchar2(70 char) not null,
    father_name varchar2(70 char),
    date_of_birth date not null,
    gender char(1 char) not null,

    contact_email varchar2(254 char) not null,
    contact_phone varchar2(16 char) not null,
    user_password varchar2(256) not null,

    kyc_verified char(1 char) default '0' not null,
    user_status varchar2(20 char) default 'PENDING' not null,
    failed_login_attempts number(1) default 0 not null,
    login_locked_until timestamp(6),
    registered_at timestamp(6) default SYSTIMESTAMP not null,


    constraint pk_bu_user_id primary key (user_id) using index tablespace TS_BANK_IDX,
    constraint uq_bu_contact_email unique (contact_email) using index tablespace TS_BANK_IDX,
    constraint uq_bu_contact_phone unique (contact_phone) using index tablespace TS_BANK_IDX,
    constraint chk_bu_contact_email check (contact_email = lower(contact_email) and contact_email like '_%@_%._%'),
    constraint chk_bu_contact_phone check (regexp_like(contact_phone, '^\+[0-9]{10,15}$')),
    constraint chk_bu_date_of_birth check (date_of_birth >= date '1900-01-01'),
    constraint chk_bu_gender check (gender in ('M', 'F')),
    constraint chk_bu_kyc_verified check (kyc_verified in ('1', '0')),
    constraint chk_bu_user_status check (user_status in ('PENDING', 'ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED')),
    constraint chk_bu_active_kyc check (user_status <> 'ACTIVE' or kyc_verified = '1'),
    constraint chk_bu_failed_login_attempts check (failed_login_attempts between 0 and 7)
)
    tablespace TS_BANK_CORE;



CREATE Table UserPassports(
    passport_id number generated always as identity,
    user_id number not null,

    issuing_country char(2 char) not null,
    passport_number_enc raw(128) not null,
    passport_number_hash raw(32) not null,
    personal_number_enc raw(128) not null,
    personal_number_hash raw(32) not null,
    issue_date date not null,
    expiry_date date not null,


    constraint pk_up_passport_id primary key (passport_id) using index tablespace TS_BANK_IDX,
    constraint fk_up_user_id foreign key (user_id) references BankUsers(user_id),
    constraint uq_up_user_id unique (user_id) using index tablespace TS_BANK_IDX,
    constraint uq_up_passport_number unique (issuing_country, passport_number_hash) using index tablespace TS_BANK_IDX,
    constraint uq_up_personal_number unique (issuing_country, personal_number_hash) using index tablespace TS_BANK_IDX,
    constraint chk_up_issuing_country check (regexp_like(issuing_country, '^[A-Z]{2}$')),
    constraint chk_up_issue_date check (issue_date >= date '1950-01-01'),
    constraint chk_up_expiry_date check (expiry_date > issue_date)
)
    tablespace TS_BANK_CORE;



CREATE Table Employees(
    web_login varchar2(64 char) constraint uq_emp_web_login unique,
    employee_id number generated always as identity,

    first_name varchar2(70 char) not null,
    last_name varchar2(70 char) not null,
    father_name varchar2(70 char),
    position_name varchar2(50 char) not null,

    contact_email varchar2(254 char) not null,
    contact_phone varchar2(16 char) not null,
    password_hash raw(32) not null,
    password_salt raw(16) not null,

    employee_status varchar2(20 char) default 'ACTIVE' not null,
    failed_login_attempts number(1) default 0 not null,
    login_locked_until timestamp(6),
    hired_at timestamp(6) default SYSTIMESTAMP not null,


    constraint pk_emp_employee_id primary key (employee_id) using index tablespace TS_BANK_IDX,
    constraint uq_emp_contact_email unique (contact_email) using index tablespace TS_BANK_IDX,
    constraint uq_emp_contact_phone unique (contact_phone) using index tablespace TS_BANK_IDX,
    constraint chk_emp_contact_email check (contact_email = lower(contact_email) and contact_email like '_%@_%._%'),
    constraint chk_emp_contact_phone check (regexp_like(contact_phone, '^\+[0-9]{10,15}$')),
    constraint chk_emp_employee_status check (employee_status in ('ACTIVE', 'ON_LEAVE', 'DISMISSED')),
    constraint chk_emp_failed_login_attempts check (failed_login_attempts between 0 and 7)
)
    tablespace TS_BANK_REF;



CREATE Table Administrators(
    admin_id number generated always as identity,

    login varchar2(30 char) not null,
    password_hash raw(32) not null,
    password_salt raw(16) not null,

    admin_status varchar2(20 char) default 'ACTIVE' not null,
    failed_login_attempts number(1) default 0 not null,
    login_locked_until timestamp(6),
    created_at timestamp(6) default SYSTIMESTAMP not null,


    constraint pk_adm_admin_id primary key (admin_id) using index tablespace TS_BANK_IDX,
    constraint uq_adm_login unique (login) using index tablespace TS_BANK_IDX,
    constraint chk_adm_login check (regexp_like(login, '^[a-z][a-z0-9_]{2,29}$')),
    constraint chk_adm_admin_status check (admin_status in ('ACTIVE', 'BLOCKED')),
    constraint chk_adm_failed_login_attempts check (failed_login_attempts between 0 and 7)
)
    tablespace TS_BANK_REF;



CREATE Table BankAccounts(
    account_id number generated always as identity,
    owner_id number not null,
    currency_code char(3 char) not null,
    opened_by number not null,

    account_number varchar2(34 char) not null,
    account_type varchar2(20 char) not null,
    account_status varchar2(20 char) default 'ACTIVE' not null,

    balance number(17, 2) default 0 not null,
    overdraft_limit number(17, 2) default 0 not null,
    debt_due_at date,
    annual_interest_rate number(5, 2) default 0 not null,
    daily_limit number(17, 2) not null,
    operation_limit number(17, 2) not null,

    opened_at timestamp(6) default SYSTIMESTAMP not null,
    closed_at timestamp(6),
    interest_product_code varchar2(24 char),
    interest_through date,
    interest_remainder number(12, 10) default 0 not null,
    deposit_funded_on date,
    deposit_due_on date,
    deposit_paid_on date,


    constraint pk_ba_account_id primary key (account_id) using index tablespace TS_BANK_IDX,
    constraint fk_ba_owner_id foreign key (owner_id) references BankUsers(user_id),
    constraint fk_ba_currency_code foreign key (currency_code) references Currencies(currency_code),
    constraint fk_ba_opened_by foreign key (opened_by) references Employees(employee_id),
    constraint fk_ba_interest_product_code foreign key (interest_product_code) references InterestProducts(product_code),
    constraint uq_ba_account_number unique (account_number) using index tablespace TS_BANK_IDX,
    constraint chk_ba_account_number check (regexp_like(account_number, '^[A-Z]{2}[0-9]{2}[A-Z0-9]{1,30}$')),
    constraint chk_ba_account_type check (account_type in ('CURRENT', 'SAVINGS', 'DEPOSIT', 'CREDIT')),
    constraint chk_ba_account_status check (account_status in ('ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED')),
    constraint chk_ba_overdraft_limit check (overdraft_limit >= 0 and (account_type = 'CREDIT' or overdraft_limit = 0)),
    constraint chk_ba_balance check (balance >= -overdraft_limit),
    constraint chk_ba_debt_due_at check (
        (account_type = 'CREDIT' and balance < 0 and debt_due_at is not null)
        or ((account_type <> 'CREDIT' or balance >= 0) and debt_due_at is null)
    ),
    constraint chk_ba_annual_interest_rate check (annual_interest_rate between 0 and 100),
    constraint chk_ba_operation_limit check (operation_limit > 0),
    constraint chk_ba_daily_limit check (daily_limit >= operation_limit),
    constraint chk_ba_closed_at check ((account_status = 'CLOSED' and closed_at is not null and closed_at >= opened_at) or (account_status <> 'CLOSED' and closed_at is null))
)
    tablespace TS_BANK_CORE;



CREATE Table BankCards(
    card_id number generated always as identity,
    account_id number not null,
    card_type_code varchar2(20 char) not null,
    issued_by number not null,

    card_number_enc raw(128) not null,
    card_number_hash raw(32) not null,
    card_last4 char(4 char) not null,
    card_holder_name varchar2(40 char) not null,
    payment_system varchar2(20 char) not null,
    expiry_date date not null,

    pin_hash raw(32) not null,
    failed_pin_attempts number(1) default 0 not null,
    pin_locked_until timestamp(6),

    card_status varchar2(20 char) default 'ACTIVE' not null,
    issued_at timestamp(6) default SYSTIMESTAMP not null,
    closed_at timestamp(6),


    constraint pk_bcd_card_id primary key (card_id) using index tablespace TS_BANK_IDX,
    constraint fk_bcd_account_id foreign key (account_id) references BankAccounts(account_id),
    constraint fk_bcd_card_type_code foreign key (card_type_code) references CardTypes(card_type_code),
    constraint fk_bcd_issued_by foreign key (issued_by) references Employees(employee_id),
    constraint uq_bcd_card_number_hash unique (card_number_hash) using index tablespace TS_BANK_IDX,
    constraint chk_bcd_card_last4 check (regexp_like(card_last4, '^[0-9]{4}$')),
    constraint chk_bcd_card_holder_name check (regexp_like(card_holder_name, '^[A-Z][A-Z .-]*$')),
    constraint chk_bcd_payment_system check (payment_system in ('VISA', 'MASTERCARD', 'BELKART', 'MIR')),
    constraint chk_bcd_failed_pin_attempts check (failed_pin_attempts between 0 and 7),
    constraint chk_bcd_card_status check (card_status in ('ACTIVE', 'FROZEN', 'BLOCKED', 'EXPIRED', 'CLOSED')),
    constraint chk_bcd_expiry_date check (expiry_date > issued_at),
    constraint chk_bcd_closed_at check ((card_status = 'CLOSED' and closed_at is not null and closed_at >= issued_at) or (card_status <> 'CLOSED' and closed_at is null))
)
    tablespace TS_BANK_CORE;



CREATE Table Operations(
    operation_id number generated always as identity,
    from_account_id number,
    to_account_id number,

    operation_type varchar2(20 char) not null,
    operation_status varchar2(20 char) default 'COMPLETED' not null,
    amount number(17, 2) not null,
    description varchar2(250 char),
    created_at timestamp(6) default SYSTIMESTAMP not null,


    constraint pk_op_operation_id primary key (operation_id) using index tablespace TS_BANK_IDX,
    constraint fk_op_from_account_id foreign key (from_account_id) references BankAccounts(account_id),
    constraint fk_op_to_account_id foreign key (to_account_id) references BankAccounts(account_id),
    constraint chk_op_operation_type check (operation_type in ('TRANSFER', 'PAYMENT', 'DEPOSIT', 'WITHDRAWAL', 'INTEREST')),
    constraint chk_op_operation_status check (operation_status in ('PENDING', 'COMPLETED', 'FAILED', 'CANCELLED')),
    constraint chk_op_amount check (amount > 0),
    constraint chk_op_accounts check (
        (operation_type = 'TRANSFER' and from_account_id is not null and to_account_id is not null and from_account_id <> to_account_id)
        or (operation_type = 'PAYMENT' and from_account_id is not null and trim(description) is not null)
        or (operation_type in ('DEPOSIT', 'INTEREST') and from_account_id is null and to_account_id is not null)
        or (operation_type = 'WITHDRAWAL' and from_account_id is not null and to_account_id is null)
    )
)
    tablespace TS_BANK_TX
    partition by range (created_at)
    interval (numtoyminterval(1, 'MONTH'))
    store in (TS_BANK_TX)
    (
        partition p_ops_init values less than (timestamp '2026-01-01 00:00:00') tablespace TS_BANK_TX
    );



CREATE Table CardOperations(
    operation_id number not null,
    card_id number not null,


    constraint pk_cop_operation_id primary key (operation_id) using index tablespace TS_BANK_IDX,
    constraint fk_cop_operation_id foreign key (operation_id) references Operations(operation_id),
    constraint fk_cop_card_id foreign key (card_id) references BankCards(card_id)
)
    tablespace TS_BANK_TX;



CREATE Table AuditLog(
    log_id number generated always as identity,
    user_id number,
    employee_id number,
    admin_id number,

    action_type varchar2(30 char) not null,
    entity_name varchar2(30 char),
    entity_id number,
    action_timestamp timestamp(6) default SYSTIMESTAMP not null,
    ip_address varchar2(45 char),
    details varchar2(500 char),


    constraint pk_al_log_id primary key (log_id) using index tablespace TS_BANK_IDX,
    constraint fk_al_user_id foreign key (user_id) references BankUsers(user_id),
    constraint fk_al_employee_id foreign key (employee_id) references Employees(employee_id),
    constraint fk_al_admin_id foreign key (admin_id) references Administrators(admin_id),
    constraint chk_al_action_type check (action_type in (
        'INSERT', 'UPDATE', 'DELETE', 'LOGIN_SUCCESS', 'LOGIN_FAILED', 'FREEZE', 'BLOCK', 'UNBLOCK'
    )),
    constraint chk_al_actor check (nvl2(user_id, 1, 0) + nvl2(employee_id, 1, 0) + nvl2(admin_id, 1, 0) <= 1),
    constraint chk_al_entity check ((entity_name is null and entity_id is null) or (entity_name is not null and entity_id is not null))
)
    tablespace TS_BANK_AUDIT
    partition by range (action_timestamp)
    interval (numtoyminterval(1, 'MONTH'))
    store in (TS_BANK_AUDIT)
    (
        partition p_audit_init values less than (timestamp '2026-01-01 00:00:00') tablespace TS_BANK_AUDIT
    );
