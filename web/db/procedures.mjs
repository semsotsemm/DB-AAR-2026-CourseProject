const dateParameter = (name) => `to_date(:${name}, 'FXYYYY-MM-DD')`;
const periodEnd = 'cast(systimestamp as timestamp)';
const periodStart = `${periodEnd} - numtodsinterval(:days, 'DAY')`;

const oraclePackages = {
  client: 'pkg_bank_client_api',
  employee: 'pkg_bank_employee_api',
  senior: 'pkg_bank_senior_emp_api',
  admin: 'pkg_bank_admin_api',
  json: 'pkg_bank_json_api',
  auth: 'pkg_bank_auth',
  cardRequests: 'pkg_card_requests',
  bankRequests: 'pkg_bank_requests',
  registration: 'pkg_registration',
  reports: 'pkg_web_reports',
  staffRoles: 'pkg_web_staff_roles',
  cashData: 'pkg_web_cash_data'
};

export class ProcedureDefinition {
  constructor(name, parameters = '') {
    this.name = name;
    this.parameters = parameters;
  }
}

export class BankActionDefinition {
  constructor(allowedRoles, procedure) {
    this.allowedRoles = Array.isArray(allowedRoles)
      ? [...allowedRoles]
      : String(allowedRoles).split(' ').filter(Boolean);
    this.procedure = procedure;
  }

  isAllowedForRole(role) {
    return this.allowedRoles.includes(role);
  }
}

function createProcedure(name, parameters = '') {
  return new ProcedureDefinition(name, parameters);
}

function createAction(roles, packageName, procedureName, parameters) {
  const fullName = packageName ? `${packageName}.${procedureName}` : procedureName;
  return new BankActionDefinition(roles, createProcedure(fullName, parameters));
}

