-- =============================================================================
-- 14_InsertValues.sql
-- Начальное заполнение справочников и тестовых данных схемы BANK_OWNER.
-- Пароли клиентов передаются в открытом виде (хэшируются триггером),
-- паспорта и номера карт шифруются через pkg_bank_crypto.
-- =============================================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

insert into Currencies (currency_code, currency_name) values ('BYN', 'Белорусский рубль');
insert into Currencies (currency_code, currency_name) values ('USD', 'Доллар США');
insert into Currencies (currency_code, currency_name) values ('EUR', 'Евро');

insert into CardTypes (card_type_code, card_type_name, daily_limit, operation_limit) values ('CLASSIC', 'Классическая', 3000, 1000);
insert into CardTypes (card_type_code, card_type_name, daily_limit, operation_limit) values ('GOLD', 'Золотая', 15000, 5000);
insert into CardTypes (card_type_code, card_type_name, daily_limit, operation_limit) values ('PLATINUM', 'Платиновая', 60000, 20000);

DECLARE
    v_now constant timestamp(6) := SYSTIMESTAMP;

    v_ivanov           number;
    v_petrova          number;
    v_sidorov          number;
    v_kozlova          number;
    v_novikov          number;
    v_admin            number;
    v_ivanov_byn       number;
    v_ivanov_usd       number;
    v_petrova_byn      number;
    v_petrova_credit   number;
    v_ivanov_gold      number;
    v_petrova_classic  number;
    v_petrova_platinum number;
    v_operation        number;

    function days_ago(p_days number) return timestamp is
    begin
        return v_now - numtodsinterval(p_days, 'DAY');
    end;

    function add_user(
        p_first_name varchar2, p_last_name varchar2, p_father_name varchar2,
        p_date_of_birth date, p_gender char, p_email varchar2, p_phone varchar2,
        p_password varchar2, p_kyc_verified char, p_status varchar2
    ) return number is
        v_registered_at timestamp(6) := days_ago(60);
        v_id            number;
    begin
        insert into BankUsers (
            first_name, last_name, father_name, date_of_birth, gender,
            contact_email, contact_phone, user_password,
            kyc_verified, user_status, registered_at
        ) values (
            p_first_name, p_last_name, p_father_name, p_date_of_birth, p_gender,
            p_email, p_phone, p_password,
            p_kyc_verified, p_status, v_registered_at
        ) returning user_id into v_id;

        return v_id;
    end;

    procedure add_passport(
        p_user_id number, p_country char, p_passport_number varchar2,
        p_personal_number varchar2, p_issue_date date, p_expiry_date date
    ) is
        v_passport_enc  raw(128) := pkg_bank_crypto.encrypt_aes256(p_passport_number);
        v_passport_hash raw(32)  := pkg_bank_crypto.compute_hmac(p_country || ':' || p_passport_number);
        v_personal_enc  raw(128) := pkg_bank_crypto.encrypt_aes256(p_personal_number);
        v_personal_hash raw(32)  := pkg_bank_crypto.compute_hmac(p_country || ':' || p_personal_number);
    begin
        insert into UserPassports (
            user_id, issuing_country, passport_number_enc, passport_number_hash,
            personal_number_enc, personal_number_hash, issue_date, expiry_date
        ) values (
            p_user_id, p_country, v_passport_enc, v_passport_hash,
            v_personal_enc, v_personal_hash, p_issue_date, p_expiry_date
        );
    end;

    function add_employee(
        p_first_name varchar2, p_last_name varchar2, p_father_name varchar2,
        p_position varchar2, p_email varchar2, p_phone varchar2, p_salt raw, p_hash raw
    ) return number is
        v_salt     raw(16) := p_salt;
        v_hash     raw(32) := p_hash;
        v_hired_at timestamp(6) := days_ago(365);
        v_id       number;
    begin
        insert into Employees (
            first_name, last_name, father_name, position_name,
            contact_email, contact_phone, password_hash, password_salt, hired_at
        ) values (
            p_first_name, p_last_name, p_father_name, p_position,
            p_email, p_phone, v_hash, v_salt, v_hired_at
        ) returning employee_id into v_id;

        return v_id;
    end;

    function add_admin(p_login varchar2, p_salt raw, p_hash raw) return number is
        v_salt       raw(16) := p_salt;
        v_hash       raw(32) := p_hash;
        v_created_at timestamp(6) := days_ago(365);
        v_id         number;
    begin
        insert into Administrators (login, password_hash, password_salt, created_at)
        values (p_login, v_hash, v_salt, v_created_at)
        returning admin_id into v_id;

        return v_id;
    end;

    function add_account(
        p_owner_id number, p_currency char, p_opened_by number, p_number varchar2,
        p_type varchar2, p_daily_limit number, p_operation_limit number,
        p_overdraft_limit number default 0, p_interest_rate number default 0
    ) return number is
        v_opened_at timestamp(6) := days_ago(30);
        v_id        number;
    begin
        insert into BankAccounts (
            owner_id, currency_code, opened_by, account_number, account_type,
            overdraft_limit, annual_interest_rate, daily_limit, operation_limit, opened_at
        ) values (
            p_owner_id, p_currency, p_opened_by, p_number, p_type,
            p_overdraft_limit, p_interest_rate, p_daily_limit, p_operation_limit, v_opened_at
        ) returning account_id into v_id;

        return v_id;
    end;

    function add_card(
        p_account_id number, p_type varchar2, p_issued_by number, p_card_number varchar2,
        p_holder varchar2, p_payment_system varchar2, p_pin char
    ) return number is
        v_number_enc  raw(128) := pkg_bank_crypto.encrypt_aes256(p_card_number);
        v_number_hash raw(32)  := pkg_bank_crypto.compute_hmac(p_card_number);
        v_pin_hash    raw(32)  := pkg_bank_crypto.compute_hmac(RAWTOHEX(v_number_hash) || ':' || trim(p_pin));
        v_last4       char(4)  := substr(p_card_number, -4);
        v_issued_at   timestamp(6) := days_ago(20);
        v_expiry_date date := add_months(trunc(sysdate, 'MM'), 36);
        v_id          number;
    begin
        insert into BankCards (
            account_id, card_type_code, issued_by, card_number_enc, card_number_hash,
            card_last4, card_holder_name, payment_system, expiry_date, pin_hash, issued_at
        ) values (
            p_account_id, p_type, p_issued_by, v_number_enc, v_number_hash,
            v_last4, p_holder, p_payment_system, v_expiry_date, v_pin_hash, v_issued_at
        ) returning card_id into v_id;

        return v_id;
    end;

    procedure add_audit(
        p_action varchar2, p_created_at timestamp,
        p_user_id number default null, p_employee_id number default null, p_admin_id number default null,
        p_entity_name varchar2 default null, p_entity_id number default null,
        p_ip varchar2 default null, p_details varchar2 default null
    ) is
    begin
        insert into AuditLog (
            user_id, employee_id, admin_id, action_type,
            entity_name, entity_id, action_timestamp, ip_address, details
        ) values (
            p_user_id, p_employee_id, p_admin_id, p_action,
            p_entity_name, p_entity_id, p_created_at, p_ip, p_details
        );
    end;

    function add_operation(
        p_type varchar2, p_from number, p_to number, p_amount number,
        p_description varchar2, p_created_at timestamp,
        p_user_id number default null, p_employee_id number default null,
        p_card_id number default null, p_status varchar2 default 'COMPLETED'
    ) return number is
        v_id number;
    begin
        insert into Operations (
            from_account_id, to_account_id, operation_type, operation_status,
            amount, description, created_at
        ) values (
            p_from, p_to, p_type, p_status,
            p_amount, p_description, p_created_at
        ) returning operation_id into v_id;

        if p_card_id is not null then
            insert into CardOperations (operation_id, card_id) values (v_id, p_card_id);
        end if;

        if p_status = 'COMPLETED' then
            update BankAccounts set balance = balance - p_amount where account_id = p_from;
            update BankAccounts set balance = balance + p_amount where account_id = p_to;
        end if;

        add_audit('INSERT', p_created_at, p_user_id => p_user_id, p_employee_id => p_employee_id,
                  p_entity_name => 'Operations', p_entity_id => v_id);

        return v_id;
    end;
