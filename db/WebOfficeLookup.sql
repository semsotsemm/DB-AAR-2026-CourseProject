create or replace procedure web_office_lookup(
    p_actor number, p_role varchar2, p_lookup varchar2, p_search varchar2,
    p_kind varchar2, p_currency varchar2, p_rows out sys_refcursor
) authid definer is
    v_search varchar2(120 char) := lower(substr(trim(p_search),1,120));
    v_active number;
begin
    if p_role <> 'EMPLOYEE' or p_role is null then
        raise_application_error(-20120,'Справочник доступен сотрудникам банка.');
    end if;
    pkg_bank_session.require_identity('EMPLOYEE',p_actor);
    select count(*) into v_active from Employees
    where employee_id=p_actor and employee_status='ACTIVE'
      and (login_locked_until is null or login_locked_until<=systimestamp);
    if v_active=0 then raise_application_error(-20301,'Сотрудник неактивен.'); end if;

    if p_lookup in ('client','active-client') then
        open p_rows for
            select to_char(user_id) option_id,
                   last_name||' '||first_name||' '||father_name||' · ID '||user_id option_label
            from BankUsers
            where (p_lookup='client' or (user_status='ACTIVE' and kyc_verified='1'))
              and (v_search is null or instr(lower(last_name||' '||first_name||' '||father_name||' '||user_id),v_search)>0)
            order by user_id desc fetch first 50 rows only;
    elsif p_lookup in ('account','active-account','cash-account') then
        open p_rows for
            select to_char(a.account_id) option_id,
                   u.last_name||' '||u.first_name||' · '||a.account_number||' · '||a.currency_code||' · ID '||a.account_id option_label
            from BankAccounts a join BankUsers u on u.user_id=a.owner_id
            where (p_lookup='account' or a.account_status='ACTIVE')
              and (p_lookup<>'cash-account' or (u.user_status='ACTIVE' and u.kyc_verified='1'))
              and (v_search is null or instr(lower(u.last_name||' '||u.first_name||' '||a.account_number||' '||a.account_id),v_search)>0)
            order by a.account_id desc fetch first 50 rows only;
    elsif p_lookup='card' then
        open p_rows for
            select to_char(c.card_id) option_id,
                   c.card_holder_name||' · •••• '||c.card_last4||' · ID '||c.card_id option_label
            from BankCards c
            where c.card_status<>'CLOSED'
              and (v_search is null or instr(lower(c.card_holder_name||' '||c.card_last4||' '||c.card_id),v_search)>0)
            order by c.card_id desc fetch first 50 rows only;
    elsif p_lookup='product' then
        open p_rows for
            select product_code option_id, product_name||' · '||currency_code||' · '||product_code option_label
            from InterestProducts
            where (p_kind is null or account_type=p_kind)
              and (p_currency is null or currency_code=p_currency)
              and (v_search is null or instr(lower(product_name||' '||product_code),v_search)>0)
            order by product_code fetch first 50 rows only;
    elsif p_lookup='currency' then
        open p_rows for
            select currency_code option_id, currency_code||' · '||currency_name option_label
            from Currencies order by currency_code;
    else
        raise_application_error(-20312,'Неизвестный справочник.');
    end if;
end;
/
grant execute on web_office_lookup to rl_bank_emp,rl_bank_senior_emp;
