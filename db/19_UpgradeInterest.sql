-- Запускать под BANK_OWNER в целевой PDB через SQL*Plus в паузе между операциями.
-- Старые вклады без тарифа сохраняют прежние условия.
WHENEVER OSERROR EXIT FAILURE ROLLBACK
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET SQLBLANKLINES ON
SET DEFINE OFF

@@18_UpgradeCredit.sql
@@12_CreateJobs.sql
