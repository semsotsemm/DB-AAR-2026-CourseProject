DECLARE
  v_admin NUMBER;
  v_rows SYS_REFCURSOR;
  v_start TIMESTAMP := SYSTIMESTAMP;
BEGIN
  pkg_bank_auth.login_admin('adminalexey', :admin_password, NULL, v_admin);
  pkg_bank_admin_api.set_oracle_role(v_admin, 'BANK_EMP', 'RL_BANK_SENIOR_EMP', 1);
  pkg_bank_admin_api.set_oracle_role(v_admin, 'BANK_EMP', 'RL_BANK_SENIOR_EMP', 0);
  pkg_bank_admin_api.get_audit_log_report(v_admin, v_start, SYSTIMESTAMP + INTERVAL '1' MINUTE, v_rows);
  DBMS_SQL.RETURN_RESULT(v_rows);
END;
