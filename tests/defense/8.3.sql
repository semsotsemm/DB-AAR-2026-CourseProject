DECLARE
  v_director NUMBER;
  v_rows SYS_REFCURSOR;
BEGIN
  pkg_bank_auth.login_employee('d.novikov@bank.by', :staff_password, NULL, v_director);
  pkg_bank_senior_emp_api.set_interest_rate(v_director, 'SAV_BYN', 6, TRUNC(SYSDATE) + 1);
  
  OPEN v_rows FOR
    SELECT 'SAV_BYN' AS tariff, TRUNC(SYSDATE) + 1 AS effective_on,
        pkg_bank_interest.annual_rate('SAV_BYN', TRUNC(SYSDATE)) AS today_pct,
        pkg_bank_interest.annual_rate('SAV_BYN', TRUNC(SYSDATE) + 1) AS tomorrow_pct
    FROM dual;
    
  DBMS_SQL.RETURN_RESULT(v_rows);
END;
