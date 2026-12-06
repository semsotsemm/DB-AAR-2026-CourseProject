CREATE User bank_owner 
    identified by "HycAe^!65n!7"
    default tablespace users
    temporary tablespace temp
    quota 250m on users;
    
    
GRANT CREATE Session, CREATE Table, CREATE View, CREATE Procedure
    to bank_owner;


WHENEVER SQLERROR EXIT SQL.SQLCODE;


@@CreateTables.sql;