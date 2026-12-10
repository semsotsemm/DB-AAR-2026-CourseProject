CREATE or REPLACE Function hash_password_sha256(p_raw_password in varchar2)
    return varchar2
    is
        v_salt raw(16);
        v_hash raw(32);
    begin
        v_salt := DBMS_CRYPTO.RANDOMBYTES(16);
        
        v_hash := DBMS_CRYPTO.HASH(
            src => UTL_RAW.CONCAT(v_salt, UTL_I18N.STRING_TO_RAW(p_raw_password, 'AL32UTF8')),
            typ => DBMS_CRYPTO.HASH_SH256
        );
        
        return RAWTOHEX(v_salt) || '$' || RAWTOHEX(v_hash);
    end;
    /
        