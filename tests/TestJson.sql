-- =============================================================================
-- tests/TestJson.sql
-- Тестирование экспорта/импорта JSON через CLOB, файлы BANK_JSON_DIR и
-- проверку «защиты от дурака» при импорте операций.
-- Выполнять под BANK_OWNER (SET SERVEROUTPUT ON).
-- =============================================================================

set serveroutput on size unlimited

DECLARE
    v_admin_id      number;
    v_ivanov_byn_id number;
    v_json_clients  clob;
    v_json_ops      clob;
    v_json_fromfile clob;
    v_cnt           number;
    v_bad_ops_json  clob;
BEGIN
    select admin_id into v_admin_id from Administrators where login = 'admin_main';
    select account_id into v_ivanov_byn_id from BankAccounts where account_number = 'BY13BNKB30120000000000000001';

    -- 1. Экспорт маскированных клиентов в JSON и запись в файл
    pkg_bank_json_api.export_clients_json(v_admin_id, v_json_clients);
    DBMS_OUTPUT.PUT_LINE('Клиенты JSON (первые 300 симв.): ' || substr(v_json_clients, 1, 300));

    pkg_bank_json_api.export_json_to_file(v_admin_id, 'clients_export.json', v_json_clients);
    pkg_bank_json_api.import_json_from_file(v_admin_id, 'clients_export.json', v_json_fromfile);
    DBMS_OUTPUT.PUT_LINE('Прочитано из файла clients_export.json, длина=' || DBMS_LOB.GETLENGTH(v_json_fromfile));

    -- 2. Экспорт операций за последние 30 дней
    pkg_bank_json_api.export_operations_json(v_admin_id, SYSTIMESTAMP - 30, SYSTIMESTAMP + 1, v_json_ops);
    pkg_bank_json_api.export_json_to_file(v_admin_id, 'operations_export.json', v_json_ops);
    DBMS_OUTPUT.PUT_LINE('Операции JSON экспортированы в operations_export.json, длина=' || DBMS_LOB.GETLENGTH(v_json_ops));

    -- 3. Импорт справочника валют и типов карт из JSON
    pkg_bank_json_api.import_currencies_json(
        v_admin_id,
        '[{"currencyCode":"RUB","currencyName":"Российский рубль"},{"currencyCode":"PLN","currencyName":"Польский злотый"}]',
        v_cnt
    );
    DBMS_OUTPUT.PUT_LINE('Импортировано валют: ' || v_cnt);

    pkg_bank_json_api.import_card_types_json(
        v_admin_id,
        '[{"cardTypeCode":"INFINITE","cardTypeName":"Бесконечная","dailyLimit":120000,"operationLimit":40000}]',
        v_cnt
    );
    DBMS_OUTPUT.PUT_LINE('Импортировано типов карт: ' || v_cnt);

    -- 4. Импорт корректного перевода через JSON
    pkg_bank_json_api.import_operations_json(
        v_admin_id,
        '[{"fromAccountId":' || v_ivanov_byn_id || ',"toAccountNumber":"BY13BNKB30120000000000000003","operationType":"TRANSFER","amount":15.50,"description":"Импорт JSON"}]',
        v_cnt
    );
    DBMS_OUTPUT.PUT_LINE('Проведено операций из JSON: ' || v_cnt);

    -- 5. Проверка защиты от дурака при импорте JSON (сумма > разового лимита)
    v_bad_ops_json := '[{"fromAccountId":' || v_ivanov_byn_id || ',"toAccountNumber":"BY13BNKB30120000000000000003","operationType":"TRANSFER","amount":999999,"description":"Обход лимита"}]';
    begin
        pkg_bank_json_api.import_operations_json(v_admin_id, v_bad_ops_json, v_cnt);
        DBMS_OUTPUT.PUT_LINE('[FAIL] Операция сверх лимита из JSON не была отклонена!');
    exception
        when others then
            DBMS_OUTPUT.PUT_LINE('[PASS] Операция сверх лимита из JSON отклонена: ' || sqlerrm);
    end;
END;
/
