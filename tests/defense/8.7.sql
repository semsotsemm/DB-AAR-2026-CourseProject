DECLARE
  v_user NUMBER;
  v_manager NUMBER;
  v_director NUMBER;
  v_account NUMBER;
  v_iban VARCHAR2(34);
  v_op NUMBER;
  v_balance NUMBER;
  v_due DATE;
BEGIN
  pkg_bank_auth.login_client('anna.petrova@gmail.com', 'Petrova#2026', NULL, v_user);
  pkg_bank_auth.login_employee('e.kozlova@bank.by', :staff_password, NULL, v_manager);
  pkg_bank_employee_api.open_account(v_manager, v_user, 'BYN', 'CREDIT',
      500, 200, 200, 0, v_account, v_iban);
  pkg_bank_auth.login_client('anna.petrova@gmail.com', 'Petrova#2026', NULL, v_user);
  pkg_bank_client_api.make_payment(v_user, v_account, 40, 'Credit purchase', NULL, v_op);
  SELECT balance, debt_due_at INTO v_balance, v_due FROM BankAccounts WHERE account_id = v_account;
  DBMS_OUTPUT.PUT_LINE('Balance: ' || v_balance || '; due: ' || TO_CHAR(v_due, 'YYYY-MM-DD'));
  UPDATE BankAccounts SET debt_due_at = SYSDATE - 1 WHERE account_id = v_account;
  COMMIT;
  BEGIN
    pkg_bank_client_api.make_payment(v_user, v_account, 1, 'Overdue purchase', NULL, v_op);
    RAISE_APPLICATION_ERROR(-20911, 'Overdue debit accepted');
  EXCEPTION WHEN OTHERS THEN
    IF SQLCODE <> -20222 THEN RAISE; END IF;
    DBMS_OUTPUT.PUT_LINE('Overdue debit rejected: ' || SQLERRM);
  END;
  pkg_bank_auth.login_employee('d.novikov@bank.by', :staff_password, NULL, v_director);
  pkg_bank_senior_emp_api.deposit_cash(v_director, v_account, 40, 'Repayment', v_op);
  SELECT balance, debt_due_at INTO v_balance, v_due FROM BankAccounts WHERE account_id = v_account;
  DBMS_OUTPUT.PUT_LINE('After repayment: ' || v_balance || '; due: ' || NVL(TO_CHAR(v_due, 'YYYY-MM-DD'), 'NULL'));
END;