BEGIN
    v_ivanov  := add_user('Иван', 'Иванов', 'Иванович', date '1995-04-12', 'M',
                          'ivan.ivanov@mail.by', '+375291112233', 'Ivanov#2026', '1', 'ACTIVE');
    v_petrova := add_user('Анна', 'Петрова', 'Сергеевна', date '1998-09-03', 'F',
                          'anna.petrova@gmail.com', '+375447654321', 'Petrova#2026', '1', 'ACTIVE');
    v_sidorov := add_user('Павел', 'Сидоров', null, date '2001-01-20', 'M',
                          'pavel.sidorov@yandex.by', '+375339998877', 'Sidorov#2026', '0', 'PENDING');

    add_passport(v_ivanov,  'BY', 'MP1234567', '3120495A001PB1', date '2019-05-14', date '2029-05-14');
    add_passport(v_petrova, 'BY', 'MC7654321', '4030998A002PB3', date '2021-10-01', date '2031-10-01');
    add_passport(v_sidorov, 'BY', 'KH1122334', '3200101A003PB7', date '2017-02-11', date '2027-02-11');

    v_kozlova := add_employee('Елена', 'Козлова', 'Викторовна', 'Операционист',
                              'e.kozlova@bank.by', '+375172001010', hextoraw('A91EC3BF504F8BAFB9094318F818AAC4'), hextoraw('00F50F933FD6F775A45735E09B5730A37332DFA3E9610A3B8B91949643EF273E'));
    v_novikov := add_employee('Дмитрий', 'Новиков', null, 'Старший операционист',
                              'd.novikov@bank.by', '+375172001011', hextoraw('AA2BFE1DA23571EB8EB7DEBA0943FEA0'), hextoraw('DEED82D0758DAD3B9F51339601FD5879EB5D021CB581BFBD7A983BA5C98AC493'));

    update Employees set web_login='manageralexey' where contact_email='e.kozlova@bank.by';
    update Employees set web_login='directoralexey' where contact_email='d.novikov@bank.by';
    v_admin := add_admin(lower('AdminAlexey'), hextoraw('FE4B026C1E1820E4359DF279A10BB75D'), hextoraw('B6500C7D0C3EFE4F631ABCC2EE55CC4EDE5E58AC9BD45243D9C29E27A4A21BDC'));

    v_ivanov_byn     := add_account(v_ivanov,  'BYN', v_kozlova, 'BY13BNKB30120000000000000001', 'CURRENT', 5000, 2000);
    v_ivanov_usd     := add_account(v_ivanov,  'USD', v_kozlova, 'BY13BNKB30140000000000000002', 'SAVINGS', 1000, 500,
                                    p_interest_rate => 3.5);
    v_petrova_byn    := add_account(v_petrova, 'BYN', v_novikov, 'BY13BNKB30120000000000000003', 'CURRENT', 3000, 1000);
    v_petrova_credit := add_account(v_petrova, 'BYN', v_novikov, 'BY13BNKB30120000000000000004', 'CREDIT', 2000, 1000,
                                    p_overdraft_limit => 1000, p_interest_rate => 18);

    v_ivanov_gold      := add_card(v_ivanov_byn,     'GOLD',     v_kozlova, '4111111111111111', 'IVAN IVANOV',  'VISA',       '1234');
    v_petrova_classic  := add_card(v_petrova_byn,    'CLASSIC',  v_novikov, '9112380012345678', 'ANNA PETROVA', 'BELKART',    '4321');
    v_petrova_platinum := add_card(v_petrova_credit, 'PLATINUM', v_novikov, '5555555555554444', 'ANNA PETROVA', 'MASTERCARD', '0000');

    v_operation := add_operation('DEPOSIT', null, v_ivanov_byn, 3000, 'Внесение наличных в кассе', days_ago(10), p_employee_id => v_kozlova);
    v_operation := add_operation('DEPOSIT', null, v_ivanov_usd, 1500, 'Внесение наличных в кассе', days_ago(9), p_employee_id => v_kozlova);
    v_operation := add_operation('DEPOSIT', null, v_petrova_byn, 800, 'Внесение наличных в кассе', days_ago(9), p_employee_id => v_novikov);

    v_operation := add_operation('TRANSFER', v_ivanov_byn, v_petrova_byn, 250, 'Возврат долга', days_ago(5), p_user_id => v_ivanov);
    v_operation := add_operation('PAYMENT', v_ivanov_byn, null, 89.90, 'Оплата мобильной связи', days_ago(3),
                                 p_user_id => v_ivanov, p_card_id => v_ivanov_gold);
    v_operation := add_operation('PAYMENT', v_petrova_credit, null, 450, 'Оплата покупки в магазине', days_ago(2),
                                 p_user_id => v_petrova, p_card_id => v_petrova_platinum);
    v_operation := add_operation('WITHDRAWAL', v_petrova_byn, null, 100, 'Снятие наличных в банкомате', days_ago(1),
                                 p_user_id => v_petrova, p_card_id => v_petrova_classic);

    v_operation := add_operation('TRANSFER', v_petrova_byn, v_ivanov_byn, 5000, 'Перевод родственнику', days_ago(1),
                                 p_user_id => v_petrova, p_status => 'CANCELLED');
    add_audit('UPDATE', days_ago(0.5), p_admin_id => v_admin, p_entity_name => 'Operations', p_entity_id => v_operation,
              p_details => 'Отменено: превышен лимит на операцию');

    add_audit('LOGIN_SUCCESS', days_ago(5),   p_user_id => v_ivanov, p_ip => '93.84.10.21');
    add_audit('LOGIN_SUCCESS', days_ago(0.6), p_admin_id => v_admin, p_ip => '10.0.0.5');
    add_audit('LOGIN_FAILED',  days_ago(0.7), p_ip => '185.12.44.7', p_details => 'Неизвестный email');
END;
/

commit;

@@15_InitInterestProducts.sql

BEGIN
    DBMS_MVIEW.REFRESH('MV_DAILY_OPERATIONS_STATS', 'C');
END;
/
