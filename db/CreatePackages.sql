-- =============================================================================
-- CreatePackages.sql
-- Пакеты PL/SQL схемы BANK_OWNER (AUTHID DEFINER) (ЛР 8, 9, 10, 11):
--   Внутренние (без прав ролям): pkg_bank_crypto, pkg_bank_audit
--   Публичные: pkg_bank_auth, pkg_bank_client_api, pkg_bank_employee_api,
--              pkg_bank_senior_emp_api, pkg_bank_admin_api, pkg_bank_json_api
-- =============================================================================

-- =============================================================================
-- 1. ВНУТРЕННИЙ ПАКЕТ: pkg_bank_crypto (шифрование AES-256-CBC + HMAC, маскирование)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_crypto
    authid definer
as
    function encrypt_aes256(p_plain in varchar2) return raw;
    function decrypt_aes256(p_cipher in raw) return varchar2;
    function compute_hmac(p_plain in varchar2) return raw;
    function hash_staff_password(p_password in varchar2, p_salt in raw) return raw;
    function verify_user_password(p_raw_password in varchar2, p_stored_hash in varchar2) return number;

    function mask_card_last4(p_last4 in varchar2) return varchar2;
    function mask_phone(p_phone in varchar2) return varchar2;
    function mask_email(p_email in varchar2) return varchar2;
    function mask_passport(p_doc in varchar2) return varchar2;
    function mask_full_name(p_last_name in varchar2, p_first_name in varchar2, p_father_name in varchar2 default null) return varchar2;
end pkg_bank_crypto;
/

CREATE or REPLACE Package Body pkg_bank_crypto
as
    -- Учебные ключи шифрования и HMAC (в продакшене выносятся в Oracle Wallet / Key Vault)
    c_enc_key constant raw(32) := HEXTORAW('00112233445566778899AABBCCDDEEFF00112233445566778899AABBCCDDEEFF');
    c_mac_key constant raw(32) := HEXTORAW('FFEEDDCCBBAA99887766554433221100FFEEDDCCBBAA99887766554433221100');
    c_cipher  constant pls_integer := DBMS_CRYPTO.ENCRYPT_AES256 + DBMS_CRYPTO.CHAIN_CBC + DBMS_CRYPTO.PAD_PKCS5;

    function constant_time_eq(p_a in raw, p_b in raw) return boolean is
        v_len  pls_integer;
        v_diff pls_integer := 0;
    begin
        if p_a is null or p_b is null then
            return false;
        end if;
        v_len := UTL_RAW.LENGTH(p_a);
        if v_len <> UTL_RAW.LENGTH(p_b) then
            return false;
        end if;
        for i in 1 .. v_len loop
            if UTL_RAW.SUBSTR(p_a, i, 1) <> UTL_RAW.SUBSTR(p_b, i, 1) then
                v_diff := v_diff + 1;
            end if;
        end loop;
        return v_diff = 0;
    end constant_time_eq;

    function encrypt_aes256(p_plain in varchar2) return raw is
        v_iv   raw(16);
        v_ct   raw(2000);
        v_body raw(2000);
        v_mac  raw(32);
    begin
        if p_plain is null then
            return null;
        end if;
        v_iv   := DBMS_CRYPTO.RANDOMBYTES(16);
        v_ct   := DBMS_CRYPTO.ENCRYPT(
            src => UTL_I18N.STRING_TO_RAW(p_plain, 'AL32UTF8'),
            typ => c_cipher,
            key => c_enc_key,
            iv  => v_iv
        );
        v_body := UTL_RAW.CONCAT(v_iv, v_ct);
        v_mac  := DBMS_CRYPTO.MAC(src => v_body, typ => DBMS_CRYPTO.HMAC_SH256, key => c_mac_key);
        return UTL_RAW.CONCAT(v_body, v_mac);
    end encrypt_aes256;

    function decrypt_aes256(p_cipher in raw) return varchar2 is
        v_total_len pls_integer;
        v_body      raw(2000);
        v_mac       raw(32);
        v_calc_mac  raw(32);
        v_iv        raw(16);
        v_ct        raw(2000);
        v_plain_raw raw(2000);
    begin
        if p_cipher is null then
            return null;
        end if;
        v_total_len := UTL_RAW.LENGTH(p_cipher);
        if v_total_len <= 48 then
            RAISE_APPLICATION_ERROR(-20801, 'Некорректная длина зашифрованного контейнера.');
        end if;

        v_body     := UTL_RAW.SUBSTR(p_cipher, 1, v_total_len - 32);
        v_mac      := UTL_RAW.SUBSTR(p_cipher, v_total_len - 31, 32);
        v_calc_mac := DBMS_CRYPTO.MAC(src => v_body, typ => DBMS_CRYPTO.HMAC_SH256, key => c_mac_key);

        if not constant_time_eq(v_mac, v_calc_mac) then
            RAISE_APPLICATION_ERROR(-20801, 'Нарушена целостность зашифрованного контейнера (ошибка MAC).');
        end if;

        v_iv := UTL_RAW.SUBSTR(v_body, 1, 16);
        v_ct := UTL_RAW.SUBSTR(v_body, 17);
        v_plain_raw := DBMS_CRYPTO.DECRYPT(
            src => v_ct,
            typ => c_cipher,
            key => c_enc_key,
            iv  => v_iv
        );
        return UTL_I18N.RAW_TO_CHAR(v_plain_raw, 'AL32UTF8');
    end decrypt_aes256;

    function compute_hmac(p_plain in varchar2) return raw is
    begin
        if p_plain is null then
            return null;
        end if;
        return DBMS_CRYPTO.MAC(
            src => UTL_I18N.STRING_TO_RAW(p_plain, 'AL32UTF8'),
            typ => DBMS_CRYPTO.HMAC_SH256,
            key => c_mac_key
        );
    end compute_hmac;

    function hash_staff_password(p_password in varchar2, p_salt in raw) return raw is
    begin
        return DBMS_CRYPTO.HASH(
            src => UTL_RAW.CONCAT(p_salt, UTL_I18N.STRING_TO_RAW(p_password, 'AL32UTF8')),
            typ => DBMS_CRYPTO.HASH_SH256
        );
    end hash_staff_password;

    function verify_user_password(p_raw_password in varchar2, p_stored_hash in varchar2) return number is
        v_salt         raw(16);
        v_expected_hex varchar2(64);
        v_actual_hex   varchar2(64);
    begin
        if p_raw_password is null or p_stored_hash is null then
            return 0;
        end if;
        if length(p_stored_hash) <> 97 or instr(p_stored_hash, '$') <> 33 then
            return 0;
        end if;

        v_salt         := HEXTORAW(substr(p_stored_hash, 1, 32));
        v_expected_hex := substr(p_stored_hash, 34);
        v_actual_hex   := RAWTOHEX(hash_staff_password(p_raw_password, v_salt));

        if v_actual_hex = v_expected_hex then
            return 1;
        end if;
        return 0;
    exception
        when others then
            return 0;
    end verify_user_password;

    function mask_card_last4(p_last4 in varchar2) return varchar2 is
    begin
        if p_last4 is null then
            return null;
        end if;
        return '**** **** **** ' || p_last4;
    end mask_card_last4;

    function mask_phone(p_phone in varchar2) return varchar2 is
    begin
        if p_phone is null or length(p_phone) <= 8 then
            return '****';
        end if;
        return substr(p_phone, 1, 4) || lpad('*', length(p_phone) - 8, '*') || substr(p_phone, -4);
    end mask_phone;

    function mask_email(p_email in varchar2) return varchar2 is
        v_at pls_integer;
    begin
        if p_email is null then
            return null;
        end if;
        v_at := instr(p_email, '@');
        if v_at <= 2 then
            return '***' || substr(p_email, v_at);
        end if;
        return substr(p_email, 1, 2) || '***' || substr(p_email, v_at);
    end mask_email;

    function mask_passport(p_doc in varchar2) return varchar2 is
    begin
        if p_doc is null or length(p_doc) <= 4 then
            return '****';
        end if;
        return substr(p_doc, 1, 2) || lpad('*', length(p_doc) - 4, '*') || substr(p_doc, -2);
    end mask_passport;

    function mask_full_name(p_last_name in varchar2, p_first_name in varchar2, p_father_name in varchar2 default null) return varchar2 is
    begin
        return p_last_name || ' ' || substr(p_first_name, 1, 1) || '.'
            || case when p_father_name is not null then ' ' || substr(p_father_name, 1, 1) || '.' end;
    end mask_full_name;
end pkg_bank_crypto;
/


-- =============================================================================
-- 2. ВНУТРЕННИЙ ПАКЕТ: pkg_bank_audit (журналирование в транзакции и автономное)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_audit
    authid definer
as
    procedure log_event(
        p_action_type in varchar2,
        p_user_id     in number default null,
        p_employee_id in number default null,
        p_admin_id    in number default null,
        p_entity_name in varchar2 default null,
        p_entity_id   in number default null,
        p_ip_address  in varchar2 default null,
        p_details     in varchar2 default null
    );

    procedure log_event_auto(
        p_action_type in varchar2,
        p_user_id     in number default null,
        p_employee_id in number default null,
        p_admin_id    in number default null,
        p_entity_name in varchar2 default null,
        p_entity_id   in number default null,
        p_ip_address  in varchar2 default null,
        p_details     in varchar2 default null
    );
end pkg_bank_audit;
/

CREATE or REPLACE Package Body pkg_bank_audit
as
    procedure log_event(
        p_action_type in varchar2,
        p_user_id     in number default null,
        p_employee_id in number default null,
        p_admin_id    in number default null,
        p_entity_name in varchar2 default null,
        p_entity_id   in number default null,
        p_ip_address  in varchar2 default null,
        p_details     in varchar2 default null
    ) is
    begin
        insert into AuditLog (
            user_id, employee_id, admin_id, action_type,
            entity_name, entity_id, ip_address, details
        ) values (
            p_user_id, p_employee_id, p_admin_id, p_action_type,
            p_entity_name, p_entity_id, p_ip_address, substr(p_details, 1, 500)
        );
    end log_event;

    procedure log_event_auto(
        p_action_type in varchar2,
        p_user_id     in number default null,
        p_employee_id in number default null,
        p_admin_id    in number default null,
        p_entity_name in varchar2 default null,
        p_entity_id   in number default null,
        p_ip_address  in varchar2 default null,
        p_details     in varchar2 default null
    ) is
        pragma autonomous_transaction;
    begin
        begin
            insert into AuditLog (
                user_id, employee_id, admin_id, action_type,
                entity_name, entity_id, ip_address, details
            ) values (
                p_user_id, p_employee_id, p_admin_id, p_action_type,
                p_entity_name, p_entity_id, p_ip_address, substr(p_details, 1, 500)
            );
        exception
            when others then
                if sqlcode = -2291 then
                    insert into AuditLog (
                        user_id, employee_id, admin_id, action_type,
                        entity_name, entity_id, ip_address, details
                    ) values (
                        null, null, null, p_action_type,
                        p_entity_name, p_entity_id, p_ip_address, substr(p_details, 1, 500)
                    );
                else
                    rollback;
                    return;
                end if;
        end;
        commit;
    end log_event_auto;
end pkg_bank_audit;
/


-- =============================================================================
-- 3. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_auth (регистрация, вход с блокировками 3/5/7, PIN)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_auth
    authid definer
