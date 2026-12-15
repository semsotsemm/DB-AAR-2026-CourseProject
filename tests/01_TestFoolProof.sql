-- =============================================================================
-- tests/01_TestFoolProof.sql
-- Автоматический прогон «защиты от дурака», криптографии, блокировок и
-- базовых бизнес-сценариев. Выполнять под BANK_OWNER (SET SERVEROUTPUT ON).
-- =============================================================================

whenever sqlerror exit sql.sqlcode rollback
set serveroutput on size unlimited

DECLARE
    v_passed number := 0;
    v_failed number := 0;

    v_ivanov_id       number;
    v_petrova_id      number;
    v_sidorov_id      number;
    v_kozlova_id      number;
    v_novikov_id      number;
    v_admin_id        number;

    v_ivanov_byn_id   number;
    v_ivanov_usd_id   number;
    v_petrova_byn_id  number;
    v_petrova_cred_id number;

    v_ivanov_gold_id     number;
    v_petrova_classic_id number;

    v_tmp_acc_id      number;
    v_tmp_acc_no      varchar2(34);
    v_op_id           number;
    v_bal_before      number;
    v_bal_after       number;
    v_diff_cnt        number;

    v_enc             raw(256);
    v_dec             varchar2(256);
    v_bad_enc         raw(256);

    v_orig_phone      varchar2(16);
    v_chk_phone       varchar2(16);
    v_rc              sys_refcursor;
    v_ops_cnt         number;
    v_op_rec_id       number;
    v_op_dir          varchar2(10);
    v_op_type         varchar2(20);
    v_op_stat         varchar2(20);
    v_op_amt          number;
    v_op_cur          char(3 char);
    v_op_cp_id        number;
    v_op_desc         varchar2(500 char);
    v_op_ts           timestamp(6);

    procedure pass(p_name varchar2) is
    begin
        v_passed := v_passed + 1;
        DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_name);
    end;

    procedure fail(p_name varchar2, p_msg varchar2) is
    begin
        v_failed := v_failed + 1;
        DBMS_OUTPUT.PUT_LINE('[FAIL] ' || p_name || ' -> ' || p_msg);
    end;

    procedure expect_error(p_name varchar2, p_expected_code number, p_actual_code number, p_err varchar2) is
    begin
        if p_actual_code = p_expected_code then
            pass(p_name || ' (ORA' || p_actual_code || ')');
        else
            fail(p_name, 'ожидался код ' || p_expected_code || ', получен ' || p_actual_code || ': ' || p_err);
        end if;
    end;
