CREATE or REPLACE Package pkg_bank_validate authid definer 
    as
        function valid_name(p_value varchar2) return boolean;
        function valid_email(p_value varchar2) return boolean;
        function valid_phone(p_value varchar2) return boolean;
        function valid_money(p_value number) return boolean;
        function valid_rate(p_value number) return boolean;
        function valid_limits(p_daily number, p_operation number) return boolean;
        procedure validate_document(p_country varchar2, p_passport varchar2, p_personal varchar2, p_birth date, p_issue date, p_expiry date);
    end pkg_bank_validate;
    /

CREATE or REPLACE Package Body pkg_bank_validate 
    as
        function valid_name(p_value varchar2) return boolean 
            is
            begin
                return trim(p_value) is not null and length(trim(p_value)) <= 70 and regexp_like(trim(p_value), '^[[:alpha:]]+([ ''’-][[:alpha:]]+)*$', 'c');
            end;
    
    
        function valid_email(p_value varchar2) return boolean 
            is
                v_email varchar2(32767) := trim(p_value);
            begin
                return v_email is not null and length(v_email) <= 254 and instr(v_email, '@') between 2 and 65 and regexp_like(v_email, '^[A-Za-z0-9_%+''-]+([.][A-Za-z0-9_%+''-]+)*@[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?([.][A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$', 'c');
            end;
    
    
        function valid_phone(p_value varchar2) return boolean 
            is
                v_phone varchar2(32767) := trim(p_value);
            begin
                return v_phone is not null
                       and regexp_like(v_phone, '^\+[1-9][0-9]{9,14}$', 'c')
                       and (substr(v_phone, 1, 4) <> '+375' or length(v_phone) = 13);
            end;
    
    
        function valid_money(p_value number) return boolean 
            is
            begin
                return p_value is not null and p_value between 0 and 999999999999999.99 and p_value = round(p_value, 2);
            end;
    
    
        function valid_rate(p_value number) return boolean 
            is
            begin
                return p_value is not null and p_value between 0 and 100 and p_value = round(p_value, 2);
            end;
    
    
        function valid_limits(p_daily number, p_operation number) return boolean 
            is
            begin
                return valid_money(p_daily) and valid_money(p_operation) and p_operation > 0 and p_daily >= p_operation;
            end;
    
    
        procedure validate_document(p_country varchar2, p_passport varchar2, p_personal varchar2, p_birth date, p_issue date, p_expiry date) 
            is
            begin
                if p_country is null or not regexp_like(p_country, '^[A-Z]{2}$', 'c') or p_passport is null or not regexp_like(p_passport, '^[A-Z0-9]{3,40}$', 'c') or p_personal is null or not regexp_like(p_personal, '^[A-Z0-9]{3,40}$', 'c') then
                    RAISE_APPLICATION_ERROR(-20107, 'Некорректный код страны или реквизиты паспорта.');
                end if;
                if p_country = 'BY' and (not regexp_like(p_passport, '^[A-Z]{2}[0-9]{7}$', 'c') or not regexp_like(p_personal, '^[0-9]{7}[A-Z][0-9]{3}[A-Z]{2}[0-9]$', 'c') ) then
                    RAISE_APPLICATION_ERROR(-20107, 'Для паспорта РБ нужны две латинские буквы и семь цифр, личный номер должен содержать 14 символов установленного формата.');
                end if;
                if p_issue is null or p_expiry is null or trunc(p_issue) < greatest(date '1950-01-01', trunc(p_birth)) or trunc(p_issue) > trunc(sysdate) or trunc(p_expiry) <= trunc(p_issue) or trunc(p_expiry) < trunc(sysdate) then
                    RAISE_APPLICATION_ERROR(-20107, 'Проверьте даты выдачи и окончания срока действия паспорта.');
                end if;
            end validate_document;
    end pkg_bank_validate;
    /


CREATE or REPLACE Package pkg_bank_crypto authid definer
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
        c_enc_key constant raw(32) := HEXTORAW('00112233445566778899AABBCCDDEEFF00112233445566778899AABBCCDDEEFF');
        c_mac_key constant raw(32) := HEXTORAW('FFEEDDCCBBAA99887766554433221100FFEEDDCCBBAA99887766554433221100');
        -- aes, block, доп --
        c_cipher constant pls_integer := DBMS_CRYPTO.ENCRYPT_AES256 + DBMS_CRYPTO.CHAIN_CBC + DBMS_CRYPTO.PAD_PKCS5;
    

        -- Защита от ta --
        function constant_time_eq(p_a in raw, p_b in raw) return boolean 
            is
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
    
    
        function encrypt_aes256(p_plain in varchar2) return raw 
            is
                v_iv   raw(16);
                v_ct   raw(2000);
                v_body raw(2000);
                v_mac  raw(32);
            begin
                if p_plain is null then
                    return null;
                end if;
                v_iv := DBMS_CRYPTO.RANDOMBYTES(16);
                v_ct := DBMS_CRYPTO.ENCRYPT(
                    src => UTL_I18N.STRING_TO_RAW(p_plain, 'AL32UTF8'),
                    typ => c_cipher,
                    key => c_enc_key,
                    iv  => v_iv
                );
                v_body := UTL_RAW.CONCAT(v_iv, v_ct);
                v_mac := DBMS_CRYPTO.MAC(src => v_body, typ => DBMS_CRYPTO.HMAC_SH256, key => c_mac_key);
                return UTL_RAW.CONCAT(v_body, v_mac);
            end encrypt_aes256;
        
    
        function decrypt_aes256(p_cipher in raw) return varchar2
            is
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
        
                v_body := UTL_RAW.SUBSTR(p_cipher, 1, v_total_len - 32);
                v_mac := UTL_RAW.SUBSTR(p_cipher, v_total_len - 31, 32);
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
    
    
        function compute_hmac(p_plain in varchar2) return raw
            is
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
    
    
        function verify_user_password(p_raw_password in varchar2, p_stored_hash in varchar2) return number 
            is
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
        
        
        function mask_card_last4(p_last4 in varchar2) return varchar2 
            is
            begin
                if p_last4 is null then
                    return null;
                end if;
                return '**** **** **** ' || p_last4;
            end mask_card_last4;
    
    
        function mask_phone(p_phone in varchar2) return varchar2 
            is
            begin
                if p_phone is null or length(p_phone) <= 8 then
                    return '****';
                end if;
                return substr(p_phone, 1, 4) || lpad('*', length(p_phone) - 8, '*') || substr(p_phone, -4);
            end mask_phone;
        
        
        function mask_email(p_email in varchar2) return varchar2 
            is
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
    
    
        function mask_passport(p_doc in varchar2) return varchar2 
            is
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
    

CREATE or REPLACE Package pkg_bank_audit authid definer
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
        procedure log_event(p_action_type in varchar2, p_user_id in number default null, p_employee_id in number default null, p_admin_id    in number default null, p_entity_name in varchar2 default null, p_entity_id   in number default null, p_ip_address  in varchar2 default null, p_details     in varchar2 default null )
            is
            begin
                insert into AuditLog (
                    user_id, employee_id, admin_id, action_type,
                    entity_name, entity_id, ip_address, details
                ) values (
                    p_user_id, p_employee_id, p_admin_id, p_action_type,
                    p_entity_name, p_entity_id, p_ip_address, substr(p_details, 1, 500)
                );
            end log_event;
        
        
        procedure log_event_auto(p_action_type in varchar2, p_user_id     in number default null, p_employee_id in number default null, p_admin_id    in number default null, p_entity_name in varchar2 default null, p_entity_id   in number default null, p_ip_address  in varchar2 default null,  p_details     in varchar2 default null) 
            is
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


CREATE or REPLACE Package pkg_bank_session authid definer
    as
        procedure require_role(p_kind in varchar2);
        procedure set_identity(p_kind in varchar2, p_id in number);
        procedure clear_identity;
        procedure require_identity(p_kind in varchar2, p_id in number);
        procedure require_admin;
        procedure set_import_mode(p_enabled in boolean);
        function in_import return boolean;
    end pkg_bank_session;
    /


CREATE or REPLACE Package Body pkg_bank_session
    as
        g_kind    varchar2(10);
        g_id      number;
        g_import  boolean := false;
    
        function is_owner return boolean is
        begin
            return SYS_CONTEXT('USERENV', 'SESSION_USER') = 'BANK_OWNER';
        end is_owner;


        -- чек права --
        procedure require_role(p_kind in varchar2) is
            begin
                if is_owner then
                    return;
                end if;

                if (p_kind = 'CLIENT' and DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_CLIENT')) or (p_kind = 'EMPLOYEE' and (DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_EMP') or DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_SENIOR_EMP') or DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_ADMIN'))) or (p_kind = 'ADMIN' and DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_ADMIN')) or (p_kind = 'REGISTER' and (DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_CLIENT') or DBMS_SESSION.SESSION_IS_ROLE_ENABLED('RL_BANK_ADMIN')))
                then
                    return;
                end if;

                RAISE_APPLICATION_ERROR(-20120, 'Роль Oracle не разрешает это действие.');
            end require_role;

        
        procedure set_identity(p_kind in varchar2, p_id in number)
            is
            begin
                g_kind := p_kind;
                g_id := p_id;
            end set_identity;


        procedure clear_identity
            is
            begin
                g_kind := null;
                g_id := null;
            end clear_identity;


        -- Переданный id = нашему, записанному id --
        procedure require_identity(p_kind in varchar2, p_id in number)
            is
                v_count number;
            begin
                if p_id is null then
                    RAISE_APPLICATION_ERROR(-20121, 'Не указан идентификатор учётной записи.');
                end if;

                if is_owner or (p_kind = 'CLIENT' and g_import) then
                    return;
                end if;

                require_role(p_kind);
                if g_kind is null or g_kind <> p_kind or g_id is null or g_id <> p_id then
                    RAISE_APPLICATION_ERROR(-20121, 'Действие доступно только для учётной записи текущего сеанса.');
                end if;

                if p_kind = 'CLIENT' then
                    SELECT count(*)
                        into v_count
                        FROM BankUsers
                        WHERE user_id = p_id and user_status = 'ACTIVE' and (login_locked_until is null or login_locked_until <= SYSTIMESTAMP);

                    if v_count = 0 then
                        RAISE_APPLICATION_ERROR(-20101, 'Учётная запись клиента не активна.');
                    end if;
                end if;
            end require_identity;


        procedure require_admin
            is
                v_count number;
            begin
                if is_owner then
                    return;
                end if;

                require_identity('ADMIN', g_id);
                SELECT count(*)
                    into v_count
                    FROM Administrators
                    WHERE admin_id = g_id and admin_status = 'ACTIVE' and (login_locked_until is null or login_locked_until <= SYSTIMESTAMP);

                if v_count = 0 then
                    RAISE_APPLICATION_ERROR(-20401, 'Учётная запись администратора не активна.');
                end if;
            end require_admin;

            procedure set_import_mode(p_enabled in boolean)
                is
                begin
                    g_import := p_enabled;
                end set_import_mode;

            function in_import return boolean
                is
                begin
                    return g_import;
                end in_import;
        end pkg_bank_session;
        /


