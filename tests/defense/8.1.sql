SELECT USER AS login, SYS_CONTEXT('USERENV', 'CON_NAME') AS pdb
FROM dual;

DECLARE
  v_user NUMBER;
  v_director NUMBER;
  v_manager NUMBER;
  v_rows SYS_REFCURSOR;
  v_profile v_clients_masked%ROWTYPE;
BEGIN
      BEGIN
        SELECT user_id 
            INTO v_user 
            FROM BankUsers
            WHERE contact_email = 'daria.defense3@example.com';
      EXCEPTION
        WHEN NO_DATA_FOUND THEN
          pkg_bank_auth.register_client(
            'Daria', 'Ivanova', 'Olegovna', DATE '1997-05-07', 'F',
            'daria.defense3@example.com', '+375295550731', '12345678!kf',
            'BY', 'MP8900731', '4070597A073PB0',
            DATE '2022-05-07', DATE '2032-05-07', NULL, v_user
          );
      END;
      
  pkg_bank_auth.login_employee('d.novikov@bank.by', :staff_password, NULL, v_director);
  pkg_bank_senior_emp_api.verify_client_kyc(v_director, v_user);
  
  pkg_bank_auth.login_employee('e.kozlova@bank.by', :staff_password, NULL, v_manager);
  pkg_bank_employee_api.get_client_info_masked(v_manager, v_user, v_rows);
  
  FETCH v_rows INTO v_profile;
  CLOSE v_rows;

  DBMS_OUTPUT.PUT_LINE('USER_ID = ' || v_profile.user_id);
  DBMS_OUTPUT.PUT_LINE('NAME = ' || v_profile.full_name_masked);
  DBMS_OUTPUT.PUT_LINE('EMAIL = ' || v_profile.email_masked);
  DBMS_OUTPUT.PUT_LINE('PHONE = ' || v_profile.phone_masked);
  DBMS_OUTPUT.PUT_LINE('KYC_VERIFIED = ' || v_profile.kyc_verified);
  DBMS_OUTPUT.PUT_LINE('USER_STATUS = ' || v_profile.user_status);
  DBMS_OUTPUT.PUT_LINE('REGISTERED_AT = ' || TO_CHAR(v_profile.registered_at, 'YYYY-MM-DD HH24:MI:SS'));
END;