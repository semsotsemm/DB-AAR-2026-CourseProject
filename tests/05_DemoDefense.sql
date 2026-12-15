-- Run on a freshly installed, separate demo PDB from the project root.
-- Usage: @tests/05_DemoDefense.sql localhost:1521/AAR_BANK_PDB
whenever sqlerror exit sql.sqlcode rollback
set define on echo off verify off feedback off serveroutput on
set linesize 200 pagesize 60 tab off
define demo_service = &1
accept owner_password char prompt 'Oracle BANK_OWNER password: ' hide
accept client_password char prompt 'Oracle BANK_CLIENT password: ' hide
accept manager_password char prompt 'Oracle BANK_EMP password: ' hide
accept director_password char prompt 'Oracle BANK_SENIOR_EMP password: ' hide
accept admin_password char prompt 'Oracle BANK_ADMIN password: ' hide
accept ivan_password char prompt 'Application Ivanov password: ' hide
accept kozlova_password char prompt 'Application Kozlova password: ' hide
accept novikov_password char prompt 'Application Novikov password: ' hide
accept main_password char prompt 'Application adminalexey password: ' hide

variable demo_user number
variable client_id number
variable manager_id number
variable director_id number
variable admin_id number
variable savings_id number
variable deposit_id number
variable account_no varchar2(34)
variable current_id number
variable card_id number
variable op_id number
variable result refcursor

connect BANK_OWNER/"&owner_password"@&demo_service
begin
    select account_id into :current_id from BankAccounts
    where account_number = 'BY13BNKB30120000000000000001';
end;
/

prompt === 8.1 Registration and KYC ===
connect BANK_CLIENT/"&client_password"@&demo_service
exec pkg_bank_auth.register_client('Daria', 'Demo', null, date '1997-05-07', 'F', 'daria.defense@example.com', '+375295550731', 'DemoCourse#731', 'BY', 'MP8900731', '4070597A073PB0', date '2022-05-07', date '2032-05-07', null, :demo_user)
connect BANK_SENIOR_EMP/"&director_password"@&demo_service
exec pkg_bank_auth.login_employee('d.novikov@bank.by', '&novikov_password', null, :director_id)
exec pkg_bank_senior_emp_api.verify_client_kyc(:director_id, :demo_user)
connect BANK_EMP/"&manager_password"@&demo_service
exec pkg_bank_auth.login_employee('e.kozlova@bank.by', '&kozlova_password', null, :manager_id)
exec pkg_bank_employee_api.get_client_info_masked(:manager_id, :demo_user, :result)
column full_name_masked format a20
column email_masked format a32
column phone_masked format a18
column user_status format a12
print result

prompt === 8.2 Open and fund savings ===
exec pkg_bank_employee_api.open_account(:manager_id, :demo_user, 'BYN', 'SAVINGS', 5000, 2000, 0, 0, :savings_id, :account_no, 'SAV_BYN')
connect BANK_SENIOR_EMP/"&director_password"@&demo_service
exec pkg_bank_auth.login_employee('d.novikov@bank.by', '&novikov_password', null, :director_id)
exec pkg_bank_senior_emp_api.deposit_cash(:director_id, :savings_id, 1000, 'Defense: savings funding', :op_id)
connect BANK_CLIENT/"&client_password"@&demo_service
exec pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', null, :client_id)
column account_number format a28
column account_type format a10
column currency_code format a8 heading CCY
column account_status noprint
column overdraft_limit noprint
column annual_interest_rate format 990.99 heading RATE_PCT
column daily_limit noprint
column operation_limit noprint
column closed_at noprint
column debt_amount noprint
column debt_due_at noprint
column interest_product_code format a16 heading TARIFF
column deposit_paid_on noprint
alter session set nls_date_format = 'YYYY-MM-DD';
alter session set nls_timestamp_format = 'YYYY-MM-DD HH24:MI:SS';
exec pkg_bank_client_api.get_my_accounts(:client_id, :result)
print result

prompt === 8.3 Director schedules a new savings rate ===
connect BANK_SENIOR_EMP/"&director_password"@&demo_service
exec pkg_bank_auth.login_employee('d.novikov@bank.by', '&novikov_password', null, :director_id)
exec pkg_bank_senior_emp_api.set_interest_rate(:director_id, 'SAV_BYN', 6, trunc(sysdate) + 1)
connect BANK_OWNER/"&owner_password"@&demo_service
column old_rate heading TODAY_PCT
column new_rate heading TOMORROW_PCT
select 'SAV_BYN' tariff,
       to_char(trunc(sysdate) + 1, 'YYYY-MM-DD') effective_on,
       pkg_bank_interest.annual_rate('SAV_BYN', sysdate) old_rate,
       pkg_bank_interest.annual_rate('SAV_BYN', trunc(sysdate) + 1) new_rate
