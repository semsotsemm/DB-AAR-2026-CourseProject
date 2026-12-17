#!/bin/bash
set -euo pipefail
root='sys/"'$ORACLE_PASSWORD'"@//oracle:1521/FREE as sysdba'
owner='bank_owner/"'$BANK_OWNER_PASSWORD'"@//oracle:1521/AAR_BANK_PDB'
sql() {
  { printf 'whenever oserror exit failure\nwhenever sqlerror exit failure rollback\nset termout off\nset define off heading off feedback off pagesize 0 sqlblanklines on\nconnect %s\n' "$1"; cat; printf '\nexit\n'; } | sqlplus -s -L /nolog
}
exists=$(sql "$root" <<'SQL'
select count(*) from dba_pdbs where pdb_name='AAR_BANK_PDB';
SQL
) || { echo "Cannot connect to FREE"; exit 1; }
if [[ $exists =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
  echo "Creating AAR_BANK_PDB"
  sql "$root" <<'SQL'
@01_CreatePDB.sql
@02_CreateTablespaces.sql
@03_CreateSchema.sql
alter system register;
SQL
  sleep 5
  sql "$owner" <<'SQL'
@00_CreateDataBase.sql
SQL
  sql "$root" <<'SQL'
alter session set container=AAR_BANK_PDB;
@17_CreateSynonyms.sql
SQL
else
  echo "Using existing AAR_BANK_PDB"
  sql "$root" <<'SQL'
begin
  for p in (select name from v$pdbs where name='AAR_BANK_PDB' and open_mode='MOUNTED') loop
    execute immediate 'alter pluggable database AAR_BANK_PDB open';
    execute immediate 'alter pluggable database AAR_BANK_PDB save state';
  end loop;
end;
/
alter system register;
SQL
  pricing=$(sql "$owner" <<'SQL'
select count(*) from user_tab_columns where table_name='CARDREQUESTS' and column_name='ISSUE_FEE';
SQL
)
  if [[ $pricing =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
set termout on
@CardPricing.sql
SQL
  fi
  review=$(sql "$owner" <<'SQL'
select count(*) from user_objects
where object_name='PKG_REGISTRATION' and object_type='PACKAGE BODY' and status='VALID'
  and exists (select 1 from user_procedures
              where object_name='PKG_REGISTRATION' and procedure_name='RECENT_DECISIONS');
SQL
)
  if [[ $review =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@RegistrationReview.sql
SQL
  fi
  account_request_api=$(sql "$owner" <<'SQL'
select count(*) from user_source where name='PKG_BANK_REQUESTS' and type='PACKAGE BODY'
  and text like '%return its original ID%'
  and exists (select 1 from user_procedures
              where object_name='PKG_BANK_REQUESTS' and procedure_name='WEB_LOGIN_CLIENT');
SQL
)
  if [[ $account_request_api =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@RequestApi.sql
SQL
  fi
  office_lookup=$(sql "$owner" <<'SQL'
select count(*) from user_objects where object_name='WEB_OFFICE_LOOKUP' and object_type='PROCEDURE' and status='VALID';
SQL
)
  if [[ $office_lookup =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebOfficeLookup.sql
SQL
  fi
  client_activity=$(sql "$owner" <<'SQL'
select count(*) from user_objects where object_name='WEB_CLIENT_ACTIVITY' and object_type='PROCEDURE' and status='VALID';
SQL
)
  if [[ $client_activity =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebClientActivity.sql
SQL
  fi
  demo_import=$(sql "$owner" <<'SQL'
select count(*) from user_objects
where object_name='WEB_IMPORT_DEMO_DATA' and object_type='PROCEDURE' and status='VALID'
  and exists (select 1 from user_source where name='WEB_IMPORT_DEMO_DATA' and type='PROCEDURE' and text like '%procedure check_duplicate_client%');
SQL
)
  if [[ $demo_import =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebDemoData.sql
SQL
  fi
  staff_roles=$(sql "$owner" <<'SQL'
select count(*) from user_objects
where object_name='PKG_WEB_STAFF_ROLES' and object_type='PACKAGE BODY' and status='VALID'
  and exists (select 1 from user_procedures
              where object_name='PKG_WEB_STAFF_ROLES' and procedure_name='CREATE_STAFF');
SQL
)
  if [[ $staff_roles =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebStaffRoles.sql
SQL
  fi
  cash_data=$(sql "$owner" <<'SQL'
select count(*) from user_objects where object_name='PKG_WEB_CASH_DATA' and object_type='PACKAGE BODY' and status='VALID'
  and exists (select 1 from user_source where name='PKG_WEB_CASH_DATA' and type='PACKAGE BODY' and text like '%p_count:=v_size%');
SQL
)
  if [[ $cash_data =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebCashAndImport.sql
SQL
  fi
  web_reports=$(sql "$owner" <<'SQL'
select count(*) from user_objects
where object_name='PKG_WEB_REPORTS' and object_type='PACKAGE BODY' and status='VALID'
  and exists (select 1 from user_procedures
              where object_name='PKG_WEB_REPORTS' and procedure_name='UPDATE_CLIENT');
SQL
)
  if [[ $web_reports =~ ^[[:space:]]*0[[:space:]]*$ ]]; then
    sql "$owner" <<'SQL'
@WebReports.sql
SQL
  fi
fi
sql "$root" <<'SQL'
alter session set container=AAR_BANK_PDB;
declare
  n number;
begin
  select count(*) into n from dba_objects where owner='BANK_OWNER' and status='VALID'
    and ((object_type='PACKAGE BODY' and object_name in ('PKG_BANK_AUTH','PKG_BANK_CLIENT_API','PKG_BANK_EMPLOYEE_API','PKG_BANK_SENIOR_EMP_API','PKG_BANK_ADMIN_API','PKG_BANK_JSON_API','PKG_BANK_REQUESTS','PKG_WEB_REPORTS','PKG_CARD_REQUESTS','PKG_REGISTRATION','PKG_WEB_CASH_DATA','PKG_WEB_STAFF_ROLES'))
    or (object_type='PROCEDURE' and object_name in ('WEB_LOGIN_DIRECTOR','WEB_LOGIN_EMPLOYEE','WEB_ADMIN_STATS','WEB_OFFICE_LOOKUP','WEB_CLIENT_ACTIVITY','WEB_IMPORT_DEMO_DATA')));
  if n<>18 then raise_application_error(-20001,'Check BANK_OWNER packages and WebLogin.sql'); end if;
end;
/
SQL
echo "AAR_BANK_PDB ready"
