-- =============================================================================
-- CreateDataBase.sql
-- Главный сценарий развёртывания объектов схемы BANK_OWNER.
--
-- Порядок полной установки с нуля:
--   Шаг 1 (под SYS в CDB$ROOT, опционально): @@CreatePDB.sql
--   Шаг 2 (под SYS в целевой PDB):           @@CreateTablespaces.sql
--                                            @@CreateSchema.sql
--   Шаг 3 (под BANK_OWNER в целевой PDB):    @@CreateDataBase.sql  <-- этот файл
--   Шаг 4 (под SYS в целевой PDB):           @@CreateSynonyms.sql
--
-- Для полного удаления и сброса (под SYS в целевой PDB): @@CleanupDataBase.sql
-- =============================================================================

WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

@@CreateSequences.sql
@@CreateFunctions.sql
@@CreateTable.sql
@@CreateIndexes.sql
@@CreateTriggers.sql
@@CreateViews.sql
@@CreatePackages.sql
@@CreateJobs.sql
@@Grants.sql
@@InsertValues.sql
@@SelectAll.sql
