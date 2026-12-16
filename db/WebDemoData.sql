create or replace procedure web_import_demo_data(
    p_admin number, p_json clob, p_clients out number, p_accounts out number, p_count out number, p_total out number
) authid definer is
    type numbers_by_ref is table of number index by pls_integer;
    account_ids numbers_by_ref;
    balances numbers_by_ref;
    client_id number;
    account_id_value number;
    employee_id_value number;
    base_day date := trunc(sysdate)-90;
    issue_day date := trunc(sysdate)-366;
    expiry_day date := add_months(trunc(sysdate),60);
    source_id number;
    target_id number;
    previous_day number := -1;

    procedure check_duplicate_client(p_passport varchar2, p_personal varchar2, p_email varchar2, p_phone varchar2) is
        conflicting_client number;
    begin
        select min(user_id) into conflicting_client from UserPassports
        where issuing_country='BY' and passport_number_hash=pkg_bank_crypto.compute_hmac('BY:'||p_passport);
        if conflicting_client is not null then
            raise_application_error(-20531,'Клиент с номером паспорта '||p_passport||' уже существует (ID '||conflicting_client||').');
        end if;

        select min(user_id) into conflicting_client from UserPassports
        where issuing_country='BY' and personal_number_hash=pkg_bank_crypto.compute_hmac('BY:'||p_personal);
        if conflicting_client is not null then
            raise_application_error(-20531,'Личный номер в записи с паспортом '||p_passport||' уже используется (ID '||conflicting_client||').');
        end if;

        select min(user_id) into conflicting_client from BankUsers
        where contact_email=p_email or contact_phone=p_phone;
        if conflicting_client is not null then
            raise_application_error(-20531,'Телефон или почта в записи с паспортом '||p_passport||' уже используются (ID '||conflicting_client||').');
        end if;
    end;
