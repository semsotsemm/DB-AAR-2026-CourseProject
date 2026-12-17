create or replace procedure web_import_demo_data(
    p_admin number, p_json clob, p_clients out number, p_accounts out number, p_count out number, p_total out number
) authid definer is
    type numbers_by_ref is table of number index by pls_integer;
    type flags_by_ref is table of char(1) index by pls_integer;
    type codes_by_ref is table of varchar2(32) index by pls_integer;
    type dates_by_ref is table of date index by pls_integer;

    type t_num_list is table of number index by pls_integer;
    type t_str_list is table of varchar2(250 char) index by pls_integer;
    type t_kind_list is table of varchar2(20) index by pls_integer;
    type t_ts_list is table of timestamp(6) index by pls_integer;

    client_ids numbers_by_ref;
    account_ids numbers_by_ref;
    balances numbers_by_ref;
    overdrafts numbers_by_ref;
    acc_currencies codes_by_ref;
    acc_types codes_by_ref;
    acc_statuses codes_by_ref;
    deposit_funded dates_by_ref;
    deposit_due dates_by_ref;
    card_ids numbers_by_ref;
    card_acc_refs numbers_by_ref;

    client_id number;
    account_id_value number;
    card_id_value number;
    employee_id_value number;
    base_day date := trunc(sysdate)-90;
    default_issue_day date := trunc(sysdate)-366;
    default_expiry_day date := add_months(trunc(sysdate),60);
    has_accounts boolean := false;
    source_id number;
    target_id number;
    previous_day number := -1;

    v_email varchar2(254 char);
    v_phone varchar2(16 char);
    v_password varchar2(256);
    v_user_status varchar2(20);
    v_kyc char(1);
    v_birth date;
    v_issue date;
    v_expiry date;
    v_reg_at timestamp(6);

    v_acc_status varchar2(20);
    v_overdraft number;
    v_rate number;
    v_product varchar2(24 char);
    v_through date;
    v_opened_at timestamp(6);
    v_closed_at timestamp(6);
    v_match number;

    v_pan_hash raw(32);
    v_pin_hash raw(32);
    v_card_status varchar2(20);
    v_issued_at timestamp(6);
    v_card_closed_at timestamp(6);

    v_cards_count number := 0;
    v_card_ops_count number := 0;
    v_sec_offset number;
    v_batch_size number := 0;
    c_batch_limit constant pls_integer := 5000;

    v_from_ids t_num_list;
    v_to_ids t_num_list;
    v_kinds t_kind_list;
    v_amounts t_num_list;
    v_notes t_str_list;
    v_created t_ts_list;
    v_op_card_ids t_num_list;

    v_upd_acc_ids t_num_list;
    v_upd_balances t_num_list;
    v_dep_acc_ids t_num_list;
    v_dep_funded t_ts_list;
    v_dep_due t_ts_list;
    v_upd_idx pls_integer := 0;
    v_dep_idx pls_integer := 0;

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

    procedure flush_operations_batch is
        v_new_op_ids t_num_list;
        v_cop_op_ids t_num_list;
        v_cop_card_ids t_num_list;
        v_cop_idx pls_integer := 0;
    begin
        if v_batch_size = 0 then
            return;
        end if;

        forall i in 1 .. v_batch_size
            insert into Operations(from_account_id,to_account_id,operation_type,amount,description,created_at)
            values(v_from_ids(i),v_to_ids(i),v_kinds(i),v_amounts(i),v_notes(i),v_created(i))
            returning operation_id bulk collect into v_new_op_ids;

        for i in 1 .. v_new_op_ids.count loop
            if v_op_card_ids(i) is not null then
                v_cop_idx := v_cop_idx + 1;
                v_cop_op_ids(v_cop_idx) := v_new_op_ids(i);
                v_cop_card_ids(v_cop_idx) := v_op_card_ids(i);
            end if;
        end loop;

        if v_cop_idx > 0 then
            forall j in 1 .. v_cop_idx
                insert into CardOperations(operation_id,card_id)
                values(v_cop_op_ids(j),v_cop_card_ids(j));
            v_card_ops_count := v_card_ops_count + v_cop_idx;
        end if;

        v_from_ids.delete;
        v_to_ids.delete;
        v_kinds.delete;
        v_amounts.delete;
        v_notes.delete;
        v_created.delete;
        v_op_card_ids.delete;
        v_batch_size := 0;
    end;
