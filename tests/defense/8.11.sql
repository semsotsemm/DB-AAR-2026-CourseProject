DECLARE
  v_admin NUMBER;
  v_json CLOB;
  v_count NUMBER;
BEGIN
  pkg_bank_auth.login_admin('adminalexey', :admin_password, NULL, v_admin);
  pkg_bank_json_api.export_operations_json(v_admin, SYSTIMESTAMP - INTERVAL '1' DAY,
      SYSTIMESTAMP + INTERVAL '1' MINUTE, v_json);
  pkg_bank_json_api.export_json_to_file(v_admin, 'defense_export.json', v_json);
  DBMS_OUTPUT.PUT_LINE('Export: defense_export.json, characters=' || DBMS_LOB.GETLENGTH(v_json));
  pkg_bank_json_api.export_json_to_file(v_admin, 'defense_import.json',
      '[{"fromAccountId":1,"toAccountNumber":"BY13BNKB30120000000000000003","operationType":"TRANSFER","amount":15.50,"description":"Defense JSON"}]');
  pkg_bank_json_api.import_json_from_file(v_admin, 'defense_import.json', v_json);
  pkg_bank_json_api.import_operations_json(v_admin, v_json, v_count);
  DBMS_OUTPUT.PUT_LINE('Import: defense_import.json, operations=' || v_count);
  BEGIN
    pkg_bank_json_api.import_operations_json(v_admin,
      '[{"fromAccountId":1,"toAccountNumber":"BY13BNKB30120000000000000003","operationType":"TRANSFER","amount":1},
        {"fromAccountId":1,"toAccountNumber":"BY13BNKB30120000000000000003","operationType":"TRANSFER","amount":1.235}]',
      v_count);
    RAISE_APPLICATION_ERROR(-20911, 'Invalid batch accepted');
  EXCEPTION WHEN OTHERS THEN
    IF SQLCODE <> -20201 THEN RAISE; END IF;
    DBMS_OUTPUT.PUT_LINE('Invalid batch rolled back: ' || SQLERRM);
  END;
END;