begin
    pkg_bank_session.require_identity('ADMIN',p_admin);
    pkg_bank_session.require_admin;
    select min(employee_id) into employee_id_value from Employees where employee_status='ACTIVE';
    if employee_id_value is null then
        raise_application_error(-20532,'Для импорта нужен активный сотрудник банка.');
    end if;

    p_clients:=0;
    p_accounts:=0;
    p_count:=0;
    for c in (
        select j.* from json_table(p_json,'$.clients[*]' error on error columns(
            row_no for ordinality,
            ref number path '$.ref',
            first_name varchar2(70 char) path '$.firstName',
            last_name varchar2(70 char) path '$.lastName',
            father_name varchar2(70 char) path '$.fatherName',
            birth_text varchar2(10) path '$.birthDate',
            gender varchar2(1) path '$.gender',
            email varchar2(254 char) path '$.email',
            phone varchar2(16 char) path '$.phone',
            passport_no varchar2(20) path '$.passportNumber',
            personal_no varchar2(20) path '$.personalNumber'
        )) j order by j.row_no
    ) loop
        if c.ref is null or c.ref not between 1 and 2147483647 or c.ref<>trunc(c.ref)
           or c.email is null or not regexp_like(c.email,'^demo[.]v2[.][0-9]+@example[.]invalid$','c')
           or c.gender is null or c.gender not in ('M','F')
           or not pkg_bank_validate.valid_name(c.first_name)
           or not pkg_bank_validate.valid_name(c.last_name)
           or not pkg_bank_validate.valid_name(c.father_name)
           or not pkg_bank_validate.valid_phone(c.phone)
           or c.phone not like '+1202555%'
           or substr(c.passport_no,1,2)<>'ZZ' then
            raise_application_error(-20530,'Некорректная запись демонстрационного клиента № '||c.row_no||'.');
        end if;

        pkg_bank_validate.validate_document('BY',c.passport_no,c.personal_no,
            to_date(c.birth_text,'FXYYYY-MM-DD'),issue_day,expiry_day);
        check_duplicate_client(c.passport_no,c.personal_no,c.email,c.phone);
        if account_ids.exists(c.ref) then
            raise_application_error(-20530,'Повтор ссылки на клиента в записи № '||c.row_no||'.');
        end if;

        begin
            insert into BankUsers(first_name,last_name,father_name,date_of_birth,gender,
                                  contact_email,contact_phone,user_password,kyc_verified,user_status)
            values(c.first_name,c.last_name,c.father_name,to_date(c.birth_text,'FXYYYY-MM-DD'),c.gender,
                   c.email,c.phone,rawtohex(dbms_crypto.randombytes(24)),'1','ACTIVE')
            returning user_id into client_id;

            insert into UserPassports(user_id,issuing_country,passport_number_enc,passport_number_hash,
                                      personal_number_enc,personal_number_hash,issue_date,expiry_date)
            values(client_id,'BY',pkg_bank_crypto.encrypt_aes256(c.passport_no),
                   pkg_bank_crypto.compute_hmac('BY:'||c.passport_no),
                   pkg_bank_crypto.encrypt_aes256(c.personal_no),
                   pkg_bank_crypto.compute_hmac('BY:'||c.personal_no),issue_day,expiry_day);

            insert into BankAccounts(owner_id,currency_code,opened_by,account_number,account_type,
                                     daily_limit,operation_limit,opened_at)
            values(client_id,'BYN',employee_id_value,'BY13DEMO3013'||to_char(client_id,'FM0000000000000000'),
                   'CURRENT',100000,50000,base_day)
            returning account_id into account_id_value;
        exception when dup_val_on_index then
            check_duplicate_client(c.passport_no,c.personal_no,c.email,c.phone);
            raise_application_error(-20531,'Не удалось сохранить клиента с паспортом '||c.passport_no||' из-за совпадения реквизитов.');
        end;
        account_ids(c.ref):=account_id_value;
        balances(c.ref):=0;
        p_clients:=p_clients+1;
        p_accounts:=p_accounts+1;
    end loop;
    if account_ids.count=0 then
        raise_application_error(-20530,'В файле нет клиентов для импорта.');
    end if;

    for o in (
        select j.* from json_table(p_json,'$.operations[*]' error on error columns(
            row_no for ordinality,
            source_ref number path '$.fromRef' null on empty,
            target_ref number path '$.toRef' null on empty,
            kind varchar2(20) path '$.type',
            amount number path '$.amount',
            day_offset number path '$.day',
            note varchar2(250 char) path '$.description'
        )) j
        order by j.row_no
    ) loop
        if o.day_offset is null or o.day_offset not between 0 and 89
           or o.day_offset<>trunc(o.day_offset) or o.day_offset<previous_day
           or not pkg_bank_validate.valid_money(o.amount) or o.amount<=0 or o.amount>50000
           or o.kind is null or o.kind not in ('DEPOSIT','TRANSFER','PAYMENT','WITHDRAWAL')
           or (o.kind in ('DEPOSIT','TRANSFER') and o.target_ref is null)
           or (o.kind in ('PAYMENT','WITHDRAWAL') and o.target_ref is not null)
           or (o.kind='DEPOSIT' and o.source_ref is not null)
           or (o.kind<>'DEPOSIT' and o.source_ref is null)
           or (o.kind='TRANSFER' and o.source_ref=o.target_ref)
           or trim(o.note) is null then
            raise_application_error(-20530,'Некорректная демонстрационная операция № '||o.row_no);
        end if;
        previous_day:=o.day_offset;
        source_id:=null;
        target_id:=null;
        if o.source_ref is not null then
            if o.source_ref<>trunc(o.source_ref) or not account_ids.exists(o.source_ref)
               or balances(o.source_ref)<o.amount then
                raise_application_error(-20530,'Недопустимое списание в демонстрационной операции № '||o.row_no);
            end if;
            source_id:=account_ids(o.source_ref);
            balances(o.source_ref):=balances(o.source_ref)-o.amount;
        end if;
        if o.target_ref is not null then
            if o.target_ref<>trunc(o.target_ref) or not account_ids.exists(o.target_ref) then
                raise_application_error(-20530,'Неизвестный получатель демооперации № '||o.row_no);
            end if;
            target_id:=account_ids(o.target_ref);
            balances(o.target_ref):=balances(o.target_ref)+o.amount;
        end if;
        insert into Operations(from_account_id,to_account_id,operation_type,amount,description,created_at)
        values(source_id,target_id,o.kind,o.amount,o.note,
               cast(base_day+o.day_offset as timestamp)+numtodsinterval(o.row_no,'SECOND'));
        p_count:=p_count+1;
    end loop;

    forall ref in indices of account_ids
        update BankAccounts set balance=balances(ref) where account_id=account_ids(ref);
    pkg_bank_audit.log_event(p_action_type=>'INSERT',p_admin_id=>p_admin,
        p_entity_name=>'DemoData',p_entity_id=>p_admin,
        p_details=>'Демо-импорт: клиентов '||p_clients||', счетов '||p_accounts||', операций '||p_count);
    select (select count(*) from Currencies)+(select count(*) from CardTypes)
         +(select count(*) from BankUsers)+(select count(*) from UserPassports)
         +(select count(*) from Employees)+(select count(*) from Administrators)
         +(select count(*) from BankAccounts)+(select count(*) from BankCards)
         +(select count(*) from Operations)+(select count(*) from CardOperations)
         +(select count(*) from AuditLog)+(select count(*) from InterestProducts)
         +(select count(*) from InterestRates)+(select count(*) from AccountRequests)
         +(select count(*) from CardRequests)
    into p_total from dual;
    commit;
exception
    when others then rollback; raise;
end;
/
grant execute on web_import_demo_data to rl_bank_admin;