as
    procedure register_client(
        p_first_name      in varchar2,
        p_last_name       in varchar2,
        p_father_name     in varchar2 default null,
        p_date_of_birth   in date,
        p_gender          in char,
        p_email           in varchar2,
        p_phone           in varchar2,
        p_password        in varchar2,
        p_issuing_country in char,
        p_passport_number in varchar2,
        p_personal_number in varchar2,
        p_issue_date      in date,
        p_expiry_date     in date,
        p_ip              in varchar2 default null,
        p_user_id         out number
    );

    procedure login_client(
        p_email    in varchar2,
        p_password in varchar2,
        p_ip       in varchar2 default null,
        p_user_id  out number
    );

    procedure login_employee(
        p_email       in varchar2,
        p_password    in varchar2,
        p_ip          in varchar2 default null,
        p_employee_id out number
    );

    procedure login_admin(
        p_login    in varchar2,
        p_password in varchar2,
        p_ip       in varchar2 default null,
        p_admin_id out number
    );

    procedure verify_card_pin(
        p_card_id in number,
        p_pin     in char,
        p_user_id in number,
        p_ip      in varchar2 default null
    );
end pkg_bank_auth;
/

CREATE or REPLACE Package Body pkg_bank_auth
as
    procedure record_failed_client_login(
        p_user_id  in number,
        p_attempts in number,
        p_ip       in varchar2
    ) is
        pragma autonomous_transaction;
        v_next   number := least(p_attempts + 1, 7);
        v_status varchar2(20);
        v_until  timestamp(6);
    begin
        if v_next >= 7 then
            v_status := 'BLOCKED';
            v_until  := null;
        elsif v_next >= 5 then
            v_status := 'FROZEN';
            v_until  := SYSTIMESTAMP + numtodsinterval(30, 'MINUTE');
        elsif v_next >= 3 then
            v_status := 'FROZEN';
            v_until  := SYSTIMESTAMP + numtodsinterval(5, 'MINUTE');
        else
            v_status := 'ACTIVE';
            v_until  := null;
        end if;

        update BankUsers
        set failed_login_attempts = v_next,
            user_status           = v_status,
            login_locked_until    = v_until
        where user_id = p_user_id;

        pkg_bank_audit.log_event(
            p_action_type => case when v_next >= 7 then 'BLOCK' when v_next in (3, 5) then 'FREEZE' else 'LOGIN_FAILED' end,
            p_user_id     => p_user_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_ip_address  => p_ip,
            p_details     => 'Неудачная попытка входа (' || v_next || ' из 7)'
        );
        commit;
    end record_failed_client_login;

    procedure record_failed_emp_login(
        p_employee_id in number,
        p_attempts    in number,
        p_ip          in varchar2
    ) is
        pragma autonomous_transaction;
        v_next  number := least(p_attempts + 1, 7);
        v_until timestamp(6);
    begin
        if v_next >= 5 then
            v_until := SYSTIMESTAMP + numtodsinterval(30, 'MINUTE');
        elsif v_next >= 3 then
            v_until := SYSTIMESTAMP + numtodsinterval(5, 'MINUTE');
        end if;

        update Employees
        set failed_login_attempts = v_next,
            login_locked_until    = case when v_next >= 7 then SYSTIMESTAMP + interval '3650' day else nvl(v_until, login_locked_until) end,
            employee_status       = case when v_next >= 7 then 'DISMISSED' else employee_status end
        where employee_id = p_employee_id;

        pkg_bank_audit.log_event(
            p_action_type => case when v_next >= 7 then 'BLOCK' else 'LOGIN_FAILED' end,
            p_employee_id => p_employee_id,
            p_entity_name => 'Employees',
            p_entity_id   => p_employee_id,
            p_ip_address  => p_ip,
            p_details     => 'Неудачный вход сотрудника (' || v_next || ' из 7)'
        );
        commit;
    end record_failed_emp_login;

    procedure record_failed_admin_login(
        p_admin_id in number,
        p_attempts in number,
        p_ip       in varchar2
    ) is
        pragma autonomous_transaction;
        v_next   number := least(p_attempts + 1, 7);
        v_status varchar2(20) := case when v_next >= 7 then 'BLOCKED' else 'ACTIVE' end;
        v_until  timestamp(6);
    begin
        if v_next >= 5 and v_next < 7 then
            v_until := SYSTIMESTAMP + numtodsinterval(30, 'MINUTE');
        elsif v_next >= 3 and v_next < 5 then
            v_until := SYSTIMESTAMP + numtodsinterval(5, 'MINUTE');
        end if;

        update Administrators
        set failed_login_attempts = v_next,
            admin_status          = v_status,
            login_locked_until    = v_until
        where admin_id = p_admin_id;

        pkg_bank_audit.log_event(
            p_action_type => case when v_next >= 7 then 'BLOCK' else 'LOGIN_FAILED' end,
            p_admin_id    => p_admin_id,
            p_entity_name => 'Administrators',
            p_entity_id   => p_admin_id,
            p_ip_address  => p_ip,
            p_details     => 'Неудачный вход администратора (' || v_next || ' из 7)'
        );
        commit;
    end record_failed_admin_login;

    procedure record_failed_pin(
        p_card_id  in number,
        p_user_id  in number,
        p_attempts in number,
        p_ip       in varchar2
    ) is
        pragma autonomous_transaction;
        v_next   number := least(p_attempts + 1, 7);
        v_status varchar2(20);
        v_until  timestamp(6);
    begin
        if v_next >= 7 then
            v_status := 'BLOCKED';
            v_until  := null;
        elsif v_next >= 5 then
            v_status := 'FROZEN';
            v_until  := SYSTIMESTAMP + numtodsinterval(30, 'MINUTE');
        elsif v_next >= 3 then
            v_status := 'FROZEN';
            v_until  := SYSTIMESTAMP + numtodsinterval(5, 'MINUTE');
        else
            v_status := 'ACTIVE';
            v_until  := null;
        end if;

        update BankCards
        set failed_pin_attempts = v_next,
            card_status         = v_status,
            pin_locked_until    = v_until
        where card_id = p_card_id;

        pkg_bank_audit.log_event(
            p_action_type => case when v_next >= 7 then 'BLOCK' when v_next in (3, 5) then 'FREEZE' else 'LOGIN_FAILED' end,
            p_user_id     => p_user_id,
            p_entity_name => 'BankCards',
            p_entity_id   => p_card_id,
            p_ip_address  => p_ip,
            p_details     => 'Неверный PIN-код карты (' || v_next || ' из 7)'
        );
        commit;
    end record_failed_pin;

    procedure register_client(
        p_first_name      in varchar2,
        p_last_name       in varchar2,
        p_father_name     in varchar2 default null,
        p_date_of_birth   in date,
        p_gender          in char,
        p_email           in varchar2,
        p_phone           in varchar2,
        p_password        in varchar2,
        p_issuing_country in char,
        p_passport_number in varchar2,
        p_personal_number in varchar2,
        p_issue_date      in date,
        p_expiry_date     in date,
        p_ip              in varchar2 default null,
        p_user_id         out number
    ) is
        v_email   varchar2(254) := lower(trim(p_email));
        v_phone   varchar2(16)  := trim(p_phone);
        v_country char(2 char)  := upper(trim(p_issuing_country));
        v_pass_no varchar2(64)  := upper(trim(p_passport_number));
        v_pers_no varchar2(64)  := upper(trim(p_personal_number));
    begin
        savepoint sp_reg;

        if trim(p_first_name) is null or trim(p_last_name) is null then
            RAISE_APPLICATION_ERROR(-20105, 'Имя и фамилия обязательны для регистрации.');
        end if;
        if p_password is null or length(p_password) < 8 then
            RAISE_APPLICATION_ERROR(-20106, 'Пароль должен содержать не менее 8 символов.');
        end if;
        if v_pass_no is null or v_pers_no is null then
            RAISE_APPLICATION_ERROR(-20107, 'Реквизиты паспорта обязательны.');
        end if;

        insert into BankUsers (
            first_name, last_name, father_name, date_of_birth, gender,
            contact_email, contact_phone, user_password, kyc_verified, user_status
        ) values (
            trim(p_first_name), trim(p_last_name), trim(p_father_name), p_date_of_birth, upper(p_gender),
            v_email, v_phone, p_password, '0', 'PENDING'
        ) returning user_id into p_user_id;

        insert into UserPassports (
            user_id, issuing_country,
            passport_number_enc, passport_number_hash,
            personal_number_enc, personal_number_hash,
            issue_date, expiry_date
        ) values (
            p_user_id, v_country,
            pkg_bank_crypto.encrypt_aes256(v_pass_no), pkg_bank_crypto.compute_hmac(v_country || ':' || v_pass_no),
            pkg_bank_crypto.encrypt_aes256(v_pers_no), pkg_bank_crypto.compute_hmac(v_country || ':' || v_pers_no),
            p_issue_date, p_expiry_date
        );

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_user_id     => p_user_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_ip_address  => p_ip,
            p_details     => 'Регистрация нового клиента (ожидает KYC)'
        );
        commit;
    exception
        when dup_val_on_index then
            rollback to sp_reg;
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_ip_address => p_ip, p_details => 'Дубликат email/телефона/паспорта при регистрации');
            RAISE_APPLICATION_ERROR(-20110, 'Пользователь с таким email, телефоном или паспортом уже зарегистрирован.');
        when others then
            rollback to sp_reg;
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_ip_address => p_ip, p_details => sqlerrm);
            raise;
    end register_client;

    procedure login_client(
        p_email    in varchar2,
        p_password in varchar2,
        p_ip       in varchar2 default null,
        p_user_id  out number
    ) is
        v_rec BankUsers%rowtype;
    begin
        begin
            select * into v_rec
            from BankUsers
            where contact_email = lower(trim(p_email));
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_ip_address => p_ip, p_details => 'Попытка входа: неизвестный email');
                RAISE_APPLICATION_ERROR(-20103, 'Неверный email или пароль.');
        end;

        if v_rec.user_status in ('BLOCKED', 'CLOSED') then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_user_id => v_rec.user_id, p_ip_address => p_ip, p_details => 'Вход отклонён: статус ' || v_rec.user_status);
            RAISE_APPLICATION_ERROR(-20101, 'Учётная запись клиента заблокирована или закрыта.');
        end if;

        if v_rec.user_status = 'PENDING' then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_user_id => v_rec.user_id, p_ip_address => p_ip, p_details => 'Вход отклонён: не пройдена проверка KYC');
            RAISE_APPLICATION_ERROR(-20104, 'Учётная запись ожидает подтверждения KYC.');
        end if;

        if v_rec.login_locked_until is not null and v_rec.login_locked_until > SYSTIMESTAMP then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_user_id => v_rec.user_id, p_ip_address => p_ip, p_details => 'Вход во время временной заморозки');
            RAISE_APPLICATION_ERROR(-20102, 'Вход временно заморожен из-за неверных попыток.');
        end if;

        if pkg_bank_crypto.verify_user_password(p_password, v_rec.user_password) = 0 then
            record_failed_client_login(v_rec.user_id, v_rec.failed_login_attempts, p_ip);
            RAISE_APPLICATION_ERROR(-20103, 'Неверный email или пароль.');
        end if;

        update BankUsers
        set failed_login_attempts = 0,
            login_locked_until    = null,
            user_status           = 'ACTIVE'
        where user_id = v_rec.user_id;

        pkg_bank_audit.log_event(
            p_action_type => 'LOGIN_SUCCESS',
            p_user_id     => v_rec.user_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => v_rec.user_id,
            p_ip_address  => p_ip
        );
        commit;
        p_user_id := v_rec.user_id;
    end login_client;

    procedure login_employee(
        p_email       in varchar2,
        p_password    in varchar2,
        p_ip          in varchar2 default null,
        p_employee_id out number
    ) is
        v_rec Employees%rowtype;
    begin
        begin
            select * into v_rec
            from Employees
            where contact_email = lower(trim(p_email));
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_ip_address => p_ip, p_details => 'Вход сотрудника: неизвестный email');
                RAISE_APPLICATION_ERROR(-20103, 'Неверный email или пароль.');
        end;

        if v_rec.employee_status <> 'ACTIVE' then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_employee_id => v_rec.employee_id, p_ip_address => p_ip, p_details => 'Статус сотрудника: ' || v_rec.employee_status);
            RAISE_APPLICATION_ERROR(-20101, 'Учётная запись сотрудника не активна.');
        end if;

        if v_rec.login_locked_until is not null and v_rec.login_locked_until > SYSTIMESTAMP then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_employee_id => v_rec.employee_id, p_ip_address => p_ip, p_details => 'Вход сотрудника во время заморозки');
            RAISE_APPLICATION_ERROR(-20102, 'Вход временно заморожен.');
        end if;

        if pkg_bank_crypto.hash_staff_password(p_password, v_rec.password_salt) <> v_rec.password_hash then
            record_failed_emp_login(v_rec.employee_id, v_rec.failed_login_attempts, p_ip);
            RAISE_APPLICATION_ERROR(-20103, 'Неверный email или пароль.');
        end if;

        update Employees
        set failed_login_attempts = 0,
            login_locked_until    = null
        where employee_id = v_rec.employee_id;

        pkg_bank_audit.log_event(
            p_action_type => 'LOGIN_SUCCESS',
            p_employee_id => v_rec.employee_id,
            p_entity_name => 'Employees',
            p_entity_id   => v_rec.employee_id,
            p_ip_address  => p_ip
        );
        commit;
        p_employee_id := v_rec.employee_id;
    end login_employee;

    procedure login_admin(
        p_login    in varchar2,
        p_password in varchar2,
        p_ip       in varchar2 default null,
        p_admin_id out number
    ) is
        v_rec Administrators%rowtype;
    begin
        begin
            select * into v_rec
            from Administrators
            where login = lower(trim(p_login));
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_ip_address => p_ip, p_details => 'Вход администратора: неизвестный логин');
                RAISE_APPLICATION_ERROR(-20103, 'Неверный логин или пароль.');
        end;

        if v_rec.admin_status <> 'ACTIVE' then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_admin_id => v_rec.admin_id, p_ip_address => p_ip, p_details => 'Администратор заблокирован');
            RAISE_APPLICATION_ERROR(-20101, 'Учётная запись администратора заблокирована.');
        end if;

        if v_rec.login_locked_until is not null and v_rec.login_locked_until > SYSTIMESTAMP then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_admin_id => v_rec.admin_id, p_ip_address => p_ip, p_details => 'Вход администратора во время заморозки');
            RAISE_APPLICATION_ERROR(-20102, 'Вход временно заморожен.');
        end if;

        if pkg_bank_crypto.hash_staff_password(p_password, v_rec.password_salt) <> v_rec.password_hash then
            record_failed_admin_login(v_rec.admin_id, v_rec.failed_login_attempts, p_ip);
            RAISE_APPLICATION_ERROR(-20103, 'Неверный логин или пароль.');
        end if;

        update Administrators
        set failed_login_attempts = 0,
            login_locked_until    = null
        where admin_id = v_rec.admin_id;

        pkg_bank_audit.log_event(
            p_action_type => 'LOGIN_SUCCESS',
            p_admin_id    => v_rec.admin_id,
            p_entity_name => 'Administrators',
            p_entity_id   => v_rec.admin_id,
            p_ip_address  => p_ip
        );
        commit;
        p_admin_id := v_rec.admin_id;
    end login_admin;

    procedure verify_card_pin(
        p_card_id in number,
        p_pin     in char,
        p_user_id in number,
        p_ip      in varchar2 default null
    ) is
        v_card      BankCards%rowtype;
        v_owner_id  number;
        v_pin_check raw(32);
    begin
        begin
            select bcd.*, ba.owner_id
            into v_card.card_id, v_card.account_id, v_card.card_type_code, v_card.issued_by,
                 v_card.card_number_enc, v_card.card_number_hash, v_card.card_last4,
                 v_card.card_holder_name, v_card.payment_system, v_card.expiry_date,
                 v_card.pin_hash, v_card.failed_pin_attempts, v_card.pin_locked_until,
                 v_card.card_status, v_card.issued_at, v_card.closed_at,
                 v_owner_id
            from BankCards bcd
                join BankAccounts ba on ba.account_id = bcd.account_id
            where bcd.card_id = p_card_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20216, 'Карта не найдена.');
        end;

        if v_owner_id <> p_user_id then
            pkg_bank_audit.log_event_auto('LOGIN_FAILED', p_user_id => p_user_id, p_entity_name => 'BankCards', p_entity_id => p_card_id, p_ip_address => p_ip, p_details => 'Попытка проверки чужой карты');
            RAISE_APPLICATION_ERROR(-20216, 'Карта не принадлежит указанному клиенту.');
        end if;

        if v_card.card_status in ('BLOCKED', 'EXPIRED', 'CLOSED') then
            RAISE_APPLICATION_ERROR(-20217, 'Карта неактивна (' || v_card.card_status || ').');
        end if;

        if v_card.expiry_date <= trunc(sysdate) then
            RAISE_APPLICATION_ERROR(-20218, 'Срок действия карты истёк.');
        end if;

        if v_card.pin_locked_until is not null and v_card.pin_locked_until > SYSTIMESTAMP then
            RAISE_APPLICATION_ERROR(-20219, 'Ввод PIN-кода временно заморожен.');
        end if;

        v_pin_check := pkg_bank_crypto.compute_hmac(RAWTOHEX(v_card.card_number_hash) || ':' || trim(p_pin));
        if v_pin_check <> v_card.pin_hash then
            record_failed_pin(p_card_id, p_user_id, v_card.failed_pin_attempts, p_ip);
            RAISE_APPLICATION_ERROR(-20111, 'Неверный PIN-код карты.');
        end if;

        update BankCards
        set failed_pin_attempts = 0,
            pin_locked_until    = null,
            card_status         = 'ACTIVE'
        where card_id = p_card_id;
        commit;
    end verify_card_pin;
