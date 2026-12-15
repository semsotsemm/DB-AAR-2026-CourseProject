create or replace procedure web_login_employee(
    p_login varchar2, p_password varchar2, p_ip varchar2, p_id out number
) authid definer is
    v_email Employees.contact_email%type;
begin
    select contact_email into v_email from Employees
    where web_login = lower(trim(p_login)) and lower(trim(position_name)) in ('операционист','менеджер','менеджер банка');
    pkg_bank_auth.login_employee(v_email,p_password,p_ip,p_id);
exception when no_data_found then
    raise_application_error(-20103,'Проверьте кабинет, логин и пароль.');
end;
/
grant execute on web_login_employee to rl_bank_emp;

create or replace procedure web_login_director(
    p_email varchar2, p_password varchar2, p_ip varchar2, p_id out number
) authid definer is
    v_email Employees.contact_email%type;
begin
    select contact_email into v_email from Employees
    where web_login = lower(trim(p_email)) and lower(trim(position_name)) in ('старший операционист','директор','директор банка');
    pkg_bank_auth.login_employee(v_email,p_password,p_ip,p_id);
exception when no_data_found then
    raise_application_error(-20104,'Проверьте кабинет, логин и пароль.');
end;
/
grant execute on web_login_director to rl_bank_senior_emp;

create or replace procedure web_admin_stats(
    p_admin number, p_days number, p_rows out sys_refcursor
) authid definer is
    v_status administrators.admin_status%type;
    v_today date := trunc(sysdate);
begin
    pkg_bank_session.require_identity('ADMIN',p_admin);
    pkg_bank_session.require_admin;
    select admin_status into v_status from administrators where admin_id=p_admin;
    if v_status <> 'ACTIVE' or p_days is null or p_days not in (7,30,90) then
        raise_application_error(-20401,'Проверьте статус администратора и период.');
    end if;
    open p_rows for
        with calendar as (
            select v_today-p_days+level as day_date from dual connect by level<=p_days
        ), totals as (
            select trunc(o.created_at) as day_date, count(*) as qty,
                sum(case when a.currency_code='BYN' and o.operation_type='DEPOSIT' then o.amount else 0 end) as deposit,
                sum(case when a.currency_code='BYN' and o.operation_type='TRANSFER' then o.amount else 0 end) as transfer,
                sum(case when a.currency_code='BYN' and o.operation_type='PAYMENT' then o.amount else 0 end) as payment,
                sum(case when a.currency_code='BYN' and o.operation_type='WITHDRAWAL' then o.amount else 0 end) as withdrawal,
                sum(case when a.currency_code='BYN' and o.operation_type='INTEREST' then o.amount else 0 end) as interest
            from operations o join bankaccounts a on a.account_id=coalesce(o.from_account_id,o.to_account_id)
            where o.operation_status='COMPLETED' and o.created_at>=v_today-p_days+1 and o.created_at<v_today+1
            group by trunc(o.created_at)
        )
        select to_char(c.day_date,'YYYY-MM-DD') as day_key, null as kind, nvl(t.qty,0) as qty,
               t.deposit,t.transfer,t.payment,t.withdrawal,t.interest
        from calendar c left join totals t on c.day_date=t.day_date
        union all
        select null,account_type,count(*),null,null,null,null,null from bankaccounts
        where account_status='ACTIVE' group by account_type
        order by 1,2;
end;
/
grant execute on web_admin_stats to rl_bank_admin;