CREATE or REPLACE Package pkg_bank_auth authid definer
    as
        procedure register_client(
            p_first_name in varchar2,
            p_last_name in varchar2,
            p_father_name in varchar2 default null,
            p_date_of_birth in date,
            p_gender in char,
            p_email in varchar2,
            p_phone in varchar2,
            p_password in varchar2,
            p_issuing_country in char,
            p_passport_number in varchar2,
            p_personal_number in varchar2,
            p_issue_date in date,
            p_expiry_date in date,
            p_ip in varchar2 default null,
            p_user_id out number
        );
    
        procedure login_client(
            p_email in varchar2,
            p_password in varchar2,
            p_ip in varchar2 default null,
            p_user_id out number
        );
    
        procedure login_employee(
            p_email in varchar2,
            p_password in varchar2,
            p_ip in varchar2 default null,
            p_employee_id out number
        );
    
        procedure login_admin(
            p_login in varchar2,
            p_password in varchar2,
            p_ip in varchar2 default null,
            p_admin_id out number
        );
    
        procedure logout;
    
        procedure verify_card_pin(
            p_card_id in number,
            p_pin in char,
            p_user_id in number,
            p_ip in varchar2 default null
        );
    end pkg_bank_auth;
    /


CREATE or REPLACE Package Body pkg_bank_auth
    as
        procedure record_failed_client_login(p_user_id in number, p_attempts in number, p_ip in varchar2)
            is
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

                UPDATE BankUsers
                    SET failed_login_attempts = v_next,
                        user_status = v_status,
                        login_locked_until = v_until
                    WHERE user_id = p_user_id;

                pkg_bank_audit.log_event(
                    p_action_type => case when v_next >= 7 then 'BLOCK' when v_next in (3, 5) then 'FREEZE' else 'LOGIN_FAILED' end,
                    p_user_id => p_user_id,
                    p_entity_name => 'BankUsers',
                    p_entity_id  => p_user_id,
                    p_ip_address => p_ip,
                    p_details => 'Неудачная попытка входа (' || v_next || ' из 7)'
                );
                commit;
            end record_failed_client_login;


        procedure record_failed_emp_login(p_employee_id in number, p_attempts in number, p_ip in varchar2)
            is
                pragma autonomous_transaction;
                v_next number := least(p_attempts + 1, 7);
                v_until timestamp(6);
            begin
                if v_next >= 5 then
                    v_until := SYSTIMESTAMP + numtodsinterval(30, 'MINUTE');
                elsif v_next >= 3 then
                    v_until := SYSTIMESTAMP + numtodsinterval(5, 'MINUTE');
                end if;

                update Employees
                    set failed_login_attempts = v_next,
                        login_locked_until = case when v_next >= 7 then SYSTIMESTAMP + NUMTODSINTERVAL(3650, 'DAY') else nvl(v_until, login_locked_until) end,
                        employee_status = case when v_next >= 7 then 'DISMISSED' else employee_status end
                    where employee_id = p_employee_id;

                pkg_bank_audit.log_event(
                    p_action_type => case when v_next >= 7 then 'BLOCK' else 'LOGIN_FAILED' end,
                    p_employee_id => p_employee_id,
                    p_entity_name => 'Employees',
                    p_entity_id => p_employee_id,
                    p_ip_address => p_ip,
                    p_details => 'Неудачный вход сотрудника (' || v_next || ' из 7)'
                );
                commit;
            end record_failed_emp_login;


        procedure record_failed_admin_login(p_admin_id in number, p_attempts in number, p_ip in varchar2)
            is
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
                        admin_status = v_status,
                        login_locked_until = v_until
                    where admin_id = p_admin_id;

                pkg_bank_audit.log_event(
                    p_action_type => case when v_next >= 7 then 'BLOCK' else 'LOGIN_FAILED' end,
                    p_admin_id => p_admin_id,
                    p_entity_name => 'Administrators',
                    p_entity_id => p_admin_id,
                    p_ip_address => p_ip,
                    p_details => 'Неудачный вход администратора (' || v_next || ' из 7)'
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
            v_email   varchar2(32767) := lower(trim(p_email));
            v_phone   varchar2(32767) := trim(p_phone);
            v_country varchar2(32767) := upper(trim(p_issuing_country));
            v_pass_no varchar2(32767) := upper(trim(p_passport_number));
            v_pers_no varchar2(32767) := upper(trim(p_personal_number));
        begin
            savepoint sp_reg;
            pkg_bank_session.require_role('REGISTER');
    
            if not pkg_bank_validate.valid_name(p_first_name)
               or not pkg_bank_validate.valid_name(p_last_name)
               or (p_father_name is not null and not pkg_bank_validate.valid_name(p_father_name)) then
                RAISE_APPLICATION_ERROR(-20105, 'Имя, фамилия и отчество должны содержать буквы. Между частями допустимы пробел, дефис и апостроф.');
            end if;
            if p_password is null or length(p_password) < 8 or lengthb(p_password) > 256
               or trim(p_password) is null then
                RAISE_APPLICATION_ERROR(-20106, 'Пароль должен содержать не менее 8 символов и занимать не более 256 байт.');
            end if;
            if not pkg_bank_validate.valid_email(v_email) or not pkg_bank_validate.valid_phone(v_phone) then
                RAISE_APPLICATION_ERROR(-20108, 'Проверьте e-mail и номер телефона. После +375 должно быть 9 цифр.');
            end if;
            if p_date_of_birth is null or trunc(p_date_of_birth) not between date '1900-01-01' and trunc(sysdate)
               or p_gender is null or upper(trim(p_gender)) not in ('M', 'F') then
                RAISE_APPLICATION_ERROR(-20109, 'Некорректная дата рождения или код пола.');
            end if;
            pkg_bank_validate.validate_document(v_country, v_pass_no, v_pers_no,
                                                p_date_of_birth, p_issue_date, p_expiry_date);
    
            insert into BankUsers (
                first_name, last_name, father_name, date_of_birth, gender,
                contact_email, contact_phone, user_password, kyc_verified, user_status
            ) values (
                trim(p_first_name), trim(p_last_name), trim(p_father_name), trunc(p_date_of_birth), upper(trim(p_gender)),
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
                trunc(p_issue_date), trunc(p_expiry_date)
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
            pkg_bank_session.clear_identity;
            pkg_bank_session.require_role('CLIENT');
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
            pkg_bank_session.set_identity('CLIENT', p_user_id);
        end login_client;
    
        procedure login_employee(
            p_email       in varchar2,
            p_password    in varchar2,
            p_ip          in varchar2 default null,
            p_employee_id out number
        ) is
            v_rec Employees%rowtype;
        begin
            pkg_bank_session.clear_identity;
            pkg_bank_session.require_role('EMPLOYEE');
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
            pkg_bank_session.set_identity('EMPLOYEE', p_employee_id);
        end login_employee;
    
        procedure login_admin(
            p_login    in varchar2,
            p_password in varchar2,
            p_ip       in varchar2 default null,
            p_admin_id out number
        ) is
            v_rec Administrators%rowtype;
        begin
            pkg_bank_session.clear_identity;
            pkg_bank_session.require_role('ADMIN');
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
            pkg_bank_session.set_identity('ADMIN', p_admin_id);
        end login_admin;
    
        procedure logout is
        begin
            pkg_bank_session.clear_identity;
        end logout;
    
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
    

CREATE or REPLACE Package pkg_bank_interest authid definer 
    as
        function annual_rate(p_code in varchar2, p_day in date) return number;
        procedure open_products(p_cursor out sys_refcursor);
        procedure credit_account(p_account in BankAccounts%rowtype, p_amount in number);
        procedure accrue(p_today in date);
    end pkg_bank_interest;
    /


CREATE or REPLACE Package Body pkg_bank_interest 
    as
        function annual_rate(p_code in varchar2, p_day in date) return number is
            v_rate number;
        begin
            select max(annual_rate) keep (dense_rank last order by effective_on)
            into v_rate
            from InterestRates
            where product_code = p_code and effective_on <= trunc(p_day);
            return v_rate;
        end annual_rate;
    
        procedure open_products(p_cursor out sys_refcursor) is
        begin
            open p_cursor for
                select product_code, product_name, account_type, currency_code, term_months, min_amount,
                       pkg_bank_interest.annual_rate(product_code, sysdate) as annual_interest_rate
                from InterestProducts
                order by account_type, currency_code, product_code;
        end open_products;
    
        procedure credit_account(p_account in BankAccounts%rowtype, p_amount in number) is
            v_product InterestProducts%rowtype;
            v_funded_on date;
        begin
            if p_account.account_type = 'DEPOSIT' and p_account.interest_product_code is not null then
                if p_account.deposit_funded_on is not null then
                    RAISE_APPLICATION_ERROR(-20224, 'Срочный вклад пополняется только один раз.');
                end if;
                select * into v_product from InterestProducts where product_code = p_account.interest_product_code;
                if p_amount < v_product.min_amount then
                    RAISE_APPLICATION_ERROR(-20225, 'Сумма первого взноса меньше минимальной по тарифу.');
                end if;
    
                v_funded_on := trunc(sysdate);
                update BankAccounts
                set balance = balance + p_amount,
                    deposit_funded_on = v_funded_on,
                    deposit_due_on = ADD_MONTHS(v_funded_on, v_product.term_months)
                where account_id = p_account.account_id;
            else
                update BankAccounts set balance = balance + p_amount where account_id = p_account.account_id;
            end if;
        end credit_account;
    
        procedure post_interest(
            p_account_id in number, p_amount in number, p_on in date, p_details in varchar2
        ) is
        begin
            if p_amount > 0 then
                insert into Operations (
                    to_account_id, operation_type, operation_status, amount, description, created_at
                ) values (
                    p_account_id, 'INTEREST', 'COMPLETED', p_amount, p_details, cast(p_on as timestamp)
                );
                update BankAccounts set balance = balance + p_amount where account_id = p_account_id;
            end if;
        end post_interest;
    
        procedure accrue_savings(p_account in BankAccounts%rowtype, p_today in date) is
            v_day date := p_account.interest_through + 1;
            v_balance number;
            v_rate number;
            v_raw number;
            v_amount number;
            v_remainder number := p_account.interest_remainder;
        begin
            while v_day < p_today loop
                -- Остаток на конец дня восстанавливается по журналу, в том числе после пропуска задания.
                select nvl(sum(case direction when 'CREDIT' then amount else -amount end), 0)
                into v_balance
                from v_account_history
                where account_id = p_account.account_id and operation_status = 'COMPLETED'
                  and created_at < cast(v_day + 1 as timestamp);
    
                v_rate := annual_rate(p_account.interest_product_code, v_day);
                v_raw := greatest(0, v_balance) * nvl(v_rate, 0) / 36500 + v_remainder;
                v_amount := trunc(v_raw, 2);
                v_remainder := trunc(v_raw - v_amount, 10);
                post_interest(p_account.account_id, v_amount, v_day + 1,
                    'Проценты за ' || to_char(v_day, 'YYYY-MM-DD'));
                v_day := v_day + 1;
            end loop;
    
            update BankAccounts
            set interest_through = p_today - 1, interest_remainder = v_remainder
            where account_id = p_account.account_id;
        end accrue_savings;
    
        procedure accrue(p_today in date) is
            v_account BankAccounts%rowtype;
            v_day date := least(trunc(p_today), trunc(sysdate));
            v_amount number;
        begin
            for a in (
                select account_id from BankAccounts
                where interest_product_code is not null and account_status <> 'CLOSED'
                  and ((account_type = 'SAVINGS' and interest_through < v_day - 1)
                    or (account_type = 'DEPOSIT' and deposit_due_on <= v_day and deposit_paid_on is null))
                order by account_id
            ) loop
                select * into v_account from BankAccounts
                where account_id = a.account_id
                for update wait 5;
    
                -- После получения блокировки повторно проверяем, не обработал ли счёт другой сеанс.
                if v_account.account_status <> 'CLOSED' then
                    if v_account.account_type = 'SAVINGS' and v_account.interest_through < v_day - 1 then
                        accrue_savings(v_account, v_day);
                    elsif v_account.account_type = 'DEPOSIT' and v_account.deposit_due_on <= v_day
                        and v_account.deposit_paid_on is null then
                        v_amount := round(v_account.balance * v_account.annual_interest_rate
                            * (v_account.deposit_due_on - v_account.deposit_funded_on) / 36500, 2);
                        post_interest(v_account.account_id, v_amount, v_account.deposit_due_on, 'Проценты по срочному вкладу');
                        update BankAccounts set deposit_paid_on = v_day where account_id = v_account.account_id;
                    end if;
                end if;
                commit;
            end loop;
        exception
            when others then
                rollback;
                raise;
        end accrue;
    end pkg_bank_interest;
    /


CREATE or REPLACE Package pkg_bank_client_api authid definer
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
    
        procedure get_interest_products(p_user_id in number, p_cursor out sys_refcursor);
    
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
    
            if not pkg_bank_validate.valid_money(p_amount) or p_amount <= 0 then
                RAISE_APPLICATION_ERROR(-20201, 'Сумма операции должна быть положительной (до 2 знаков после запятой).');
            end if;
    
            if length(p_description) > 250 then
                RAISE_APPLICATION_ERROR(-20215, 'Назначение операции не должно превышать 250 символов.');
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
    
            if v_from_acc.account_type = 'DEPOSIT' and v_from_acc.interest_product_code is not null
                and v_from_acc.deposit_paid_on is null then
                RAISE_APPLICATION_ERROR(-20223, 'Расходы со вклада доступны после окончания срока и выплаты процентов.');
            end if;
    
            if v_from_acc.debt_due_at <= SYSDATE then
                RAISE_APPLICATION_ERROR(-20222, 'Срок погашения овердрафта истёк. Пополните счёт до нулевого остатка.');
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
                pkg_bank_interest.credit_account(v_to_acc, p_amount);
            end if;
    
            pkg_bank_audit.log_event(
                p_action_type => 'INSERT',
                p_user_id     => p_user_id,
                p_entity_name => 'Operations',
                p_entity_id   => p_operation_id,
                p_details     => p_operation_type || ' на сумму ' || to_char(p_amount, 'FM999999999999990.00') || ' ' || v_from_acc.currency_code
            );
    
            if not pkg_bank_session.in_import then
                commit;
            end if;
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
            v_number varchar2(32767) := upper(trim(p_to_account_number));
        begin
            pkg_bank_session.require_identity('CLIENT', p_user_id);
            if v_number is null or not regexp_like(v_number, '^[A-Z]{2}[0-9]{2}[A-Z0-9]{1,30}$', 'c')
               or (substr(v_number, 1, 2) = 'BY' and length(v_number) <> 28) then
                RAISE_APPLICATION_ERROR(-20203, 'Некорректный формат номера счёта получателя.');
            end if;
            begin
                select account_id into v_to_account_id
                from BankAccounts
                where account_number = v_number;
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
            v_phone             varchar2(32767) := trim(p_recipient_phone);
            v_from_currency     char(3 char);
            v_recip_user_id     number;
            v_recip_status      varchar2(20);
            v_recip_kyc         char(1);
            v_to_account_number varchar2(34 char);
        begin
            pkg_bank_session.require_identity('CLIENT', p_user_id);
            if not pkg_bank_validate.valid_phone(v_phone) then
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
                      and (account_type <> 'DEPOSIT' or interest_product_code is null)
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
            open p_cursor for
                select account_id, account_number, currency_code, account_type,
                       account_status, balance, overdraft_limit,
                       case when account_type = 'SAVINGS' and interest_product_code is not null
                            then pkg_bank_interest.annual_rate(interest_product_code, sysdate)
                            else annual_interest_rate
                       end as annual_interest_rate,
                       daily_limit, operation_limit, opened_at, closed_at,
                       greatest(-balance, 0) as debt_amount, debt_due_at,
                       interest_product_code, deposit_funded_on, deposit_due_on, deposit_paid_on
                from BankAccounts
                where owner_id = p_user_id
                order by opened_at desc;
        end get_my_accounts;
    
        procedure get_interest_products(p_user_id in number, p_cursor out sys_refcursor) is
        begin
            pkg_bank_session.require_identity('CLIENT', p_user_id);
            pkg_bank_interest.open_products(p_cursor);
        end get_interest_products;
    
        procedure get_my_cards(
            p_user_id in number,
            p_cursor  out sys_refcursor
        ) is
        begin
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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
            pkg_bank_session.require_identity('CLIENT', p_user_id);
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


CREATE or REPLACE Package pkg_bank_employee_api authid definer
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
            p_account_number       out varchar2,
            p_interest_product     in varchar2 default null,
            p_request_id           in number default null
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
            pkg_bank_session.require_identity('EMPLOYEE', p_employee_id);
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
            p_account_number       out varchar2,
            p_interest_product     in varchar2 default null,
            p_request_id           in number default null
        ) is
            v_user_status varchar2(20);
            v_kyc         char(1);
            v_seq_val     number;
            v_type        varchar2(32767) := upper(trim(p_account_type));
            v_product     varchar2(32767) := upper(trim(p_interest_product));
            v_rate        number := p_annual_interest_rate;
            v_through     date;
            v_match       number;
        begin
            require_active_employee(p_employee_id);
    
            if v_type is null or v_type not in ('CURRENT', 'SAVINGS', 'DEPOSIT', 'CREDIT')
               or p_currency_code is null or not regexp_like(upper(trim(p_currency_code)), '^[A-Z]{3}$', 'c') then
                RAISE_APPLICATION_ERROR(-20312, 'Некорректный тип счёта или код валюты.');
            end if;
            if not pkg_bank_validate.valid_limits(p_daily_limit, p_operation_limit)
               or not pkg_bank_validate.valid_money(p_overdraft_limit)
               or (v_type <> 'CREDIT' and p_overdraft_limit <> 0)
               or not pkg_bank_validate.valid_rate(p_annual_interest_rate) then
                RAISE_APPLICATION_ERROR(-20309, 'Некорректные лимиты, овердрафт или ставка при открытии счёта.');
            end if;
    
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
    
            if v_type in ('SAVINGS', 'DEPOSIT') then
                if v_type = 'SAVINGS' then
                    v_product := nvl(v_product, 'SAV_' || upper(trim(p_currency_code)));
                    v_through := trunc(sysdate) - 1;
                end if;
                select count(*) into v_match from InterestProducts
                where product_code = v_product and account_type = v_type
                  and currency_code = upper(trim(p_currency_code));
                v_rate := pkg_bank_interest.annual_rate(v_product, sysdate);
                if v_match = 0 or v_rate is null then
                    RAISE_APPLICATION_ERROR(-20312, 'Выберите действующий тариф для типа и валюты счёта.');
                end if;
            elsif v_product is not null then
                RAISE_APPLICATION_ERROR(-20312, 'Тариф применяется только к сберегательным счетам и вкладам.');
            end if;
    
            if p_request_id is not null then
                select request_id into v_match from AccountRequests
                where request_id=p_request_id and status='PENDING' and user_id=p_owner_id
                  and account_type=v_type and currency_code=upper(trim(p_currency_code))
                  and decode(product_code,v_product,1,0)=1
                  and (v_type<>'CREDIT' or p_overdraft_limit>0) for update;
            end if;
            v_seq_val        := seq_iban_account_no.nextval;
            p_account_number := 'BY13BNKB3012' || lpad(to_char(v_seq_val), 16, '0');
    
            insert into BankAccounts (
                owner_id, currency_code, opened_by, account_number, account_type,
                overdraft_limit, annual_interest_rate, daily_limit, operation_limit,
                interest_product_code, interest_through
            ) values (
                p_owner_id, upper(trim(p_currency_code)), p_employee_id, p_account_number, v_type,
                p_overdraft_limit, v_rate, p_daily_limit, p_operation_limit, v_product, v_through
            ) returning account_id into p_account_id;

            if p_request_id is not null then
                update AccountRequests set status='APPROVED',account_id=p_account_id,
                    reviewed_by=p_employee_id,reviewed_at=systimestamp
                where request_id=p_request_id and status='PENDING';
                if sql%rowcount<>1 then raise_application_error(-20314,'Заявка уже рассмотрена.'); end if;
                pkg_bank_audit.log_event(p_action_type=>'UPDATE',p_employee_id=>p_employee_id,
                    p_entity_name=>'AccountRequests',p_entity_id=>p_request_id);
            end if;
    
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
            v_pan        varchar2(32767) := regexp_replace(p_card_number, '\s+', '');
            v_pan_hash   raw(32);
            v_pin_hash   raw(32);
        begin
            require_active_employee(p_employee_id);
    
            if v_pan is null or not regexp_like(v_pan, '^[0-9]{16}$', 'c') then
                RAISE_APPLICATION_ERROR(-20303, 'Номер карты должен содержать ровно 16 цифр.');
            end if;
            if trim(p_pin) is null or not regexp_like(trim(p_pin), '^[0-9]{4}$', 'c') then
                RAISE_APPLICATION_ERROR(-20304, 'PIN-код должен состоять из 4 цифр.');
            end if;
            if trim(p_card_holder_name) is null or length(trim(p_card_holder_name)) > 40
               or not regexp_like(upper(trim(p_card_holder_name)), '^[A-Z]+([ .-][A-Z]+)*[.]?$', 'c')
               or trim(p_payment_system) is null
               or upper(trim(p_payment_system)) not in ('VISA', 'MASTERCARD', 'BELKART', 'MIR') then
                RAISE_APPLICATION_ERROR(-20304, 'Некорректное имя держателя карты или платёжная система.');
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


CREATE or REPLACE Package pkg_bank_senior_emp_api authid definer
    as
        procedure create_interest_product(
            p_employee_id in number, p_code in varchar2, p_name in varchar2,
            p_type in varchar2, p_currency in varchar2, p_rate in number,
            p_term_months in number default null, p_min_amount in number default 0
        );
    
        procedure set_interest_rate(
            p_employee_id in number, p_code in varchar2, p_rate in number, p_effective_on in date
        );
    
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
            pkg_bank_session.require_identity('EMPLOYEE', p_employee_id);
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
    
        procedure create_interest_product(
            p_employee_id in number, p_code in varchar2, p_name in varchar2,
            p_type in varchar2, p_currency in varchar2, p_rate in number,
            p_term_months in number default null, p_min_amount in number default 0
        ) is
            v_code varchar2(32767) := upper(trim(p_code));
        begin
            savepoint sp_interest_product;
            require_active_employee(p_employee_id);
            if v_code is null or not regexp_like(v_code, '^[A-Z0-9_]{1,24}$', 'c')
               or trim(p_name) is null or length(trim(p_name)) > 100
               or not pkg_bank_validate.valid_rate(p_rate)
               or not pkg_bank_validate.valid_money(p_min_amount) then
                RAISE_APPLICATION_ERROR(-20313, 'Некорректный код, название, процентная ставка или минимальный взнос.');
            end if;
            if upper(trim(p_type)) = 'DEPOSIT' then
                if p_term_months is null or p_term_months <> trunc(p_term_months)
                   or p_term_months not between 1 and 120 or p_min_amount <= 0 then
                    RAISE_APPLICATION_ERROR(-20313, 'Для вклада укажите срок от 1 до 120 месяцев и положительный минимальный взнос.');
                end if;
            elsif trim(p_type) is null or upper(trim(p_type)) <> 'SAVINGS'
                  or p_term_months is not null or p_min_amount <> 0 then
                RAISE_APPLICATION_ERROR(-20313, 'Для сберегательного тарифа не задаются срок и минимальный взнос.');
            end if;
    
            insert into InterestProducts (product_code, product_name, account_type, currency_code, term_months, min_amount)
            values (v_code, trim(p_name), upper(trim(p_type)), upper(trim(p_currency)), p_term_months, p_min_amount);
            insert into InterestRates (product_code, effective_on, annual_rate)
            values (v_code, trunc(sysdate), p_rate);
    
            pkg_bank_audit.log_event(
                p_action_type => 'INSERT', p_employee_id => p_employee_id, p_entity_name => 'InterestProducts',
                p_entity_id => 0, p_details => 'Создан тариф ' || v_code
            );
            commit;
        exception
            when others then
                rollback to sp_interest_product;
                raise;
        end create_interest_product;
    
        procedure set_interest_rate(
            p_employee_id in number, p_code in varchar2, p_rate in number, p_effective_on in date
        ) is
            v_code varchar2(32767) := upper(trim(p_code));
        begin
            savepoint sp_interest_rate;
            require_active_employee(p_employee_id);
            if v_code is null or not regexp_like(v_code, '^[A-Z0-9_]{1,24}$', 'c')
               or not pkg_bank_validate.valid_rate(p_rate) then
                RAISE_APPLICATION_ERROR(-20313, 'Некорректный код тарифа или процентная ставка.');
            end if;
            if p_effective_on is null or trunc(p_effective_on) <= trunc(sysdate) then
                RAISE_APPLICATION_ERROR(-20313, 'Новую ставку можно назначить начиная с завтрашнего дня.');
            end if;
    
            merge into InterestRates r
            using (select v_code as product_code, trunc(p_effective_on) as effective_on from dual) src
            on (r.product_code = src.product_code and r.effective_on = src.effective_on)
            when matched then update set r.annual_rate = p_rate
            when not matched then insert (product_code, effective_on, annual_rate)
            values (src.product_code, src.effective_on, p_rate);
    
            pkg_bank_audit.log_event(
                p_action_type => 'UPDATE', p_employee_id => p_employee_id, p_entity_name => 'InterestProducts',
                p_entity_id => 0, p_details => 'Изменена ставка тарифа ' || v_code
            );
            commit;
        exception
            when others then
                rollback to sp_interest_rate;
                raise;
        end set_interest_rate;
    
        procedure verify_client_kyc(
            p_employee_id in number,
            p_user_id     in number
        ) is
            v_status BankUsers.user_status%type;
            v_birth BankUsers.date_of_birth%type;
            v_passport UserPassports%rowtype;
        begin
            require_active_employee(p_employee_id);
    
            begin
                select user_status, date_of_birth into v_status, v_birth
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
    
            begin
                select * into v_passport from UserPassports where user_id = p_user_id;
            exception
                when no_data_found then
                    RAISE_APPLICATION_ERROR(-20107, 'Для подтверждения клиента нужны паспортные данные.');
            end;
            pkg_bank_validate.validate_document(v_passport.issuing_country,
                pkg_bank_crypto.decrypt_aes256(v_passport.passport_number_enc),
                pkg_bank_crypto.decrypt_aes256(v_passport.personal_number_enc),
                v_birth, v_passport.issue_date, v_passport.expiry_date);
    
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
            savepoint sp_cash_deposit;
            require_active_employee(p_employee_id);
    
            if not pkg_bank_validate.valid_money(p_amount) or p_amount <= 0 then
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
    
            pkg_bank_interest.credit_account(v_acc, p_amount);
    
            insert into Operations (
                from_account_id, to_account_id, operation_type, operation_status, amount, description
            ) values (
                null, p_account_id, 'DEPOSIT', 'COMPLETED', p_amount, nvl(trim(p_description), 'Пополнение счёта в кассе')
            ) returning operation_id into p_operation_id;
    
            pkg_bank_audit.log_event(
                p_action_type => 'INSERT',
                p_employee_id => p_employee_id,
                p_entity_name => 'Operations',
                p_entity_id   => p_operation_id,
                p_details     => 'Пополнение счёта ' || v_acc.account_number || ' на ' || to_char(p_amount, 'FM999999999999990.00') || ' ' || v_acc.currency_code
            );
            commit;
        exception
            when others then
                rollback to sp_cash_deposit;
                raise;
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
    
            if not pkg_bank_validate.valid_limits(p_daily_limit, p_operation_limit) then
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
    
            if v_acc.account_type = 'SAVINGS' and v_acc.interest_through < trunc(sysdate) - 1 then
                RAISE_APPLICATION_ERROR(-20314, 'Перед закрытием нужно завершить начисление процентов за прошедшие дни.');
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


CREATE or REPLACE Package pkg_bank_admin_api authid definer
    as
        procedure set_oracle_role(
            p_admin_id in number,
            p_username in varchar2,
            p_role     in varchar2,
            p_grant    in number
        );
    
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
            pkg_bank_session.require_identity('ADMIN', p_admin_id);
            pkg_bank_session.require_admin;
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
    
        procedure set_oracle_role(
            p_admin_id in number,
            p_username in varchar2,
            p_role     in varchar2,
            p_grant    in number
        ) is
            v_username varchar2(128) := upper(trim(p_username));
            v_role     varchar2(128) := upper(trim(p_role));
        begin
            require_active_admin(p_admin_id);
    
            if v_username is null or v_username not in ('BANK_CLIENT', 'BANK_EMP', 'BANK_SENIOR_EMP')
                or v_role is null or v_role not in ('RL_BANK_CLIENT', 'RL_BANK_EMP', 'RL_BANK_SENIOR_EMP', 'RL_BANK_ADMIN')
                or p_grant is null or p_grant not in (0, 1)
            then
                RAISE_APPLICATION_ERROR(-20408, 'Допустимы только прикладные роли и управляемые учётные записи банка.');
            end if;
    
            if p_grant = 1 then
                execute immediate 'GRANT ' || v_role || ' TO ' || v_username;
            else
                execute immediate 'REVOKE ' || v_role || ' FROM ' || v_username;
            end if;
    
            pkg_bank_audit.log_event_auto(
                p_action_type => 'UPDATE',
                p_admin_id    => p_admin_id,
                p_entity_name => 'OracleRole',
                p_entity_id   => p_admin_id,
                p_details     => case when p_grant = 1 then 'GRANT ' else 'REVOKE ' end || v_role || ' / ' || v_username
            );
        end set_oracle_role;
    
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
    
            if p_password is null or length(p_password) < 8 or lengthb(p_password) > 256
               or trim(p_password) is null then
                RAISE_APPLICATION_ERROR(-20402, 'Пароль сотрудника должен содержать не менее 8 символов и занимать не более 256 байт.');
            end if;
            if not pkg_bank_validate.valid_name(p_first_name) or not pkg_bank_validate.valid_name(p_last_name)
               or (p_father_name is not null and not pkg_bank_validate.valid_name(p_father_name))
               or not pkg_bank_validate.valid_email(p_email) or not pkg_bank_validate.valid_phone(p_phone)
               or trim(p_position_name) is null or length(trim(p_position_name)) > 50 then
                RAISE_APPLICATION_ERROR(-20402, 'Проверьте ФИО, должность, e-mail и телефон сотрудника.');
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
    
            if trim(p_position_name) is null or length(trim(p_position_name)) > 50 then
                RAISE_APPLICATION_ERROR(-20402, 'Должность должна содержать от 1 до 50 символов.');
            end if;
    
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
    
            if (p_first_name is not null and not pkg_bank_validate.valid_name(p_first_name))
               or (p_last_name is not null and not pkg_bank_validate.valid_name(p_last_name))
               or (trim(p_father_name) is not null and not pkg_bank_validate.valid_name(p_father_name)) then
                RAISE_APPLICATION_ERROR(-20406, 'Имя, фамилия и отчество должны содержать буквы.');
            end if;
            if p_email is not null and not pkg_bank_validate.valid_email(p_email) then
                RAISE_APPLICATION_ERROR(-20406, 'Некорректный формат e-mail.');
            end if;
            if p_phone is not null and not pkg_bank_validate.valid_phone(p_phone) then
                RAISE_APPLICATION_ERROR(-20406, 'Некорректный формат номера телефона.');
            end if;
    
            v_new_first  := nvl(trim(p_first_name), v_old_first);
            v_new_last   := nvl(trim(p_last_name), v_old_last);
            v_new_father := case when p_father_name is not null then trim(p_father_name) else v_old_father end;
            v_new_email  := nvl(lower(trim(p_email)), v_old_email);
            v_new_phone  := nvl(trim(p_phone), v_old_phone);
    
    
    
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


CREATE or REPLACE Package pkg_bank_json_api authid definer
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

        procedure import_demo_data(
            p_admin_id in number,
            p_json     in clob,
            p_clients  out number,
            p_accounts out number,
            p_count    out number,
            p_total    out number
        );
    end pkg_bank_json_api;
    /


CREATE or REPLACE Package Body pkg_bank_json_api
    as
        procedure require_active_admin(p_admin_id in number)
            is
                v_status varchar2(20);
            begin
                pkg_bank_session.require_identity('ADMIN', p_admin_id);
                pkg_bank_session.require_admin;

                SELECT admin_status
                    into v_status
                    FROM Administrators
                    WHERE admin_id = p_admin_id;

                if v_status <> 'ACTIVE' then
                    RAISE_APPLICATION_ERROR(-20401, 'Учётная запись администратора заблокирована.');
                end if;
            exception
                when no_data_found then
                    RAISE_APPLICATION_ERROR(-20401, 'Администратор не найден.');
            end require_active_admin;


        procedure validate_json_text(p_json in clob)
            is
                v_valid number;
            begin
                if p_json is null then
                    RAISE_APPLICATION_ERROR(-20501, 'Пустой JSON-документ.');
                end if;
                SELECT
                    CASE WHEN p_json is json then 1 else 0 end
                    into v_valid
                    from dual;

                if v_valid = 0 then
                    RAISE_APPLICATION_ERROR(-20501, 'Некорректный синтаксис JSON.');
                end if;
            end validate_json_text;


        procedure validate_filename(p_filename in varchar2)
            is
            begin
                if p_filename is null
                   or instr(p_filename, '..') > 0
                   or not regexp_like(p_filename, '^[A-Za-z0-9_.-]+\.json$')
                then
                    RAISE_APPLICATION_ERROR(-20502, 'Недопустимое имя файла JSON.');
                end if;
            end validate_filename;


        procedure export_clients_json(p_admin_id in number, p_json out clob)
            is
            begin
                require_active_admin(p_admin_id);

                SELECT nvl(
                    JSON_ARRAYAGG(
                        JSON_OBJECT(
                            'userId' value user_id,
                            'fullNameMasked' value full_name_masked,
                            'emailMasked' value email_masked,
                            'phoneMasked' value phone_masked,
                            'kycVerified' value kyc_verified,
                            'status' value user_status,
                            'registeredAt' value to_char(registered_at, 'YYYY-MM-DD"T"HH24:MI:SS')
                        )
                        order by user_id
                        returning clob
                    ),
                    to_clob('[]')
                )
                    into p_json
                    FROM v_clients_masked;

                pkg_bank_audit.log_event(
                    p_action_type => 'INSERT',
                    p_admin_id => p_admin_id,
                    p_entity_name => 'BankUsers',
                    p_entity_id => p_admin_id,
                    p_details => 'Экспорт маскированного списка клиентов в JSON'
                );
                commit;
            end export_clients_json;


        procedure export_operations_json(p_admin_id  in number, p_from_date in timestamp, p_to_date in timestamp, p_json out clob)
            is
            begin
                require_active_admin(p_admin_id);

                SELECT nvl(
                    JSON_ARRAYAGG(
                        JSON_OBJECT(
                            'operationId' value op.operation_id,
                            'operationType' value op.operation_type,
                            'operationStatus' value op.operation_status,
                            'fromAccountNumber' value ba_from.account_number,
                            'toAccountNumber' value ba_to.account_number,
                            'currency' value coalesce(ba_from.currency_code, ba_to.currency_code),
                            'amount' value op.amount,
                            'description' value op.description,
                            'createdAt' value to_char(op.created_at, 'YYYY-MM-DD"T"HH24:MI:SS.FF3')
                        )
                        order by op.created_at desc, op.operation_id desc
                        returning clob
                    ),
                    to_clob('[]')
                )
                    into p_json
                    FROM Operations op
                        left join BankAccounts ba_from on ba_from.account_id = op.from_account_id
                        left join BankAccounts ba_to on ba_to.account_id = op.to_account_id
                    WHERE op.created_at >= p_from_date and op.created_at < p_to_date;

                pkg_bank_audit.log_event(
                    p_action_type => 'INSERT',
                    p_admin_id    => p_admin_id,
                    p_entity_name => 'Operations',
                    p_entity_id   => p_admin_id,
                    p_details     => 'Экспорт операций в JSON'
                );
                commit;
            end export_operations_json;


        procedure export_json_to_file(p_admin_id in number, p_filename in varchar2, p_json in clob)
            is
                v_file UTL_FILE.FILE_TYPE;
                v_len pls_integer;
                v_pos pls_integer := 1;
                v_chunk varchar2(8000 char);
                v_raw raw(32767);
            begin
                require_active_admin(p_admin_id);
                validate_filename(p_filename);
                validate_json_text(p_json);

                v_file := UTL_FILE.FOPEN('BANK_JSON_DIR', p_filename, 'wb', 32767);
                v_len := DBMS_LOB.GETLENGTH(p_json);

                while v_pos <= v_len
                    loop
                        v_chunk := DBMS_LOB.SUBSTR(p_json, 8000, v_pos);
                        v_raw := UTL_I18N.STRING_TO_RAW(v_chunk, 'AL32UTF8');
                        UTL_FILE.PUT_RAW(v_file, v_raw, true);
                        v_pos := v_pos + length(v_chunk);
                    end loop;

                UTL_FILE.FCLOSE(v_file);

                pkg_bank_audit.log_event(
                    p_action_type => 'INSERT',
                    p_admin_id => p_admin_id,
                    p_entity_name => 'Administrators',
                    p_entity_id => p_admin_id,
                    p_details => 'Экспорт JSON в файл: ' || p_filename
                );
                commit;
            exception
                when others then
                    if UTL_FILE.IS_OPEN(v_file) then
                        UTL_FILE.FCLOSE(v_file);
                    end if;
                    raise;
            end export_json_to_file;


        procedure import_json_from_file(p_admin_id in number, p_filename in varchar2, p_json out clob)
            is
                v_bfile       bfile;
                v_dest_offset integer := 1;
                v_src_offset  integer := 1;
                v_lang_ctx    integer := DBMS_LOB.DEFAULT_LANG_CTX;
                v_warning     integer;
            begin
                require_active_admin(p_admin_id);
                validate_filename(p_filename);

                -- Ссылка на файл json --
                v_bfile := BFILENAME('BANK_JSON_DIR', p_filename);
                DBMS_LOB.CREATETEMPORARY(p_json, true);
                DBMS_LOB.OPEN(v_bfile, DBMS_LOB.LOB_READONLY);

                DBMS_LOB.LOADCLOBFROMFILE(
                    dest_lob => p_json,
                    src_bfile => v_bfile,
                    amount => DBMS_LOB.LOBMAXSIZE,
                    dest_offset => v_dest_offset,
                    src_offset => v_src_offset,
                    bfile_csid => NLS_CHARSET_ID('AL32UTF8'),
                    lang_context => v_lang_ctx,
                    warning => v_warning
                );
                DBMS_LOB.CLOSE(v_bfile);

                validate_json_text(p_json);

                pkg_bank_audit.log_event(
                    p_action_type => 'INSERT',
                    p_admin_id => p_admin_id,
                    p_entity_name => 'Administrators',
                    p_entity_id => p_admin_id,
                    p_details => 'Чтение JSON из файла: ' || p_filename
                );
                commit;
            exception
                when others then
                    if DBMS_LOB.ISOPEN(v_bfile) = 1 then
                        DBMS_LOB.CLOSE(v_bfile);
                    end if;
                    raise;
            end import_json_from_file;


        procedure import_demo_data(p_admin_id in number, p_json in clob, p_clients out number, p_accounts out number, p_count out number, p_total out number)
            is
                -- Надо как-то связать полученные из json объекты и id уже существующих объектов бд чтобы в дальнейшем обработать--
                type numbers_by_ref is table of number index by pls_integer;
                type codes_by_ref is table of varchar2(32) index by pls_integer;
                type dates_by_ref is table of date index by pls_integer;

                type t_num_list is table of number index by pls_integer;
                type t_str_list is table of varchar2(250 char) index by pls_integer;
                type t_kind_list is table of varchar2(20) index by pls_integer;
                type t_ts_list is table of timestamp(6) index by pls_integer;

                client_ids numbers_by_ref;
                account_ids numbers_by_ref;
                balances numbers_by_ref;
                overdrafts numbers_by_ref;
                acc_currencies codes_by_ref;
                acc_types codes_by_ref;
                acc_statuses codes_by_ref;
                deposit_funded dates_by_ref;
                deposit_due dates_by_ref;
                card_ids numbers_by_ref;
                card_acc_refs numbers_by_ref;

                client_id number;
                account_id_value number;
                card_id_value number;
                employee_id_value number;
                base_day date := trunc(sysdate) - 90;
                default_issue_day date := trunc(sysdate) - 366;
                default_expiry_day date := add_months(trunc(sysdate), 60);
                has_accounts boolean := false;
                source_id number;
                target_id number;
                previous_day number := -1;

                v_email varchar2(254 char);
                v_phone varchar2(16 char);
                v_password varchar2(256);
                v_user_status varchar2(20);
                v_kyc char(1);
                v_birth date;
                v_issue date;
                v_expiry date;
                v_reg_at timestamp(6);

                v_acc_status varchar2(20);
                v_overdraft number;
                v_rate number;
                v_product varchar2(24 char);
                v_through date;
                v_opened_at timestamp(6);
                v_closed_at timestamp(6);
                v_match number;

                v_pan_hash raw(32);
                v_pin_hash raw(32);
                v_card_status varchar2(20);
                v_issued_at timestamp(6);
                v_card_closed_at timestamp(6);

                v_cards_count number := 0;
                v_card_ops_count number := 0;
                v_card_req_count number := 0;
                v_sec_offset number;
                v_batch_size number := 0;
                c_batch_limit constant pls_integer := 5000;

                v_from_ids t_num_list;
                v_to_ids t_num_list;
                v_kinds t_kind_list;
                v_amounts t_num_list;
                v_notes t_str_list;
                v_created t_ts_list;
                v_op_card_ids t_num_list;

                v_upd_acc_ids t_num_list;
                v_upd_balances t_num_list;
                v_dep_acc_ids t_num_list;
                v_dep_funded t_ts_list;
                v_dep_due t_ts_list;
                v_upd_idx pls_integer := 0;
                v_dep_idx pls_integer := 0;

                procedure check_duplicate_client(p_passport varchar2, p_personal varchar2, p_email varchar2, p_phone varchar2)
                    is
                        conflicting_client number;
                    begin
                        SELECT min(user_id)
                            into conflicting_client
                            FROM UserPassports
                            WHERE issuing_country = 'BY' and passport_number_hash = pkg_bank_crypto.compute_hmac('BY:' || p_passport);

                        if conflicting_client is not null then
                            raise_application_error(-20531, 'Клиент с номером паспорта ' || p_passport || ' уже существует (ID ' || conflicting_client || ').');
                        end if;

                        SELECT min(user_id)
                            into conflicting_client
                            FROM UserPassports
                            WHERE issuing_country = 'BY' and personal_number_hash = pkg_bank_crypto.compute_hmac('BY:' || p_personal);

                        if conflicting_client is not null then
                            raise_application_error(-20531, 'Личный номер в записи с паспортом ' || p_passport || ' уже используется (ID ' || conflicting_client || ').');
                        end if;

                        SELECT min(user_id)
                            into conflicting_client
                            FROM BankUsers
                            WHERE contact_email = p_email or contact_phone = p_phone;

                        if conflicting_client is not null then
                            raise_application_error(-20531, 'Телефон или почта в записи с паспортом ' || p_passport || ' уже используются (ID ' || conflicting_client || ').');
                        end if;
                    end check_duplicate_client;


                -- Сбрасываем бач по таблицам --
                procedure flush_operations_batch
                    is
                        v_new_op_ids t_num_list; -- Все операции --
                        v_cop_op_ids t_num_list; -- Где указаны карты --
                        v_cop_card_ids t_num_list;
                        v_cop_idx pls_integer := 0; -- Обработанные операции --
                    begin
                        if v_batch_size = 0 then
                            return;
                        end if;

                        forall i in 1 .. v_batch_size
                            insert into Operations(from_account_id, to_account_id, operation_type, amount, description, created_at)
                                            values(v_from_ids(i), v_to_ids(i), v_kinds(i), v_amounts(i), v_notes(i), v_created(i))
                                            returning operation_id bulk collect into v_new_op_ids;

                        for i in 1 .. v_new_op_ids.count loop
                            if v_op_card_ids(i) is not null then
                                v_cop_idx := v_cop_idx + 1;
                                v_cop_op_ids(v_cop_idx) := v_new_op_ids(i);
                                v_cop_card_ids(v_cop_idx) := v_op_card_ids(i);
                            end if;
                        end loop;

                        if v_cop_idx > 0 then
                            forall j in 1 .. v_cop_idx
                                insert into CardOperations(operation_id, card_id)
                                                    values(v_cop_op_ids(j), v_cop_card_ids(j));
                            v_card_ops_count := v_card_ops_count + v_cop_idx;
                        end if;

                        v_from_ids.delete;
                        v_to_ids.delete;
                        v_kinds.delete;
                        v_amounts.delete;
                        v_notes.delete;
                        v_created.delete;
                        v_op_card_ids.delete;
                        v_batch_size := 0;
                    end flush_operations_batch;


                begin
                    require_active_admin(p_admin_id);
                    validate_json_text(p_json);

                    SELECT min(employee_id)
                        into employee_id_value
                        FROM Employees
                        WHERE employee_status = 'ACTIVE';

                    if employee_id_value is null then
                        raise_application_error(-20532, 'Для импорта нужен активный сотрудник банка.');
                    end if;

                    has_accounts := json_exists(p_json, '$.accounts[0]');
                    p_clients := 0;
                    p_accounts := 0;
                    p_count := 0;

                    for c in (
                        SELECT j.*
                            FROM json_table(p_json, '$.clients[*]' error on error columns(
                                row_no for ordinality, -- Нумеруем выбранные id по порядку --
                                ref number path '$.ref',
                                first_name varchar2(70 char) path '$.firstName',
                                last_name varchar2(70 char) path '$.lastName',
                                father_name varchar2(70 char) path '$.fatherName' null on empty,
                                birth_text varchar2(10) path '$.birthDate',
                                gender varchar2(1) path '$.gender',
                                email varchar2(254 char) path '$.email',
                                phone varchar2(16 char) path '$.phone',
                                password_raw varchar2(256) path '$.password' null on empty,
                                user_status varchar2(20) path '$.status' null on empty,
                                passport_no varchar2(20) path '$.passportNumber',
                                personal_no varchar2(20) path '$.personalNumber',
                                issue_text varchar2(10) path '$.issueDate' null on empty,
                                expiry_text varchar2(10) path '$.expiryDate' null on empty,
                                reg_days_ago number path '$.registeredDaysAgo' null on empty
                            )
                        ) j order by j.row_no
                    ) loop
                        v_email := lower(trim(c.email));
                        v_phone := trim(c.phone);
                        v_user_status := upper(nvl(trim(c.user_status), 'ACTIVE'));

                        if c.ref is null or c.ref not between 1 and 2147483647 or c.ref <> trunc(c.ref) or not pkg_bank_validate.valid_email(v_email) or c.gender is null or c.gender not in ('M', 'F') or not pkg_bank_validate.valid_name(c.first_name) or not pkg_bank_validate.valid_name(c.last_name) or (trim(c.father_name) is not null and not pkg_bank_validate.valid_name(c.father_name)) or not pkg_bank_validate.valid_phone(v_phone) or v_user_status not in ('PENDING', 'ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED') then
                            raise_application_error(-20530, 'Некорректная запись клиента № ' || c.row_no || '.');
                        end if;

                        v_birth := to_date(c.birth_text, 'FXYYYY-MM-DD');
                        v_issue := case when c.issue_text is not null then to_date(c.issue_text, 'FXYYYY-MM-DD') else default_issue_day end;
                        v_expiry := case when c.expiry_text is not null then to_date(c.expiry_text, 'FXYYYY-MM-DD') else default_expiry_day end;
                        pkg_bank_validate.validate_document('BY', c.passport_no, c.personal_no, v_birth, v_issue, v_expiry);

                        if client_ids.exists(c.ref) then
                            raise_application_error(-20530, 'Повтор ссылки на клиента в записи № ' || c.row_no || '.');
                        end if;
                        check_duplicate_client(c.passport_no, c.personal_no, v_email, v_phone);

                        v_kyc := case when v_user_status = 'PENDING' then '0' else '1' end;
                        v_password := case when trim(c.password_raw) is not null then c.password_raw else substr(v_email, 1, instr(v_email, '@') - 1) end;
                        v_reg_at := cast(trunc(sysdate) - greatest(0, nvl(c.reg_days_ago, 120)) as timestamp) + numtodsinterval(mod(c.row_no * 37, 50000) + 28800, 'SECOND');

                        begin
                            INSERT into BankUsers(first_name, last_name, father_name, date_of_birth, gender, contact_email, contact_phone, user_password, kyc_verified, user_status, registered_at)
                                            VALUES(trim(c.first_name), trim(c.last_name), trim(c.father_name), v_birth, c.gender, v_email, v_phone, v_password, v_kyc, v_user_status, v_reg_at)
                                            returning user_id into client_id;

                            INSERT into UserPassports(user_id, issuing_country, passport_number_enc, passport_number_hash, personal_number_enc, personal_number_hash, issue_date, expiry_date)
                                                VALUES(client_id, 'BY', pkg_bank_crypto.encrypt_aes256(c.passport_no), pkg_bank_crypto.compute_hmac('BY:' || c.passport_no), pkg_bank_crypto.encrypt_aes256(c.personal_no), pkg_bank_crypto.compute_hmac('BY:' || c.personal_no), v_issue, v_expiry);

                            if not has_accounts then
                                insert into BankAccounts(owner_id, currency_code, opened_by, account_number, account_type, daily_limit, operation_limit, opened_at)
                                                    values(client_id, 'BYN', employee_id_value, 'BY13DEMO3013' || to_char(client_id, 'FM0000000000000000'), 'CURRENT', 100000, 50000, base_day)
                                                    returning account_id into account_id_value;

                                account_ids(c.ref) := account_id_value;
                                balances(c.ref) := 0;
                                overdrafts(c.ref) := 0;
                                acc_currencies(c.ref) := 'BYN';
                                acc_types(c.ref) := 'CURRENT';
                                acc_statuses(c.ref) := 'ACTIVE';
                                p_accounts := p_accounts + 1;
                            end if;
                        exception when dup_val_on_index then
                            check_duplicate_client(c.passport_no, c.personal_no, v_email, v_phone);
                            raise_application_error(-20531, 'Не удалось сохранить клиента с паспортом ' || c.passport_no || ' из-за совпадения реквизитов.');
                        end;

                        client_ids(c.ref) := client_id;
                        p_clients := p_clients + 1;
                    end loop;

                    if p_clients = 0 then
                        raise_application_error(-20530, 'В файле нет клиентов для импорта.');
                    end if;

                    if has_accounts then
                        for a in (
                            select j.* from json_table(p_json, '$.accounts[*]' error on error columns(
                                row_no for ordinality,
                                ref number path '$.ref',
                                client_ref number path '$.clientRef',
                                acc_no varchar2(34 char) path '$.number',
                                currency varchar2(3 char) path '$.currency',
                                acc_type varchar2(20) path '$.type',
                                acc_status varchar2(20) path '$.status' null on empty,
                                overdraft number path '$.overdraftLimit' null on empty,
                                rate number path '$.annualRate' null on empty,
                                product_code varchar2(24 char) path '$.productCode' null on empty,
                                daily_lim number path '$.dailyLimit',
                                op_lim number path '$.operationLimit',
                                opened_days_ago number path '$.openedDaysAgo' null on empty
                            )) j order by j.row_no
                        ) loop
                            v_acc_status := upper(nvl(trim(a.acc_status), 'ACTIVE'));
                            v_overdraft := nvl(a.overdraft, 0);
                            v_rate := nvl(a.rate, 0);

                            if a.ref is null or a.ref not between 1 and 2147483647 or a.ref <> trunc(a.ref)
                               or account_ids.exists(a.ref)
                               or a.client_ref is null or not client_ids.exists(a.client_ref)
                               or a.acc_no is null or not regexp_like(a.acc_no, '^[A-Z]{2}[0-9]{2}[A-Z0-9]{1,30}$', 'c')
                               or a.currency is null or a.currency not in ('BYN', 'USD', 'EUR')
                               or a.acc_type is null or a.acc_type not in ('CURRENT', 'SAVINGS', 'DEPOSIT', 'CREDIT')
                               or v_acc_status not in ('ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED')
                               or not pkg_bank_validate.valid_limits(a.daily_lim, a.op_lim)
                               or not pkg_bank_validate.valid_money(v_overdraft)
                               or (a.acc_type <> 'CREDIT' and v_overdraft <> 0)
                               or not pkg_bank_validate.valid_rate(v_rate) then
                                raise_application_error(-20530, 'Некорректная запись счёта № ' || a.row_no || '.');
                            end if;

                            v_product := upper(trim(a.product_code));
                            v_through := null;
                            if a.acc_type in ('SAVINGS', 'DEPOSIT') then
                                if a.acc_type = 'SAVINGS' then
                                    v_product := nvl(v_product, 'SAV_' || a.currency);
                                    v_through := trunc(sysdate) - 1;
                                else
                                    v_product := nvl(v_product, 'DEP_BYN_6');
                                end if;
                                select count(*) into v_match from InterestProducts
                                where product_code = v_product and account_type = a.acc_type and currency_code = a.currency;
                                if v_match = 0 then
                                    raise_application_error(-20530, 'Неизвестный процентный тариф ' || v_product || ' в записи счёта № ' || a.row_no || '.');
                                end if;
                                if a.rate is null then
                                    v_rate := nvl(pkg_bank_interest.annual_rate(v_product, sysdate), 0);
                                end if;
                            elsif v_product is not null then
                                raise_application_error(-20530, 'Тариф допустим только для SAVINGS и DEPOSIT в счёте № ' || a.row_no || '.');
                            end if;

                            v_opened_at := cast(trunc(sysdate) - greatest(91, nvl(a.opened_days_ago, 95)) as timestamp)
                                         + numtodsinterval(mod(a.row_no * 53, 40000) + 32400, 'SECOND');
                            v_closed_at := case
                                when v_acc_status = 'CLOSED' then
                                    greatest(v_opened_at + numtodsinterval(1, 'HOUR'), cast(base_day + 89 as timestamp) + numtodsinterval(86300, 'SECOND'))
                                else null
                            end;

                            begin
                                insert into BankAccounts(owner_id, currency_code, opened_by, account_number, account_type, account_status, overdraft_limit, annual_interest_rate, daily_limit, operation_limit, interest_product_code, interest_through, opened_at, closed_at)
                                    values (
                                        client_ids(a.client_ref), a.currency, employee_id_value, a.acc_no, a.acc_type, v_acc_status,
                                        v_overdraft, v_rate, a.daily_lim, a.op_lim,
                                        v_product, v_through, v_opened_at, v_closed_at
                                    ) returning account_id into account_id_value;
                            exception when dup_val_on_index then
                                raise_application_error(-20531, 'Счёт с номером ' || a.acc_no || ' уже существует.');
                            end;

                            account_ids(a.ref) := account_id_value;
                            balances(a.ref) := 0;
                            overdrafts(a.ref) := v_overdraft;
                            acc_currencies(a.ref) := a.currency;
                            acc_types(a.ref) := a.acc_type;
                            acc_statuses(a.ref) := v_acc_status;
                            p_accounts := p_accounts + 1;
                        end loop;
                    end if;

                    if account_ids.count = 0 then
                        raise_application_error(-20530, 'В файле нет счетов для импорта.');
                    end if;

                    if json_exists(p_json, '$.cards[0]') then
                        for k in (
                            select j.* from json_table(p_json, '$.cards[*]' error on error columns(
                                row_no for ordinality,
                                ref number path '$.ref',
                                acc_ref number path '$.accountRef',
                                card_type varchar2(20 char) path '$.cardType',
                                pan varchar2(19) path '$.cardNumber',
                                holder varchar2(40 char) path '$.holderName',
                                payment_sys varchar2(20 char) path '$.paymentSystem',
                                pin varchar2(4) path '$.pin',
                                card_status varchar2(20 char) path '$.status' null on empty,
                                issued_days_ago number path '$.issuedDaysAgo' null on empty,
                                expiry_text varchar2(10) path '$.expiryDate'
                            )) j order by j.row_no
                        ) loop
                            v_card_status := upper(nvl(trim(k.card_status), 'ACTIVE'));
                            if k.ref is null or k.ref not between 1 and 2147483647 or k.ref <> trunc(k.ref)
                               or card_ids.exists(k.ref)
                               or k.acc_ref is null or not account_ids.exists(k.acc_ref)
                               or k.pan is null or not regexp_like(k.pan, '^[0-9]{16}$', 'c')
                               or k.pin is null or not regexp_like(k.pin, '^[0-9]{4}$', 'c')
                               or k.card_type is null or upper(trim(k.card_type)) not in ('CLASSIC', 'GOLD', 'PLATINUM')
                               or k.payment_sys is null or upper(trim(k.payment_sys)) not in ('VISA', 'MASTERCARD', 'BELKART', 'MIR')
                               or v_card_status not in ('ACTIVE', 'FROZEN', 'BLOCKED', 'EXPIRED', 'CLOSED')
                               or k.holder is null or not regexp_like(upper(trim(k.holder)), '^[A-Z][A-Z .-]*$', 'c') then
                                raise_application_error(-20530, 'Некорректная запись карты № ' || k.row_no || '.');
                            end if;

                            v_issued_at := cast(trunc(sysdate) - greatest(91, nvl(k.issued_days_ago, 92)) as timestamp)
                                         + numtodsinterval(mod(k.row_no * 29, 40000) + 32400, 'SECOND');
                            v_expiry := to_date(k.expiry_text, 'FXYYYY-MM-DD');
                            if v_expiry <= trunc(v_issued_at) then
                                raise_application_error(-20530, 'Срок действия карты № ' || k.row_no || ' должен быть позже даты выпуска.');
                            end if;
                            v_card_closed_at := case
                                when v_card_status = 'CLOSED' then
                                    greatest(v_issued_at + numtodsinterval(1, 'HOUR'), cast(base_day + 89 as timestamp) + numtodsinterval(86300, 'SECOND'))
                                else null
                            end;

                            v_pan_hash := pkg_bank_crypto.compute_hmac(k.pan);
                            v_pin_hash := pkg_bank_crypto.compute_hmac(RAWTOHEX(v_pan_hash) || ':' || k.pin);

                            begin
                                insert into BankCards(account_id, card_type_code, issued_by, card_number_enc, card_number_hash, card_last4, card_holder_name, payment_system, expiry_date, pin_hash, card_status, issued_at, closed_at)
                                    values (account_ids(k.acc_ref), upper(trim(k.card_type)), employee_id_value, pkg_bank_crypto.encrypt_aes256(k.pan), v_pan_hash, substr(k.pan, -4), upper(trim(k.holder)), upper(trim(k.payment_sys)), v_expiry, v_pin_hash, v_card_status, v_issued_at, v_card_closed_at)
                                    returning card_id into card_id_value;
                            exception when dup_val_on_index then
                                raise_application_error(-20531, 'Карта в записи № ' || k.row_no || ' дублирует уже существующую карту.');
                            end;

                            card_ids(k.ref) := card_id_value;
                            card_acc_refs(k.ref) := k.acc_ref;
                            v_cards_count := v_cards_count + 1;
                        end loop;
                    end if;

                    for o in (
                        select j.* from json_table(p_json, '$.operations[*]' error on error columns(
                            row_no for ordinality,
                            source_ref number path '$.fromRef' null on empty,
                            target_ref number path '$.toRef' null on empty,
                            kind varchar2(20) path '$.type',
                            amount number path '$.amount',
                            day_offset number path '$.day',
                            sec_offset number path '$.sec' null on empty,
                            note varchar2(250 char) path '$.description',
                            card_ref number path '$.cardRef' null on empty
                        )) j
                        order by j.row_no
                    ) loop
                        if o.day_offset is null or o.day_offset not between 0 and 89
                           or o.day_offset <> trunc(o.day_offset) or o.day_offset < previous_day
                           or not pkg_bank_validate.valid_money(o.amount) or o.amount <= 0 or o.amount > 500000
                           or o.kind is null or o.kind not in ('DEPOSIT', 'TRANSFER', 'PAYMENT', 'WITHDRAWAL', 'INTEREST')
                           or (o.kind in ('DEPOSIT', 'INTEREST', 'TRANSFER') and o.target_ref is null)
                           or (o.kind in ('PAYMENT', 'WITHDRAWAL') and o.target_ref is not null)
                           or (o.kind in ('DEPOSIT', 'INTEREST') and o.source_ref is not null)
                           or (o.kind not in ('DEPOSIT', 'INTEREST') and o.source_ref is null)
                           or (o.kind = 'TRANSFER' and o.source_ref = o.target_ref)
                           or trim(o.note) is null then
                            raise_application_error(-20530, 'Некорректная операция № ' || o.row_no);
                        end if;

                        v_sec_offset := nvl(o.sec_offset, mod(o.row_no, 86400));
                        if v_sec_offset < 0 or v_sec_offset > 86399 or v_sec_offset <> trunc(v_sec_offset) then
                            raise_application_error(-20530, 'Некорректное время операции № ' || o.row_no);
                        end if;

                        previous_day := o.day_offset;
                        source_id := null;
                        target_id := null;

                        if o.source_ref is not null then
                            if o.source_ref <> trunc(o.source_ref) or not account_ids.exists(o.source_ref)
                               or (balances(o.source_ref) - o.amount) < -overdrafts(o.source_ref) then
                                raise_application_error(-20530, 'Недопустимое списание в операции № ' || o.row_no);
                            end if;
                            source_id := account_ids(o.source_ref);
                            balances(o.source_ref) := balances(o.source_ref) - o.amount;
                        end if;

                        if o.target_ref is not null then
                            if o.target_ref <> trunc(o.target_ref) or not account_ids.exists(o.target_ref) then
                                raise_application_error(-20530, 'Неизвестный получатель в операции № ' || o.row_no);
                            end if;
                            if o.kind = 'TRANSFER' and acc_currencies(o.source_ref) <> acc_currencies(o.target_ref) then
                                raise_application_error(-20530, 'Межвалютный перевод в операции № ' || o.row_no);
                            end if;
                            target_id := account_ids(o.target_ref);
                            balances(o.target_ref) := balances(o.target_ref) + o.amount;
                            if o.kind = 'DEPOSIT' and acc_types(o.target_ref) = 'DEPOSIT' and not deposit_funded.exists(o.target_ref) then
                                deposit_funded(o.target_ref) := base_day + o.day_offset;
                                deposit_due(o.target_ref) := add_months(base_day + o.day_offset, 6);
                            end if;
                        end if;

                        if o.card_ref is not null then
                            if o.source_ref is null or not card_ids.exists(o.card_ref) or card_acc_refs(o.card_ref) <> o.source_ref then
                                raise_application_error(-20530, 'Некорректная привязка карты в операции № ' || o.row_no);
                            end if;
                        end if;

                        v_batch_size := v_batch_size + 1;
                        v_from_ids(v_batch_size) := source_id;
                        v_to_ids(v_batch_size) := target_id;
                        v_kinds(v_batch_size) := o.kind;
                        v_amounts(v_batch_size) := o.amount;
                        v_notes(v_batch_size) := o.note;
                        v_created(v_batch_size) := cast(base_day + o.day_offset as timestamp) + numtodsinterval(v_sec_offset, 'SECOND');
                        v_op_card_ids(v_batch_size) := case when o.card_ref is not null then card_ids(o.card_ref) else null end;

                        if v_batch_size >= c_batch_limit then
                            flush_operations_batch;
                        end if;
                        p_count := p_count + 1;
                    end loop;

                    flush_operations_batch;

                    declare
                        ref_key pls_integer := account_ids.first;
                    begin
                        while ref_key is not null loop
                            if acc_statuses(ref_key) = 'CLOSED' and balances(ref_key) <> 0 then
                                raise_application_error(-20530, 'Закрытый счёт № ' || ref_key || ' должен иметь нулевой баланс.');
                            end if;
                            v_upd_idx := v_upd_idx + 1;
                            v_upd_acc_ids(v_upd_idx) := account_ids(ref_key);
                            v_upd_balances(v_upd_idx) := balances(ref_key);

                            if deposit_funded.exists(ref_key) then
                                v_dep_idx := v_dep_idx + 1;
                                v_dep_acc_ids(v_dep_idx) := account_ids(ref_key);
                                v_dep_funded(v_dep_idx) := deposit_funded(ref_key);
                                v_dep_due(v_dep_idx) := deposit_due(ref_key);
                            end if;
                            ref_key := account_ids.next(ref_key);
                        end loop;
                    end;

                    if v_upd_idx > 0 then
                        forall i in 1 .. v_upd_idx
                            update BankAccounts set balance = v_upd_balances(i) where account_id = v_upd_acc_ids(i);
                    end if;

                    if v_dep_idx > 0 then
                        forall i in 1 .. v_dep_idx
                            update BankAccounts
                            set deposit_funded_on = v_dep_funded(i), deposit_due_on = v_dep_due(i)
                            where account_id = v_dep_acc_ids(i);
                    end if;

                    pkg_bank_audit.log_event(
                        p_action_type => 'INSERT',
                        p_admin_id    => p_admin_id,
                        p_entity_name => 'DemoData',
                        p_entity_id   => p_admin_id,
                        p_details     => 'Демо-импорт: клиентов ' || p_clients || ', счетов ' || p_accounts || ', карт ' || v_cards_count || ', операций ' || p_count || ', карточных ' || v_card_ops_count
                    );

                    begin
                        execute immediate 'select count(*) from CardRequests' into v_card_req_count;
                    exception
                        when others then
                            v_card_req_count := 0;
                    end;

                    SELECT (SELECT count(*) FROM Currencies) + (SELECT count(*) FROM CardTypes)
                         + (SELECT count(*) FROM BankUsers) + (SELECT count(*) FROM UserPassports)
                         + (SELECT count(*) FROM Employees) + (SELECT count(*) FROM Administrators)
                         + (SELECT count(*) FROM BankAccounts) + (SELECT count(*) FROM BankCards)
                         + (SELECT count(*) FROM Operations) + (SELECT count(*) FROM CardOperations)
                         + (SELECT count(*) FROM AuditLog) + (SELECT count(*) FROM InterestProducts)
                         + (SELECT count(*) FROM InterestRates) + (SELECT count(*) FROM AccountRequests)
                         + v_card_req_count
                        into p_total
                        FROM dual;
                    commit;
                exception
                    when others then
                        rollback;
                        raise;
                end import_demo_data;
            end pkg_bank_json_api;
            /