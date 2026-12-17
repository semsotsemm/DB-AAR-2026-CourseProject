create or replace package pkg_web_reports authid definer as
    procedure get_page(p_admin number,p_report varchar2,p_query varchar2,p_filter varchar2,
                       p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor);
    procedure get_staff_page(p_employee number,p_report varchar2,p_query varchar2,p_filter varchar2,
                             p_sort varchar2,p_dir varchar2,p_skip number,p_rows out sys_refcursor);
    procedure get_director_audit_page(p_employee number,p_query varchar2,p_filter varchar2,
                                      p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor);
    procedure director_log_stats(p_employee number,p_days number,p_rows out sys_refcursor);
    procedure log_stats(p_admin number,p_days number,p_rows out sys_refcursor);
    procedure update_client(
        p_admin number, p_user number,
        p_first varchar2, p_last varchar2, p_father varchar2,
        p_email varchar2, p_phone varchar2, p_birth date, p_gender varchar2,
        p_reason varchar2 default null,
        p_password varchar2 default null
    );
    procedure build_text_report(
        p_admin number,
        p_report varchar2,
        p_days number default 30,
        p_text out clob
    );
end;
/
create or replace package body pkg_web_reports as
    procedure check_access(p_admin number,p_days number) is
    begin
        pkg_bank_session.require_identity('ADMIN',p_admin);
        pkg_bank_session.require_admin;
        if p_days is null or p_days not in (7,30,90) then
            raise_application_error(-20401,'Недопустимый период.');
        end if;
    end;
    procedure require_director(p_employee number) is
        v_active number;
    begin
        pkg_bank_session.require_identity('EMPLOYEE',p_employee);
        if sys_context('USERENV','SESSION_USER') <> 'BANK_SENIOR_EMP' then
            raise_application_error(-20120,'Доступ разрешён только директору банка.');
        end if;
        select count(*) into v_active from Employees
        where employee_id=p_employee and employee_status='ACTIVE'
          and (login_locked_until is null or login_locked_until<=systimestamp)
          and lower(trim(position_name)) in ('старший операционист','директор','директор банка');
        if v_active=0 then
            raise_application_error(-20301,'Учётная запись директора не активна.');
        end if;
    end;
    procedure run_paginated_query(
        p_fields varchar2, p_src varchar2, p_facet varchar2, p_use_days boolean,
        p_query varchar2, p_filter varchar2, p_sort varchar2, p_dir varchar2,
        p_skip number, p_days number, p_rows out sys_refcursor
    ) is
        col varchar2(60);
        ordering varchar2(100);
        search_sql varchar2(6000);
        src varchar2(3000) := p_src;
        stmt varchar2(16000);
    begin
        for i in 1..regexp_count(p_fields,',')+1 loop
            col:=regexp_substr(p_fields,'[^,]+',1,i);
            if col=p_sort then ordering:=col; end if;
            if i>1 then search_sql:=search_sql||' or '; end if;
            if col in ('DATE_OF_BIRTH','REGISTERED_AT','LOGIN_LOCKED_UNTIL','ACTION_TIMESTAMP','CREATED_AT','OPENED_AT','EXPIRY_DATE','ISSUED_AT','EFFECTIVE_ON') then
                col:='to_char('||col||',''DD.MM.YYYY HH24:MI:SS'')';
            end if;
            search_sql:=search_sql||'instr(lower('||col||'),f.q)>0';
        end loop;
        if ordering is null then ordering:=regexp_substr(p_fields,'[^,]+'); end if;
        if p_dir='desc' then ordering:=ordering||' desc'; end if;
        if p_use_days then
            stmt:='select t.*,count(*) over() total_rows from ('||src||') t
                   cross join (select lower(trim(:q)) q,:facet v from dual) f
                   where (f.v is null or t.'||p_facet||'=f.v) and (f.q is null or '||search_sql||')
                   order by '||ordering||' nulls last,1 offset :skip rows fetch next 25 rows only';
            open p_rows for stmt using p_days,p_query,p_filter,greatest(0,nvl(p_skip,0));
        else
            stmt:='select t.*,count(*) over() total_rows from ('||src||') t
                   cross join (select lower(trim(:q)) q,:facet v from dual) f
                   where (f.v is null or t.'||p_facet||'=f.v) and (f.q is null or '||search_sql||')
                   order by '||ordering||' nulls last,1 offset :skip rows fetch next 25 rows only';
            open p_rows for stmt using p_query,p_filter,greatest(0,nvl(p_skip,0));
        end if;
    end;

    procedure get_page(p_admin number,p_report varchar2,p_query varchar2,p_filter varchar2,
                       p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor) is
        fields varchar2(2000);
        src varchar2(3000);
        facet varchar2(40);
    begin
        check_access(p_admin,p_days);
        case p_report
        when 'clients' then
            fields:='USER_ID,LAST_NAME,FIRST_NAME,FATHER_NAME,CONTACT_EMAIL,CONTACT_PHONE,USER_STATUS,KYC_VERIFIED,DATE_OF_BIRTH,GENDER,REGISTERED_AT,FAILED_LOGIN_ATTEMPTS,LOGIN_LOCKED_UNTIL,PASSWORD_STATE';
            src:=q'[select user_id,last_name,first_name,father_name,contact_email,contact_phone,user_status,kyc_verified,
                    date_of_birth,gender,registered_at,failed_login_attempts,login_locked_until,
                    case when regexp_like(user_password,'^[[:xdigit:]]{32}[$][[:xdigit:]]{64}$') then substr(user_password,34,4)||'…'||substr(user_password,-4) when user_password is null then 'Нет' else 'Скрыто' end password_state from BankUsers]';
            facet:='USER_STATUS';
        when 'accounts' then
            fields:='ACCOUNT_ID,OWNER_NAME_MASKED,ACCOUNT_NUMBER,CURRENCY_CODE,ACCOUNT_TYPE,ACCOUNT_STATUS,BALANCE,OVERDRAFT_LIMIT,DAILY_LIMIT,OPERATION_LIMIT,ACTIVE_CARDS_COUNT,OPENED_AT';
            src:='select '||fields||' from v_account_summary';
            facet:='ACCOUNT_TYPE';
        when 'balances' then
            fields:='ACCOUNT_ID,ACCOUNT_NUMBER,CURRENCY_CODE,CURRENT_BALANCE,CALCULATED_BALANCE,BALANCE_DIFF';
            src:='select '||fields||' from v_balance_control';
            facet:='CURRENCY_CODE';
        when 'operations' then
            fields:='OPERATION_ID,CREATED_AT,OPERATION_TYPE,OPERATION_STATUS,AMOUNT,CURRENCY_CODE,FROM_ACCOUNT_NUMBER,TO_ACCOUNT_NUMBER,DESCRIPTION';
            src:='select o.operation_id,o.created_at,o.operation_type,o.operation_status,o.amount,
                coalesce(a.currency_code,b.currency_code) currency_code,a.account_number from_account_number,
                b.account_number to_account_number,o.description from Operations o
                left join BankAccounts a on a.account_id=o.from_account_id
                left join BankAccounts b on b.account_id=o.to_account_id
                where o.created_at>=trunc(sysdate)-:days+1 and o.created_at<sysdate';
            facet:='OPERATION_TYPE';
        when 'audit' then
            fields:='LOG_ID,ACTION_TIMESTAMP,ACTION_TYPE,ENTITY_NAME,ENTITY_ID,USER_ID,EMPLOYEE_ID,ADMIN_ID,IP_ADDRESS,DETAILS';
            src:='select '||fields||' from AuditLog where action_timestamp>=trunc(sysdate)-:days+1 and action_timestamp<sysdate';
            facet:='ACTION_TYPE';
        else raise_application_error(-20401,'Неизвестный отчёт.');
        end case;
        run_paginated_query(fields, src, facet, p_report in ('operations','audit'),
            p_query, p_filter, p_sort, p_dir, p_skip, p_days, p_rows);
    end;

    procedure get_staff_page(p_employee number,p_report varchar2,p_query varchar2,p_filter varchar2,
                             p_sort varchar2,p_dir varchar2,p_skip number,p_rows out sys_refcursor) is
        v_active number;
        fields varchar2(2000);
        src varchar2(3000);
        facet varchar2(40);
    begin
        pkg_bank_session.require_identity('EMPLOYEE',p_employee);
        select count(*) into v_active from Employees
        where employee_id=p_employee and employee_status='ACTIVE'
          and (login_locked_until is null or login_locked_until<=systimestamp);
        if v_active=0 then
            raise_application_error(-20301,'Учётная запись сотрудника не активна.');
        end if;

        case p_report
        when 'clients' then
            fields:='USER_ID,LAST_NAME,FIRST_NAME,FATHER_NAME,CONTACT_EMAIL,CONTACT_PHONE,USER_STATUS,KYC_VERIFIED,DATE_OF_BIRTH,GENDER,REGISTERED_AT,FAILED_LOGIN_ATTEMPTS,LOGIN_LOCKED_UNTIL';
            src:='select '||fields||' from BankUsers';
            facet:='USER_STATUS';
        when 'accounts' then
            fields:='ACCOUNT_ID,OWNER_NAME_MASKED,ACCOUNT_NUMBER,CURRENCY_CODE,ACCOUNT_TYPE,ACCOUNT_STATUS,BALANCE,OVERDRAFT_LIMIT,DAILY_LIMIT,OPERATION_LIMIT,ACTIVE_CARDS_COUNT,OPENED_AT';
            src:='select '||fields||' from v_account_summary';
            facet:='ACCOUNT_TYPE';
        when 'cards' then
            fields:='CARD_ID,CARD_MASKED,CARD_HOLDER_NAME,ACCOUNT_ID,ACCOUNT_NUMBER,CURRENCY_CODE,CARD_TYPE_NAME,PAYMENT_SYSTEM,CARD_STATUS,EXPIRY_DATE,CARD_DAILY_LIMIT,CARD_OPERATION_LIMIT,ISSUED_AT';
            src:='select '||fields||' from v_cards_masked';
            facet:='CARD_STATUS';
        when 'rates' then
            fields:='PRODUCT_CODE,PRODUCT_NAME,ACCOUNT_TYPE,CURRENCY_CODE,ANNUAL_INTEREST_RATE,EFFECTIVE_ON,TERM_MONTHS,MIN_AMOUNT';
            src:=q'[select p.product_code,p.product_name,p.account_type,p.currency_code,
                    pkg_bank_interest.annual_rate(p.product_code,sysdate) as annual_interest_rate,
                    (select max(r.effective_on) from InterestRates r where r.product_code=p.product_code and r.effective_on<=trunc(sysdate)) as effective_on,
                    p.term_months,p.min_amount from InterestProducts p]';
            facet:='ACCOUNT_TYPE';
        else raise_application_error(-20401,'Неизвестный отчёт.');
        end case;
        run_paginated_query(fields, src, facet, false,
            p_query, p_filter, p_sort, p_dir, p_skip, 30, p_rows);
    end;

    procedure get_director_audit_page(p_employee number,p_query varchar2,p_filter varchar2,
                                      p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor) is
        fields constant varchar2(400) := 'LOG_ID,ACTION_TIMESTAMP,ACTION_TYPE,ENTITY_NAME,ENTITY_ID,USER_ID,EMPLOYEE_ID,ADMIN_ID,IP_ADDRESS,DETAILS';
        src constant varchar2(500) := 'select '||fields||' from AuditLog where action_timestamp>=trunc(sysdate)-:days+1 and action_timestamp<sysdate';
    begin
        require_director(p_employee);
        if p_days is null or p_days not in (7,30,90) then
            raise_application_error(-20401,'Недопустимый период.');
        end if;
        run_paginated_query(fields, src, 'ACTION_TYPE', true,
            p_query, p_filter, p_sort, p_dir, p_skip, p_days, p_rows);
    end;

    procedure open_log_stats(p_days number,p_rows out sys_refcursor) is
    begin
        open p_rows for
            with logs as (
                select trunc(action_timestamp) d, action_type,
                    case when admin_id is not null then 'Администраторы'
                         when employee_id is not null then 'Сотрудники'
                         when user_id is not null then 'Клиенты' else 'Без пользователя' end actor
                from AuditLog where action_timestamp>=trunc(sysdate)-p_days+1 and action_timestamp<sysdate
            ), calendar as (select trunc(sysdate)-p_days+level d from dual connect by level<=p_days)
            select 'DAY' kind,to_char(c.d,'YYYY-MM-DD') label,count(l.action_type) qty
                from calendar c left join logs l on l.d=c.d group by c.d
            union all select 'ACTION',action_type,count(*) from logs group by action_type
            union all select 'ACTOR',actor,count(*) from logs group by actor
            order by 1,2;
    end;

    procedure director_log_stats(p_employee number,p_days number,p_rows out sys_refcursor) is
    begin
        require_director(p_employee);
        if p_days is null or p_days not in (7,30,90) then
            raise_application_error(-20401,'Недопустимый период.');
        end if;
        open_log_stats(p_days, p_rows);
    end;

    procedure log_stats(p_admin number,p_days number,p_rows out sys_refcursor) is
    begin
        check_access(p_admin,p_days);
        open_log_stats(p_days, p_rows);
    end;
    procedure update_client(
        p_admin number, p_user number,
        p_first varchar2, p_last varchar2, p_father varchar2,
        p_email varchar2, p_phone varchar2, p_birth date, p_gender varchar2,
        p_reason varchar2 default null,
        p_password varchar2 default null
    ) is
        v_user_id BankUsers.user_id%type;
        v_gender char(1 char) := upper(trim(p_gender));
        v_has_password boolean := trim(p_password) is not null;
    begin
        pkg_bank_session.require_identity('ADMIN',p_admin);
        pkg_bank_session.require_admin;

        begin
            select user_id into v_user_id from BankUsers where user_id=p_user for update wait 5;
        exception when no_data_found then
            raise_application_error(-20302,'Клиент не найден.');
        end;

        if not pkg_bank_validate.valid_name(p_first)
           or not pkg_bank_validate.valid_name(p_last)
           or (trim(p_father) is not null and not pkg_bank_validate.valid_name(p_father)) then
            raise_application_error(-20406,'Имя, фамилия и отчество должны содержать буквы.');
        end if;
        if not pkg_bank_validate.valid_email(p_email) then
            raise_application_error(-20406,'Некорректный формат e-mail.');
        end if;
        if not pkg_bank_validate.valid_phone(p_phone) then
            raise_application_error(-20406,'Некорректный формат номера телефона.');
        end if;
        if p_birth is null or p_birth < date '1900-01-01' or p_birth > trunc(sysdate) then
            raise_application_error(-20406,'Проверьте дату рождения клиента.');
        end if;
        if v_gender is null or v_gender not in ('M','F') then
            raise_application_error(-20406,'Укажите пол клиента (M или F).');
        end if;
        if v_has_password and (length(p_password) < 8 or lengthb(p_password) > 256) then
            raise_application_error(-20402,'Пароль клиента должен содержать не менее 8 символов.');
        end if;

        begin
            if v_has_password then
                update BankUsers
                set first_name=trim(p_first),
                    last_name=trim(p_last),
                    father_name=trim(p_father),
                    contact_email=lower(trim(p_email)),
                    contact_phone=trim(p_phone),
                    date_of_birth=p_birth,
                    gender=v_gender,
                    user_password=p_password
                where user_id=p_user;
            else
                update BankUsers
                set first_name=trim(p_first),
                    last_name=trim(p_last),
                    father_name=trim(p_father),
                    contact_email=lower(trim(p_email)),
                    contact_phone=trim(p_phone),
                    date_of_birth=p_birth,
                    gender=v_gender
                where user_id=p_user;
            end if;
        exception when dup_val_on_index then
            raise_application_error(-20407,'Указанный e-mail или телефон уже используется другим клиентом.');
        end;

        pkg_bank_audit.log_event(
            p_action_type=>'UPDATE',
            p_admin_id=>p_admin,
            p_entity_name=>'BankUsers',
            p_entity_id=>p_user,
            p_details=>'Обновление профиля клиента'||case when v_has_password then ' (пароль изменён)' end||case when trim(p_reason) is not null then '. '||trim(p_reason) end
        );
        commit;
    exception when others then
        rollback;
        raise;
    end;

    procedure build_text_report(
        p_admin number,
        p_report varchar2,
        p_days number default 30,
        p_text out clob
    ) is
        v_days number := nvl(p_days, 30);
        v_report varchar2(32) := lower(trim(p_report));
        v_now timestamp(6) := systimestamp;
        v_total number;
        v_7 number;
        v_30 number;
        v_90 number;
        v_kyc_yes number;
        v_kyc_no number;
        v_male number;
        v_female number;
        v_with_acc number;
        v_without_acc number;
        v_credit_cnt number;
        v_debt_cnt number;
        v_debt_sum number;
        v_overdraft_sum number;
        v_cards_total number;
        v_cards_active number;
        v_bal_diff_cnt number;
        v_ops_period number;
        v_cops_period number;
        v_title varchar2(100);

        procedure append_line(p_line varchar2 default '') is
            v_buf varchar2(4000 char) := p_line || chr(10);
        begin
            dbms_lob.writeappend(p_text, length(v_buf), v_buf);
        end;

        function fmt_num(p_val number) return varchar2 is
        begin
            return to_char(nvl(p_val, 0), 'FM999G999G999G990', 'NLS_NUMERIC_CHARACTERS=''. ''');
        end;

        function fmt_money(p_val number) return varchar2 is
        begin
            return to_char(nvl(p_val, 0), 'FM999G999G999G990D00', 'NLS_NUMERIC_CHARACTERS='', ''');
        end;
    begin
        check_access(p_admin, v_days);
        if v_report not in ('clients', 'accounts', 'operations') then
            raise_application_error(-20401, 'Неизвестный тип отчёта.');
        end if;

        v_title := case v_report
            when 'clients' then 'ОТЧЁТ ПО КЛИЕНТАМ'
            when 'accounts' then 'ОТЧЁТ ПО СЧЕТАМ И КАРТАМ'
            else 'ОТЧЁТ ПО ОПЕРАЦИЯМ (ЗА ' || v_days || ' ДН.)'
        end;

        dbms_lob.createtemporary(p_text, true);
        append_line('========================================================================');
        append_line('БАНК «ИНТЕГРАЛ» — ' || v_title);
        append_line('Дата и время формирования: ' || to_char(v_now, 'DD.MM.YYYY HH24:MI:SS'));
        append_line('========================================================================');
        append_line;

        if v_report = 'clients' then
            select count(*),
                   count(case when registered_at >= trunc(sysdate) - 6 then 1 end),
                   count(case when registered_at >= trunc(sysdate) - 29 then 1 end),
                   count(case when registered_at >= trunc(sysdate) - 89 then 1 end),
                   count(case when kyc_verified = '1' then 1 end),
                   count(case when kyc_verified <> '1' then 1 end),
                   count(case when gender = 'M' then 1 end),
                   count(case when gender = 'F' then 1 end)
            into v_total, v_7, v_30, v_90, v_kyc_yes, v_kyc_no, v_male, v_female
            from BankUsers;

            select count(distinct owner_id) into v_with_acc
            from BankAccounts where account_status = 'ACTIVE';
            v_without_acc := greatest(0, v_total - v_with_acc);

            append_line('1. ОБЩАЯ СВОДКА');
            append_line('   Всего клиентов в базе:               ' || fmt_num(v_total));
            append_line('   Зарегистрировано за последние 7 дн.: ' || fmt_num(v_7));
            append_line('   Зарегистрировано за последние 30 дн.:' || ' ' || fmt_num(v_30));
            append_line('   Зарегистрировано за последние 90 дн.:' || ' ' || fmt_num(v_90));
            append_line('   KYC подтверждён / на проверке:       ' || fmt_num(v_kyc_yes) || ' / ' || fmt_num(v_kyc_no));
            append_line('   Пол (Мужчины / Женщины):             ' || fmt_num(v_male) || ' / ' || fmt_num(v_female));
            append_line('   С активными счетами / без счетов:    ' || fmt_num(v_with_acc) || ' / ' || fmt_num(v_without_acc));
            append_line;
            append_line('2. РАСПРЕДЕЛЕНИЕ ПО СТАТУСАМ');
            for r in (
                select user_status, count(*) cnt
                from BankUsers
                group by user_status
                order by cnt desc, user_status
            ) loop
                append_line('   - ' || rpad(r.user_status, 12) || ': ' || fmt_num(r.cnt));
            end loop;
            append_line;
            append_line('3. ПОСЛЕДНИЕ 10 ЗАРЕГИСТРИРОВАННЫХ КЛИЕНТОВ');
            for r in (
                select user_id, last_name || ' ' || first_name || nvl2(father_name, ' ' || father_name, '') as full_name,
                       contact_email, user_status, registered_at
                from BankUsers
                order by registered_at desc, user_id desc
                fetch first 10 rows only
            ) loop
                append_line('   #' || r.user_id || ' | ' || r.full_name || ' | ' || r.contact_email || ' | ' || r.user_status || ' | ' || to_char(r.registered_at, 'DD.MM.YYYY HH24:MI'));
            end loop;

        elsif v_report = 'accounts' then
            select count(*),
                   count(case when opened_at >= trunc(sysdate) - 6 then 1 end),
                   count(case when opened_at >= trunc(sysdate) - 29 then 1 end),
                   count(case when opened_at >= trunc(sysdate) - 89 then 1 end),
                   count(case when account_type = 'CREDIT' then 1 end),
                   count(case when account_type = 'CREDIT' and balance < 0 then 1 end),
                   nvl(sum(case when account_type = 'CREDIT' and balance < 0 then -balance else 0 end), 0),
                   nvl(sum(case when account_type = 'CREDIT' then overdraft_limit else 0 end), 0)
            into v_total, v_7, v_30, v_90, v_credit_cnt, v_debt_cnt, v_debt_sum, v_overdraft_sum
            from BankAccounts;

            select count(*), count(case when card_status = 'ACTIVE' then 1 end)
            into v_cards_total, v_cards_active
            from BankCards;

            select count(*) into v_bal_diff_cnt
            from v_balance_control where balance_diff <> 0;

            append_line('1. ОБЩАЯ СВОДКА ПО СЧЕТАМ');
            append_line('   Всего счетов в базе:                 ' || fmt_num(v_total));
            append_line('   Открыто за последние 7 дн.:          ' || fmt_num(v_7));
            append_line('   Открыто за последние 30 дн.:         ' || fmt_num(v_30));
            append_line('   Открыто за последние 90 дн.:         ' || fmt_num(v_90));
            append_line('   Расхождений в сверке остатков:       ' || fmt_num(v_bal_diff_cnt));
            append_line;
            append_line('2. СЧЕТА ПО ТИПАМ');
            for r in (
                select account_type, count(*) cnt
                from BankAccounts group by account_type order by cnt desc, account_type
            ) loop
                append_line('   - ' || rpad(r.account_type, 12) || ': ' || fmt_num(r.cnt));
            end loop;
            append_line;
            append_line('3. СЧЕТА ПО СТАТУСАМ');
            for r in (
                select account_status, count(*) cnt
                from BankAccounts group by account_status order by cnt desc, account_status
            ) loop
                append_line('   - ' || rpad(r.account_status, 12) || ': ' || fmt_num(r.cnt));
            end loop;
            append_line;
            append_line('4. ОСТАТКИ ПО ВАЛЮТАМ');
            for r in (
                select currency_code, count(*) cnt, nvl(sum(balance), 0) total_bal, nvl(avg(balance), 0) avg_bal
                from BankAccounts group by currency_code order by currency_code
            ) loop
                append_line('   - ' || r.currency_code || ': счетов ' || fmt_num(r.cnt) || ', сумма ' || fmt_money(r.total_bal) || ', средний остаток ' || fmt_money(r.avg_bal));
            end loop;
            append_line;
            append_line('5. КРЕДИТНЫЙ ПОРТФЕЛЬ И КАРТЫ');
            append_line('   Кредитных счетов / с задолженностью: ' || fmt_num(v_credit_cnt) || ' / ' || fmt_num(v_debt_cnt));
            append_line('   Сумма задолженности / лимит:         ' || fmt_money(v_debt_sum) || ' / ' || fmt_money(v_overdraft_sum));
            append_line('   Выпущено карт всего / активных:      ' || fmt_num(v_cards_total) || ' / ' || fmt_num(v_cards_active));
            for r in (
                select payment_system || ' (' || card_type_code || ')' as grp, count(*) cnt
                from BankCards group by payment_system, card_type_code order by payment_system, card_type_code
            ) loop
                append_line('   - ' || rpad(r.grp, 24) || ': ' || fmt_num(r.cnt));
            end loop;

        else
            select count(*),
                   count(case when created_at >= trunc(sysdate) - 6 and created_at < sysdate + 1 then 1 end),
                   count(case when created_at >= trunc(sysdate) - 29 and created_at < sysdate + 1 then 1 end),
                   count(case when created_at >= trunc(sysdate) - 89 and created_at < sysdate + 1 then 1 end),
                   count(case when created_at >= trunc(sysdate) - v_days + 1 and created_at < sysdate + 1 then 1 end)
            into v_total, v_7, v_30, v_90, v_ops_period
            from Operations;

            select count(*)
            into v_cops_period
            from CardOperations co
            join Operations o on o.operation_id = co.operation_id
            where o.created_at >= trunc(sysdate) - v_days + 1
              and o.created_at < sysdate + 1;

            append_line('1. ОБЩАЯ СВОДКА ПО ОПЕРАЦИЯМ');
            append_line('   Всего операций в базе:               ' || fmt_num(v_total));
            append_line('   За последние 7 / 30 / 90 дн.:        ' || fmt_num(v_7) || ' / ' || fmt_num(v_30) || ' / ' || fmt_num(v_90));
            append_line('   За выбранный период (' || v_days || ' дн.):         ' || fmt_num(v_ops_period));
            append_line('   Из них по картам за период:          ' || fmt_num(v_cops_period));
            append_line;
            append_line('2. РАСПРЕДЕЛЕНИЕ ЗА ПЕРИОД ПО СТАТУСАМ');
            for r in (
                select operation_status, count(*) cnt
                from Operations
                where created_at >= trunc(sysdate) - v_days + 1 and created_at < sysdate + 1
                group by operation_status
                order by cnt desc, operation_status
            ) loop
                append_line('   - ' || rpad(r.operation_status, 12) || ': ' || fmt_num(r.cnt));
            end loop;
            append_line;
            append_line('3. ВЫПОЛНЕННЫЕ ОПЕРАЦИИ ЗА ПЕРИОД ПО ТИПАМ И ВАЛЮТАМ');
            for r in (
                select o.operation_type,
                       coalesce(a.currency_code, b.currency_code) as currency_code,
                       count(*) cnt,
                       nvl(sum(o.amount), 0) total_amt,
                       nvl(avg(o.amount), 0) avg_amt
                from Operations o
                left join BankAccounts a on a.account_id = o.from_account_id
                left join BankAccounts b on b.account_id = o.to_account_id
                where o.operation_status = 'COMPLETED'
                  and o.created_at >= trunc(sysdate) - v_days + 1 and o.created_at < sysdate + 1
                group by o.operation_type, coalesce(a.currency_code, b.currency_code)
                order by o.operation_type, currency_code
            ) loop
                append_line('   - ' || rpad(r.operation_type, 11) || ' ' || r.currency_code || ': ' || fmt_num(r.cnt) || ' шт., сумма ' || fmt_money(r.total_amt) || ', сред. ' || fmt_money(r.avg_amt));
            end loop;
            append_line;
            append_line('4. ТОП-5 ДНЕЙ ПО ЧИСЛУ ОПЕРАЦИЙ ЗА ПЕРИОД');
            for r in (
                select trunc(o.created_at) op_day,
                       count(*) cnt,
                       nvl(sum(case when coalesce(a.currency_code, b.currency_code) = 'BYN' then o.amount else 0 end), 0) byn_amt
                from Operations o
                left join BankAccounts a on a.account_id = o.from_account_id
                left join BankAccounts b on b.account_id = o.to_account_id
                where o.created_at >= trunc(sysdate) - v_days + 1 and o.created_at < sysdate + 1
                group by trunc(o.created_at)
                order by cnt desc, op_day desc
                fetch first 5 rows only
            ) loop
                append_line('   - ' || to_char(r.op_day, 'DD.MM.YYYY') || ': ' || fmt_num(r.cnt) || ' опер. (оборот в BYN: ' || fmt_money(r.byn_amt) || ')');
            end loop;
        end if;

        append_line;
        append_line('========================================================================');

        pkg_bank_audit.log_event(
            p_action_type => 'INSERT',
            p_admin_id    => p_admin,
            p_entity_name => 'TextReport',
            p_entity_id   => p_admin,
            p_details     => 'Формирование текстового отчёта: ' || v_report || ' (' || v_days || ' дн.)'
        );
        commit;
    exception when others then
        if dbms_lob.istemporary(p_text) = 1 then
            dbms_lob.freetemporary(p_text);
        end if;
        rollback;
        raise;
    end;
end;
/
grant execute on pkg_web_reports to rl_bank_admin,rl_bank_emp,rl_bank_senior_emp;
