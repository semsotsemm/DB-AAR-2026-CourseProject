whenever sqlerror exit sql.sqlcode rollback
set serveroutput on size unlimited

DECLARE
    v_demo_id number;
    v_staff_id number;
    v_admin_id number;
    v_account_id number;
    v_count number;
    v_passes number := 0;

    procedure expect_error(p_message varchar2, p_code number, p_call varchar2) is
    begin
        execute immediate 'begin ' || p_call || '; end;';
        raise_application_error(-20911, 'Unexpected success: ' || p_message);
    exception
        when others then
            if sqlcode <> p_code then
                raise_application_error(-20911, p_message || ': ' || sqlerrm);
            end if;
            v_passes := v_passes + 1;
            dbms_output.put_line('[PASS] ' || p_message);
    end;

    procedure check_registration(
        p_label varchar2, p_code number, p_first varchar2 default 'Анна-Мария',
        p_phone varchar2 default '+375291990443', p_email varchar2 default 'validation.new@example.com',
        p_birth date default date '1997-07-07', p_pass varchar2 default 'MP8900743',
        p_person varchar2 default '4070797A074PB0', p_expiry date default date '2099-01-01'
    ) is
    begin
        pkg_bank_auth.register_client(p_first, 'О’Коннор', null, p_birth, 'F', p_email, p_phone,
            'Validation#2026', 'BY', p_pass, p_person, date '2022-05-07', p_expiry, null, v_demo_id);
        if p_code <> 0 then
            raise_application_error(-20911, 'Unexpected success: ' || p_label);
        end if;
        v_passes := v_passes + 1;
        dbms_output.put_line('[PASS] ' || p_label);
    exception
        when others then
            if p_code = 0 or sqlcode <> p_code then
                raise_application_error(-20911, p_label || ': ' || sqlerrm);
            end if;
            v_passes := v_passes + 1;
            dbms_output.put_line('[PASS] ' || p_label);
    end;
BEGIN
    check_registration('Digits mixed into given name', -20105, p_first => 'Дарья123');
    check_registration('Name made of punctuation', -20105, p_first => '--');
    check_registration('Belarusian passport with extra digits', -20107, p_pass => 'MP890111117321');
    check_registration('Personal number with extra character', -20107, p_person => '40702597A173PB0');
    check_registration('Incorrect Belarusian phone length', -20108, p_phone => '+37529199044');
    check_registration('Email with repeated @', -20108, p_email => 'a@@b.example');
    check_registration('Future date of birth', -20109, p_birth => trunc(sysdate) + 1);
    check_registration('Expired passport', -20107, p_expiry => date '2023-01-01');
    select count(*) into v_count from BankUsers where contact_email = 'validation.new@example.com';
    if v_count <> 0 then raise_application_error(-20911, 'Invalid registration left a user'); end if;
    check_registration('Valid Cyrillic, hyphen and apostrophe in name', 0);

    select employee_id into v_staff_id from Employees where contact_email = 'd.novikov@bank.by';
    select admin_id into v_admin_id from Administrators where login = 'adminalexey';
    select account_id into v_account_id from BankAccounts where account_number = 'BY13BNKB30120000000000000001';

    expect_error('Недопустимые символы в имени сотрудника', -20402,
        'declare v_id number; begin pkg_bank_admin_api.create_employee(' || v_admin_id ||
        ', ''Manager1'', ''Test'', null, ''Manager'', ''staff.validation@example.com'', ''+375291990441'', ''DemoPwd#2026'', v_id); end');
    expect_error('Неверный формат телефона при обновлении профиля', -20406,
        'pkg_bank_admin_api.update_client_profile(' || v_admin_id || ', ' || v_demo_id || ', p_phone => ''+3750000000'')');
    expect_error('Пустая должность', -20402,
        'pkg_bank_admin_api.update_employee_position(' || v_admin_id || ', ' || v_staff_id || ', ''   '')');
    savepoint legacy_passport;
    update UserPassports set passport_number_enc = pkg_bank_crypto.encrypt_aes256('MP890111117321')
    where user_id = v_demo_id;
    expect_error('KYC: неверный номер уже сохранённого паспорта', -20107,
        'pkg_bank_senior_emp_api.verify_client_kyc(' || v_staff_id || ', ' || v_demo_id || ')');
    rollback to legacy_passport;
    pkg_bank_senior_emp_api.verify_client_kyc(v_staff_id, v_demo_id);

    expect_error('Пустой номер карты', -20303,
        'declare v_id number; begin pkg_bank_employee_api.issue_card(' || v_staff_id || ', ' || v_account_id ||
        ', ''CLASSIC'', null, ''TEST USER'', ''VISA'', ''1234'', v_id); end');
    expect_error('Пустой PIN', -20304,
        'declare v_id number; begin pkg_bank_employee_api.issue_card(' || v_staff_id || ', ' || v_account_id ||
        ', ''CLASSIC'', ''4111111111117731'', ''TEST USER'', ''VISA'', null, v_id); end');
    expect_error('Лимит с третьим знаком после запятой', -20309,
        'pkg_bank_senior_emp_api.update_account_limits(' || v_staff_id || ', ' || v_account_id || ', 1000, 10.123)');
    expect_error('Отрицательная ставка', -20313,
        'pkg_bank_senior_emp_api.set_interest_rate(' || v_staff_id || ', ''SAV_BYN'', -1, trunc(sysdate) + 1)');
    expect_error('Другой тип JSON вместо массива', -20501,
        'declare n number; begin pkg_bank_json_api.import_currencies_json(' || v_admin_id || ', ''{}'', n); end');
    expect_error('Дробный идентификатор счёта в JSON', -20501,
        'declare n number; begin pkg_bank_json_api.import_operations_json(' || v_admin_id ||
        ', ''[{"fromAccountId":1.5,"operationType":"PAYMENT","amount":1}]'', n); end');
    expect_error('Лимит карты с третьим знаком после запятой в JSON', -20501,
        'declare n number; begin pkg_bank_json_api.import_card_types_json(' || v_admin_id ||
        ', ''[{"cardTypeCode":"INVALID","cardTypeName":"Тест","dailyLimit":1000,"operationLimit":1.123}]'', n); end');

    dbms_output.put_line('Input validation: PASS=' || v_passes);
END;
/

