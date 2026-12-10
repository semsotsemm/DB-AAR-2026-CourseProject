CREATE or REPLACE Trigger trg_bankuser_password_hash
    BEFORE INSERT or UPDATE of password_hash on bank_user
    for each row
    begin
        if :NEW.password_hash is not null and(length(:NEW.password_hash) != 97 or INSTR(:NEW.password_hash, '$') != 33)
        then
            :NEW.password_hash := hash_password_sha256(:NEW.password_hash);
        end if;
    end;
    /