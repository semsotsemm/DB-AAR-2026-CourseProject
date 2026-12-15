DECLARE
  v_user NUMBER;
  v_director NUMBER;
  v_account NUMBER;
  v_iban VARCHAR2(34);
  v_product_code CONSTANT VARCHAR2(24) := 'DEMO_DEP_' || DBMS_RANDOM.STRING('X', 15);
  v_op NUMBER;
  v_day DATE := TRUNC(SYSDATE);
  v_balance NUMBER;
  v_rate NUMBER;
BEGIN
  pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', NULL, v_user);
  pkg_bank_auth.login_employee('d.novikov@bank.by', :staff_password, NULL, v_director);
  pkg_bank_senior_emp_api.create_interest_product(
      v_director, v_product_code, 'Defense deposit test', 'DEPOSIT', 'BYN', 36.5, 6, 500);
  pkg_bank_employee_api.open_account(v_director, v_user, 'BYN', 'DEPOSIT',
      5000, 2000, 0, 0, v_account, v_iban, v_product_code);
  pkg_bank_senior_emp_api.deposit_cash(v_director, v_account, 500, 'First deposit', v_op);
  BEGIN
    pkg_bank_senior_emp_api.deposit_cash(v_director, v_account, 500, 'Second deposit', v_op);
    RAISE_APPLICATION_ERROR(-20911, 'Second deposit accepted');
  EXCEPTION WHEN OTHERS THEN
    IF SQLCODE <> -20224 THEN RAISE; END IF;
    DBMS_OUTPUT.PUT_LINE('Second deposit rejected: ' || SQLERRM);
  END;
  pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', NULL, v_user);
  BEGIN
    pkg_bank_client_api.withdraw_cash(v_user, v_account, 1, NULL, v_op);
    RAISE_APPLICATION_ERROR(-20911, 'Early withdrawal accepted');
  EXCEPTION WHEN OTHERS THEN
    IF SQLCODE <> -20223 THEN RAISE; END IF;
    DBMS_OUTPUT.PUT_LINE('Early withdrawal rejected: ' || SQLERRM);
  END;
  UPDATE BankAccounts SET deposit_funded_on = v_day - 3, deposit_due_on = v_day
  WHERE account_id = v_account;
  UPDATE InterestRates SET annual_rate = 14 WHERE product_code = v_product_code;
  COMMIT;
  pkg_bank_jobs.accrue_interest;
  SELECT balance, annual_interest_rate INTO v_balance, v_rate
  FROM BankAccounts WHERE account_id = v_account AND deposit_paid_on = v_day;
  DBMS_OUTPUT.PUT_LINE('Balance after maturity: ' || v_balance || '; fixed rate: ' || v_rate);
END;