end pkg_bank_auth;
/


-- =============================================================================
-- 4. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_client_api (операции клиента, перевод по телефону)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_client_api
    authid definer
as
    procedure transfer_by_account(
        p_user_id           in number,
        p_from_account_id   in number,
        p_to_account_number in varchar2,
        p_amount            in number,
        p_description       in varchar2 default null,
        p_card_id           in number default null,
        p_operation_id      out number
    );

    procedure transfer_by_phone(
        p_user_id         in number,
        p_from_account_id in number,
        p_recipient_phone in varchar2,
        p_amount          in number,
        p_description     in varchar2 default null,
        p_card_id         in number default null,
        p_operation_id    out number
    );

    procedure make_payment(
        p_user_id         in number,
        p_from_account_id in number,
        p_amount          in number,
        p_description     in varchar2,
        p_card_id         in number default null,
        p_operation_id    out number
    );

    procedure withdraw_cash(
        p_user_id         in number,
        p_from_account_id in number,
        p_amount          in number,
        p_card_id         in number default null,
        p_operation_id    out number
    );

    procedure get_my_profile(
        p_user_id in number,
        p_cursor  out sys_refcursor
    );

    procedure get_my_accounts(
        p_user_id in number,
        p_cursor  out sys_refcursor
    );

    procedure get_my_cards(
        p_user_id in number,
        p_cursor  out sys_refcursor
    );

    procedure get_account_statement(
        p_user_id    in number,
        p_account_id in number,
        p_from_date  in timestamp,
        p_to_date    in timestamp,
        p_cursor     out sys_refcursor
    );

    procedure export_my_statement_json(
        p_user_id    in number,
        p_account_id in number,
        p_from_date  in timestamp,
        p_to_date    in timestamp,
        p_json       out clob
    );
end pkg_bank_client_api;
/