begin
    pkg_bank_session.require_identity('ADMIN',p_admin);
    pkg_bank_session.require_admin;
    select min(employee_id) into employee_id_value from Employees where employee_status='ACTIVE';
    if employee_id_value is null then
        raise_application_error(-20532,'Для импорта нужен активный сотрудник банка.');
    end if;

    has_accounts := json_exists(p_json, '$.accounts[0]');
    p_clients:=0;
    p_accounts:=0;
    p_count:=0;

    for c in (
        select j.* from json_table(p_json,'$.clients[*]' error on error columns(
            row_no for ordinality,
            ref number path '$.ref',
            first_name varchar2(70 char) path '$.firstName',
            last_name varchar2(70 char) path '$.lastName',
            father_name varchar2(70 char) path '$.fatherName' null on empty,
            birth_text varchar2(10) path '$.birthDate',
            gender varchar2(1) path '$.gender',
            email varchar2(254 char) path '$.email',
            phone varchar2(16 char) path '$.phone',
            password_raw varchar2(256) path '$.password' null on empty,
            user_status varchar2(20) path '$.status' null on empty,
            passport_no varchar2(20) path '$.passportNumber',
            personal_no varchar2(20) path '$.personalNumber',
            issue_text varchar2(10) path '$.issueDate' null on empty,
            expiry_text varchar2(10) path '$.expiryDate' null on empty,
            reg_days_ago number path '$.registeredDaysAgo' null on empty
        )) j order by j.row_no
    ) loop
        v_email := lower(trim(c.email));
        v_phone := trim(c.phone);
        v_user_status := upper(nvl(trim(c.user_status), 'ACTIVE'));

        if c.ref is null or c.ref not between 1 and 2147483647 or c.ref<>trunc(c.ref)
           or not pkg_bank_validate.valid_email(v_email)
           or c.gender is null or c.gender not in ('M','F')
           or not pkg_bank_validate.valid_name(c.first_name)
           or not pkg_bank_validate.valid_name(c.last_name)
           or (trim(c.father_name) is not null and not pkg_bank_validate.valid_name(c.father_name))
           or not pkg_bank_validate.valid_phone(v_phone)
           or v_user_status not in ('PENDING','ACTIVE','FROZEN','BLOCKED','CLOSED') then
            raise_application_error(-20530,'Некорректная запись клиента № '||c.row_no||'.');
        end if;

        v_birth := to_date(c.birth_text,'FXYYYY-MM-DD');
        v_issue := case when c.issue_text is not null then to_date(c.issue_text,'FXYYYY-MM-DD') else default_issue_day end;
        v_expiry := case when c.expiry_text is not null then to_date(c.expiry_text,'FXYYYY-MM-DD') else default_expiry_day end;
        pkg_bank_validate.validate_document('BY',c.passport_no,c.personal_no,v_birth,v_issue,v_expiry);

        if client_ids.exists(c.ref) then
            raise_application_error(-20530,'Повтор ссылки на клиента в записи № '||c.row_no||'.');
        end if;
        check_duplicate_client(c.passport_no,c.personal_no,v_email,v_phone);

        v_kyc := case when v_user_status = 'PENDING' then '0' else '1' end;
        v_password := case when trim(c.password_raw) is not null then c.password_raw else substr(v_email, 1, instr(v_email, '@') - 1) end;
        v_reg_at := cast(trunc(sysdate) - greatest(0, nvl(c.reg_days_ago, 120)) as timestamp)
                  + numtodsinterval(mod(c.row_no * 37, 50000) + 28800, 'SECOND');

        begin
            insert into BankUsers(first_name,last_name,father_name,date_of_birth,gender,
                                  contact_email,contact_phone,user_password,kyc_verified,user_status,registered_at)
            values(trim(c.first_name),trim(c.last_name),trim(c.father_name),v_birth,c.gender,
                   v_email,v_phone,v_password,v_kyc,v_user_status,v_reg_at)
            returning user_id into client_id;

            insert into UserPassports(user_id,issuing_country,passport_number_enc,passport_number_hash,
                                      personal_number_enc,personal_number_hash,issue_date,expiry_date)
            values(client_id,'BY',pkg_bank_crypto.encrypt_aes256(c.passport_no),
                   pkg_bank_crypto.compute_hmac('BY:'||c.passport_no),
                   pkg_bank_crypto.encrypt_aes256(c.personal_no),
                   pkg_bank_crypto.compute_hmac('BY:'||c.personal_no),v_issue,v_expiry);

            if not has_accounts then
                insert into BankAccounts(owner_id,currency_code,opened_by,account_number,account_type,
                                         daily_limit,operation_limit,opened_at)
                values(client_id,'BYN',employee_id_value,'BY13DEMO3013'||to_char(client_id,'FM0000000000000000'),
                       'CURRENT',100000,50000,base_day)
                returning account_id into account_id_value;

                account_ids(c.ref):=account_id_value;
                balances(c.ref):=0;
                overdrafts(c.ref):=0;
                acc_currencies(c.ref):='BYN';
                acc_types(c.ref):='CURRENT';
                acc_statuses(c.ref):='ACTIVE';
                p_accounts:=p_accounts+1;
            end if;
        exception when dup_val_on_index then
            check_duplicate_client(c.passport_no,c.personal_no,v_email,v_phone);
            raise_application_error(-20531,'Не удалось сохранить клиента с паспортом '||c.passport_no||' из-за совпадения реквизитов.');
        end;

        client_ids(c.ref):=client_id;
        p_clients:=p_clients+1;
    end loop;

    if p_clients=0 then
        raise_application_error(-20530,'В файле нет клиентов для импорта.');
    end if;

    if has_accounts then
        for a in (
            select j.* from json_table(p_json,'$.accounts[*]' error on error columns(
                row_no for ordinality,
                ref number path '$.ref',
                client_ref number path '$.clientRef',
                acc_no varchar2(34 char) path '$.number',
                currency varchar2(3 char) path '$.currency',
                acc_type varchar2(20) path '$.type',
                acc_status varchar2(20) path '$.status' null on empty,
                overdraft number path '$.overdraftLimit' null on empty,
                rate number path '$.annualRate' null on empty,
                product_code varchar2(24 char) path '$.productCode' null on empty,
                daily_lim number path '$.dailyLimit',
                op_lim number path '$.operationLimit',
                opened_days_ago number path '$.openedDaysAgo' null on empty
            )) j order by j.row_no
        ) loop
            v_acc_status := upper(nvl(trim(a.acc_status), 'ACTIVE'));
            v_overdraft := nvl(a.overdraft, 0);
            v_rate := nvl(a.rate, 0);

            if a.ref is null or a.ref not between 1 and 2147483647 or a.ref<>trunc(a.ref)
               or account_ids.exists(a.ref)
               or a.client_ref is null or not client_ids.exists(a.client_ref)
               or a.acc_no is null or not regexp_like(a.acc_no,'^[A-Z]{2}[0-9]{2}[A-Z0-9]{1,30}$','c')
               or a.currency is null or a.currency not in ('BYN','USD','EUR')
               or a.acc_type is null or a.acc_type not in ('CURRENT','SAVINGS','DEPOSIT','CREDIT')
               or v_acc_status not in ('ACTIVE','FROZEN','BLOCKED','CLOSED')
               or not pkg_bank_validate.valid_limits(a.daily_lim, a.op_lim)
               or not pkg_bank_validate.valid_money(v_overdraft)
               or (a.acc_type <> 'CREDIT' and v_overdraft <> 0)
               or not pkg_bank_validate.valid_rate(v_rate) then
                raise_application_error(-20530,'Некорректная запись счёта № '||a.row_no||'.');
            end if;

            v_product := upper(trim(a.product_code));
            v_through := null;
            if a.acc_type in ('SAVINGS','DEPOSIT') then
                if a.acc_type = 'SAVINGS' then
                    v_product := nvl(v_product, 'SAV_'||a.currency);
                    v_through := trunc(sysdate) - 1;
                else
                    v_product := nvl(v_product, 'DEP_BYN_6');
                end if;
                select count(*) into v_match from InterestProducts
                where product_code = v_product and account_type = a.acc_type and currency_code = a.currency;
                if v_match = 0 then
                    raise_application_error(-20530,'Неизвестный процентный тариф '||v_product||' в записи счёта № '||a.row_no||'.');
                end if;
                if a.rate is null then
                    v_rate := nvl(pkg_bank_interest.annual_rate(v_product, sysdate), 0);
                end if;
            elsif v_product is not null then
                raise_application_error(-20530,'Тариф допустим только для SAVINGS и DEPOSIT в счёте № '||a.row_no||'.');
            end if;

            v_opened_at := cast(trunc(sysdate) - greatest(91, nvl(a.opened_days_ago, 95)) as timestamp)
                         + numtodsinterval(mod(a.row_no * 53, 40000) + 32400, 'SECOND');
            v_closed_at := case
                when v_acc_status = 'CLOSED' then
                    greatest(v_opened_at + numtodsinterval(1,'HOUR'), cast(base_day + 89 as timestamp) + numtodsinterval(86300,'SECOND'))
                else null
            end;

            begin
                insert into BankAccounts(
                    owner_id,currency_code,opened_by,account_number,account_type,account_status,
                    overdraft_limit,annual_interest_rate,daily_limit,operation_limit,
                    interest_product_code,interest_through,opened_at,closed_at
                ) values (
                    client_ids(a.client_ref),a.currency,employee_id_value,a.acc_no,a.acc_type,v_acc_status,
                    v_overdraft,v_rate,a.daily_lim,a.op_lim,
                    v_product,v_through,v_opened_at,v_closed_at
                ) returning account_id into account_id_value;
            exception when dup_val_on_index then
                raise_application_error(-20531,'Счёт с номером '||a.acc_no||' уже существует.');
            end;

            account_ids(a.ref):=account_id_value;
            balances(a.ref):=0;
            overdrafts(a.ref):=v_overdraft;
            acc_currencies(a.ref):=a.currency;
            acc_types(a.ref):=a.acc_type;
            acc_statuses(a.ref):=v_acc_status;
            p_accounts:=p_accounts+1;
        end loop;
    end if;

    if account_ids.count=0 then
        raise_application_error(-20530,'В файле нет счетов для импорта.');
    end if;

    if json_exists(p_json, '$.cards[0]') then
        for k in (
            select j.* from json_table(p_json,'$.cards[*]' error on error columns(
                row_no for ordinality,
                ref number path '$.ref',
                acc_ref number path '$.accountRef',
                card_type varchar2(20 char) path '$.cardType',
                pan varchar2(19) path '$.cardNumber',
                holder varchar2(40 char) path '$.holderName',
                payment_sys varchar2(20 char) path '$.paymentSystem',
                pin varchar2(4) path '$.pin',
                card_status varchar2(20 char) path '$.status' null on empty,
                issued_days_ago number path '$.issuedDaysAgo' null on empty,
                expiry_text varchar2(10) path '$.expiryDate'
            )) j order by j.row_no
        ) loop
            v_card_status := upper(nvl(trim(k.card_status), 'ACTIVE'));
            if k.ref is null or k.ref not between 1 and 2147483647 or k.ref<>trunc(k.ref)
               or card_ids.exists(k.ref)
               or k.acc_ref is null or not account_ids.exists(k.acc_ref)
               or k.pan is null or not regexp_like(k.pan,'^[0-9]{16}$','c')
               or k.pin is null or not regexp_like(k.pin,'^[0-9]{4}$','c')
               or k.card_type is null or upper(trim(k.card_type)) not in ('CLASSIC','GOLD','PLATINUM')
               or k.payment_sys is null or upper(trim(k.payment_sys)) not in ('VISA','MASTERCARD','BELKART','MIR')
               or v_card_status not in ('ACTIVE','FROZEN','BLOCKED','EXPIRED','CLOSED')
               or k.holder is null or not regexp_like(upper(trim(k.holder)),'^[A-Z][A-Z .-]*$','c') then
                raise_application_error(-20530,'Некорректная запись карты № '||k.row_no||'.');
            end if;

            v_issued_at := cast(trunc(sysdate) - greatest(91, nvl(k.issued_days_ago, 92)) as timestamp)
                         + numtodsinterval(mod(k.row_no * 29, 40000) + 32400, 'SECOND');
            v_expiry := to_date(k.expiry_text,'FXYYYY-MM-DD');
            if v_expiry <= trunc(v_issued_at) then
                raise_application_error(-20530,'Срок действия карты № '||k.row_no||' должен быть позже даты выпуска.');
            end if;
            v_card_closed_at := case
                when v_card_status = 'CLOSED' then
                    greatest(v_issued_at + numtodsinterval(1,'HOUR'), cast(base_day + 89 as timestamp) + numtodsinterval(86300,'SECOND'))
                else null
            end;

            v_pan_hash := pkg_bank_crypto.compute_hmac(k.pan);
            v_pin_hash := pkg_bank_crypto.compute_hmac(RAWTOHEX(v_pan_hash)||':'||k.pin);

            begin
                insert into BankCards(
                    account_id,card_type_code,issued_by,card_number_enc,card_number_hash,
                    card_last4,card_holder_name,payment_system,expiry_date,pin_hash,
                    card_status,issued_at,closed_at
                ) values (
                    account_ids(k.acc_ref),upper(trim(k.card_type)),employee_id_value,
                    pkg_bank_crypto.encrypt_aes256(k.pan),v_pan_hash,substr(k.pan,-4),
                    upper(trim(k.holder)),upper(trim(k.payment_sys)),v_expiry,v_pin_hash,
                    v_card_status,v_issued_at,v_card_closed_at
                ) returning card_id into card_id_value;
            exception when dup_val_on_index then
                raise_application_error(-20531,'Карта в записи № '||k.row_no||' дублирует уже существующую карту.');
            end;

            card_ids(k.ref):=card_id_value;
            card_acc_refs(k.ref):=k.acc_ref;
            v_cards_count:=v_cards_count+1;
        end loop;
    end if;

    for o in (
        select j.* from json_table(p_json,'$.operations[*]' error on error columns(
            row_no for ordinality,
            source_ref number path '$.fromRef' null on empty,
            target_ref number path '$.toRef' null on empty,
            kind varchar2(20) path '$.type',
            amount number path '$.amount',
            day_offset number path '$.day',
            sec_offset number path '$.sec' null on empty,
            note varchar2(250 char) path '$.description',
            card_ref number path '$.cardRef' null on empty
        )) j
        order by j.row_no
    ) loop
        if o.day_offset is null or o.day_offset not between 0 and 89
           or o.day_offset<>trunc(o.day_offset) or o.day_offset<previous_day
           or not pkg_bank_validate.valid_money(o.amount) or o.amount<=0 or o.amount>500000
           or o.kind is null or o.kind not in ('DEPOSIT','TRANSFER','PAYMENT','WITHDRAWAL','INTEREST')
           or (o.kind in ('DEPOSIT','INTEREST','TRANSFER') and o.target_ref is null)
           or (o.kind in ('PAYMENT','WITHDRAWAL') and o.target_ref is not null)
           or (o.kind in ('DEPOSIT','INTEREST') and o.source_ref is not null)
           or (o.kind not in ('DEPOSIT','INTEREST') and o.source_ref is null)
           or (o.kind='TRANSFER' and o.source_ref=o.target_ref)
           or trim(o.note) is null then
            raise_application_error(-20530,'Некорректная операция № '||o.row_no);
        end if;

        v_sec_offset := nvl(o.sec_offset, mod(o.row_no, 86400));
        if v_sec_offset < 0 or v_sec_offset > 86399 or v_sec_offset <> trunc(v_sec_offset) then
            raise_application_error(-20530,'Некорректное время операции № '||o.row_no);
        end if;

        previous_day:=o.day_offset;
        source_id:=null;
        target_id:=null;

        if o.source_ref is not null then
            if o.source_ref<>trunc(o.source_ref) or not account_ids.exists(o.source_ref)
               or (balances(o.source_ref) - o.amount) < -overdrafts(o.source_ref) then
                raise_application_error(-20530,'Недопустимое списание в операции № '||o.row_no);
            end if;
            source_id:=account_ids(o.source_ref);
            balances(o.source_ref):=balances(o.source_ref)-o.amount;
        end if;

        if o.target_ref is not null then
            if o.target_ref<>trunc(o.target_ref) or not account_ids.exists(o.target_ref) then
                raise_application_error(-20530,'Неизвестный получатель в операции № '||o.row_no);
            end if;
            if o.kind='TRANSFER' and acc_currencies(o.source_ref) <> acc_currencies(o.target_ref) then
                raise_application_error(-20530,'Межвалютный перевод в операции № '||o.row_no);
            end if;
            target_id:=account_ids(o.target_ref);
            balances(o.target_ref):=balances(o.target_ref)+o.amount;
            if o.kind='DEPOSIT' and acc_types(o.target_ref)='DEPOSIT' and not deposit_funded.exists(o.target_ref) then
                deposit_funded(o.target_ref):=base_day+o.day_offset;
                deposit_due(o.target_ref):=add_months(base_day+o.day_offset,6);
            end if;
        end if;

        if o.card_ref is not null then
            if o.source_ref is null or not card_ids.exists(o.card_ref) or card_acc_refs(o.card_ref) <> o.source_ref then
                raise_application_error(-20530,'Некорректная привязка карты в операции № '||o.row_no);
            end if;
        end if;

        v_batch_size := v_batch_size + 1;
        v_from_ids(v_batch_size) := source_id;
        v_to_ids(v_batch_size) := target_id;
        v_kinds(v_batch_size) := o.kind;
        v_amounts(v_batch_size) := o.amount;
        v_notes(v_batch_size) := o.note;
        v_created(v_batch_size) := cast(base_day+o.day_offset as timestamp)+numtodsinterval(v_sec_offset,'SECOND');
        v_op_card_ids(v_batch_size) := case when o.card_ref is not null then card_ids(o.card_ref) else null end;

        if v_batch_size >= c_batch_limit then
            flush_operations_batch;
        end if;
        p_count:=p_count+1;
    end loop;

    flush_operations_batch;

    declare
        ref_key pls_integer := account_ids.first;
    begin
        while ref_key is not null loop
            if acc_statuses(ref_key) = 'CLOSED' and balances(ref_key) <> 0 then
                raise_application_error(-20530,'Закрытый счёт № '||ref_key||' должен иметь нулевой баланс.');
            end if;
            v_upd_idx := v_upd_idx + 1;
            v_upd_acc_ids(v_upd_idx) := account_ids(ref_key);
            v_upd_balances(v_upd_idx) := balances(ref_key);

            if deposit_funded.exists(ref_key) then
                v_dep_idx := v_dep_idx + 1;
                v_dep_acc_ids(v_dep_idx) := account_ids(ref_key);
                v_dep_funded(v_dep_idx) := deposit_funded(ref_key);
                v_dep_due(v_dep_idx) := deposit_due(ref_key);
            end if;
            ref_key := account_ids.next(ref_key);
        end loop;
    end;

    if v_upd_idx > 0 then
        forall i in 1 .. v_upd_idx
            update BankAccounts set balance=v_upd_balances(i) where account_id=v_upd_acc_ids(i);
    end if;

    if v_dep_idx > 0 then
        forall i in 1 .. v_dep_idx
            update BankAccounts
            set deposit_funded_on=v_dep_funded(i), deposit_due_on=v_dep_due(i)
            where account_id=v_dep_acc_ids(i);
    end if;

    pkg_bank_audit.log_event(p_action_type=>'INSERT',p_admin_id=>p_admin,
        p_entity_name=>'DemoData',p_entity_id=>p_admin,
        p_details=>'Демо-импорт: клиентов '||p_clients||', счетов '||p_accounts||', карт '||v_cards_count||', операций '||p_count||', карточных '||v_card_ops_count);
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