BEGIN
    -- Получаем тестовые ID из 14_InsertValues.sql
    select user_id into v_ivanov_id  from BankUsers where contact_email = 'ivan.ivanov@mail.by';
    select user_id into v_petrova_id from BankUsers where contact_email = 'anna.petrova@gmail.com';
    select user_id into v_sidorov_id from BankUsers where contact_email = 'pavel.sidorov@yandex.by';
    select employee_id into v_kozlova_id from Employees where contact_email = 'e.kozlova@bank.by';
    select employee_id into v_novikov_id from Employees where contact_email = 'd.novikov@bank.by';
    select admin_id into v_admin_id from Administrators where login = 'adminalexey';

    select account_id into v_ivanov_byn_id   from BankAccounts where account_number = 'BY13BNKB30120000000000000001';
    select account_id into v_ivanov_usd_id   from BankAccounts where account_number = 'BY13BNKB30140000000000000002';
    select account_id into v_petrova_byn_id  from BankAccounts where account_number = 'BY13BNKB30120000000000000003';
    select account_id into v_petrova_cred_id from BankAccounts where account_number = 'BY13BNKB30120000000000000004';

    select card_id into v_ivanov_gold_id     from BankCards where account_id = v_ivanov_byn_id  and card_last4 = '1111';
    select card_id into v_petrova_classic_id from BankCards where account_id = v_petrova_byn_id and card_last4 = '5678';

    -- 1. Перевод по несуществующему номеру телефона
    begin
        pkg_bank_client_api.transfer_by_phone(v_ivanov_id, v_ivanov_byn_id, '+375290000000', 10, 'Тест', null, v_op_id);
        fail('1. Перевод на несуществующий телефон', 'исключение не выброшено');
    exception
        when others then expect_error('1. Перевод на несуществующий телефон', -20210, sqlcode, sqlerrm);
    end;

    -- 2. Перевод по телефону клиенту со статусом PENDING (нет KYC)
    begin
        pkg_bank_client_api.transfer_by_phone(v_ivanov_id, v_ivanov_byn_id, '+375339998877', 10, 'Тест', null, v_op_id);
        fail('2. Перевод по телефону PENDING-клиенту', 'исключение не выброшено');
    exception
        when others then expect_error('2. Перевод по телефону PENDING-клиенту', -20211, sqlcode, sqlerrm);
    end;

    -- 3. Перевод по телефону при отсутствии счёта в валюте отправителя (USD -> у Петровой нет USD)
    begin
        pkg_bank_client_api.transfer_by_phone(v_ivanov_id, v_ivanov_usd_id, '+375447654321', 10, 'Тест USD', null, v_op_id);
        fail('3. Перевод по телефону без счёта в нужной валюте', 'исключение не выброшено');
    exception
        when others then expect_error('3. Перевод по телефону без счёта в нужной валюте', -20212, sqlcode, sqlerrm);
    end;

    -- 4. Перевод самому себе на тот же счёт
    begin
        pkg_bank_client_api.transfer_by_account(v_ivanov_id, v_ivanov_byn_id, 'BY13BNKB30120000000000000001', 10, 'Себе', null, v_op_id);
        fail('4. Перевод на тот же счёт', 'исключение не выброшено');
    exception
        when others then expect_error('4. Перевод на тот же счёт', -20205, sqlcode, sqlerrm);
    end;

    -- 5. Перевод между счетами разных валют (BYN -> USD)
    begin
        pkg_bank_client_api.transfer_by_account(v_ivanov_id, v_ivanov_byn_id, 'BY13BNKB30140000000000000002', 10, 'Разные валюты', null, v_op_id);
        fail('5. Разные валюты счетов', 'исключение не выброшено');
    exception
        when others then expect_error('5. Разные валюты счетов', -20206, sqlcode, sqlerrm);
    end;

    -- 6. Некорректная сумма (0 и 3 знака после запятой)
    begin
        pkg_bank_client_api.make_payment(v_ivanov_id, v_ivanov_byn_id, 10.123, 'Тест дробь', null, v_op_id);
        fail('6. Сумма с 3 знаками после запятой', 'исключение не выброшено');
    exception
        when others then expect_error('6. Сумма с 3 знаками после запятой', -20201, sqlcode, sqlerrm);
    end;

    -- 7. Недостаточно средств на счёте (и превышение овердрафта)
    begin
        pkg_bank_client_api.make_payment(v_petrova_id, v_petrova_cred_id, 800, 'Сверх овердрафта', null, v_op_id);
        fail('7. Превышение баланса/овердрафта', 'исключение не выброшено');
    exception
        when others then expect_error('7. Превышение баланса/овердрафта', -20207, sqlcode, sqlerrm);
    end;

    -- 8. Превышение максимального баланса получателя (> 999999999999999.99)
    pkg_bank_employee_api.open_account(v_novikov_id, v_petrova_id, 'BYN', 'CURRENT', 999999999999999.99, 999999999999999.99, 0, 0, v_tmp_acc_id, v_tmp_acc_no);
    pkg_bank_senior_emp_api.deposit_cash(v_novikov_id, v_tmp_acc_id, 999999999999950.00, 'Тест максимума', v_op_id);
    begin
        pkg_bank_client_api.transfer_by_account(v_ivanov_id, v_ivanov_byn_id, v_tmp_acc_no, 100, 'Переполнение', null, v_op_id);
        fail('8. Переполнение баланса получателя', 'исключение не выброшено');
    exception
        when others then expect_error('8. Переполнение баланса получателя', -20208, sqlcode, sqlerrm);
    end;
    pkg_bank_client_api.withdraw_cash(v_petrova_id, v_tmp_acc_id, 999999999999950.00, null, v_op_id);
    pkg_bank_senior_emp_api.close_account(v_novikov_id, v_tmp_acc_id, 'Очистка после теста');

    -- 9. Превышение разового лимита счёта (у Иванова operation_limit = 2000)
    begin
        pkg_bank_client_api.transfer_by_account(v_ivanov_id, v_ivanov_byn_id, 'BY13BNKB30120000000000000003', 2100, 'Сверх лимита', null, v_op_id);
        fail('9. Разовый лимит счёта', 'исключение не выброшено');
    exception
        when others then expect_error('9. Разовый лимит счёта', -20209, sqlcode, sqlerrm);
    end;

    -- 10. Превышение разового лимита типа карты CLASSIC (1000) при более высоком лимите счёта (увеличим временно лимит счёта)
    pkg_bank_senior_emp_api.update_account_limits(v_novikov_id, v_petrova_byn_id, 10000, 5000);
    pkg_bank_senior_emp_api.deposit_cash(v_novikov_id, v_petrova_byn_id, 2000, 'Пополнение под тест карты', v_op_id);
    begin
        pkg_bank_client_api.make_payment(v_petrova_id, v_petrova_byn_id, 1500, 'Сверх лимита карты CLASSIC', v_petrova_classic_id, v_op_id);
        fail('10. Разовый лимит типа карты CLASSIC', 'исключение не выброшено');
    exception
        when others then expect_error('10. Разовый лимит типа карты CLASSIC', -20214, sqlcode, sqlerrm);
    end;
    pkg_bank_senior_emp_api.update_account_limits(v_novikov_id, v_petrova_byn_id, 3000, 1000);

    -- 11. Платёж без назначения
    begin
        pkg_bank_client_api.make_payment(v_ivanov_id, v_ivanov_byn_id, 10, '   ', null, v_op_id);
        fail('11. Платёж с пустым назначением', 'исключение не выброшено');
    exception
        when others then expect_error('11. Платёж с пустым назначением', -20215, sqlcode, sqlerrm);
    end;

    -- 12. Закрытие счёта с ненулевым балансом
    begin
        pkg_bank_senior_emp_api.close_account(v_novikov_id, v_ivanov_byn_id, 'Тест');
        fail('12. Закрытие счёта с остатком', 'исключение не выброшено');
    exception
        when others then expect_error('12. Закрытие счёта с остатком', -20310, sqlcode, sqlerrm);
    end;

    -- 13. Успешный перевод по номеру телефона (сверка балансов до/после)
    select balance into v_bal_before from BankAccounts where account_id = v_ivanov_byn_id;
    pkg_bank_client_api.transfer_by_phone(v_ivanov_id, v_ivanov_byn_id, '+375447654321', 50.00, 'Подарок', null, v_op_id);
    select balance into v_bal_after from BankAccounts where account_id = v_ivanov_byn_id;
    if v_bal_before - v_bal_after = 50.00 then
        pass('13. Успешный перевод по номеру телефона (op_id=' || v_op_id || ')');
    else
        fail('13. Успешный перевод по номеру телефона', 'неверный остаток');
    end if;

    -- 14. Запрет операций при блокировке получателя (после 7 неверных попыток входа)
    for i in 1 .. 7 loop
        begin
            pkg_bank_auth.login_client('anna.petrova@gmail.com', 'WrongPass!', '127.0.0.1', v_op_id);
        exception
            when others then null;
        end;
        if i = 3 then
            begin
                pkg_bank_auth.login_client('anna.petrova@gmail.com', 'Petrova#2026', '127.0.0.1', v_op_id);
                fail('14a. Временная заморозка входа после 3 ошибок', 'исключение не выброшено');
            exception
                when others then expect_error('14a. Временная заморозка входа после 3 ошибок', -20102, sqlcode, sqlerrm);
            end;
        end if;
        if i < 7 then
            update BankUsers set login_locked_until = null where user_id = v_petrova_id;
            commit;
        end if;
    end loop;

    begin
        pkg_bank_client_api.transfer_by_phone(v_ivanov_id, v_ivanov_byn_id, '+375447654321', 10, 'Заблокированному', null, v_op_id);
        fail('14b. Перевод заблокированному после 7 ошибок входа', 'исключение не выброшено');
    exception
        when others then expect_error('14b. Перевод заблокированному после 7 ошибок входа', -20211, sqlcode, sqlerrm);
    end;

    -- Разблокируем Петрову и проверяем успешный вход
    pkg_bank_senior_emp_api.set_client_status(v_novikov_id, v_petrova_id, 'ACTIVE', 'Разблокировка после теста');
    pkg_bank_auth.login_client('anna.petrova@gmail.com', 'Petrova#2026', '127.0.0.1', v_op_id);
    if v_op_id = v_petrova_id then
        pass('15. Разблокировка и вход клиента со сбросом счётчика');
    else
        fail('15. Разблокировка и вход клиента', 'неверный user_id');
    end if;

    -- 16. Криптография: шифрование, расшифрование и защита от подмены (Encrypt-then-MAC)
    v_enc := pkg_bank_crypto.encrypt_aes256('MP1234567');
    v_dec := pkg_bank_crypto.decrypt_aes256(v_enc);
    if v_dec = 'MP1234567' then
        pass('16a. AES-256-CBC + HMAC цикл шифрования/расшифрования');
    else
        fail('16a. AES-256-CBC', 'расшифровано: ' || v_dec);
    end if;

    v_bad_enc := UTL_RAW.CONCAT(HEXTORAW('FF'), UTL_RAW.SUBSTR(v_enc, 2));
    begin
        v_dec := pkg_bank_crypto.decrypt_aes256(v_bad_enc);
        fail('16b. Проверка подделки шифротекста', 'исключение не выброшено');
    exception
        when others then expect_error('16b. Проверка подделки шифротекста', -20801, sqlcode, sqlerrm);
    end;

    -- 17. Триггеры неизменяемости истории и аудита
    begin
        delete from Operations where operation_id = v_op_id;
        fail('17a. Запрет DELETE из Operations', 'исключение не выброшено');
    exception
        when others then expect_error('17a. Запрет DELETE из Operations', -20901, sqlcode, sqlerrm);
    end;

    begin
        delete from AuditLog where rownum = 1;
        fail('17b. Запрет DELETE из AuditLog', 'исключение не выброшено');
    exception
        when others then expect_error('17b. Запрет DELETE из AuditLog', -20903, sqlcode, sqlerrm);
    end;

    -- 18. Контроль сходимости всех балансов через v_balance_control
    select count(*) into v_diff_cnt from v_balance_control where balance_diff <> 0;
    if v_diff_cnt = 0 then
        pass('18. Сверка v_balance_control (все балансы сходятся)');
    else
        fail('18. Сверка v_balance_control', 'расхождений: ' || v_diff_cnt);
    end if;

    -- 19. Редактирование профиля клиента администратором (update_client_profile)
    select contact_phone into v_orig_phone from BankUsers where user_id = v_petrova_id;

    pkg_bank_admin_api.update_client_profile(
        p_admin_id => v_admin_id,
        p_user_id  => v_petrova_id,
        p_phone    => '+375297776655',
        p_reason   => 'Смена номера по заявлению'
    );
    select contact_phone into v_chk_phone from BankUsers where user_id = v_petrova_id;

    pkg_bank_admin_api.update_client_profile(
        p_admin_id => v_admin_id,
        p_user_id  => v_petrova_id,
        p_phone    => v_orig_phone,
        p_reason   => 'Восстановление тестовых данных'
    );

    if v_chk_phone = '+375297776655' then
        pass('19a. Обновление контактов клиента администратором');
    else
        fail('19a. Обновление контактов клиента администратором', 'получено: ' || v_chk_phone);
    end if;

    begin
        pkg_bank_admin_api.update_client_profile(
            p_admin_id => v_admin_id,
            p_user_id  => v_petrova_id,
            p_email    => 'ivan.ivanov@mail.by'
        );
        fail('19b. Отклонение дубля e-mail при обновлении профиля', 'исключение не выброшено');
    exception
        when others then expect_error('19b. Отклонение дубля e-mail при обновлении профиля', -20407, sqlcode, sqlerrm);
    end;

    -- 20. Просмотр операций по счёту сотрудником банка (get_account_operations)
    v_ops_cnt := 0;
    pkg_bank_employee_api.get_account_operations(
        p_employee_id => v_kozlova_id,
        p_account_id  => v_ivanov_byn_id,
        p_cursor      => v_rc
    );
    loop
        fetch v_rc into v_op_rec_id, v_op_dir, v_op_type, v_op_stat,
                        v_op_amt, v_op_cur, v_op_cp_id, v_op_desc, v_op_ts;
        exit when v_rc%notfound;
        v_ops_cnt := v_ops_cnt + 1;
    end loop;
    if v_rc%isopen then
        close v_rc;
    end if;

    if v_ops_cnt > 0 then
        pass('20a. Просмотр операций по счёту сотрудником (записей=' || v_ops_cnt || ')');
    else
        fail('20a. Просмотр операций по счёту сотрудником', 'курсор пуст');
    end if;

    begin
        pkg_bank_employee_api.get_account_operations(
            p_employee_id => v_kozlova_id,
            p_account_id  => -1,
            p_cursor      => v_rc
        );
        if v_rc%isopen then
            close v_rc;
        end if;
        fail('20b. Запрос операций по несуществующему счёту', 'исключение не выброшено');
    exception
        when others then
            if v_rc%isopen then
                close v_rc;
            end if;
            expect_error('20b. Запрос операций по несуществующему счёту', -20303, sqlcode, sqlerrm);
    end;

    -- 21. Срок овердрафта, просрочка и погашение.
    declare
        v_credit_id  number;
        v_credit_no  varchar2(34);
        v_due_at     date;
        v_first_due  date;
        v_expired    date := SYSDATE - 1;
        v_start      date;
        v_balance    number;
    begin
        pkg_bank_employee_api.open_account(
            v_kozlova_id, v_petrova_id, 'BYN', 'CREDIT', 500, 200, 200, 0,
            v_credit_id, v_credit_no
        );

        v_start := SYSDATE;
        pkg_bank_client_api.make_payment(v_petrova_id, v_credit_id, 40, 'Первый овердрафт', null, v_op_id);
        select balance, debt_due_at into v_balance, v_first_due
        from BankAccounts where account_id = v_credit_id;
        if v_balance = -40 and v_first_due between ADD_MONTHS(v_start, 2) and ADD_MONTHS(SYSDATE, 2) then
            pass('21a. Первый овердрафт получает срок два месяца');
        else
            fail('21a. Первый овердрафт', 'неверный остаток или срок');
        end if;

        pkg_bank_client_api.make_payment(v_petrova_id, v_credit_id, 10, 'Повторное списание', null, v_op_id);
        select balance, debt_due_at into v_balance, v_due_at
        from BankAccounts where account_id = v_credit_id;
        if v_balance = -50 and v_due_at = v_first_due then
            pass('21b. Повторное списание сохраняет срок');
        else
            fail('21b. Повторное списание', 'изменился срок или неверный остаток');
        end if;

        -- Сдвигаем только срок на тестовом счёте, чтобы проверить просрочку сразу.
        update BankAccounts set debt_due_at = v_expired where account_id = v_credit_id;
        commit;

        begin
            pkg_bank_client_api.make_payment(v_petrova_id, v_credit_id, 1, 'Просроченный овердрафт', null, v_op_id);
            fail('21c. Списание с просроченного счёта', 'исключение не выброшено');
        exception
            when others then expect_error('21c. Списание с просроченного счёта', -20222, sqlcode, sqlerrm);
        end;

        pkg_bank_senior_emp_api.deposit_cash(v_novikov_id, v_credit_id, 20, 'Частичное погашение', v_op_id);
        select balance, debt_due_at into v_balance, v_due_at
        from BankAccounts where account_id = v_credit_id;
        if v_balance = -30 and v_due_at = v_expired then
            pass('21d. Кассовое пополнение уменьшает долг и сохраняет срок');
        else
            fail('21d. Частичное погашение', 'изменился срок или неверный остаток');
        end if;

        begin
            pkg_bank_client_api.withdraw_cash(v_petrova_id, v_credit_id, 1, null, v_op_id);
            fail('21e. Снятие после частичного погашения', 'исключение не выброшено');
        exception
            when others then expect_error('21e. Снятие после частичного погашения', -20222, sqlcode, sqlerrm);
        end;

        pkg_bank_client_api.transfer_by_account(v_ivanov_id, v_ivanov_byn_id, v_credit_no, 30, 'Полное погашение', null, v_op_id);
        select balance, debt_due_at into v_balance, v_due_at
        from BankAccounts where account_id = v_credit_id;
        if v_balance = 0 and v_due_at is null then
            pass('21f. Входящий перевод полностью погашает долг и сбрасывает срок');
        else
            fail('21f. Полное погашение', 'неверный остаток или срок не сброшен');
        end if;

        v_start := SYSDATE;
        pkg_bank_client_api.make_payment(v_petrova_id, v_credit_id, 10, 'Новый овердрафт', null, v_op_id);
        select balance, debt_due_at into v_balance, v_due_at
        from BankAccounts where account_id = v_credit_id;
        if v_balance = -10 and v_due_at between ADD_MONTHS(v_start, 2) and ADD_MONTHS(SYSDATE, 2) then
            pass('21g. После погашения расходы доступны и начинается новый срок');
        else
            fail('21g. Новый овердрафт', 'неверный остаток или новый срок');
        end if;

        select count(*) into v_diff_cnt from v_balance_control where balance_diff <> 0;
        if v_diff_cnt = 0 then
            pass('21h. После погашения остатки совпадают с журналом операций');
        else
            fail('21h. Сверка остатков', 'найдены расхождения после операций с овердрафтом');
        end if;
    end;

    DBMS_OUTPUT.PUT_LINE('-------------------------------------------------');
    DBMS_OUTPUT.PUT_LINE('ИТОГО: PASS=' || v_passed || ', FAIL=' || v_failed);
    if v_failed > 0 then
        RAISE_APPLICATION_ERROR(-20911, 'Функциональные проверки завершились с ошибками.');
    end if;
END;
/

-- -----------------------------------------------------------------------------
-- Ручная проверка разграничения ролей (запускать под bank_emp / bank_client):
--   1) Под bank_emp:
--        SELECT * FROM bank_owner.BankUsers;                  -- ожидается ORA-00942
--        EXEC pkg_bank_senior_emp_api.deposit_cash(...);      -- ожидается PLS-00201 (нет прав)
--        -- Доступен только pkg_bank_employee_api (открытие счёта, карты, маски)
--   2) Под bank_client:
--        SELECT * FROM bank_owner.Operations;                 -- ожидается ORA-00942
--        EXEC pkg_bank_admin_api.get_clients_report(...);     -- ожидается PLS-00201 (нет прав)
-- -----------------------------------------------------------------------------
