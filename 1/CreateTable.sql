CREATE Table BankUser(
    user_id number generated always as identity,
    
    first_name varchar2(70 char) not null,
    father_name varchar2(70 char),
    last_name varchar2(70 char) not null,
    date_of_birth date not null,
    
    contact_email varchar2(40 char) not null,
    contact_phone varchar2(20 char) not null,
    password_hash varchar2(128) not null,

    
    constraint pk_bu_user_id primary key (user_id)
);



CREATE Table BankAccount(
    account_id number generated always as identity,
    owner_id number not null,
    
    account_number varchar2(34 char) not null,
    status varchar2(20 char),
    opening_date timestamp(6) default SYSTIMESTAMP not null,
    closing_date timestamp(6) default SYSTIMESTAMP not null,
    currency_code char(3 char) not null,
    opening_by number not null,
    
    -- До квадрилиона (больше денег чем в мире) --
    balance number(17, 2) not null, 
    
    
    constraint pk_ba_account_id primary key (account_id),
    constraint fk_ba_owner_id foreign key (owner_id) references BankUser(user_id)
);

    

CREATE Table BankCard(
    card_id number generated always as identity,
    account_id number not null,
    
    card_number varchar2(19 char) not null,
    card_verification_value char(3 char),
    pin_code char(4 char),
    status varchar2(20),
    opening_date timestamp(6) default SYSTIMESTAMP not null,
    closing_date timestamp(6) default SYSTIMESTAMP not null,
    
    
    constraint pk_bc_card_id primary key (card_id),
    constraint fk_bc_account_id foreign key (account_id) references BankAccount(account_id)
);
