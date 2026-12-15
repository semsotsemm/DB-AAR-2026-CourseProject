DECLARE
  v_manager NUMBER;
  v_account CONSTANT NUMBER := 1;
  v_card NUMBER;
  v_rows SYS_REFCURSOR;
BEGIN
  pkg_bank_auth.login_employee('e.kozlova@bank.by', :staff_password, NULL, v_manager);
  pkg_bank_employee_api.issue_card(v_manager, v_account, 'CLASSIC', '4111111111117731', 'IVAN IVANOV', 'VISA', '7311', v_card);
  pkg_bank_employee_api.set_card_status(v_manager, v_card, 'BLOCKED', 'Defense test');
  pkg_bank_employee_api.get_account_cards(v_manager, v_account, v_rows);
  DBMS_SQL.RETURN_RESULT(v_rows);
END;
