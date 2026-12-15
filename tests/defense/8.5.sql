DECLARE
  v_user NUMBER;
  v_manager NUMBER;
  v_director NUMBER;
  v_account NUMBER;
  v_iban VARCHAR2(34);
  v_op NUMBER;
  v_rows SYS_REFCURSOR;
BEGIN
  pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', NULL, v_user);
  
  pkg_bank_auth.login_employee('e.kozlova@bank.by', :staff_password, NULL, v_manager);
  pkg_bank_employee_api.open_account(v_manager, v_user, 'BYN', 'DEPOSIT', 5000, 2000, 0, 0, v_account, v_iban, 'DEP_BYN_6');
  
  pkg_bank_auth.login_employee('d.novikov@bank.by', :staff_password, NULL, v_director);
  pkg_bank_senior_emp_api.deposit_cash(v_director, v_account, 500, 'Defense funding', v_op);
  
  pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', NULL, v_user);
  pkg_bank_client_api.get_my_accounts(v_user, v_rows);
  DBMS_SQL.RETURN_RESULT(v_rows);
END;