CREATE or REPLACE Package Body pkg_bank_client_api
as
    c_max_balance constant number(17, 2) := 999999999999999.99;

    procedure execute_debit_operation(
        p_user_id         in number,
        p_from_account_id in number,
        p_to_account_id   in number,
        p_operation_type  in varchar2,
        p_amount          in number,
        p_description     in varchar2,
        p_card_id         in number,
        p_operation_id    out number
    ) is
        v_sender          BankUsers%rowtype;
        v_from_acc        BankAccounts%rowtype;
        v_to_acc          BankAccounts%rowtype;
        v_to_owner_status varchar2(20);
        v_to_owner_kyc    char(1);
        v_daily_spent     number(17, 2);
        v_card            BankCards%rowtype;
        v_card_daily_lim  number(17, 2);
        v_card_op_lim     number(17, 2);
        v_card_spent      number(17, 2);
        v_first_lock      number;
        v_second_lock     number;
        v_tmp_acc         BankAccounts%rowtype;
    begin
        savepoint sp_op;

        if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount, 2) then
            RAISE_APPLICATION_ERROR(-20201, 'Сумма операции должна быть положительной (до 2 знаков после запятой).');
        end if;

        if p_operation_type = 'PAYMENT' and trim(p_description) is null then
            RAISE_APPLICATION_ERROR(-20215, 'Для платежа обязательно укажите назначение.');
        end if;

        begin
            select * into v_sender
            from BankUsers
            where user_id = p_user_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20202, 'Пользователь не найден.');
        end;

        if v_sender.user_status <> 'ACTIVE' or v_sender.kyc_verified <> '1' then
            RAISE_APPLICATION_ERROR(-20202, 'Учётная запись клиента не активна или не прошла KYC.');
        end if;

        if p_to_account_id is not null and p_to_account_id = p_from_account_id then
            RAISE_APPLICATION_ERROR(-20205, 'Счёт списания и счёт зачисления не могут совпадать.');
        end if;

        -- Блокируем счета в строгом порядке возрастания account_id для исключения взаимоблокировок
        if p_to_account_id is not null then
            v_first_lock  := least(p_from_account_id, p_to_account_id);
            v_second_lock := greatest(p_from_account_id, p_to_account_id);

            begin
                select * into v_tmp_acc from BankAccounts where account_id = v_first_lock for update wait 5;
                if v_first_lock = p_from_account_id then
                    v_from_acc := v_tmp_acc;
                else
                    v_to_acc := v_tmp_acc;
                end if;

                select * into v_tmp_acc from BankAccounts where account_id = v_second_lock for update wait 5;
                if v_second_lock = p_from_account_id then
                    v_from_acc := v_tmp_acc;
                else
                    v_to_acc := v_tmp_acc;
                end if;
            exception
                when no_data_found then
                    RAISE_APPLICATION_ERROR(-20203, 'Один из указанных счетов не найден.');
            end;
        else
            begin
                select * into v_from_acc from BankAccounts where account_id = p_from_account_id for update wait 5;
            exception
                when no_data_found then
                    RAISE_APPLICATION_ERROR(-20203, 'Счёт списания не найден.');
            end;
        end if;

        if v_from_acc.owner_id <> p_user_id then
            RAISE_APPLICATION_ERROR(-20203, 'Счёт списания не принадлежит текущему клиенту.');
        end if;

        if v_from_acc.account_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20204, 'Счёт списания не активен (' || v_from_acc.account_status || ').');
        end if;

        if v_from_acc.balance - p_amount < -v_from_acc.overdraft_limit then
            RAISE_APPLICATION_ERROR(-20207, 'Недостаточно средств на счёте списания.');
        end if;

        if p_amount > v_from_acc.operation_limit then
            RAISE_APPLICATION_ERROR(-20209, 'Превышен разовый лимит по счёту (' || v_from_acc.operation_limit || ').');
        end if;

        select nvl(sum(amount), 0)
        into v_daily_spent
        from Operations
        where from_account_id = p_from_account_id
          and operation_status = 'COMPLETED'
          and created_at >= trunc(systimestamp)
          and created_at < trunc(systimestamp) + 1;

        if v_daily_spent + p_amount > v_from_acc.daily_limit then
            RAISE_APPLICATION_ERROR(-20213, 'Превышен суточный лимит по счёту (' || v_from_acc.daily_limit || ').');
        end if;

        if p_card_id is not null then
            begin
                select bcd.*, ct.daily_limit, ct.operation_limit
                into v_card.card_id, v_card.account_id, v_card.card_type_code, v_card.issued_by,
                     v_card.card_number_enc, v_card.card_number_hash, v_card.card_last4,
                     v_card.card_holder_name, v_card.payment_system, v_card.expiry_date,
                     v_card.pin_hash, v_card.failed_pin_attempts, v_card.pin_locked_until,
                     v_card.card_status, v_card.issued_at, v_card.closed_at,
                     v_card_daily_lim, v_card_op_lim
                from BankCards bcd
                    join CardTypes ct on ct.card_type_code = bcd.card_type_code
                where bcd.card_id = p_card_id;
            exception
                when no_data_found then
                    RAISE_APPLICATION_ERROR(-20216, 'Банковская карта не найдена.');
            end;

            if v_card.account_id <> p_from_account_id then
                RAISE_APPLICATION_ERROR(-20216, 'Указанная карта не привязана к счёту списания.');
            end if;
            if v_card.card_status <> 'ACTIVE' then
                RAISE_APPLICATION_ERROR(-20217, 'Банковская карта не активна (' || v_card.card_status || ').');
            end if;
            if v_card.expiry_date <= trunc(sysdate) then
                RAISE_APPLICATION_ERROR(-20218, 'Срок действия карты истёк.');
            end if;
            if v_card.pin_locked_until is not null and v_card.pin_locked_until > SYSTIMESTAMP then
                RAISE_APPLICATION_ERROR(-20219, 'Операции по карте временно заморожены.');
            end if;
            if p_amount > v_card_op_lim then
                RAISE_APPLICATION_ERROR(-20214, 'Превышен разовый лимит по типу карты ' || v_card.card_type_code || ' (' || v_card_op_lim || ').');
            end if;

            select nvl(sum(op.amount), 0)
            into v_card_spent
            from Operations op
                join CardOperations cop on cop.operation_id = op.operation_id
            where cop.card_id = p_card_id
              and op.operation_status = 'COMPLETED'
              and op.created_at >= trunc(systimestamp)
              and op.created_at < trunc(systimestamp) + 1;

            if v_card_spent + p_amount > v_card_daily_lim then
                RAISE_APPLICATION_ERROR(-20220, 'Превышен суточный лимит по типу карты ' || v_card.card_type_code || ' (' || v_card_daily_lim || ').');
            end if;
        end if;

        if p_to_account_id is not null then
            if v_to_acc.account_status <> 'ACTIVE' then
                RAISE_APPLICATION_ERROR(-20221, 'Счёт получателя не активен (' || v_to_acc.account_status || ').');
            end if;
            if v_to_acc.currency_code <> v_from_acc.currency_code then
                RAISE_APPLICATION_ERROR(-20206, 'Валюта счёта списания (' || v_from_acc.currency_code || ') не совпадает с валютой получателя (' || v_to_acc.currency_code || ').');
            end if;

            select user_status, kyc_verified
            into v_to_owner_status, v_to_owner_kyc
            from BankUsers
            where user_id = v_to_acc.owner_id;

            if v_to_owner_status <> 'ACTIVE' or v_to_owner_kyc <> '1' then
                RAISE_APPLICATION_ERROR(-20211, 'Получатель средств заблокирован или не прошёл KYC.');
            end if;

            if v_to_acc.balance + p_amount > c_max_balance then
                RAISE_APPLICATION_ERROR(-20208, 'Зачисление приведёт к превышению максимально допустимого баланса счёта получателя.');
            end if;
        end if;

        insert into Operations (
            from_account_id, to_account_id, operation_type, operation_status, amount, description
        ) values (
            p_from_account_id, p_to_account_id, p_operation_type, 'COMPLETED', p_amount, trim(p_description)
        ) returning operation_id into p_operation_id;

        if p_card_id is not null then
            insert into CardOperations (operation_id, card_id)
            values (p_operation_id, p_card_id);
        end if;

        update BankAccounts
        set balance = balance - p_amount
        where account_id = p_from_account_id;

        if p_to_account_id is not null then
            update BankAccounts
            set balance = balance + p_amount
            where account_id = p_to_account_id;
        end if;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_user_id     => p_user_id,
            p_entity_name => 'Operations',
            p_entity_id   => p_operation_id,
            p_details     => p_operation_type || ' на сумму ' || to_char(p_amount, 'FM999999999999990.00') || ' ' || v_from_acc.currency_code
        );

        commit;
    exception
        when others then
            rollback to sp_op;
            pkg_bank_audit.log_event_auto(
                p_action_type => 'INSERT',
                p_user_id     => p_user_id,
                p_entity_name => 'BankAccounts',
                p_entity_id   => p_from_account_id,
                p_details     => 'Отказ ' || p_operation_type || ': ' || sqlerrm
            );
            raise;
    end execute_debit_operation;

    procedure transfer_by_account(
        p_user_id           in number,
        p_from_account_id   in number,
        p_to_account_number in varchar2,
        p_amount            in number,
        p_description       in varchar2 default null,
        p_card_id           in number default null,
        p_operation_id      out number
    ) is
        v_to_account_id number;
    begin
        begin
            select account_id into v_to_account_id
            from BankAccounts
            where account_number = upper(trim(p_to_account_number));
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('INSERT', p_user_id => p_user_id, p_entity_name => 'BankAccounts', p_entity_id => p_from_account_id, p_details => 'Перевод отклонён: счёт получателя не найден');
                RAISE_APPLICATION_ERROR(-20203, 'Счёт получателя с указанным номером не найден.');
        end;

        execute_debit_operation(
            p_user_id         => p_user_id,
            p_from_account_id => p_from_account_id,
            p_to_account_id   => v_to_account_id,
            p_operation_type  => 'TRANSFER',
            p_amount          => p_amount,
            p_description     => p_description,
            p_card_id         => p_card_id,
            p_operation_id    => p_operation_id
        );
    end transfer_by_account;

    procedure transfer_by_phone(
        p_user_id         in number,
        p_from_account_id in number,
        p_recipient_phone in varchar2,
        p_amount          in number,
        p_description     in varchar2 default null,
        p_card_id         in number default null,
        p_operation_id    out number
    ) is
        v_phone             varchar2(32) := trim(p_recipient_phone);
        v_from_currency     char(3 char);
        v_recip_user_id     number;
        v_recip_status      varchar2(20);
        v_recip_kyc         char(1);
        v_to_account_number varchar2(34 char);
    begin
        if v_phone is null or not regexp_like(v_phone, '^\+[0-9]{10,15}$') then
            pkg_bank_audit.log_event_auto('INSERT', p_user_id => p_user_id, p_details => 'Перевод по телефону: некорректный формат номера');
            RAISE_APPLICATION_ERROR(-20210, 'Некорректный формат номера телефона получателя (ожидается + и 10-15 цифр).');
        end if;

        begin
            select user_id, user_status, kyc_verified
            into v_recip_user_id, v_recip_status, v_recip_kyc
            from BankUsers
            where contact_phone = v_phone;
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('INSERT', p_user_id => p_user_id, p_details => 'Перевод по телефону: номер не найден');
                RAISE_APPLICATION_ERROR(-20210, 'Получатель с таким номером телефона не найден.');
        end;

        if v_recip_status <> 'ACTIVE' or v_recip_kyc <> '1' then
            pkg_bank_audit.log_event_auto('INSERT', p_user_id => p_user_id, p_entity_name => 'BankUsers', p_entity_id => v_recip_user_id, p_details => 'Перевод по телефону: получатель не активен (' || v_recip_status || ')');
            RAISE_APPLICATION_ERROR(-20211, 'Получатель заблокирован или не прошёл проверку KYC.');
        end if;

        begin
            select currency_code into v_from_currency
            from BankAccounts
            where account_id = p_from_account_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20203, 'Счёт списания не найден.');
        end;

        begin
            select account_number into v_to_account_number
            from (
                select account_number
                from BankAccounts
                where owner_id = v_recip_user_id
                  and currency_code = v_from_currency
                  and account_status = 'ACTIVE'
                order by case account_type when 'CURRENT' then 1 when 'SAVINGS' then 2 else 3 end, account_id
            )
            where rownum = 1;
        exception
            when no_data_found then
                pkg_bank_audit.log_event_auto('INSERT', p_user_id => p_user_id, p_entity_name => 'BankUsers', p_entity_id => v_recip_user_id, p_details => 'Перевод по телефону: нет счёта в валюте ' || v_from_currency);
                RAISE_APPLICATION_ERROR(-20212, 'У получателя нет активного счёта в валюте ' || v_from_currency || '.');
        end;

        transfer_by_account(
            p_user_id           => p_user_id,
            p_from_account_id   => p_from_account_id,
            p_to_account_number => v_to_account_number,
            p_amount            => p_amount,
            p_description       => nvl(p_description, 'Перевод по номеру телефона'),
            p_card_id           => p_card_id,
            p_operation_id      => p_operation_id
        );
    end transfer_by_phone;

    procedure make_payment(
        p_user_id         in number,
        p_from_account_id in number,
        p_amount          in number,
        p_description     in varchar2,
        p_card_id         in number default null,
        p_operation_id    out number
    ) is
    begin
        execute_debit_operation(
            p_user_id         => p_user_id,
            p_from_account_id => p_from_account_id,
            p_to_account_id   => null,
            p_operation_type  => 'PAYMENT',
            p_amount          => p_amount,
            p_description     => p_description,
            p_card_id         => p_card_id,
            p_operation_id    => p_operation_id
        );
    end make_payment;

    procedure withdraw_cash(
        p_user_id         in number,
        p_from_account_id in number,
        p_amount          in number,
        p_card_id         in number default null,
        p_operation_id    out number
    ) is
    begin
        execute_debit_operation(
            p_user_id         => p_user_id,
            p_from_account_id => p_from_account_id,
            p_to_account_id   => null,
            p_operation_type  => 'WITHDRAWAL',
            p_amount          => p_amount,
            p_description     => 'Снятие наличных',
            p_card_id         => p_card_id,
            p_operation_id    => p_operation_id
        );
    end withdraw_cash;

    procedure get_my_profile(
        p_user_id in number,
        p_cursor  out sys_refcursor
    ) is
    begin
        open p_cursor for
            select bu.user_id,
                   bu.first_name,
                   bu.last_name,
                   bu.father_name,
                   bu.date_of_birth,
                   bu.gender,
                   bu.contact_email,
                   bu.contact_phone,
                   bu.kyc_verified,
                   bu.user_status,
                   bu.registered_at,
                   up.issuing_country,
                   case when up.passport_number_enc is not null
                        then pkg_bank_crypto.mask_passport(pkg_bank_crypto.decrypt_aes256(up.passport_number_enc))
                   end as passport_number_masked,
                   up.expiry_date as passport_expiry_date
            from BankUsers bu
                left join UserPassports up on up.user_id = bu.user_id
            where bu.user_id = p_user_id;
    end get_my_profile;

    procedure get_my_accounts(
        p_user_id in number,
        p_cursor  out sys_refcursor
    ) is
    begin
        open p_cursor for
            select account_id, account_number, currency_code, account_type,
                   account_status, balance, overdraft_limit, annual_interest_rate,
                   daily_limit, operation_limit, opened_at, closed_at
            from BankAccounts
            where owner_id = p_user_id
            order by opened_at desc;
    end get_my_accounts;

    procedure get_my_cards(
        p_user_id in number,
        p_cursor  out sys_refcursor
    ) is
    begin
        open p_cursor for
            select cm.card_id, cm.account_id, cm.account_number, cm.currency_code,
                   cm.card_type_code, cm.card_type_name, cm.card_daily_limit,
                   cm.card_operation_limit, cm.card_masked, cm.card_holder_name,
                   cm.payment_system, cm.expiry_date, cm.card_status, cm.issued_at
            from v_cards_masked cm
                join BankAccounts ba on ba.account_id = cm.account_id
            where ba.owner_id = p_user_id
            order by cm.issued_at desc;
    end get_my_cards;

    procedure get_account_statement(
        p_user_id    in number,
        p_account_id in number,
        p_from_date  in timestamp,
        p_to_date    in timestamp,
        p_cursor     out sys_refcursor
    ) is
        v_owner_id number;
    begin
        begin
            select owner_id into v_owner_id
            from BankAccounts
            where account_id = p_account_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20203, 'Счёт не найден.');
        end;

        if v_owner_id <> p_user_id then
            RAISE_APPLICATION_ERROR(-20203, 'Доступ к выписке по чужому счёту запрещён.');
        end if;

        open p_cursor for
            select operation_id, direction, operation_type, operation_status,
                   amount, currency_code, counterparty_account_id, description, created_at
            from v_account_history
            where account_id = p_account_id
              and created_at >= p_from_date
              and created_at < p_to_date
            order by created_at desc, operation_id desc;
    end get_account_statement;

    procedure export_my_statement_json(
        p_user_id    in number,
        p_account_id in number,
        p_from_date  in timestamp,
        p_to_date    in timestamp,
        p_json       out clob
    ) is
        v_owner_id number;
    begin
        begin
            select owner_id into v_owner_id
            from BankAccounts
            where account_id = p_account_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20203, 'Счёт не найден.');
        end;

        if v_owner_id <> p_user_id then
            RAISE_APPLICATION_ERROR(-20203, 'Экспорт выписки по чужому счёту запрещён.');
        end if;

        select nvl(
            JSON_ARRAYAGG(
                JSON_OBJECT(
                    'operationId'           value operation_id,
                    'direction'             value direction,
                    'operationType'         value operation_type,
                    'status'                value operation_status,
                    'amount'                value amount,
                    'currency'              value currency_code,
                    'counterpartyAccountId' value counterparty_account_id,
                    'description'           value description,
                    'createdAt'             value to_char(created_at, 'YYYY-MM-DD"T"HH24:MI:SS.FF3')
                )
                order by created_at desc, operation_id desc
                returning clob
            ),
            to_clob('[]')
        )
        into p_json
        from v_account_history
        where account_id = p_account_id
          and created_at >= p_from_date
          and created_at < p_to_date;
    end export_my_statement_json;