function buildBankActions() {
  return {
    'card-prices': createAction('client', oraclePackages.cardRequests, 'prices', ':actor,:rows'),
    'request-card': createAction('client', oraclePackages.cardRequests, 'submit_card', ':actor,:account,:kind,:holder,:network,:pin,:design,:pan,:autoPin,:id'),
    'card-orders': createAction('client manager director admin', oraclePackages.cardRequests, 'list_cards', ':actor,:sessionRole,:rows'),
    'applicant': createAction('manager director admin', oraclePackages.cardRequests, 'applicant', ':actor,:sessionRole,:type,:request,:rows'),
    'approve-card': createAction('manager director', oraclePackages.cardRequests, 'review', ":actor,:request,'APPROVED',null,:id"),
    'decline-card': createAction('manager director', oraclePackages.cardRequests, 'review', ":actor,:request,'REJECTED',:reason,:id"),

    'report-page': createAction('admin', oraclePackages.reports, 'get_page', ':actor,:report,:query,:filter,:sort,:direction,:skip,:days,:rows'),
    'staff-report-page': createAction('manager director', oraclePackages.reports, 'get_staff_page', ':actor,:report,:query,:filter,:sort,:direction,:skip,:rows'),
    'director-audit-page': createAction('director', oraclePackages.reports, 'get_director_audit_page', ':actor,:query,:filter,:sort,:direction,:skip,:days,:rows'),
    'director-log-stats': createAction('director', oraclePackages.reports, 'director_log_stats', ':actor,:days,:rows'),
    'log-stats': createAction('admin', oraclePackages.reports, 'log_stats', ':actor,:days,:rows'),
    'bank-stats': createAction('admin', null, 'web_admin_stats', ':actor,:days,:rows'),

    'account-options': createAction('client', oraclePackages.bankRequests, 'options_for_client', ':actor,:rows'),
    'request-account': createAction('client', oraclePackages.bankRequests, 'submit_request', ':actor,:choice,:id'),
    'my-requests': createAction('client', oraclePackages.bankRequests, 'list_requests', ":actor,'CLIENT',:rows"),
    'staff-requests': createAction('manager director', oraclePackages.bankRequests, 'list_requests', ":actor,'EMPLOYEE',:rows"),
    'admin-requests': createAction('admin', oraclePackages.bankRequests, 'list_requests', ":actor,'ADMIN',:rows"),
    'approve-request': createAction('manager director', oraclePackages.bankRequests, 'approve', ':actor,:request,:daily,:limit,:credit,:id,:iban'),
    'reject-request': createAction('manager director', oraclePackages.bankRequests, 'reject_request', ':actor,:request,:reason'),

    profile: createAction('client', oraclePackages.client, 'get_my_profile', ':actor,:rows'),
    accounts: createAction('client', oraclePackages.client, 'get_my_accounts', ':actor,:rows'),
    cards: createAction('client', oraclePackages.client, 'get_my_cards', ':actor,:rows'),
    products: createAction('client', oraclePackages.client, 'get_interest_products', ':actor,:rows'),
    activity: createAction('client', null, 'web_client_activity', `:actor,:account,${periodStart},${periodEnd},:rows`),
    statement: createAction('client', oraclePackages.client, 'get_account_statement', `:actor,:account,${periodStart},${periodEnd},:rows`),
    'statement-export': createAction('client', oraclePackages.client, 'export_my_statement_json', `:actor,:account,${periodStart},${periodEnd},:json`),
    transfer: createAction('client', oraclePackages.client, 'transfer_by_account', ':actor,:account,:recipient,:amount,:description,null,:id'),
    'transfer-phone': createAction('client', oraclePackages.client, 'transfer_by_phone', ':actor,:account,:phone,:amount,:description,null,:id'),
    payment: createAction('client', oraclePackages.client, 'make_payment', ':actor,:account,:amount,:description,null,:id'),
    withdraw: createAction('client', oraclePackages.client, 'withdraw_cash', ':actor,:account,:amount,null,:id'),

    'office-lookup': createAction('manager director', null, 'web_office_lookup', ':actor,:sessionRole,:lookup,:search,:kind,:currency,:rows'),
    'client-view': createAction('manager director', oraclePackages.employee, 'get_client_info_masked', ':actor,:client,:rows'),
    limits: createAction('manager director', oraclePackages.employee, 'get_account_limits_info', ':actor,:account,:rows'),
    'account-cards': createAction('manager director', oraclePackages.employee, 'get_account_cards', ':actor,:account,:rows'),
    'open-account': createAction('manager director', oraclePackages.employee, 'open_account', ':actor,:client,:currency,:kind,:daily,:limit,nvl(:overdraft,0),0,:id,:iban,:product'),
    'card-status': createAction('manager director', oraclePackages.employee, 'set_card_status', ':actor,:card,:status,:reason'),
    'cash-withdraw': createAction('manager', oraclePackages.cashData, 'withdraw', ':actor,:account,:amount,:id'),
    'manager-update-limits': createAction('manager', oraclePackages.cashData, 'update_limits', ':actor,:account,:daily,:limit'),

    registrations: createAction('manager director admin', oraclePackages.registration, 'pending', ':actor,:sessionRole,:rows'),
    'registration-history': createAction('manager director admin', oraclePackages.registration, 'recent_decisions', ':actor,:sessionRole,:rows'),
    'registration-info': createAction('manager director admin', oraclePackages.registration, 'application', ':actor,:sessionRole,:client,:rows'),
    'registration-review': createAction('manager director admin', oraclePackages.registration, 'decide', ':actor,:sessionRole,:client,:decision,:reason'),

    deposit: createAction('director', oraclePackages.senior, 'deposit_cash', ':actor,:account,:amount,:description,:id'),
    rate: createAction('director', oraclePackages.senior, 'set_interest_rate', `:actor,:product,:rate,${dateParameter('effective')}`),
    'create-product': createAction('director', oraclePackages.senior, 'create_interest_product', ':actor,:product,:name,:kind,:currency,:rate,:term,nvl(:minimum,0)'),
    'update-limits': createAction('director', oraclePackages.senior, 'update_account_limits', ':actor,:account,:daily,:limit'),
    'set-account-status': createAction('director', oraclePackages.senior, 'set_account_status', ':actor,:account,:status,:reason'),
    close: createAction('director', oraclePackages.senior, 'close_account', ':actor,:account,:reason'),

    clients: createAction('admin', oraclePackages.admin, 'get_clients_report', ':actor,:rows'),
    'all-accounts': createAction('admin', oraclePackages.admin, 'get_accounts_report', ':actor,:rows'),
    report: createAction('admin', oraclePackages.admin, 'get_operations_report', `:actor,${periodStart},${periodEnd},:rows`),
    audit: createAction('admin', oraclePackages.admin, 'get_audit_log_report', `:actor,${periodStart},${periodEnd},:rows`),
    balances: createAction('admin', oraclePackages.admin, 'get_balance_control_report', ':actor,:rows'),
    'staff-roles': createAction('admin', oraclePackages.staffRoles, 'list_staff', ':actor,:rows'),
    'set-role': createAction('admin', oraclePackages.staffRoles, 'change_role', ':actor,:employee,:newRole'),
    'create-staff': createAction('admin', oraclePackages.staffRoles, 'create_staff', ':actor,:last,:first,:father,:login,:password,:role,:id'),
    'update-staff': createAction('admin', oraclePackages.staffRoles, 'update_staff', ':actor,:employee,:last,:first,:father,:login,:email,:phone,:role,:password'),
    'set-employee-status': createAction('admin', oraclePackages.admin, 'set_employee_status', ':actor,:employee,:status,:reason'),
    'text-report': createAction('admin', oraclePackages.reports, 'build_text_report', ':actor,:report,:days,:text'),
    'update-client': createAction('admin', oraclePackages.reports, 'update_client', `:actor,:client,:first,:last,:father,:email,:phone,${dateParameter('birth')},:gender,:reason,:password`),
    'set-client-status': createAction('admin', oraclePackages.admin, 'set_client_status', ':actor,:client,:status,:reason'),

    'export-json': createAction('admin', oraclePackages.json, 'export_operations_json', `:actor,${periodStart},${periodEnd},:json`),
    'import-json': createAction('admin', oraclePackages.json, 'import_operations_json', ':actor,:payload,:count'),
    'import-currencies': createAction('admin', oraclePackages.json, 'import_currencies_json', ':actor,:payload,:count'),
    'import-card-types': createAction('admin', oraclePackages.json, 'import_card_types_json', ':actor,:payload,:count')
  };
}

