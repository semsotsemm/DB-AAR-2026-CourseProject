create or replace package pkg_web_reports authid definer as
    procedure get_page(p_admin number,p_report varchar2,p_query varchar2,p_filter varchar2,
                       p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor);
    procedure log_stats(p_admin number,p_days number,p_rows out sys_refcursor);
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
    procedure get_page(p_admin number,p_report varchar2,p_query varchar2,p_filter varchar2,
                       p_sort varchar2,p_dir varchar2,p_skip number,p_days number,p_rows out sys_refcursor) is
        fields varchar2(2000);
        src varchar2(3000);
        facet varchar2(40);
        col varchar2(60);
        ordering varchar2(100);
        search_sql varchar2(6000);
        stmt varchar2(16000);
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
        -- Имена столбцов берутся только из фиксированного списка отчёта.
        for i in 1..regexp_count(fields,',')+1 loop
            col:=regexp_substr(fields,'[^,]+',1,i);
            if col=p_sort then ordering:=col; end if;
            if i>1 then search_sql:=search_sql||' or '; end if;
            if col in ('DATE_OF_BIRTH','REGISTERED_AT','LOGIN_LOCKED_UNTIL','ACTION_TIMESTAMP','CREATED_AT','OPENED_AT') then
                col:='to_char('||col||',''DD.MM.YYYY HH24:MI:SS'')';
            end if;
            search_sql:=search_sql||'instr(lower('||col||'),f.q)>0';
        end loop;
        if ordering is null then ordering:=regexp_substr(fields,'[^,]+'); end if;
        if p_dir='desc' then ordering:=ordering||' desc'; end if;
        if p_report not in ('operations','audit') then src:=src||' where :days>0'; end if;
        stmt:='select t.*,count(*) over() total_rows from ('||src||') t
               cross join (select lower(trim(:q)) q,:facet v from dual) f
               where (f.v is null or t.'||facet||'=f.v) and (f.q is null or '||search_sql||')
               order by '||ordering||' nulls last,1 offset :skip rows fetch next 25 rows only';
        open p_rows for stmt using p_days,p_query,p_filter,greatest(0,nvl(p_skip,0));
    end;
    procedure log_stats(p_admin number,p_days number,p_rows out sys_refcursor) is
    begin
        check_access(p_admin,p_days);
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
end;
/
grant execute on pkg_web_reports to rl_bank_admin;
