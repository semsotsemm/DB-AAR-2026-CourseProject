create or replace package pkg_web_cash_data authid definer as
    procedure withdraw(p_employee number,p_account number,p_amount number,p_id out number);
    procedure update_limits(p_employee number,p_account number,p_daily number,p_operation number);
    procedure import_demo(p_admin number,p_json clob,p_count out number,p_total out number);
end;
/
create or replace package body pkg_web_cash_data as
    procedure withdraw(p_employee number,p_account number,p_amount number,p_id out number) is
        v_owner number;
        v_employee number;
    begin
        pkg_bank_session.require_identity('EMPLOYEE',p_employee);
        select employee_id into v_employee from Employees
        where employee_id=p_employee and employee_status='ACTIVE'
          and (login_locked_until is null or login_locked_until<=systimestamp);
        select owner_id into v_owner from BankAccounts where account_id=p_account;
        pkg_bank_session.set_import_mode(true);
        pkg_bank_client_api.withdraw_cash(v_owner,p_account,p_amount,null,p_id);
        pkg_bank_session.set_import_mode(false);
        pkg_bank_audit.log_event(p_action_type=>'INSERT',p_employee_id=>p_employee,
            p_entity_name=>'Operations',p_entity_id=>p_id,p_details=>'Выдача наличных менеджером');
        commit;
    exception when others then
        pkg_bank_session.set_import_mode(false);
        rollback;
        raise;
    end;

    procedure update_limits(p_employee number,p_account number,p_daily number,p_operation number) is
        v_employee number;
        v_status BankAccounts.account_status%type;
    begin
        pkg_bank_session.require_identity('EMPLOYEE',p_employee);
        select employee_id into v_employee from Employees
        where employee_id=p_employee and employee_status='ACTIVE'
          and (login_locked_until is null or login_locked_until<=systimestamp);

        if not pkg_bank_validate.valid_limits(p_daily,p_operation) then
            raise_application_error(-20309,'Лимиты должны удовлетворять: daily_limit >= operation_limit > 0.');
        end if;

        begin
            select account_status into v_status from BankAccounts
            where account_id=p_account for update wait 5;
        exception when no_data_found then
            raise_application_error(-20305,'Счёт не найден.');
        end;

        if v_status='CLOSED' then
            raise_application_error(-20309,'Нельзя менять лимиты закрытого счёта.');
        end if;

        update BankAccounts
        set daily_limit=p_daily, operation_limit=p_operation
        where account_id=p_account;

        pkg_bank_audit.log_event(p_action_type=>'UPDATE',p_employee_id=>p_employee,
            p_entity_name=>'BankAccounts',p_entity_id=>p_account,
            p_details=>'Новые лимиты: operation='||p_operation||', daily='||p_daily);
        commit;
    exception when others then
        rollback;
        raise;
    end;

    procedure import_demo(p_admin number,p_json clob,p_count out number,p_total out number) is
        v_account number;
        v_size number;
        v_valid number;
        v_date timestamp;
        v_delta number;
    begin
        pkg_bank_session.require_identity('ADMIN',p_admin);
        pkg_bank_session.require_admin;
        select a.account_id,greatest(a.opened_at,cast(trunc(sysdate)-1 as timestamp))
        into v_account,v_date
        from BankAccounts a join BankUsers u on u.user_id=a.owner_id
        where a.account_number='BY13BNKB30120000000000000001'
          and u.contact_email='ivan.ivanov@mail.by' and u.kyc_verified='1' and u.user_status='ACTIVE'
          and a.account_status='ACTIVE' and a.account_type='CURRENT' and a.currency_code='BYN'
        for update of a.balance wait 5;

        select count(*), count(case when j.sequence_no=j.pos and j.amount=0.01 then 1 end)
        into v_size,v_valid
        from json_table(p_json,'$.operations[*]' error on error columns(
            pos for ordinality, sequence_no number path '$.n' error on error,
            amount number path '$.amount' error on error)) j;
        if v_size=0 or v_valid<>v_size then
            raise_application_error(-20530,'Демонстрационный файл должен содержать пронумерованные записи по 0,01 BYN.');
        end if;

        p_count:=v_size;

        insert into Operations(from_account_id,to_account_id,operation_type,amount,description,created_at)
        select case when mod(j.pos,2)=0 then v_account end,case when mod(j.pos,2)=1 then v_account end,
               case when mod(j.pos,2)=1 then 'DEPOSIT' else 'WITHDRAWAL' end,
               j.amount,'Демо JSON № '||j.pos,v_date+numtodsinterval(j.pos/100000,'SECOND')
        from json_table(p_json,'$.operations[*]' error on error columns(
            pos for ordinality, amount number path '$.amount' error on error)) j
        where j.pos<=p_count;
        v_delta:=mod(p_count,2)*0.01;
        if v_delta>0 then update BankAccounts set balance=balance+v_delta where account_id=v_account; end if;
        pkg_bank_audit.log_event(p_action_type=>'INSERT',p_admin_id=>p_admin,
            p_entity_name=>'Operations',p_entity_id=>v_account,p_details=>'Демо-импорт JSON: '||p_count||' операций');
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
        when no_data_found then rollback; raise_application_error(-20532,'Демонстрационный счёт Иванова недоступен.');
        when others then rollback; raise;
    end;
end;
/
grant execute on pkg_web_cash_data to rl_bank_admin,rl_bank_emp;
