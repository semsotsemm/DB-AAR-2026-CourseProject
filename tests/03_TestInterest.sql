-- Проверка процентных счетов на учебной БД под BANK_OWNER.
whenever sqlerror exit sql.sqlcode rollback
set serveroutput on size unlimited

DECLARE
    v_today date := trunc(sysdate);
    v_employee_id number;
    v_client_id number;
    v_payer_id number;
    v_payer_account_id number;
    v_payer_usd_id number;
    v_savings_id number;
    v_deposit_id number;
    v_account_no varchar2(34);
    v_deposit_no varchar2(34);
    v_operation_id number;
    v_balance number;
    v_rate number;
    v_period_end date;
    v_count number;
    v_date date;

    procedure expect(p_test varchar2, p_success boolean) is
    begin
        if p_success is null or not p_success then
            RAISE_APPLICATION_ERROR(-20911, p_test);
        end if;
        DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_test);
    end;

    procedure check_balance(p_id number, p_expected number, p_count number) is
    begin
        select balance into v_balance from BankAccounts where account_id = p_id;
        select count(*) into v_count from Operations where to_account_id = p_id and operation_type = 'INTEREST';
        expect('Остаток ' || p_expected || ', начислений ' || p_count,
               v_balance = p_expected and v_count = p_count);
    end;

