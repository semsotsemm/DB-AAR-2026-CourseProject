-- =============================================================================
-- tests/02_TestJson.sql
-- Тестирование экспорта/импорта JSON через CLOB, файлы BANK_JSON_DIR и
-- проверку «защиты от дурака» при импорте операций.
-- Выполнять под BANK_OWNER (SET SERVEROUTPUT ON).
-- =============================================================================

whenever sqlerror exit sql.sqlcode rollback
set serveroutput on size unlimited

DECLARE
    v_admin_id     number;
    v_employee_id  number;
    v_user_id      number;
    v_source_id    number;
    v_source_no    varchar2(34);
    v_op           number;
    v_cnt          number;
    v_before       number;
    v_after        number;
    v_json         clob;
    v_read         clob;

    function transfer_item(p_amount varchar2) return varchar2 is
    begin
        return '{"fromAccountId":' || v_source_id
            || ',"toAccountNumber":"BY13BNKB30120000000000000003"'
            || ',"operationType":"TRANSFER","amount":' || p_amount
            || ',"description":"Тест импорта"}';
    end transfer_item;

    procedure expect_import_error(p_test varchar2, p_json clob, p_error number) is
    begin
        pkg_bank_json_api.import_operations_json(v_admin_id, p_json, v_cnt);
        RAISE_APPLICATION_ERROR(-20911, 'Не получен ожидаемый отказ: ' || p_test);
    exception
        when others then
            if sqlcode <> p_error then
                raise;
            end if;
            DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_test || ': ' || sqlcode);
    end expect_import_error;

BEGIN
    select admin_id into v_admin_id from Administrators where login = 'adminalexey';
    select user_id into v_user_id from BankUsers where contact_email = 'ivan.ivanov@mail.by';
    select employee_id into v_employee_id from Employees where contact_email = 'e.kozlova@bank.by';

    pkg_bank_json_api.export_clients_json(v_admin_id, v_json);
    pkg_bank_json_api.export_json_to_file(v_admin_id, 'clients_export.json', v_json);
    pkg_bank_json_api.import_json_from_file(v_admin_id, 'clients_export.json', v_read);
    if DBMS_LOB.COMPARE(v_json, v_read) <> 0 or v_read is null then
        RAISE_APPLICATION_ERROR(-20911, 'JSON изменился при записи и чтении файла.');
    end if;
    DBMS_OUTPUT.PUT_LINE('[PASS] Клиенты: JSON прочитан из файла без изменений.');

    pkg_bank_json_api.export_operations_json(v_admin_id, SYSTIMESTAMP - 30, SYSTIMESTAMP + 1, v_json);
    pkg_bank_json_api.export_json_to_file(v_admin_id, 'operations_export.json', v_json);
    DBMS_OUTPUT.PUT_LINE('[PASS] Операции экспортированы в operations_export.json.');

    pkg_bank_json_api.import_currencies_json(
        v_admin_id,
        '[{"currencyCode":"RUB","currencyName":"Российский рубль"},{"currencyCode":"PLN","currencyName":"Польский злотый"}]',
        v_cnt
    );
    if v_cnt <> 2 then
        RAISE_APPLICATION_ERROR(-20911, 'Ожидался импорт двух валют.');
    end if;

    pkg_bank_json_api.import_card_types_json(
        v_admin_id,
        '[{"cardTypeCode":"INFINITE","cardTypeName":"Бесконечная","dailyLimit":120000,"operationLimit":40000}]',
        v_cnt
    );
    if v_cnt <> 1 then
        RAISE_APPLICATION_ERROR(-20911, 'Ожидался импорт одного тарифа.');
    end if;
    DBMS_OUTPUT.PUT_LINE('[PASS] Импорт валют и тарифа карты.');

    -- Отдельный счёт с остатком 1000 и разовым лимитом 100.
    pkg_bank_employee_api.open_account(v_employee_id, v_user_id, 'BYN', 'CURRENT', 1000, 100, 0, 0, v_source_id, v_source_no);
    pkg_bank_senior_emp_api.deposit_cash(v_employee_id, v_source_id, 1000, 'Подготовка JSON-теста', v_op);
    pkg_bank_json_api.export_json_to_file(v_admin_id, 'operations_import_test.json', '[' || transfer_item('15.50') || ']');
    pkg_bank_json_api.import_json_from_file(v_admin_id, 'operations_import_test.json', v_read);
    pkg_bank_json_api.import_operations_json(v_admin_id, v_read, v_cnt);
    select balance into v_after from BankAccounts where account_id = v_source_id;
    if v_cnt <> 1 or v_after <> 984.50 then
        RAISE_APPLICATION_ERROR(-20911, 'Импорт из файла не провёл ожидаемый перевод.');
    end if;
    DBMS_OUTPUT.PUT_LINE('[PASS] Перевод импортирован из файла, остаток 984.50.');

    pkg_bank_client_api.export_my_statement_json(v_user_id, v_source_id, SYSTIMESTAMP - 1, SYSTIMESTAMP + 1, v_json);
    select count(*) into v_cnt
    from JSON_TABLE(v_json, '$[*]' columns (operation_type varchar2(20) path '$.operationType'))
    where operation_type = 'TRANSFER';
    if v_cnt <> 1 then
        RAISE_APPLICATION_ERROR(-20911, 'В клиентской выписке отсутствует перевод.');
    end if;
    DBMS_OUTPUT.PUT_LINE('[PASS] Клиентская JSON-выписка содержит перевод.');

    expect_import_error('Некорректный JSON', '[{"broken":}', -20501);
    expect_import_error('Сумма с тремя знаками', '[' || transfer_item('1.235') || ']', -20201);
    expect_import_error('Превышен разовый лимит при достаточном остатке', '[' || transfer_item('150') || ']', -20209);

    select count(*) into v_before from Operations where from_account_id = v_source_id;
    expect_import_error('Вторая запись пакета превышает лимит',
        '[' || transfer_item('1.20') || ',' || transfer_item('150') || ']', -20209);
    select count(*) into v_cnt from Operations where from_account_id = v_source_id;
    select balance into v_after from BankAccounts where account_id = v_source_id;
    if v_cnt <> v_before or v_after <> 984.50 then
        RAISE_APPLICATION_ERROR(-20911, 'Отказ частично сохранил JSON-пакет.');
    end if;
    DBMS_OUTPUT.PUT_LINE('[PASS] Весь ошибочный пакет отменён, остаток сохранён.');
END;
/
