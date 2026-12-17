create or replace package pkg_bank_requests authid definer as
    procedure options_for_client(p_user number, p_rows out sys_refcursor);
    procedure submit_request(p_user number, p_choice varchar2, p_id out number);
    procedure list_requests(p_actor number, p_role varchar2, p_rows out sys_refcursor);
    procedure approve(p_emp number,p_request number,p_daily number,p_limit number,p_credit number,p_id out number,p_iban out varchar2);
    procedure reject_request(p_emp number,p_request number,p_reason varchar2);
    procedure web_login_client(p_email varchar2,p_password varchar2,p_ip varchar2,p_id out number,p_status out varchar2);
    procedure sync_client_status(p_user number,p_status out varchar2);
end;
/
create or replace package body pkg_bank_requests as
    procedure check_actor(p_actor number, p_role varchar2) is
        n number;
    begin
        pkg_bank_session.require_identity(p_role,p_actor);
        if p_role='ADMIN' then
            pkg_bank_session.require_admin;
        elsif p_role='EMPLOYEE' then
            select count(*) into n from Employees where employee_id=p_actor and employee_status='ACTIVE';
            if n=0 then raise_application_error(-20301,'Сотрудник неактивен.'); end if;
        elsif p_role is null or p_role<>'CLIENT' then
            raise_application_error(-20120,'Нет доступа.');
        end if;
    end;

    procedure options_for_client(p_user number,p_rows out sys_refcursor) is
    begin
        check_actor(p_user,'CLIENT');
        open p_rows for
            select t.kind||':'||c.currency_code as choice,t.kind as account_type,c.currency_code,
                   null as product_name,null as rate,null as min_amount,null as term_months
            from Currencies c cross join (select 'CURRENT' kind from dual union all select 'CREDIT' from dual) t
            union all
            select 'PRODUCT:'||product_code,account_type,currency_code,product_name,
                   pkg_bank_interest.annual_rate(product_code,sysdate),min_amount,term_months
            from InterestProducts where pkg_bank_interest.annual_rate(product_code,sysdate) is not null
            order by 2,3,1;
    end;

    procedure submit_request(p_user number,p_choice varchar2,p_id out number) is
        n number;
        v_type AccountRequests.account_type%type;
        v_currency Currencies.currency_code%type;
        v_product InterestProducts.product_code%type;
    begin
        check_actor(p_user,'CLIENT');
        select count(*) into n from BankUsers where user_id=p_user and kyc_verified='1';
        if n=0 then raise_application_error(-20302,'Дождитесь подтверждения паспортных данных.'); end if;
        if substr(p_choice,1,8)='PRODUCT:' then
            select account_type,currency_code,product_code into v_type,v_currency,v_product
            from InterestProducts where product_code=substr(p_choice,9)
            and pkg_bank_interest.annual_rate(product_code,sysdate) is not null;
        else
            select currency_code into v_currency from Currencies
            where p_choice in ('CURRENT:'||currency_code,'CREDIT:'||currency_code);
            v_type:=substr(p_choice,1,instr(p_choice,':')-1);
        end if;
        begin
            insert into AccountRequests(user_id,account_type,currency_code,product_code)
            values(p_user,v_type,v_currency,v_product) returning request_id into p_id;
        exception
            when dup_val_on_index then
                -- If the same request is still pending, return its original ID.
                select request_id into p_id from AccountRequests
                where user_id=p_user and account_type=v_type and currency_code=v_currency
                  and (product_code=v_product or (product_code is null and v_product is null))
                  and status='PENDING';
                return;
        end;
        pkg_bank_audit.log_event(p_action_type=>'INSERT',p_user_id=>p_user,p_entity_name=>'AccountRequests',p_entity_id=>p_id);
        commit;
    exception
        when no_data_found then raise_application_error(-20312,'Счёт или тариф сейчас недоступен. Откройте форму ещё раз.');
    end;

    procedure list_requests(p_actor number,p_role varchar2,p_rows out sys_refcursor) is
    begin
        check_actor(p_actor,p_role);
        open p_rows for
            select r.request_id,r.user_id,r.account_type,r.currency_code,r.product_code,r.status,r.created_at,
                   r.reason,a.account_number,p.product_name,count(case when r.status='PENDING' then 1 end) over() pending_count
            from AccountRequests r left join BankAccounts a on a.account_id=r.account_id
            left join InterestProducts p on p.product_code=r.product_code
            where p_role in ('ADMIN','EMPLOYEE') or r.user_id=p_actor
            order by case when r.status='PENDING' then 0 else 1 end,r.request_id desc;
    end;

    procedure approve(p_emp number,p_request number,p_daily number,p_limit number,p_credit number,p_id out number,p_iban out varchar2) is
        r AccountRequests%rowtype;
    begin
        check_actor(p_emp,'EMPLOYEE');
        select * into r from AccountRequests where request_id=p_request and status='PENDING' for update;
        if r.account_type='CREDIT' and nvl(p_credit,0)<=0 then
            raise_application_error(-20309,'Укажите положительный кредитный лимит.');
        end if;
        pkg_bank_employee_api.open_account(p_emp,r.user_id,r.currency_code,r.account_type,p_daily,p_limit,
            nvl(p_credit,0),0,p_id,p_iban,r.product_code,r.request_id);
    exception when no_data_found then raise_application_error(-20314,'Заявка не найдена или уже рассмотрена.');
    end;

    procedure reject_request(p_emp number,p_request number,p_reason varchar2) is
    begin
        check_actor(p_emp,'EMPLOYEE');
        if trim(p_reason) is null or length(trim(p_reason))>250 then raise_application_error(-20315,'Укажите причину отказа до 250 символов.'); end if;
        update AccountRequests set status='REJECTED',reason=trim(p_reason),reviewed_at=systimestamp,reviewed_by=p_emp
        where request_id=p_request and status='PENDING';
        if sql%rowcount=0 then raise_application_error(-20314,'Заявка не найдена или уже рассмотрена.'); end if;
        pkg_bank_audit.log_event(p_action_type=>'UPDATE',p_employee_id=>p_emp,p_entity_name=>'AccountRequests',p_entity_id=>p_request);
        commit;
    end;

    procedure web_login_client(p_email varchar2,p_password varchar2,p_ip varchar2,p_id out number,p_status out varchar2) is
        v_id BankUsers.user_id%type;
        v_status BankUsers.user_status%type;
        v_password BankUsers.user_password%type;
    begin
        begin
            select user_id,user_status,user_password into v_id,v_status,v_password
            from BankUsers where contact_email=lower(trim(p_email));
        exception when no_data_found then
            v_status:=null;
        end;

        if v_status='BLOCKED' then
            pkg_bank_session.clear_identity;
            pkg_bank_session.require_role('CLIENT');
            if pkg_bank_crypto.verify_user_password(p_password,v_password)=0 then
                pkg_bank_audit.log_event_auto('LOGIN_FAILED',p_user_id=>v_id,p_ip_address=>p_ip,p_details=>'Вход заблокированного клиента: неверный пароль');
                raise_application_error(-20103,'Неверный email или пароль.');
            end if;
            pkg_bank_audit.log_event_auto('LOGIN_FAILED',p_user_id=>v_id,p_ip_address=>p_ip,p_details=>'Вход заблокированного клиента: показано уведомление о блокировке');
            p_id:=v_id;
            p_status:='BLOCKED';
            return;
        end if;

        pkg_bank_auth.login_client(p_email,p_password,p_ip,p_id);
        p_status:='ACTIVE';
    end;

    procedure sync_client_status(p_user number,p_status out varchar2) is
    begin
        pkg_bank_session.require_role('CLIENT');
        select user_status into p_status from BankUsers where user_id=p_user;
        if p_status='ACTIVE' then
            pkg_bank_session.set_identity('CLIENT',p_user);
        else
            pkg_bank_session.clear_identity;
        end if;
    exception when no_data_found then
        pkg_bank_session.clear_identity;
        p_status:='CLOSED';
    end;
end;
/
grant execute on pkg_bank_requests to rl_bank_client,rl_bank_emp,rl_bank_senior_emp,rl_bank_admin;
