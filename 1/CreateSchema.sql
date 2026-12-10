CREATE User bank_owner
    identified by "HycAe^!65n!7"  
    default tablespace users
    temporary tablespace temp
    quota 500m on users
    account unlock;
    
    

GRANT CREATE Session to bank_owner;
GRANT CREATE Table to bank_owner;
GRANT CREATE Sequence to bank_owner;
GRANT CREATE Trigger to bank_owner;
GRANT CREATE Procedure to bank_owner;

GRANT Execute on DBMS_CRYPTO to bank_owner;