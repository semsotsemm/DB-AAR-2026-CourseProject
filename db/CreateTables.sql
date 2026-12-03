CREATE Table bank_currencies(
    currency_code char(3 char),
    currency_name varchar2(50 char) not null,

    constraint pk_bk_currency_code primary key(currency_code)
);



CREATE Table bank_roles(
    role_id number generated as identity, 
    role_code varchar2(20 char) not null,
    role_name varchar2(40 char) not null,
    
    constraint pk_br_role_id primary key(role_id),
    constraint uk_br_role_code unique (role_code)
);



CREATE Table bank_users(
    user_id number generated as identity, 
    oracle_username varchar2(20 char) not null,
    login varchar2(20 char) not null,
    is_blocked number(1) default 0 not null,
    created_at timestamp(6) with time zone default systimestamp not null,
    
    constraint pk_bu_user_id primary key (user_id),
    constraint chk_bu_is_blocked check(is_blocked in (0,1)),
    constraint uk_bu_oracle_username unique (oracle_username),
    constraint uk_bu_login unique (login)
);



CREATE Table bank_clients(
    client_id number generated as identity,
    user_id number not null,
    full_name_enc raw(512) not null,
    document_enc raw(256) not null,
    document_hmac raw(32) not null,
    phone_enc raw(128),
    email_enc raw(256),
    key_version number(3) default 1 not null,
    
    constraint pk_bc_client_id primary key (client_id),
    constraint fk_bc_user_id foreign key (user_id) references bank_users(user_id),
    constraint uk_bc_document_hmac unique(document_hmac),
    constraint uk_bc_user_id unique(user_id),
    constraint chk_bc_key_version check (key_version > 0)
);



CREATE Table bank_employees(
    employee_id number generated as identity,
    user_id number not null,
    full_name_enc raw(256) not null,
    position_name varchar(40),
    key_version number(3) default 1 not null,
    
    constraint pk_be_employee_id primary key (employee_id),
    constraint fk_be_user_id foreign key (user_id) references bank_users(user_id),
    constraint uk_be_user_id unique(user_id),
    constraint chk_be_key_version check(key_version > 0)
);



CREATE Table bank_accounts(
    account_id number generated as identity,
    client_id number not null,
    currency_code char(3 char),
    opened_by number not null,
    
    constraint pk_ba_account_id primary key (account_id),
    constraint fk_ba_client_id foreign key (client_id) references bank_clients(client_id),
    constraint fk_ba_currency_code foreign key (currency_code) references bank_currencies(currency_code),
    constraint fk_ba_opened_by foreign key (opened_by) references bank_employees(employee_id)
);



CREATE Table bank_account_limit(
    account_id number,
    per_operation_limit number(15, 2) not null,
    daily_limit number(15, 2) not null,
    
    constraint pk_bal_account_id primary key(account_id),
    constraint fk_bal_account_id foreign key (account_id) references bank_accounts(account_id),
    constraint chk_bal_per_operation_limit check (per_operation_limit > 0),
    constraint chk_bal_daily_limit check (daily_limit >= per_operation_limit)
);



CREATE Table bank_user_roles(
    user_id number not null,
    role_id number not null, 
    
    constraint fk_bur_user_id foreign key (user_id) references bank_users(user_id),
    constraint fk_bur_role_id foreign key (role_id) references bank_roles(role_id),
    constraint pk_bur_user_id primary key (user_id, role_id)
);



CREATE Table bank_cards(
    card_id number generated as identity,
    account_id number not null,
    issued_by number not null,
    pan_enc raw(128),
    pan_hmac raw(128),
    pan_last4 raw(32),
    expires_at timestamp(6) with time zone default systimestamp not null,
    status varchar(20 char),
    key_version number(3,1) default 1.0 not null,
    
    constraint pk_bc_card_id primary key (card_id),
    constraint fk_bc_issued_by foreign key (issued_by) references bank_employees(employee_id)
);



CREATE Table bank_operation_types(
    type_code char(3 char),
    type_name varchar(20 char),
    
    constraint pk_bat_type_code primary key (type_code)
);