from dual;

prompt === 8.5 Open and fund a fixed-term deposit ===
connect BANK_EMP/"&manager_password"@&demo_service
exec pkg_bank_auth.login_employee('e.kozlova@bank.by', '&kozlova_password', null, :manager_id)
exec pkg_bank_employee_api.open_account(:manager_id, :demo_user, 'BYN', 'DEPOSIT', 5000, 2000, 0, 0, :deposit_id, :account_no, 'DEP_BYN_6')
connect BANK_SENIOR_EMP/"&director_password"@&demo_service
exec pkg_bank_auth.login_employee('d.novikov@bank.by', '&novikov_password', null, :director_id)
exec pkg_bank_senior_emp_api.deposit_cash(:director_id, :deposit_id, 500, 'Defense: deposit funding', :op_id)
connect BANK_CLIENT/"&client_password"@&demo_service
exec pkg_bank_auth.login_client('daria.defense@example.com', 'DemoCourse#731', null, :client_id)
alter session set nls_date_format = 'YYYY-MM-DD';
alter session set nls_timestamp_format = 'YYYY-MM-DD HH24:MI:SS';
exec pkg_bank_client_api.get_my_accounts(:client_id, :result)
print result

prompt === 8.8 Issue and block a card ===
connect BANK_EMP/"&manager_password"@&demo_service
exec pkg_bank_auth.login_employee('e.kozlova@bank.by', '&kozlova_password', null, :manager_id)
exec pkg_bank_employee_api.issue_card(:manager_id, :current_id, 'CLASSIC', '4111111111117731', 'IVAN IVANOV', 'VISA', '7311', :card_id)
exec pkg_bank_employee_api.set_card_status(:manager_id, :card_id, 'BLOCKED', 'Defense: card blocked')
exec pkg_bank_employee_api.get_account_cards(:manager_id, :current_id, :result)
column card_masked format a20
column card_status format a12
column card_type_name noprint
column card_holder_name noprint
column card_daily_limit noprint
column card_operation_limit noprint
column expiry_date noprint
column issued_at noprint
print result

prompt === 8.9 Transfers, payment and cash withdrawal ===
connect BANK_CLIENT/"&client_password"@&demo_service
exec pkg_bank_auth.login_client('ivan.ivanov@mail.by', '&ivan_password', null, :client_id)
exec pkg_bank_client_api.transfer_by_account(:client_id, :current_id, 'BY13BNKB30120000000000000003', 20, 'Defense: IBAN transfer', null, :op_id)
exec pkg_bank_client_api.transfer_by_phone(:client_id, :current_id, '+375447654321', 15, 'Defense: phone transfer', null, :op_id)
exec pkg_bank_client_api.make_payment(:client_id, :current_id, 10, 'Defense: internet payment', null, :op_id)
exec pkg_bank_client_api.withdraw_cash(:client_id, :current_id, 5, null, :op_id)
exec pkg_bank_client_api.get_account_statement(:client_id, :current_id, systimestamp - interval '5' minute, systimestamp + interval '1' minute, :result)
column description format a32
column operation_status format a14
column operation_type format a16
column counterparty_account_id noprint
print result

prompt === 8.10 Grant, revoke and review audit trail ===
connect BANK_ADMIN/"&admin_password"@&demo_service
exec pkg_bank_auth.login_admin('adminalexey', '&main_password', null, :admin_id)
exec pkg_bank_admin_api.set_oracle_role(:admin_id, 'BANK_EMP', 'RL_BANK_SENIOR_EMP', 1)
exec pkg_bank_admin_api.set_oracle_role(:admin_id, 'BANK_EMP', 'RL_BANK_SENIOR_EMP', 0)
exec pkg_bank_admin_api.get_audit_log_report(:admin_id, systimestamp - interval '15' second, systimestamp + interval '1' minute, :result)
column ip_address noprint
column user_id noprint
column employee_id noprint
column entity_id noprint
column action_timestamp format a28
column details format a70
column action_type format a16
column entity_name format a16
print result
exec pkg_bank_auth.logout

undefine demo_service owner_password client_password manager_password director_password admin_password
undefine ivan_password kozlova_password novikov_password main_password
set feedback on