end pkg_bank_client_api;
/


-- =============================================================================
-- 5. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_employee_api (рядовой сотрудник: счета и карты)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_employee_api
    authid definer
as
    procedure open_account(
        p_employee_id          in number,
        p_owner_id             in number,
        p_currency_code        in char,
        p_account_type         in varchar2,
        p_daily_limit          in number,
        p_operation_limit      in number,
        p_overdraft_limit      in number default 0,
        p_annual_interest_rate in number default 0,
        p_account_id           out number,
        p_account_number       out varchar2
    );

    procedure issue_card(
        p_employee_id      in number,
        p_account_id       in number,
        p_card_type_code   in varchar2,
        p_card_number      in varchar2,
        p_card_holder_name in varchar2,
        p_payment_system   in varchar2,
        p_pin              in char,
        p_card_id          out number
    );

    procedure set_card_status(
        p_employee_id in number,
        p_card_id     in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    );

    procedure get_client_info_masked(
        p_employee_id in number,
        p_user_id     in number,
        p_cursor      out sys_refcursor
    );

    procedure get_account_limits_info(
        p_employee_id in number,
        p_account_id  in number,
        p_cursor      out sys_refcursor
    );

    procedure get_account_cards(
        p_employee_id in number,
        p_account_id  in number,
        p_cursor      out sys_refcursor
    );

    procedure get_account_operations(
        p_employee_id in number,
        p_account_id  in number,
        p_from_date   in timestamp default null,
        p_to_date     in timestamp default null,
        p_cursor      out sys_refcursor
    );
end pkg_bank_employee_api;
/

