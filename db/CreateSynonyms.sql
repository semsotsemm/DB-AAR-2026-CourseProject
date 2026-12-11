-- =============================================================================
-- CreateSynonyms.sql
-- Публичные синонимы на публичные пакеты API (ЛР 7) для работы пользователей
-- (bank_client, bank_emp, bank_senior_emp, bank_admin) без префикса схемы.
-- Выполнять под SYS AS SYSDBA внутри PDB ПОСЛЕ Grants.sql.
-- =============================================================================

CREATE or REPLACE Public Synonym pkg_bank_auth           for bank_owner.pkg_bank_auth;
CREATE or REPLACE Public Synonym pkg_bank_client_api     for bank_owner.pkg_bank_client_api;
CREATE or REPLACE Public Synonym pkg_bank_employee_api   for bank_owner.pkg_bank_employee_api;
CREATE or REPLACE Public Synonym pkg_bank_senior_emp_api for bank_owner.pkg_bank_senior_emp_api;
CREATE or REPLACE Public Synonym pkg_bank_admin_api      for bank_owner.pkg_bank_admin_api;
CREATE or REPLACE Public Synonym pkg_bank_json_api       for bank_owner.pkg_bank_json_api;
CREATE or REPLACE Public Synonym pkg_bank_jobs           for bank_owner.pkg_bank_jobs;

-- Опциональное усиление после развёртывания: запрет прямого входа под владельцем схемы.
-- Перед запуском тестов под bank_owner оставляем строку закомментированной.
-- ALTER USER bank_owner ACCOUNT LOCK;
