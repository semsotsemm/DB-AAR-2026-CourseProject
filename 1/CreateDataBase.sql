-- sys--
@@CreateSchema.sql;


-- bank_owner --
@@CreateFunctions.sql;

@@CreateTable.sql;

@@CreateTriggers.sql;


DROP User bank_owner cascade;