CREATE or REPLACE Package Body pkg_bank_employee_api
as
    procedure require_active_employee(p_employee_id in number) is
        v_status varchar2(20);
    begin
        select employee_status into v_status
        from Employees
        where employee_id = p_employee_id;

        if v_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20301, 'Учётная запись сотрудника не активна.');
        end if;
    exception
        when no_data_found then
            RAISE_APPLICATION_ERROR(-20301, 'Сотрудник не найден.');
    end require_active_employee;

    procedure open_account(
        p_employee_id          in number,
        p_owner_id             in number,
        p_currency_code        in char,
        p_account_type         in varchar2,
        p_daily_limit          in number,
        p_operation_limit      in number,
        p_overdraft_limit      in number default 0,
        p_annual_interest_rate in number default 0,
        p_account_id           out number,
        p_account_number       out varchar2
    ) is
        v_user_status varchar2(20);
        v_kyc         char(1);
        v_seq_val     number;
    begin
        require_active_employee(p_employee_id);

        begin
            select user_status, kyc_verified
            into v_user_status, v_kyc
            from BankUsers
            where user_id = p_owner_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20302, 'Клиент не найден.');
        end;

        if v_user_status <> 'ACTIVE' or v_kyc <> '1' then
            RAISE_APPLICATION_ERROR(-20302, 'Открытие счёта возможно только для активного клиента с пройденным KYC.');
        end if;

        v_seq_val        := seq_iban_account_no.nextval;
        p_account_number := 'BY13BNKB3012' || lpad(to_char(v_seq_val), 16, '0');

        insert into BankAccounts (
            owner_id, currency_code, opened_by, account_number, account_type,
            overdraft_limit, annual_interest_rate, daily_limit, operation_limit
        ) values (
            p_owner_id, upper(trim(p_currency_code)), p_employee_id, p_account_number, upper(trim(p_account_type)),
            p_overdraft_limit, p_annual_interest_rate, p_daily_limit, p_operation_limit
        ) returning account_id into p_account_id;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_employee_id => p_employee_id,
            p_entity_name => 'BankAccounts',
            p_entity_id   => p_account_id,
            p_details     => 'Открыт счёт ' || p_account_number
        );
        commit;
    end open_account;

    procedure issue_card(
        p_employee_id      in number,
        p_account_id       in number,
        p_card_type_code   in varchar2,
        p_card_number      in varchar2,
        p_card_holder_name in varchar2,
        p_payment_system   in varchar2,
        p_pin              in char,
        p_card_id          out number
    ) is
        v_acc_status varchar2(20);
        v_pan        varchar2(32) := regexp_replace(p_card_number, '\s+', '');
        v_pan_hash   raw(32);
        v_pin_hash   raw(32);
    begin
        require_active_employee(p_employee_id);

        if not regexp_like(v_pan, '^[0-9]{16}$') then
            RAISE_APPLICATION_ERROR(-20303, 'Номер карты должен содержать ровно 16 цифр.');
        end if;
        if not regexp_like(trim(p_pin), '^[0-9]{4}$') then
            RAISE_APPLICATION_ERROR(-20304, 'PIN-код должен состоять из 4 цифр.');
        end if;

        begin
            select account_status into v_acc_status
            from BankAccounts
            where account_id = p_account_id;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20305, 'Счёт не найден.');
        end;

        if v_acc_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20305, 'Выпуск карты возможен только для активного счёта.');
        end if;

        v_pan_hash := pkg_bank_crypto.compute_hmac(v_pan);
        v_pin_hash := pkg_bank_crypto.compute_hmac(RAWTOHEX(v_pan_hash) || ':' || trim(p_pin));

        insert into BankCards (
            account_id, card_type_code, issued_by,
            card_number_enc, card_number_hash, card_last4,
            card_holder_name, payment_system, expiry_date, pin_hash
        ) values (
            p_account_id, upper(trim(p_card_type_code)), p_employee_id,
            pkg_bank_crypto.encrypt_aes256(v_pan), v_pan_hash, substr(v_pan, -4),
            upper(trim(p_card_holder_name)), upper(trim(p_payment_system)),
            add_months(trunc(sysdate, 'MM'), 36), v_pin_hash
        ) returning card_id into p_card_id;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_employee_id => p_employee_id,
            p_entity_name => 'BankCards',
            p_entity_id   => p_card_id,
            p_details     => 'Выпущена карта **** ' || substr(v_pan, -4)
        );
        commit;
    end issue_card;

    procedure set_card_status(
        p_employee_id in number,
        p_card_id     in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    ) is
        v_old_status varchar2(20);
        v_status     varchar2(20) := upper(trim(p_new_status));
    begin
        require_active_employee(p_employee_id);

        if v_status not in ('ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED') then
            RAISE_APPLICATION_ERROR(-20306, 'Недопустимый целевой статус карты.');
        end if;

        begin
            select card_status into v_old_status
            from BankCards
            where card_id = p_card_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20306, 'Карта не найдена.');
        end;

        if v_old_status = 'CLOSED' then
            RAISE_APPLICATION_ERROR(-20306, 'Закрытая карта не может быть открыта повторно.');
        end if;

        update BankCards
        set card_status         = v_status,
            closed_at           = case when v_status = 'CLOSED' then SYSTIMESTAMP else null end,
            failed_pin_attempts = case when v_status = 'ACTIVE' then 0 else failed_pin_attempts end,
            pin_locked_until    = case when v_status = 'ACTIVE' then null else pin_locked_until end
        where card_id = p_card_id;

        pkg_bank_audit.log_event(
            p_action_type => case v_status when 'FROZEN' then 'FREEZE' when 'BLOCKED' then 'BLOCK' when 'ACTIVE' then 'UNBLOCK' else 'UPDATE' end,
            p_employee_id => p_employee_id,
            p_entity_name => 'BankCards',
            p_entity_id   => p_card_id,
            p_details     => 'Статус карты: ' || v_old_status || ' -> ' || v_status || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end set_card_status;

    procedure get_client_info_masked(
        p_employee_id in number,
        p_user_id     in number,
        p_cursor      out sys_refcursor
    ) is
    begin
        require_active_employee(p_employee_id);
        open p_cursor for
            select user_id, full_name_masked, email_masked, phone_masked,
                   kyc_verified, user_status, registered_at
            from v_clients_masked
            where user_id = p_user_id;
    end get_client_info_masked;

    procedure get_account_limits_info(
        p_employee_id in number,
        p_account_id  in number,
        p_cursor      out sys_refcursor
    ) is
    begin
        require_active_employee(p_employee_id);
        open p_cursor for
            select ba.account_id,
                   ba.account_number,
                   ba.currency_code,
                   ba.account_status,
                   ba.balance,
                   ba.overdraft_limit,
                   ba.operation_limit,
                   ba.daily_limit,
                   nvl((
                       select sum(op.amount)
                       from Operations op
                       where op.from_account_id = ba.account_id
                         and op.operation_status = 'COMPLETED'
                         and op.created_at >= trunc(systimestamp)
                         and op.created_at < trunc(systimestamp) + 1
                   ), 0) as spent_today,
                   ba.daily_limit - nvl((
                       select sum(op.amount)
                       from Operations op
                       where op.from_account_id = ba.account_id
                         and op.operation_status = 'COMPLETED'
                         and op.created_at >= trunc(systimestamp)
                         and op.created_at < trunc(systimestamp) + 1
                   ), 0) as remaining_daily_limit
            from BankAccounts ba
            where ba.account_id = p_account_id;
    end get_account_limits_info;

    procedure get_account_cards(
        p_employee_id in number,
        p_account_id  in number,
        p_cursor      out sys_refcursor
    ) is
    begin
        require_active_employee(p_employee_id);
        open p_cursor for
            select card_id, account_id, account_number, card_type_code, card_type_name,
                   card_daily_limit, card_operation_limit, card_masked,
                   card_holder_name, payment_system, expiry_date, card_status, issued_at
            from v_cards_masked
            where account_id = p_account_id
            order by issued_at desc;
    end get_account_cards;

    procedure get_account_operations(
        p_employee_id in number,
        p_account_id  in number,
        p_from_date   in timestamp default null,
        p_to_date     in timestamp default null,
        p_cursor      out sys_refcursor
    ) is
        v_cnt number;
    begin
        require_active_employee(p_employee_id);

        select count(*)
        into v_cnt
        from BankAccounts
        where account_id = p_account_id;

        if v_cnt = 0 then
            RAISE_APPLICATION_ERROR(-20303, 'Счёт не найден.');
        end if;

        if p_from_date is not null and p_to_date is not null and p_from_date >= p_to_date then
            RAISE_APPLICATION_ERROR(-20309, 'Некорректный период выборки операций.');
        end if;

        open p_cursor for
            select operation_id, direction, operation_type, operation_status,
                   amount, currency_code, counterparty_account_id, description, created_at
            from v_account_history
            where account_id = p_account_id
              and (p_from_date is null or created_at >= p_from_date)
              and (p_to_date is null or created_at < p_to_date)
            order by created_at desc, operation_id desc;
    end get_account_operations;
end pkg_bank_employee_api;
/


-- =============================================================================
-- 6. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_senior_emp_api (старший сотрудник: KYC, бан, пополнение)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_senior_emp_api
    authid definer
as
    procedure verify_client_kyc(
        p_employee_id in number,
        p_user_id     in number
    );

    procedure set_client_status(
        p_employee_id in number,
        p_user_id     in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    );

    procedure deposit_cash(
        p_employee_id  in number,
        p_account_id   in number,
        p_amount       in number,
        p_description  in varchar2 default 'Пополнение счёта в кассе',
        p_operation_id out number
    );

    procedure update_account_limits(
        p_employee_id     in number,
        p_account_id      in number,
        p_daily_limit     in number,
        p_operation_limit in number
    );

    procedure set_account_status(
        p_employee_id in number,
        p_account_id  in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    );

    procedure close_account(
        p_employee_id in number,
        p_account_id  in number,
        p_reason      in varchar2 default null
    );
end pkg_bank_senior_emp_api;
/

CREATE or REPLACE Package Body pkg_bank_senior_emp_api
as
    c_max_balance constant number(17, 2) := 999999999999999.99;

    procedure require_active_employee(p_employee_id in number) is
        v_status varchar2(20);
    begin
        select employee_status into v_status
        from Employees
        where employee_id = p_employee_id;

        if v_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20301, 'Учётная запись сотрудника не активна.');
        end if;
    exception
        when no_data_found then
            RAISE_APPLICATION_ERROR(-20301, 'Сотрудник не найден.');
    end require_active_employee;

    procedure verify_client_kyc(
        p_employee_id in number,
        p_user_id     in number
    ) is
        v_status varchar2(20);
    begin
        require_active_employee(p_employee_id);

        begin
            select user_status into v_status
            from BankUsers
            where user_id = p_user_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20302, 'Клиент не найден.');
        end;

        if v_status = 'CLOSED' then
            RAISE_APPLICATION_ERROR(-20302, 'Нельзя подтвердить KYC закрытого клиента.');
        end if;

        update BankUsers
        set kyc_verified = '1',
            user_status  = case when user_status = 'PENDING' then 'ACTIVE' else user_status end
        where user_id = p_user_id;

        pkg_bank_audit.log_event(
            p_action_type => 'UPDATE',
            p_employee_id => p_employee_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_details     => 'Подтверждён KYC клиента'
        );
        commit;
    end verify_client_kyc;

    procedure set_client_status(
        p_employee_id in number,
        p_user_id     in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    ) is
        v_old_status varchar2(20);
        v_kyc        char(1);
        v_status     varchar2(20) := upper(trim(p_new_status));
    begin
        require_active_employee(p_employee_id);

        if v_status not in ('ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED') then
            RAISE_APPLICATION_ERROR(-20307, 'Недопустимый статус клиента.');
        end if;

        begin
            select user_status, kyc_verified
            into v_old_status, v_kyc
            from BankUsers
            where user_id = p_user_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20302, 'Клиент не найден.');
        end;

        if v_status = 'ACTIVE' and v_kyc <> '1' then
            RAISE_APPLICATION_ERROR(-20307, 'Нельзя активировать клиента без подтверждённого KYC.');
        end if;

        update BankUsers
        set user_status           = v_status,
            failed_login_attempts = case when v_status = 'ACTIVE' then 0 else failed_login_attempts end,
            login_locked_until    = case when v_status = 'ACTIVE' then null else login_locked_until end
        where user_id = p_user_id;

        pkg_bank_audit.log_event(
            p_action_type => case v_status when 'FROZEN' then 'FREEZE' when 'BLOCKED' then 'BLOCK' when 'ACTIVE' then 'UNBLOCK' else 'UPDATE' end,
            p_employee_id => p_employee_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_details     => 'Статус клиента: ' || v_old_status || ' -> ' || v_status || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end set_client_status;

    procedure deposit_cash(
        p_employee_id  in number,
        p_account_id   in number,
        p_amount       in number,
        p_description  in varchar2 default 'Пополнение счёта в кассе',
        p_operation_id out number
    ) is
        v_acc          BankAccounts%rowtype;
        v_owner_status varchar2(20);
    begin
        require_active_employee(p_employee_id);

        if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount, 2) then
            RAISE_APPLICATION_ERROR(-20201, 'Сумма пополнения должна быть положительной (до 2 знаков).');
        end if;

        begin
            select * into v_acc
            from BankAccounts
            where account_id = p_account_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20305, 'Счёт не найден.');
        end;

        if v_acc.account_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20308, 'Пополнение возможно только для активного счёта.');
        end if;

        select user_status into v_owner_status
        from BankUsers
        where user_id = v_acc.owner_id;

        if v_owner_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20308, 'Нельзя пополнить счёт заблокированного или неактивного клиента.');
        end if;

        if v_acc.balance + p_amount > c_max_balance then
            RAISE_APPLICATION_ERROR(-20208, 'Превышен максимально допустимый баланс счёта.');
        end if;

        insert into Operations (
            from_account_id, to_account_id, operation_type, operation_status, amount, description
        ) values (
            null, p_account_id, 'DEPOSIT', 'COMPLETED', p_amount, nvl(trim(p_description), 'Пополнение счёта в кассе')
        ) returning operation_id into p_operation_id;

        update BankAccounts
        set balance = balance + p_amount
        where account_id = p_account_id;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_employee_id => p_employee_id,
            p_entity_name => 'Operations',
            p_entity_id   => p_operation_id,
            p_details     => 'Пополнение счёта ' || v_acc.account_number || ' на ' || to_char(p_amount, 'FM999999999999990.00') || ' ' || v_acc.currency_code
        );
        commit;
    end deposit_cash;

    procedure update_account_limits(
        p_employee_id     in number,
        p_account_id      in number,
        p_daily_limit     in number,
        p_operation_limit in number
    ) is
        v_status varchar2(20);
    begin
        require_active_employee(p_employee_id);

        if p_operation_limit <= 0 or p_daily_limit < p_operation_limit then
            RAISE_APPLICATION_ERROR(-20309, 'Лимиты должны удовлетворять: daily_limit >= operation_limit > 0.');
        end if;

        begin
            select account_status into v_status
            from BankAccounts
            where account_id = p_account_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20305, 'Счёт не найден.');
        end;

        if v_status = 'CLOSED' then
            RAISE_APPLICATION_ERROR(-20309, 'Нельзя менять лимиты закрытого счёта.');
        end if;

        update BankAccounts
        set daily_limit     = p_daily_limit,
            operation_limit = p_operation_limit
        where account_id = p_account_id;

        pkg_bank_audit.log_event(
            p_action_type => 'UPDATE',
            p_employee_id => p_employee_id,
            p_entity_name => 'BankAccounts',
            p_entity_id   => p_account_id,
            p_details     => 'Новые лимиты: operation=' || p_operation_limit || ', daily=' || p_daily_limit
        );
        commit;
    end update_account_limits;

    procedure set_account_status(
        p_employee_id in number,
        p_account_id  in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    ) is
        v_old_status varchar2(20);
        v_status     varchar2(20) := upper(trim(p_new_status));
    begin
        require_active_employee(p_employee_id);

        if v_status = 'CLOSED' then
            close_account(p_employee_id, p_account_id, p_reason);
            return;
        end if;

        if v_status not in ('ACTIVE', 'FROZEN', 'BLOCKED') then
            RAISE_APPLICATION_ERROR(-20309, 'Недопустимый статус счёта.');
        end if;

        begin
            select account_status into v_old_status
            from BankAccounts
            where account_id = p_account_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20305, 'Счёт не найден.');
        end;

        if v_old_status = 'CLOSED' then
            RAISE_APPLICATION_ERROR(-20309, 'Закрытый счёт нельзя открыть повторно.');
        end if;

        update BankAccounts
        set account_status = v_status
        where account_id = p_account_id;

        pkg_bank_audit.log_event(
            p_action_type => case v_status when 'FROZEN' then 'FREEZE' when 'BLOCKED' then 'BLOCK' else 'UNBLOCK' end,
            p_employee_id => p_employee_id,
            p_entity_name => 'BankAccounts',
            p_entity_id   => p_account_id,
            p_details     => 'Статус счёта: ' || v_old_status || ' -> ' || v_status || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end set_account_status;

    procedure close_account(
        p_employee_id in number,
        p_account_id  in number,
        p_reason      in varchar2 default null
    ) is
        v_acc          BankAccounts%rowtype;
        v_active_cards number;
    begin
        require_active_employee(p_employee_id);

        begin
            select * into v_acc
            from BankAccounts
            where account_id = p_account_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20305, 'Счёт не найден.');
        end;

        if v_acc.account_status = 'CLOSED' then
            RAISE_APPLICATION_ERROR(-20309, 'Счёт уже закрыт.');
        end if;

        if v_acc.balance <> 0 then
            RAISE_APPLICATION_ERROR(-20310, 'Нельзя закрыть счёт с ненулевым балансом (' || v_acc.balance || ').');
        end if;

        select count(*) into v_active_cards
        from BankCards
        where account_id = p_account_id
          and card_status not in ('CLOSED', 'EXPIRED');

        if v_active_cards > 0 then
            RAISE_APPLICATION_ERROR(-20311, 'Нельзя закрыть счёт, пока к нему привязаны незакрытые карты.');
        end if;

        update BankAccounts
        set account_status = 'CLOSED',
            closed_at      = SYSTIMESTAMP
        where account_id = p_account_id;

        pkg_bank_audit.log_event(
            p_action_type => 'UPDATE',
            p_employee_id => p_employee_id,
            p_entity_name => 'BankAccounts',
            p_entity_id   => p_account_id,
            p_details     => 'Счёт закрыт' || case when p_reason is not null then ': ' || p_reason end
        );
        commit;
    end close_account;
end pkg_bank_senior_emp_api;
/


-- =============================================================================
-- 7. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_admin_api (персонал, блокировки, отчёты)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_admin_api
    authid definer
as
    procedure create_employee(
        p_admin_id      in number,
        p_first_name    in varchar2,
        p_last_name     in varchar2,
        p_father_name   in varchar2 default null,
        p_position_name in varchar2,
        p_email         in varchar2,
        p_phone         in varchar2,
        p_password      in varchar2,
        p_employee_id   out number
    );

    procedure update_employee_position(
        p_admin_id      in number,
        p_employee_id   in number,
        p_position_name in varchar2
    );

    procedure set_employee_status(
        p_admin_id    in number,
        p_employee_id in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    );

    procedure set_client_status(
        p_admin_id   in number,
        p_user_id    in number,
        p_new_status in varchar2,
        p_reason     in varchar2 default null
    );

    procedure update_client_profile(
        p_admin_id    in number,
        p_user_id     in number,
        p_first_name  in varchar2 default null,
        p_last_name   in varchar2 default null,
        p_father_name in varchar2 default null,
        p_email       in varchar2 default null,
        p_phone       in varchar2 default null,
        p_reason      in varchar2 default null
    );

    procedure get_clients_report(p_admin_id in number, p_cursor out sys_refcursor);
    procedure get_accounts_report(p_admin_id in number, p_cursor out sys_refcursor);
    procedure get_operations_report(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_cursor    out sys_refcursor
    );
    procedure get_balance_control_report(p_admin_id in number, p_cursor out sys_refcursor);
    procedure get_audit_log_report(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_cursor    out sys_refcursor
    );
    procedure get_storage_stats(p_admin_id in number, p_cursor out sys_refcursor);
