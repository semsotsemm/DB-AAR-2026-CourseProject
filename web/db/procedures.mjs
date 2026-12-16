const dateParameter = (name) => 'to_date(:' + name + ", 'FXYYYY-MM-DD')";
const periodEnd = 'cast(systimestamp as timestamp)';
const periodStart = periodEnd + " - numtodsinterval(:days, 'DAY')";

function procedure(name, parameters = '') {
  return { name, parameters };
}

function action(roles, packageName, procedureName, parameters) {
  const name = packageName ? packageName + '.' + procedureName : procedureName;
  return { allowedRoles: roles.split(' '), procedure: procedure(name, parameters) };
}

// HTTP-действие, разрешённые роли, пакет Oracle, процедура и параметры.
const api = {
  client: 'pkg_bank_client_api', employee: 'pkg_bank_employee_api',
  senior: 'pkg_bank_senior_emp_api', admin: 'pkg_bank_admin_api', json: 'pkg_bank_json_api'
};
export const bankActions = {
  'card-prices': action('client', 'pkg_card_requests', 'prices', ':actor,:rows'),
  'request-card': action('client', 'pkg_card_requests', 'submit_card', ':actor,:account,:kind,:holder,:network,:pin,:design,:pan,:autoPin,:id'),
  'card-orders': action('client manager director admin', 'pkg_card_requests', 'list_cards', ':actor,:sessionRole,:rows'),
  'applicant': action('manager director admin', 'pkg_card_requests', 'applicant', ':actor,:sessionRole,:type,:request,:rows'),
  'approve-card': action('manager director', 'pkg_card_requests', 'review', ":actor,:request,'APPROVED',null,:id"),
  'decline-card': action('manager director', 'pkg_card_requests', 'review', ":actor,:request,'REJECTED',:reason,:id"),
  'report-page': action('admin', 'pkg_web_reports', 'get_page', ':actor,:report,:query,:filter,:sort,:direction,:skip,:days,:rows'),
  'log-stats': action('admin', 'pkg_web_reports', 'log_stats', ':actor,:days,:rows'),
  'account-options': action('client', 'pkg_bank_requests', 'options_for_client', ':actor,:rows'),
  'request-account': action('client', 'pkg_bank_requests', 'submit_request', ':actor,:choice,:id'),
  'my-requests': action('client', 'pkg_bank_requests', 'list_requests', ":actor,'CLIENT',:rows"),
  'staff-requests': action('manager director', 'pkg_bank_requests', 'list_requests', ":actor,'EMPLOYEE',:rows"),
  'admin-requests': action('admin', 'pkg_bank_requests', 'list_requests', ":actor,'ADMIN',:rows"),
  'approve-request': action('manager director', 'pkg_bank_requests', 'approve', ':actor,:request,:daily,:limit,:credit,:id,:iban'),
  'reject-request': action('manager director', 'pkg_bank_requests', 'reject_request', ':actor,:request,:reason'),
  'bank-stats': action('admin', null, 'web_admin_stats', ':actor,:days,:rows'),
  profile: action('client', api.client, 'get_my_profile', ':actor,:rows'),
  accounts: action('client', api.client, 'get_my_accounts', ':actor,:rows'),
  cards: action('client', api.client, 'get_my_cards', ':actor,:rows'),
  products: action('client', api.client, 'get_interest_products', ':actor,:rows'),
  activity: action('client', null, 'web_client_activity', ':actor,:account,' + periodStart + ',' + periodEnd + ',:rows'),
  statement: action('client', api.client, 'get_account_statement', ':actor,:account,' + periodStart + ',' + periodEnd + ',:rows'),
  'statement-export': action('client', api.client, 'export_my_statement_json', ':actor,:account,' + periodStart + ',' + periodEnd + ',:json'),
  transfer: action('client', api.client, 'transfer_by_account', ':actor,:account,:recipient,:amount,:description,null,:id'),
  'transfer-phone': action('client', api.client, 'transfer_by_phone', ':actor,:account,:phone,:amount,:description,null,:id'),
  payment: action('client', api.client, 'make_payment', ':actor,:account,:amount,:description,null,:id'),
  withdraw: action('client', api.client, 'withdraw_cash', ':actor,:account,:amount,null,:id'),
  'office-lookup': action('manager director', null, 'web_office_lookup', ':actor,:sessionRole,:lookup,:search,:kind,:currency,:rows'),
  'client-view': action('manager director', api.employee, 'get_client_info_masked', ':actor,:client,:rows'),
  limits: action('manager director', api.employee, 'get_account_limits_info', ':actor,:account,:rows'),
  'account-cards': action('manager director', api.employee, 'get_account_cards', ':actor,:account,:rows'),
  'open-account': action('manager director', api.employee, 'open_account', ':actor,:client,:currency,:kind,:daily,:limit,nvl(:overdraft,0),0,:id,:iban,:product'),
  'card-status': action('manager director', api.employee, 'set_card_status', ':actor,:card,:status,:reason'),
  'registrations': action('manager director admin', 'pkg_registration', 'pending', ':actor,:sessionRole,:rows'),
  'registration-history': action('manager director admin', 'pkg_registration', 'recent_decisions', ':actor,:sessionRole,:rows'),
  'registration-info': action('manager director admin', 'pkg_registration', 'application', ':actor,:sessionRole,:client,:rows'),
  'registration-review': action('manager director admin', 'pkg_registration', 'decide', ':actor,:sessionRole,:client,:decision,:reason'),
  deposit: action('director', api.senior, 'deposit_cash', ':actor,:account,:amount,:description,:id'),
  rate: action('director', api.senior, 'set_interest_rate', ':actor,:product,:rate,' + dateParameter('effective')),
  'create-product': action('director', api.senior, 'create_interest_product', ':actor,:product,:name,:kind,:currency,:rate,:term,nvl(:minimum,0)'),
  'update-limits': action('director', api.senior, 'update_account_limits', ':actor,:account,:daily,:limit'),
  close: action('director', api.senior, 'close_account', ':actor,:account,:reason'),
  clients: action('admin', api.admin, 'get_clients_report', ':actor,:rows'),
  'all-accounts': action('admin', api.admin, 'get_accounts_report', ':actor,:rows'),
  report: action('admin', api.admin, 'get_operations_report', ':actor,' + periodStart + ',' + periodEnd + ',:rows'),
  audit: action('admin', api.admin, 'get_audit_log_report', ':actor,' + periodStart + ',' + periodEnd + ',:rows'),
  balances: action('admin', api.admin, 'get_balance_control_report', ':actor,:rows'),
  'staff-roles': action('admin', 'pkg_web_staff_roles', 'list_staff', ':actor,:rows'),
  'set-role': action('admin', 'pkg_web_staff_roles', 'change_role', ':actor,:employee,:newRole'),
  'cash-withdraw': action('manager', 'pkg_web_cash_data', 'withdraw', ':actor,:account,:amount,:id'),
  'export-json': action('admin', api.json, 'export_operations_json', ':actor,' + periodStart + ',' + periodEnd + ',:json'),
  'import-json': action('admin', api.json, 'import_operations_json', ':actor,:payload,:count'),
  'import-currencies': action('admin', api.json, 'import_currencies_json', ':actor,:payload,:count'),
  'import-card-types': action('admin', api.json, 'import_card_types_json', ':actor,:payload,:count')
};
export const registerClient = procedure('pkg_bank_auth.register_client',
  [':first', ':last', ':father', dateParameter('birth'), ':gender', ':email', ':phone', ':password',
    ':country', ':passport', ':personal', dateParameter('issued'), dateParameter('expires'), 'null', ':id'].join(','));


const loginParameters = ':login,:password,null,:id';

export const loginProcedures = {
  client: procedure('pkg_bank_auth.login_client', loginParameters),
  manager: procedure('web_login_employee', loginParameters),
  director: procedure('web_login_director', loginParameters),
  admin: procedure('pkg_bank_auth.login_admin', loginParameters)
};

export const logoutProcedure = procedure('pkg_bank_auth.logout');
export const readCardDesign = procedure('pkg_card_requests.picture', ':actor,:sessionRole,:request,:image');
export const importDemo = procedure('pkg_web_cash_data.import_demo', ':actor,:payload,:count,:total');

export const importDemoData = procedure('web_import_demo_data', ':actor,:payload,:clientCount,:accountCount,:count,:total');

export const checkStaffSession = procedure('pkg_web_staff_roles.check_staff_session', ':actor');
