CREATE Table bank_currencies (
    currency_code char(3 char) not null,
    currency_name varchar2(50 char) not null,

    constraint pk_bcur_currency_code primary key (currency_code),
    constraint ck_bcur_currency_code check (regexp_like(currency_code, '^[A-Z]{3}$'))
);


CREATE Table bank_roles (
    role_id number(19) generated always as identity,
    role_code varchar2(20 char) not null,
    role_name varchar2(40 char) not null,

    constraint pk_br_role_id primary key (role_id),
    constraint uq_br_role_code unique (role_code)
);


CREATE Table bank_operation_types (
    type_code varchar2(12 char) not null,
    type_name varchar2(50 char) not null,

    constraint pk_bot_type_code primary key (type_code)
);


CREATE Table bank_users (
    user_id         number(19) generated always as identity,
    oracle_username varchar2(128 char) not null,
    login           varchar2(64 char) not null,
    is_blocked      number(1) default 0 not null,
    created_at      timestamp(6) with time zone default SYSTIMESTAMP not null,

    constraint pk_bu_user_id primary key (user_id),
    constraint uq_bu_oracle_username unique (oracle_username),
    constraint uq_bu_login unique (login),
    constraint ck_bu_is_blocked check (is_blocked IN (0, 1)),
    constraint ck_bu_oracle_username check (trim(oracle_username) is not null and oracle_username = upper(trim(oracle_username))),
    constraint ck_bu_login check (trim(login) is not null and login = lower(trim(login)))
);


CREATE Table bank_user_roles (
    user_id number(19) not null,
    role_id number(19) not null,

    constraint pk_bur_user_role primary key (user_id, role_id),
    constraint fk_bur_user_id foreign key (user_id) references bank_users (user_id),
    constraint fk_bur_role_id foreign key (role_id) references bank_roles (role_id)
);


CREATE Table bank_clients (
    client_id     number(19) generated always as identity,
    user_id       number(19) not null,
    full_name_enc RAW(512) not null,
    document_enc  RAW(256) not null,
    document_hmac RAW(32) not null,
    phone_enc     RAW(128),
    email_enc     RAW(256),
    key_version   number(3) default 1 not null,

    constraint pk_bcl_client_id primary key (client_id),
    constraint fk_bcl_user_id foreign key (user_id) references bank_users (user_id),
    constraint uq_bcl_user_id unique (user_id),
    constraint uq_bcl_document_hmac unique (document_hmac),
    constraint ck_bcl_key_version check (key_version > 0)
);


CREATE Table bank_employees (
    employee_id   number(19) generated always as identity,
    user_id       number(19) not null,
    full_name_enc RAW(512) not null,
    position_name varchar2(100 char),
    key_version   number(3) default 1 not null,

    constraint pk_be_employee_id primary key (employee_id),
    constraint fk_be_user_id foreign key (user_id) references bank_users (user_id),
    constraint uq_be_user_id unique (user_id),
    constraint ck_be_key_version check (key_version > 0)
);


CREATE Table bank_accounts (
    account_id      number(19) generated always as identity,
    client_id       number(19) not null,
    currency_code   char(3 char) not null,
    opened_by       number(19) not null,
    account_no      varchar2(34 char) not null,
    status          varchar2(10 char) default 'OPEN' not null,
    opening_balance number(18, 2) default 0 not null,
    balance         number(18, 2) default 0 not null,
    opened_at       timestamp(6) with time zone default SYSTIMESTAMP not null,
    closed_at       timestamp(6) WITH TIME ZONE,

    constraint pk_ba_account_id primary key (account_id),
    constraint fk_ba_client_id foreign key (client_id) references bank_clients (client_id),
    constraint fk_ba_currency_code foreign key (currency_code) references bank_currencies (currency_code),
    constraint fk_ba_opened_by foreign key (opened_by) references bank_employees (employee_id),
    constraint uq_ba_account_no unique (account_no),
    constraint ck_ba_status check (status IN ('OPEN', 'BLOCKED', 'CLOSED')),
    constraint ck_ba_opening_balance check (opening_balance >= 0),
    constraint ck_ba_balance check (balance >= 0),
    constraint ck_ba_closed_at check (
        (status = 'CLOSED' and closed_at is not null and closed_at >= opened_at)
        or (status IN ('OPEN', 'BLOCKED') and closed_at is NULL)
    )
);