end pkg_bank_admin_api;
/

CREATE or REPLACE Package Body pkg_bank_admin_api
as
    procedure require_active_admin(p_admin_id in number) is
        v_status varchar2(20);
    begin
        select admin_status into v_status
        from Administrators
        where admin_id = p_admin_id;

        if v_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20401, 'Учётная запись администратора заблокирована.');
        end if;
    exception
        when no_data_found then
            RAISE_APPLICATION_ERROR(-20401, 'Администратор не найден.');
    end require_active_admin;

    procedure create_employee(
        p_admin_id      in number,
        p_first_name    in varchar2,
        p_last_name     in varchar2,
        p_father_name   in varchar2 default null,
        p_position_name in varchar2,
        p_email         in varchar2,
        p_phone         in varchar2,
        p_password      in varchar2,
        p_employee_id   out number
    ) is
        v_salt raw(16) := DBMS_CRYPTO.RANDOMBYTES(16);
        v_hash raw(32);
    begin
        require_active_admin(p_admin_id);

        if p_password is null or length(p_password) < 8 then
            RAISE_APPLICATION_ERROR(-20402, 'Пароль сотрудника должен быть не короче 8 символов.');
        end if;

        v_hash := pkg_bank_crypto.hash_staff_password(p_password, v_salt);

        insert into Employees (
            first_name, last_name, father_name, position_name,
            contact_email, contact_phone, password_hash, password_salt
        ) values (
            trim(p_first_name), trim(p_last_name), trim(p_father_name), trim(p_position_name),
            lower(trim(p_email)), trim(p_phone), v_hash, v_salt
        ) returning employee_id into p_employee_id;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Employees',
            p_entity_id   => p_employee_id,
            p_details     => 'Создан сотрудник: ' || trim(p_position_name)
        );
        commit;
    end create_employee;

    procedure update_employee_position(
        p_admin_id      in number,
        p_employee_id   in number,
        p_position_name in varchar2
    ) is
    begin
        require_active_admin(p_admin_id);

        update Employees
        set position_name = trim(p_position_name)
        where employee_id = p_employee_id;

        if sql%rowcount = 0 then
            RAISE_APPLICATION_ERROR(-20403, 'Сотрудник не найден.');
        end if;

        pkg_bank_audit.log_event(
            p_action_type => 'UPDATE',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Employees',
            p_entity_id   => p_employee_id,
            p_details     => 'Изменена должность: ' || trim(p_position_name)
        );
        commit;
    end update_employee_position;

    procedure set_employee_status(
        p_admin_id    in number,
        p_employee_id in number,
        p_new_status  in varchar2,
        p_reason      in varchar2 default null
    ) is
        v_status varchar2(20) := upper(trim(p_new_status));
    begin
        require_active_admin(p_admin_id);

        if v_status not in ('ACTIVE', 'ON_LEAVE', 'DISMISSED') then
            RAISE_APPLICATION_ERROR(-20404, 'Недопустимый статус сотрудника.');
        end if;

        update Employees
        set employee_status       = v_status,
            failed_login_attempts = case when v_status = 'ACTIVE' then 0 else failed_login_attempts end,
            login_locked_until    = case when v_status = 'ACTIVE' then null else login_locked_until end
        where employee_id = p_employee_id;

        if sql%rowcount = 0 then
            RAISE_APPLICATION_ERROR(-20403, 'Сотрудник не найден.');
        end if;

        pkg_bank_audit.log_event(
            p_action_type => case when v_status = 'DISMISSED' then 'BLOCK' when v_status = 'ACTIVE' then 'UNBLOCK' else 'UPDATE' end,
            p_admin_id    => p_admin_id,
            p_entity_name => 'Employees',
            p_entity_id   => p_employee_id,
            p_details     => 'Статус сотрудника -> ' || v_status || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end set_employee_status;

    procedure set_client_status(
        p_admin_id   in number,
        p_user_id    in number,
        p_new_status in varchar2,
        p_reason     in varchar2 default null
    ) is
        v_old_status varchar2(20);
        v_kyc        char(1);
        v_status     varchar2(20) := upper(trim(p_new_status));
    begin
        require_active_admin(p_admin_id);

        if v_status not in ('ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED') then
            RAISE_APPLICATION_ERROR(-20405, 'Недопустимый статус клиента.');
        end if;

        begin
            select user_status, kyc_verified
            into v_old_status, v_kyc
            from BankUsers
            where user_id = p_user_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20302, 'Клиент не найден.');
        end;

        if v_status = 'ACTIVE' and v_kyc <> '1' then
            RAISE_APPLICATION_ERROR(-20405, 'Нельзя активировать клиента без KYC.');
        end if;

        update BankUsers
        set user_status           = v_status,
            failed_login_attempts = case when v_status = 'ACTIVE' then 0 else failed_login_attempts end,
            login_locked_until    = case when v_status = 'ACTIVE' then null else login_locked_until end
        where user_id = p_user_id;

        pkg_bank_audit.log_event(
            p_action_type => case v_status when 'FROZEN' then 'FREEZE' when 'BLOCKED' then 'BLOCK' when 'ACTIVE' then 'UNBLOCK' else 'UPDATE' end,
            p_admin_id    => p_admin_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_details     => 'Админ: статус ' || v_old_status || ' -> ' || v_status || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end set_client_status;

    procedure update_client_profile(
        p_admin_id    in number,
        p_user_id     in number,
        p_first_name  in varchar2 default null,
        p_last_name   in varchar2 default null,
        p_father_name in varchar2 default null,
        p_email       in varchar2 default null,
        p_phone       in varchar2 default null,
        p_reason      in varchar2 default null
    ) is
        v_old_first  BankUsers.first_name%type;
        v_old_last   BankUsers.last_name%type;
        v_old_father BankUsers.father_name%type;
        v_old_email  BankUsers.contact_email%type;
        v_old_phone  BankUsers.contact_phone%type;

        v_new_first  BankUsers.first_name%type;
        v_new_last   BankUsers.last_name%type;
        v_new_father BankUsers.father_name%type;
        v_new_email  BankUsers.contact_email%type;
        v_new_phone  BankUsers.contact_phone%type;
    begin
        require_active_admin(p_admin_id);

        if p_first_name is null and p_last_name is null and p_father_name is null
           and p_email is null and p_phone is null then
            RAISE_APPLICATION_ERROR(-20406, 'Не переданы поля для обновления профиля клиента.');
        end if;

        begin
            select first_name, last_name, father_name, contact_email, contact_phone
            into v_old_first, v_old_last, v_old_father, v_old_email, v_old_phone
            from BankUsers
            where user_id = p_user_id
            for update wait 5;
        exception
            when no_data_found then
                RAISE_APPLICATION_ERROR(-20302, 'Клиент не найден.');
        end;

        v_new_first  := nvl(trim(p_first_name), v_old_first);
        v_new_last   := nvl(trim(p_last_name), v_old_last);
        v_new_father := case when p_father_name is not null then trim(p_father_name) else v_old_father end;
        v_new_email  := nvl(lower(trim(p_email)), v_old_email);
        v_new_phone  := nvl(trim(p_phone), v_old_phone);

        if p_email is not null and (v_new_email is null or v_new_email not like '_%@_%._%') then
            RAISE_APPLICATION_ERROR(-20406, 'Некорректный формат e-mail.');
        end if;

        if p_phone is not null and (v_new_phone is null or not regexp_like(v_new_phone, '^\+[0-9]{10,15}$')) then
            RAISE_APPLICATION_ERROR(-20406, 'Некорректный формат номера телефона.');
        end if;

        begin
            update BankUsers
            set first_name    = v_new_first,
                last_name     = v_new_last,
                father_name   = v_new_father,
                contact_email = v_new_email,
                contact_phone = v_new_phone
            where user_id = p_user_id;
        exception
            when dup_val_on_index then
                RAISE_APPLICATION_ERROR(-20407, 'Указанный e-mail или телефон уже используется другим клиентом.');
        end;

        pkg_bank_audit.log_event(
            p_action_type => 'UPDATE',
            p_admin_id    => p_admin_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_user_id,
            p_details     => 'Обновление профиля клиента' || case when p_reason is not null then '. ' || p_reason end
        );
        commit;
    end update_client_profile;

    procedure get_clients_report(p_admin_id in number, p_cursor out sys_refcursor) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select user_id, full_name_masked, email_masked, phone_masked,
                   kyc_verified, user_status, registered_at
            from v_clients_masked
            order by user_id;
    end get_clients_report;

    procedure get_accounts_report(p_admin_id in number, p_cursor out sys_refcursor) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select account_id, owner_name_masked, account_number, currency_code,
                   account_type, account_status, balance, overdraft_limit,
                   daily_limit, operation_limit, active_cards_count, opened_at
            from v_account_summary
            order by account_id;
    end get_accounts_report;

    procedure get_operations_report(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_cursor    out sys_refcursor
    ) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select op.operation_id,
                   op.created_at,
                   op.operation_type,
                   op.operation_status,
                   op.amount,
                   coalesce(ba_from.currency_code, ba_to.currency_code) as currency_code,
                   ba_from.account_number as from_account_number,
                   ba_to.account_number as to_account_number,
                   op.description
            from Operations op
                left join BankAccounts ba_from on ba_from.account_id = op.from_account_id
                left join BankAccounts ba_to   on ba_to.account_id   = op.to_account_id
            where op.created_at >= p_from_date
              and op.created_at < p_to_date
            order by op.created_at desc, op.operation_id desc;
    end get_operations_report;

    procedure get_balance_control_report(p_admin_id in number, p_cursor out sys_refcursor) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select account_id, account_number, currency_code,
                   current_balance, calculated_balance, balance_diff
            from v_balance_control
            order by abs(balance_diff) desc, account_id;
    end get_balance_control_report;

    procedure get_audit_log_report(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_cursor    out sys_refcursor
    ) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select log_id, user_id, employee_id, admin_id, action_type,
                   entity_name, entity_id, action_timestamp, ip_address, details
            from AuditLog
            where action_timestamp >= p_from_date
              and action_timestamp < p_to_date
            order by action_timestamp desc, log_id desc;
    end get_audit_log_report;

    procedure get_storage_stats(p_admin_id in number, p_cursor out sys_refcursor) is
    begin
        require_active_admin(p_admin_id);
        open p_cursor for
            select tablespace_name, segment_type, segments_count,
                   total_extents, total_blocks, size_kb
            from v_storage_stats
            order by tablespace_name, segment_type;
    end get_storage_stats;
end pkg_bank_admin_api;
/


-- =============================================================================
-- 8. ПУБЛИЧНЫЙ ПАКЕТ: pkg_bank_json_api (импорт и экспорт JSON + файлы BANK_JSON_DIR)
-- =============================================================================
CREATE or REPLACE Package pkg_bank_json_api
    authid definer
as
    procedure export_clients_json(
        p_admin_id in number,
        p_json     out clob
    );

    procedure export_operations_json(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_json      out clob
    );

    procedure export_json_to_file(
        p_admin_id in number,
        p_filename in varchar2,
        p_json     in clob
    );

    procedure import_json_from_file(
        p_admin_id in number,
        p_filename in varchar2,
        p_json     out clob
    );

    procedure import_currencies_json(
        p_admin_id       in number,
        p_json           in clob,
        p_imported_count out number
    );

    procedure import_card_types_json(
        p_admin_id       in number,
        p_json           in clob,
        p_imported_count out number
    );

    procedure import_operations_json(
        p_admin_id        in number,
        p_json            in clob,
        p_processed_count out number
    );
end pkg_bank_json_api;
/

CREATE or REPLACE Package Body pkg_bank_json_api
as
    procedure require_active_admin(p_admin_id in number) is
        v_status varchar2(20);
    begin
        select admin_status into v_status
        from Administrators
        where admin_id = p_admin_id;

        if v_status <> 'ACTIVE' then
            RAISE_APPLICATION_ERROR(-20401, 'Учётная запись администратора заблокирована.');
        end if;
    exception
        when no_data_found then
            RAISE_APPLICATION_ERROR(-20401, 'Администратор не найден.');
    end require_active_admin;

    procedure validate_json_text(p_json in clob) is
        v_valid number;
    begin
        if p_json is null then
            RAISE_APPLICATION_ERROR(-20501, 'Пустой JSON-документ.');
        end if;
        select case when p_json is json then 1 else 0 end into v_valid from dual;
        if v_valid = 0 then
            RAISE_APPLICATION_ERROR(-20501, 'Некорректный синтаксис JSON.');
        end if;
    end validate_json_text;

    procedure validate_filename(p_filename in varchar2) is
    begin
        if p_filename is null
           or instr(p_filename, '..') > 0
           or not regexp_like(p_filename, '^[A-Za-z0-9_.-]+\.json$')
        then
            RAISE_APPLICATION_ERROR(-20502, 'Недопустимое имя файла JSON.');
        end if;
    end validate_filename;

    procedure export_clients_json(
        p_admin_id in number,
        p_json     out clob
    ) is
    begin
        require_active_admin(p_admin_id);

        select nvl(
            JSON_ARRAYAGG(
                JSON_OBJECT(
                    'userId'         value user_id,
                    'fullNameMasked' value full_name_masked,
                    'emailMasked'    value email_masked,
                    'phoneMasked'    value phone_masked,
                    'kycVerified'    value kyc_verified,
                    'status'         value user_status,
                    'registeredAt'   value to_char(registered_at, 'YYYY-MM-DD"T"HH24:MI:SS')
                )
                order by user_id
                returning clob
            ),
            to_clob('[]')
        )
        into p_json
        from v_clients_masked;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'BankUsers',
            p_entity_id   => p_admin_id,
            p_details     => 'Экспорт маскированного списка клиентов в JSON'
        );
        commit;
    end export_clients_json;

    procedure export_operations_json(
        p_admin_id  in number,
        p_from_date in timestamp,
        p_to_date   in timestamp,
        p_json      out clob
    ) is
    begin
        require_active_admin(p_admin_id);

        select nvl(
            JSON_ARRAYAGG(
                JSON_OBJECT(
                    'operationId'       value op.operation_id,
                    'operationType'     value op.operation_type,
                    'operationStatus'   value op.operation_status,
                    'fromAccountNumber' value ba_from.account_number,
                    'toAccountNumber'   value ba_to.account_number,
                    'currency'          value coalesce(ba_from.currency_code, ba_to.currency_code),
                    'amount'            value op.amount,
                    'description'       value op.description,
                    'createdAt'         value to_char(op.created_at, 'YYYY-MM-DD"T"HH24:MI:SS.FF3')
                )
                order by op.created_at desc, op.operation_id desc
                returning clob
            ),
            to_clob('[]')
        )
        into p_json
        from Operations op
            left join BankAccounts ba_from on ba_from.account_id = op.from_account_id
            left join BankAccounts ba_to   on ba_to.account_id   = op.to_account_id
        where op.created_at >= p_from_date
          and op.created_at < p_to_date;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Operations',
            p_entity_id   => p_admin_id,
            p_details     => 'Экспорт операций в JSON'
        );
        commit;
    end export_operations_json;

    procedure export_json_to_file(
        p_admin_id in number,
        p_filename in varchar2,
        p_json     in clob
    ) is
        v_file   UTL_FILE.FILE_TYPE;
        v_len    pls_integer;
        v_pos    pls_integer := 1;
        v_chunk  varchar2(8000 char);
        v_raw    raw(32767);
    begin
        require_active_admin(p_admin_id);
        validate_filename(p_filename);
        validate_json_text(p_json);

        v_file := UTL_FILE.FOPEN('BANK_JSON_DIR', p_filename, 'wb', 32767);
        v_len  := DBMS_LOB.GETLENGTH(p_json);

        while v_pos <= v_len loop
            v_chunk := DBMS_LOB.SUBSTR(p_json, 8000, v_pos);
            v_raw   := UTL_I18N.STRING_TO_RAW(v_chunk, 'AL32UTF8');
            UTL_FILE.PUT_RAW(v_file, v_raw, true);
            v_pos := v_pos + length(v_chunk);
        end loop;

        UTL_FILE.FCLOSE(v_file);

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Administrators',
            p_entity_id   => p_admin_id,
            p_details     => 'Экспорт JSON в файл: ' || p_filename
        );
        commit;
    exception
        when others then
            if UTL_FILE.IS_OPEN(v_file) then
                UTL_FILE.FCLOSE(v_file);
            end if;
            raise;
    end export_json_to_file;

    procedure import_json_from_file(
        p_admin_id in number,
        p_filename in varchar2,
        p_json     out clob
    ) is
        v_bfile       bfile;
        v_dest_offset integer := 1;
        v_src_offset  integer := 1;
        v_lang_ctx    integer := DBMS_LOB.DEFAULT_LANG_CTX;
        v_warning     integer;
    begin
        require_active_admin(p_admin_id);
        validate_filename(p_filename);

        v_bfile := BFILENAME('BANK_JSON_DIR', p_filename);
        DBMS_LOB.CREATETEMPORARY(p_json, true);
        DBMS_LOB.OPEN(v_bfile, DBMS_LOB.LOB_READONLY);
        DBMS_LOB.LOADCLOBFROMFILE(
            dest_lob     => p_json,
            src_bfile    => v_bfile,
            amount       => DBMS_LOB.LOBMAXSIZE,
            dest_offset  => v_dest_offset,
            src_offset   => v_src_offset,
            bfile_csid   => NLS_CHARSET_ID('AL32UTF8'),
            lang_context => v_lang_ctx,
            warning      => v_warning
        );
        DBMS_LOB.CLOSE(v_bfile);

        validate_json_text(p_json);

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Administrators',
            p_entity_id   => p_admin_id,
            p_details     => 'Чтение JSON из файла: ' || p_filename
        );
        commit;
    exception
        when others then
            if DBMS_LOB.ISOPEN(v_bfile) = 1 then
                DBMS_LOB.CLOSE(v_bfile);
            end if;
            raise;
    end import_json_from_file;

    procedure import_currencies_json(
        p_admin_id       in number,
        p_json           in clob,
        p_imported_count out number
    ) is
    begin
        require_active_admin(p_admin_id);
        validate_json_text(p_json);

        merge into Currencies dst
        using (
            select upper(trim(jt.currency_code)) as currency_code,
                   trim(jt.currency_name)        as currency_name
            from JSON_TABLE(
                p_json, '$[*]' error on error
                columns (
                    currency_code varchar2(10 char) path '$.currencyCode' error on error,
                    currency_name varchar2(50 char) path '$.currencyName' error on error
                )
            ) jt
        ) src
        on (dst.currency_code = src.currency_code)
        when matched then
            update set dst.currency_name = src.currency_name
        when not matched then
            insert (currency_code, currency_name)
            values (src.currency_code, src.currency_name);

        p_imported_count := sql%rowcount;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Currencies',
            p_entity_id   => p_admin_id,
            p_details     => 'Импорт валют из JSON: ' || p_imported_count || ' строк'
        );
        commit;
    end import_currencies_json;

    procedure import_card_types_json(
        p_admin_id       in number,
        p_json           in clob,
        p_imported_count out number
    ) is
    begin
        require_active_admin(p_admin_id);
        validate_json_text(p_json);

        merge into CardTypes dst
        using (
            select upper(trim(jt.card_type_code)) as card_type_code,
                   trim(jt.card_type_name)        as card_type_name,
                   jt.daily_limit                 as daily_limit,
                   jt.operation_limit             as operation_limit
            from JSON_TABLE(
                p_json, '$[*]' error on error
                columns (
                    card_type_code  varchar2(20 char) path '$.cardTypeCode'   error on error,
                    card_type_name  varchar2(50 char) path '$.cardTypeName'   error on error,
                    daily_limit     number(17, 2)     path '$.dailyLimit'     error on error,
                    operation_limit number(17, 2)     path '$.operationLimit' error on error
                )
            ) jt
        ) src
        on (dst.card_type_code = src.card_type_code)
        when matched then
            update set dst.card_type_name  = src.card_type_name,
                       dst.daily_limit     = src.daily_limit,
                       dst.operation_limit = src.operation_limit
        when not matched then
            insert (card_type_code, card_type_name, daily_limit, operation_limit)
            values (src.card_type_code, src.card_type_name, src.daily_limit, src.operation_limit);

        p_imported_count := sql%rowcount;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'CardTypes',
            p_entity_id   => p_admin_id,
            p_details     => 'Импорт типов карт из JSON: ' || p_imported_count || ' строк'
        );
        commit;
    end import_card_types_json;

    procedure import_operations_json(
        p_admin_id        in number,
        p_json            in clob,
        p_processed_count out number
    ) is
        v_owner_id number;
        v_op_id    number;
    begin
        require_active_admin(p_admin_id);
        validate_json_text(p_json);
        p_processed_count := 0;

        for r in (
            select jt.from_account_id,
                   jt.to_account_number,
                   upper(trim(jt.operation_type)) as operation_type,
                   jt.amount,
                   jt.description,
                   jt.card_id
            from JSON_TABLE(
                p_json, '$[*]' error on error
                columns (
                    from_account_id   number            path '$.fromAccountId'   error on error,
                    to_account_number varchar2(34 char) path '$.toAccountNumber' null on empty,
                    operation_type    varchar2(20 char) path '$.operationType'   error on error,
                    amount            number(17, 2)     path '$.amount'          error on error,
                    description       varchar2(250 char) path '$.description'    null on empty,
                    card_id           number            path '$.cardId'          null on empty
                )
            ) jt
        ) loop
            select owner_id into v_owner_id
            from BankAccounts
            where account_id = r.from_account_id;

            if r.operation_type = 'TRANSFER' then
                pkg_bank_client_api.transfer_by_account(
                    p_user_id           => v_owner_id,
                    p_from_account_id   => r.from_account_id,
                    p_to_account_number => r.to_account_number,
                    p_amount            => r.amount,
                    p_description       => r.description,
                    p_card_id           => r.card_id,
                    p_operation_id      => v_op_id
                );
            elsif r.operation_type = 'PAYMENT' then
                pkg_bank_client_api.make_payment(
                    p_user_id         => v_owner_id,
                    p_from_account_id => r.from_account_id,
                    p_amount          => r.amount,
                    p_description     => r.description,
                    p_card_id         => r.card_id,
                    p_operation_id    => v_op_id
                );
            else
                RAISE_APPLICATION_ERROR(-20503, 'Импорт JSON поддерживает только TRANSFER и PAYMENT (без обхода балансов).');
            end if;

            p_processed_count := p_processed_count + 1;
        end loop;

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin_id,
            p_entity_name => 'Operations',
            p_entity_id   => p_admin_id,
            p_details     => 'Импорт и проведение операций из JSON: ' || p_processed_count
        );
        commit;
    end import_operations_json;
end pkg_bank_json_api;
/
