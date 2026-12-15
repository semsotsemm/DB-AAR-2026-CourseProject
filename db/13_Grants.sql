-- =============================================================================
-- 13_Grants.sql
-- Разграничение прав доступа по принципу минимальных привилегий.
-- Выполнять под BANK_OWNER ПОСЛЕ 11_CreatePackages.sql и 12_CreateJobs.sql.
-- Прямые права на таблицы, представления, последовательности и внутренние
-- пакеты (pkg_bank_crypto, pkg_bank_audit) ролям НЕ выдаются.
-- =============================================================================

-- 1. Клиент (только аутентификация и собственные операции/выписки)
GRANT Execute on pkg_bank_auth       to rl_bank_client;
GRANT Execute on pkg_bank_client_api to rl_bank_client;

-- 2. Рядовой сотрудник (открытие счетов, выпуск карт, просмотр масок и лимитов)
GRANT Execute on pkg_bank_auth         to rl_bank_emp;
GRANT Execute on pkg_bank_employee_api to rl_bank_emp;

-- 3. Старший сотрудник (+ KYC, бан/разбан клиентов, пополнение, лимиты, закрытие)
GRANT Execute on pkg_bank_auth           to rl_bank_senior_emp;
GRANT Execute on pkg_bank_employee_api   to rl_bank_senior_emp;
GRANT Execute on pkg_bank_senior_emp_api to rl_bank_senior_emp;

-- 4. Главный администратор (персонал, отчёты, JSON-обмен, управление заданиями)
GRANT Execute on pkg_bank_auth           to rl_bank_admin;
GRANT Execute on pkg_bank_employee_api   to rl_bank_admin;
GRANT Execute on pkg_bank_senior_emp_api to rl_bank_admin;
GRANT Execute on pkg_bank_admin_api      to rl_bank_admin;
GRANT Execute on pkg_bank_json_api       to rl_bank_admin;
GRANT Execute on pkg_bank_jobs           to rl_bank_admin;

-- Контрольная выборка выданных объектных привилегий
select grantee, table_name as object_name, privilege
from user_tab_privs
where grantor = USER
order by grantee, table_name, privilege;