CREATE Table bank_account_limits (
    account_id          number(19) not null,
    per_operation_limit number(18, 2) not null,
    daily_limit         number(18, 2) not null,

    constraint pk_bal_account_id primary key (account_id),
    constraint fk_bal_account_id foreign key (account_id) references bank_accounts (account_id),
    constraint ck_bal_per_operation_limit check (per_operation_limit > 0),
    constraint ck_bal_daily_limit check (daily_limit >= per_operation_limit)
);


CREATE Table bank_cards (
    card_id     number(19) generated always as identity,
    account_id  number(19) not null,
    issued_by   number(19) not null,
    pan_enc     RAW(128) not null,
    pan_hmac    RAW(32) not null,
    pan_last4   char(4 char) not null,
    expires_at  timestamp(6) WITH TIME ZONE
                    default FROM_TZ(
                        CAST(ADD_MONTHS(TRUNC(SYS_EXTRACT_UTC(SYSTIMESTAMP), 'MM'), 37) AS timestamp(6)),
                        '+00:00'
                    ) not null,
    status      varchar2(20 char) default 'ACTIVE' not null,
    key_version number(3) default 1 not null,

    constraint pk_bcrd_card_id primary key (card_id),
    constraint fk_bcrd_account_id foreign key (account_id) references bank_accounts (account_id),
    constraint fk_bcrd_issued_by foreign key (issued_by) references bank_employees (employee_id),
    constraint uq_bcrd_pan_hmac unique (pan_hmac),
    constraint ck_bcrd_pan_last4 check (REGEXP_LIKE(pan_last4, '^[0-9]{4}$')),
    constraint ck_bcrd_expires_at check (
        EXTRACT(DAY    FROM SYS_EXTRACT_UTC(expires_at)) = 1 and
        EXTRACT(HOUR   FROM SYS_EXTRACT_UTC(expires_at)) = 0 and
        EXTRACT(MINUTE FROM SYS_EXTRACT_UTC(expires_at)) = 0 and
        EXTRACT(SECOND FROM SYS_EXTRACT_UTC(expires_at)) = 0
    ),
    constraint ck_bcrd_status check (status IN ('ACTIVE', 'BLOCKED', 'EXPIRED')),
    constraint ck_bcrd_key_version check (key_version > 0)
);


CREATE Table bank_operations (
    operation_id      number(19) generated always as identity,
    initiator_user_id number(19) not null,
    debit_account_id  number(19) not null,
    credit_account_id number(19) not null,
    type_code         varchar2(12 char) not null,
    amount            number(18, 2) not null,
    purpose           varchar2(250 char),
    request_id        varchar2(64 char) not null,
    created_at        timestamp(6) with time zone default SYSTIMESTAMP not null,

    constraint pk_bo_operation_id primary key (operation_id),
    constraint fk_bo_initiator_user_id foreign key (initiator_user_id) references bank_users (user_id),
    constraint fk_bo_debit_account_id foreign key (debit_account_id) references bank_accounts (account_id),
    constraint fk_bo_credit_account_id foreign key (credit_account_id) references bank_accounts (account_id),
    constraint fk_bo_type_code foreign key (type_code) references bank_operation_types (type_code),
    constraint uq_bo_initiator_request unique (initiator_user_id, request_id),
    constraint ck_bo_amount check (amount > 0),
    constraint ck_bo_accounts_diff check (debit_account_id <> credit_account_id),
    constraint ck_bo_payment_purpose check (type_code <> 'PAYMENT' or trim(purpose) is not null)
);


CREATE Table bank_audit_log (
    audit_id        number(19) generated always as identity,
    actor_user_id   number(19),
    oracle_username varchar2(128 char) not null,
    action_code     varchar2(30 char) not null,
    object_type     varchar2(30 char),
    object_id       varchar2(64 char),
    event_time      timestamp(6) with time zone default SYSTIMESTAMP not null,
    outcome         varchar2(20 char) not null,
    request_id      varchar2(64 char),
    error_code      varchar2(20 char),

    constraint pk_baud_audit_id primary key (audit_id),
    constraint fk_baud_actor_user_id foreign key (actor_user_id) references bank_users (user_id),
    constraint ck_baud_outcome check (outcome IN ('SUCCESS', 'FAILED', 'DENIED')),
    constraint ck_baud_error_code check ((outcome = 'SUCCESS' and error_code is NULL) or (outcome <> 'SUCCESS' and error_code is not null)
    )
);