BEGIN
    select employee_id into v_employee_id from Employees where contact_email = 'd.novikov@bank.by';
    select user_id into v_client_id from BankUsers where contact_email = 'anna.petrova@gmail.com';
    select owner_id, account_id into v_payer_id, v_payer_account_id from BankAccounts
    where account_number = 'BY13BNKB30120000000000000001';

    pkg_bank_senior_emp_api.create_interest_product(
        v_employee_id, 'TEST_SAV', 'Тест накоплений', 'SAVINGS', 'BYN', 36.5
    );
    pkg_bank_employee_api.open_account(
        v_employee_id, v_client_id, 'BYN', 'SAVINGS', 5000, 2000, 0, 0,
        v_savings_id, v_account_no, 'TEST_SAV'
    );

    -- В тестовой БД подготавливаем три уже прошедших дня.
    update InterestRates set effective_on = v_today - 3 where product_code = 'TEST_SAV';
    insert into InterestRates (product_code, effective_on, annual_rate) values ('TEST_SAV', v_today - 1, 73);
    insert into Operations (to_account_id, operation_type, operation_status, amount, created_at)
    values (v_savings_id, 'DEPOSIT', 'COMPLETED', 1000, cast(v_today - 3 as timestamp));
    update BankAccounts
    set balance = 1000, opened_at = cast(v_today - 3 as timestamp), interest_through = v_today - 4
    where account_id = v_savings_id;
    commit;

    pkg_bank_senior_emp_api.set_interest_rate(v_employee_id, 'TEST_SAV', 12, v_today + 1);
    expect('Новая ставка вступает в силу с указанного дня',
        pkg_bank_interest.annual_rate('TEST_SAV', v_today) = 73
        and pkg_bank_interest.annual_rate('TEST_SAV', v_today + 1) = 12);

    pkg_bank_jobs.accrue_interest;
    check_balance(v_savings_id, 1004, 3);
    pkg_bank_jobs.accrue_interest;
    check_balance(v_savings_id, 1004, 3);
    pkg_bank_client_api.withdraw_cash(v_client_id, v_savings_id, 1, null, v_operation_id);
    check_balance(v_savings_id, 1003, 3);

    -- Назначение перевода по телефону не должно выбираться из срочных вкладов.
    select account_id into v_payer_usd_id from BankAccounts
    where account_number = 'BY13BNKB30140000000000000002';
    pkg_bank_senior_emp_api.create_interest_product(
        v_employee_id, 'TEST_DEP_USD', 'Тест вклада USD', 'DEPOSIT', 'USD', 5, 3, 100
    );
    pkg_bank_employee_api.open_account(
        v_employee_id, v_client_id, 'USD', 'DEPOSIT', 5000, 2000, 0, 0,
        v_deposit_id, v_deposit_no, 'TEST_DEP_USD'
    );
    begin
        pkg_bank_client_api.transfer_by_phone(
            v_payer_id, v_payer_usd_id, '+375447654321', 100, 'Осмотр тарифа', null, v_operation_id
        );
        RAISE_APPLICATION_ERROR(-20911, 'Перевод по телефону зачислен на срочный вклад.');
    exception
        when others then
            if sqlcode <> -20212 then raise; end if;
            DBMS_OUTPUT.PUT_LINE('[PASS] Перевод по телефону не выбирает срочный вклад.');
    end;

    pkg_bank_senior_emp_api.create_interest_product(
        v_employee_id, 'TEST_DEP', 'Тест вклада', 'DEPOSIT', 'BYN', 36.5, 6, 500
    );
    pkg_bank_employee_api.open_account(
        v_employee_id, v_client_id, 'BYN', 'DEPOSIT', 5000, 2000, 0, 0,
        v_deposit_id, v_deposit_no, 'TEST_DEP'
    );

    begin
        pkg_bank_senior_emp_api.deposit_cash(v_employee_id, v_deposit_id, 499, 'Меньше минимума', v_operation_id);
        RAISE_APPLICATION_ERROR(-20911, 'Первый взнос ниже минимума прошёл.');
    exception
        when others then
            if sqlcode <> -20225 then raise; end if;
    end;
    select count(*) into v_count from Operations where to_account_id = v_deposit_id;
    expect('Отклонённый взнос не попал в журнал', v_count = 0);

    pkg_bank_client_api.transfer_by_account(v_payer_id, v_payer_account_id, v_deposit_no, 500, 'Первый взнос', null, v_operation_id);
    select deposit_due_on, annual_interest_rate into v_period_end, v_rate
    from BankAccounts where account_id = v_deposit_id;
    expect('Для вклада записаны срок и ставка', v_period_end = ADD_MONTHS(v_today, 6) and v_rate = 36.5);

    begin
        pkg_bank_senior_emp_api.deposit_cash(v_employee_id, v_deposit_id, 500, 'Второй взнос', v_operation_id);
        RAISE_APPLICATION_ERROR(-20911, 'Второй взнос прошёл.');
    exception
        when others then
            if sqlcode <> -20224 then raise; end if;
            DBMS_OUTPUT.PUT_LINE('[PASS] Второй взнос отклонён.');
    end;
    begin
        pkg_bank_client_api.withdraw_cash(v_client_id, v_deposit_id, 1, null, v_operation_id);
        RAISE_APPLICATION_ERROR(-20911, 'Досрочное снятие прошло.');
    exception
        when others then
            if sqlcode <> -20223 then raise; end if;
            DBMS_OUTPUT.PUT_LINE('[PASS] Досрочное снятие отклонено.');
    end;
    pkg_bank_jobs.accrue_interest;
    check_balance(v_deposit_id, 500, 0);

    -- На тестовом счёте сокращаем срок до трёх прошедших дней.
    update BankAccounts set deposit_funded_on = v_today - 3, deposit_due_on = v_today
    where account_id = v_deposit_id;
    update InterestRates set annual_rate = 14 where product_code = 'TEST_DEP';
    commit;

    pkg_bank_jobs.accrue_interest;
    check_balance(v_deposit_id, 501.50, 1);
    select deposit_paid_on, annual_interest_rate into v_date, v_rate from BankAccounts where account_id = v_deposit_id;
    expect('Вклад выплачен по фиксированной ставке', v_date = v_today and v_rate = 36.5);
    pkg_bank_jobs.accrue_interest;
    check_balance(v_deposit_id, 501.50, 1);

    pkg_bank_client_api.withdraw_cash(v_client_id, v_deposit_id, 501.50, null, v_operation_id);
    pkg_bank_senior_emp_api.close_account(v_employee_id, v_deposit_id);
    select count(*) into v_count from v_balance_control where balance_diff <> 0;
    expect('Вклад закрыт, остатки сходятся с журналом', v_count = 0);
END;
/
