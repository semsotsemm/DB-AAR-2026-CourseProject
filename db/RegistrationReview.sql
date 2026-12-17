create or replace package pkg_registration authid definer as
    procedure pending(p_actor number,p_role varchar2,p_rows out sys_refcursor);
    procedure recent_decisions(p_actor number,p_role varchar2,p_rows out sys_refcursor);
    procedure application(p_actor number,p_role varchar2,p_client number,p_rows out sys_refcursor);
    procedure decide(p_actor number,p_role varchar2,p_client number,p_decision varchar2,p_reason varchar2);
end;
/
create or replace package body pkg_registration as
    procedure authorize(p_actor number,p_role varchar2) is
        n number;
    begin
        pkg_bank_session.require_identity(p_role,p_actor);
        if p_role='ADMIN' then
            pkg_bank_session.require_admin;
        elsif p_role='EMPLOYEE' then
            select count(*) into n from Employees where employee_id=p_actor and employee_status='ACTIVE'
              and (login_locked_until is null or login_locked_until<=systimestamp);
            if n=0 then raise_application_error(-20301,'Сотрудник неактивен.'); end if;
        else raise_application_error(-20120,'Нет доступа.'); end if;
    end;

    procedure pending(p_actor number,p_role varchar2,p_rows out sys_refcursor) is
    begin
        authorize(p_actor,p_role);
        open p_rows for
            select user_id,last_name,first_name,father_name,registered_at,count(*) over() total
            from BankUsers where user_status='PENDING' and kyc_verified='0'
            order by registered_at desc, user_id desc;
    end;

    procedure recent_decisions(p_actor number,p_role varchar2,p_rows out sys_refcursor) is
    begin
        authorize(p_actor,p_role);
        open p_rows for
            with decisions as (
                select entity_id as user_id, action_timestamp, log_id,
                       case when details like 'Регистрация отклонена.%' then 'REJECTED'
                            else 'APPROVED' end as decision,
                       row_number() over (
                           partition by entity_id order by action_timestamp desc, log_id desc
                       ) as decision_rank
                from AuditLog
                where entity_name='BankUsers' and action_type='UPDATE'
                  and (details in ('Регистрация подтверждена', 'Подтверждён KYC клиента')
                       or details like 'Регистрация отклонена.%')
            )
            select u.user_id, u.last_name, u.first_name, u.father_name, d.decision,
                   to_char(d.action_timestamp,'DD.MM.YYYY HH24:MI:SS') as reviewed_at
            from decisions d join BankUsers u on u.user_id=d.user_id
            where d.decision_rank=1
            order by d.action_timestamp desc, d.log_id desc
            fetch first 10 rows only;
    end;

    procedure application(p_actor number,p_role varchar2,p_client number,p_rows out sys_refcursor) is
    begin
        authorize(p_actor,p_role);
        open p_rows for
            select u.first_name,u.last_name,u.father_name,to_char(u.date_of_birth,'DD.MM.YYYY') birth,
                   case u.gender when 'F' then 'Женский' else 'Мужской' end gender,
                   u.contact_email,u.contact_phone,p.issuing_country,
                   pkg_bank_crypto.decrypt_aes256(p.passport_number_enc) passport_no,
                   pkg_bank_crypto.decrypt_aes256(p.personal_number_enc) personal_no,
                   to_char(p.issue_date,'DD.MM.YYYY') issued,to_char(p.expiry_date,'DD.MM.YYYY') expires
            from BankUsers u left join UserPassports p on u.user_id=p.user_id
            where u.user_id=p_client and u.user_status='PENDING' and u.kyc_verified='0';
    end;

    procedure decide(p_actor number,p_role varchar2,p_client number,p_decision varchar2,p_reason varchar2) is
        birth date;
        doc UserPassports%rowtype;
        note varchar2(500 char);
    begin
        authorize(p_actor,p_role);
        select date_of_birth into birth from BankUsers
        where user_id=p_client and user_status='PENDING' and kyc_verified='0' for update wait 5;
        if p_decision='APPROVE' then
            begin
                select * into doc from UserPassports where user_id=p_client for update wait 5;
            exception when no_data_found then raise_application_error(-20107,'Паспортные данные отсутствуют.');
            end;
            pkg_bank_validate.validate_document(doc.issuing_country,
                pkg_bank_crypto.decrypt_aes256(doc.passport_number_enc),
                pkg_bank_crypto.decrypt_aes256(doc.personal_number_enc),birth,doc.issue_date,doc.expiry_date);
            note:='Регистрация подтверждена';
        elsif p_decision='REJECT' then
            if p_reason is null or not regexp_like(p_reason,'[^[:space:]]') or length(p_reason)>250 then
                raise_application_error(-20315,'Укажите причину отказа до 250 символов.');
            end if;
            note:='Регистрация отклонена. '||trim(p_reason);
        else raise_application_error(-20314,'Неверное решение.'); end if;
        update BankUsers set user_status=case when p_decision='APPROVE' then 'ACTIVE' else 'CLOSED' end,
            kyc_verified=case when p_decision='APPROVE' then '1' else '0' end
        where user_id=p_client and user_status='PENDING' and kyc_verified='0';
        if sql%rowcount<>1 then raise no_data_found; end if;
        pkg_bank_audit.log_event(p_action_type=>'UPDATE',
            p_employee_id=>case when p_role='EMPLOYEE' then p_actor end,
            p_admin_id=>case when p_role='ADMIN' then p_actor end,
            p_entity_name=>'BankUsers',p_entity_id=>p_client,p_details=>note);
        commit;
    exception when no_data_found then raise_application_error(-20314,'Анкета уже рассмотрена или не найдена.');
    end;
end;
/
grant execute on pkg_registration to rl_bank_admin,rl_bank_emp,rl_bank_senior_emp;
