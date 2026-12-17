SELECT * 
    FROM BANKUSERS;
    
    
SELECT * 
    FROM USERPASSPORTS;


SELECT * 
    FROM BANKACCOUNTS;

SELECT * 
    FROM AUDITLOG
    ORDER BY ACTION_TIMESTAMP;
    
    
    
    
DECLARE
  v_user NUMBER;
  v_director NUMBER;
  v_account NUMBER;
  v_iban VARCHAR2(34);
  v_product_code CONSTANT VARCHAR2(24) := 'DEMO_SAV_' || DBMS_RANDOM.STRING('X', 15);
  v_day DATE := TRUNC(SYSDATE);
  v_balance NUMBER;
  v_count NUMBER;

  PROCEDURE show_result(p_run VARCHAR2) 
      IS
      BEGIN
        SELECT balance INTO v_balance FROM BankAccounts WHERE account_id = v_account;
        SELECT COUNT(*) INTO v_count FROM Operations
        WHERE to_account_id = v_account AND operation_type = 'INTEREST';
        DBMS_OUTPUT.PUT_LINE(p_run || ': balance=' || v_balance || ', INTEREST=' || v_count);
      END;

BEGIN
  pkg_bank_auth.login_client('alex@gmail.com', '20062018no', NULL, v_user);
  pkg_bank_auth.login_employee('d.novikov@bank.by', '20062018no', NULL, v_director);
  
  pkg_bank_senior_emp_api.create_interest_product(v_director, v_product_code, 'Defense savings test', 'SAVINGS', 'BYN', 36.5);
  pkg_bank_employee_api.open_account(v_director, v_user, 'BYN', 'SAVINGS', 5000, 2000, 0, 0, v_account, v_iban, v_product_code);
  
  UPDATE InterestRates 
    SET effective_on = v_day - 3    
    WHERE product_code = v_product_code;
    
  INSERT INTO InterestRates (product_code, effective_on, annual_rate)
                      VALUES (v_product_code, v_day - 1, 73);
  INSERT INTO Operations (to_account_id, operation_type, operation_status, amount, created_at)
                    VALUES (v_account, 'DEPOSIT', 'COMPLETED', 1000, CAST(v_day - 3 AS TIMESTAMP));

  UPDATE BankAccounts 
    SET balance = 1000, opened_at = CAST(v_day - 3 AS TIMESTAMP), interest_through = v_day - 4 WHERE account_id = v_account;
  COMMIT;
  show_result('До начисления процентов');
  pkg_bank_jobs.accrue_interest;
  show_result('Первое начисление');
  pkg_bank_jobs.accrue_interest;
  show_result('Второе начисление');
END;
