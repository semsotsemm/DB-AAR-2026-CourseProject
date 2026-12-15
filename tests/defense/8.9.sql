DECLARE
  v_user NUMBER;
  v_account CONSTANT NUMBER := 1;
  v_op NUMBER;
  v_rows SYS_REFCURSOR;
  v_start TIMESTAMP := SYSTIMESTAMP;
BEGIN
  pkg_bank_auth.login_client('ivan.ivanov@mail.by', 'Ivanov#2026', NULL, v_user);
  pkg_bank_client_api.transfer_by_account(v_user, v_account, 'BY13BNKB30120000000000000003', 20, 'Defense IBAN', NULL, v_op);
  pkg_bank_client_api.transfer_by_phone(v_user, v_account, '+375447654321', 15, 'Defense phone', NULL, v_op);
  pkg_bank_client_api.make_payment(v_user, v_account, 10, 'Internet payment', NULL, v_op);
  pkg_bank_client_api.withdraw_cash(v_user, v_account, 5, NULL, v_op);
  pkg_bank_client_api.get_account_statement(v_user, v_account, v_start, SYSTIMESTAMP + INTERVAL '1' MINUTE, v_rows);
  DBMS_SQL.RETURN_RESULT(v_rows);
END;