export const bankActions = buildBankActions();

export const registerClient = createProcedure(
  `${oraclePackages.auth}.register_client`,
  [
    ':first', ':last', ':father', dateParameter('birth'), ':gender', ':email', ':phone', ':password',
    ':country', ':passport', ':personal', dateParameter('issued'), dateParameter('expires'), 'null', ':id'
  ].join(',')
);

const loginParameters = ':login,:password,null,:id';

export const loginProcedures = {
  client: createProcedure(`${oraclePackages.bankRequests}.web_login_client`, ':login,:password,null,:id,:accountStatus'),
  manager: createProcedure('web_login_employee', loginParameters),
  director: createProcedure('web_login_director', loginParameters),
  admin: createProcedure(`${oraclePackages.auth}.login_admin`, loginParameters)
};

export const logoutProcedure = createProcedure(`${oraclePackages.auth}.logout`);
export const readCardDesign = createProcedure(`${oraclePackages.cardRequests}.picture`, ':actor,:sessionRole,:request,:image');
export const importDemo = createProcedure(`${oraclePackages.cashData}.import_demo`, ':actor,:payload,:count,:total');
export const importDemoData = createProcedure('web_import_demo_data', ':actor,:payload,:clientCount,:accountCount,:count,:total');
export const checkStaffSession = createProcedure(`${oraclePackages.staffRoles}.check_staff_session`, ':actor');
export const syncClientStatus = createProcedure(`${oraclePackages.bankRequests}.sync_client_status`, ':actor,:accountStatus');

export class ProcedureCatalog {
  constructor({
    actions = bankActions,
    logins = loginProcedures,
    register = registerClient,
    logout = logoutProcedure,
    cardDesign = readCardDesign,
    demoImport = importDemo,
    demoDataImport = importDemoData,
    staffSessionCheck = checkStaffSession,
    clientStatusSync = syncClientStatus
  } = {}) {
    this.actions = actions;
    this.loginProcedures = logins;
    this.registerClient = register;
    this.logoutProcedure = logout;
    this.readCardDesign = cardDesign;
    this.importDemo = demoImport;
    this.importDemoData = demoDataImport;
    this.checkStaffSession = staffSessionCheck;
    this.syncClientStatus = clientStatusSync;
  }

  getAction(actionName) {
    return Object.hasOwn(this.actions, actionName) ? this.actions[actionName] : null;
  }

  getLoginProcedure(role) {
    return Object.hasOwn(this.loginProcedures, role) ? this.loginProcedures[role] : null;
  }
}

export const defaultProcedureCatalog = new ProcedureCatalog();
