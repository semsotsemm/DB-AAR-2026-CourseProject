alter table CardRequests add (
    reserved_hash raw(32) unique,
    issue_fee number(8,2) default 0 not null,
    monthly_fee number(8,2) default 0 not null,
    next_fee_on date
);
update CardRequests set reserved_hash=pkg_bank_crypto.compute_hmac(pkg_bank_crypto.decrypt_aes256(pan_enc))
where status='PENDING';
create index ix_card_fee_due on CardRequests(next_fee_on);

create or replace view v_card_prices as
with kinds(kind,issue,monthly) as (
    select 'CLASSIC',0,0 from dual union all select 'GOLD',14,5 from dual union all select 'PLATINUM',25,8 from dual
), networks(network,extra,service_fee,prefix) as (
    select 'MIR',0,0,'2' from dual union all select 'BELKART',0,0,'9' from dual union all
    select 'VISA',10,3,'4' from dual union all select 'MASTERCARD',8,2,'5' from dual
)
select k.*,n.*,issue+extra issue_total,monthly+service_fee monthly_total,t.daily_limit,t.operation_limit
from kinds k join CardTypes t on t.card_type_code=k.kind cross join networks n;

create or replace procedure collect_card_fees authid definer as
    due date;
    paid number;
begin
    for item in (select request_id from CardRequests where next_fee_on<=trunc(sysdate) order by request_id) loop
        select next_fee_on into due from CardRequests where request_id=item.request_id for update;
        if due<=trunc(sysdate) then
            for r in (select q.*,b.issued_at,b.expiry_date,b.card_last4 from CardRequests q join BankCards b on b.card_id=q.card_id
                      where q.request_id=item.request_id and b.card_status='ACTIVE' and b.expiry_date>sysdate for update of b.card_status) loop
                update BankAccounts set balance=balance-r.monthly_fee
                where account_id=r.account_id and currency_code='BYN' and account_status='ACTIVE' and balance>=r.monthly_fee;
                if sql%rowcount=1 then
                    insert into Operations(from_account_id,operation_type,amount,description)
                    values(r.account_id,'PAYMENT',r.monthly_fee,'Обслуживание карты •'||r.card_last4||' за '||to_char(due,'MM.YYYY'));
                    paid:=round(months_between(trunc(due,'MM'),trunc(r.issued_at,'MM')));
                    update CardRequests set next_fee_on=add_months(trunc(r.issued_at),paid+1) where request_id=r.request_id;
                end if;
            end loop;
        end if;
        commit;
    end loop;
exception when others then rollback; raise;
end;
/
begin
    dbms_scheduler.create_job(job_name=>'BANK_OWNER.JOB_CARD_FEES',job_type=>'STORED_PROCEDURE',
        job_action=>'BANK_OWNER.COLLECT_CARD_FEES',repeat_interval=>'FREQ=DAILY;BYHOUR=9;BYMINUTE=0;BYSECOND=0',enabled=>true);
end;
/

create or replace package pkg_card_requests authid definer as
    procedure prices(p_user number,p_rows out sys_refcursor);
    procedure submit_card(p_user number,p_account number,p_kind varchar2,p_holder varchar2,p_network varchar2,p_pin varchar2,p_design blob,p_pan varchar2,p_autoPin out varchar2,p_id out number);
    procedure list_cards(p_actor number,p_role varchar2,p_rows out sys_refcursor);
    procedure review(p_emp number,p_request number,p_decision varchar2,p_reason varchar2,p_id out number);
    procedure picture(p_actor number,p_role varchar2,p_request number,p_image out blob);
    procedure applicant(p_actor number,p_role varchar2,p_type varchar2,p_request number,p_rows out sys_refcursor);
end;
/
create or replace package body pkg_card_requests as
    procedure authorize(p_actor number,p_role varchar2) is
        n number;
    begin
        pkg_bank_session.require_identity(p_role,p_actor);
        if p_role='ADMIN' then pkg_bank_session.require_admin;
        elsif p_role='EMPLOYEE' then
            select count(*) into n from Employees where employee_id=p_actor and employee_status='ACTIVE';
            if n=0 then raise_application_error(-20301,'Сотрудник неактивен.'); end if;
        elsif p_role is null or p_role<>'CLIENT' then raise_application_error(-20120,'Нет доступа.');
        end if;
    end;
    procedure check_account(p_account number,p_user number) is
        n number;
    begin
        select a.account_id into n from BankAccounts a join BankUsers u on a.owner_id=u.user_id
        where a.account_id=p_account and a.owner_id=p_user and a.account_status='ACTIVE'
          and u.kyc_verified='1' and u.user_status='ACTIVE' for update of a.account_status,u.user_status;
    exception when no_data_found then raise_application_error(-20305,'Выберите свой активный счёт и проверьте статус профиля.');
    end;
    procedure prices(p_user number,p_rows out sys_refcursor) is
    begin
        authorize(p_user,'CLIENT');
        open p_rows for select * from v_card_prices;
    end;
    procedure submit_card(p_user number,p_account number,p_kind varchar2,p_holder varchar2,p_network varchar2,p_pin varchar2,p_design blob,p_pan varchar2,p_autoPin out varchar2,p_id out number) is
        pan varchar2(16);
        tariff v_card_prices%rowtype;
        pin_value varchar2(4);
        n number;
        h varchar2(32767):=upper(trim(p_holder));
    begin
        authorize(p_user,'CLIENT');
        check_account(p_account,p_user);
        if p_kind is null or p_kind not in ('CLASSIC','GOLD','PLATINUM') or p_network is null or p_network not in ('VISA','MASTERCARD','BELKART','MIR') then
            raise_application_error(-20303,'Выберите тип карты и платёжную систему.');
        end if;
        if h is null or length(h)>40 or not regexp_like(h,'^[A-Z]+([ .-][A-Z]+)*[.]?$','c') then
            raise_application_error(-20304,'Укажите имя и фамилию латиницей, до 40 символов.');
        end if;
        select * into tariff from v_card_prices where kind=p_kind and network=p_network;
        if tariff.issue_total>0 then
            select count(*) into n from BankAccounts where account_id=p_account and currency_code='BYN' and account_type<>'DEPOSIT';
            if n=0 then raise_application_error(-20316,'Для платной карты выберите счёт в BYN без срочного вклада.'); end if;
        end if;
        if p_kind='CLASSIC' then
            if p_pin is not null then raise_application_error(-20304,'Свой ПИН доступен с Gold.'); end if;
            p_autoPin:=to_char(mod(to_number(rawtohex(dbms_crypto.randombytes(4)),'XXXXXXXX'),10000),'FM0000');
            pin_value:=p_autoPin;
        elsif p_pin is null or not regexp_like(p_pin,'^[0-9]{4}$','c') then raise_application_error(-20304,'ПИН должен состоять из четырёх цифр.');
        else pin_value:=p_pin; end if;
        if p_design is not null and (dbms_lob.getlength(p_design)>2097152 or dbms_lob.getlength(p_design)<3 or dbms_lob.substr(p_design,3,1)<>hextoraw('FFD8FF')) then
            raise_application_error(-20304,'Изображение не удалось сохранить.');
        end if;
        if p_pan is not null then
            if p_kind<>'PLATINUM' then raise_application_error(-20317,'Выбор номера доступен только для Platinum.'); end if;
            if not regexp_like(p_pan,'^[0-9]{16}$') or substr(p_pan,1,1)<>tariff.prefix then
                raise_application_error(-20317,'Введите 16 цифр. Первая цифра для этой системы — '||tariff.prefix||'.');
            end if;
            pan:=p_pan;
        else
            pan:=tariff.prefix||to_char(mod(to_number(rawtohex(dbms_crypto.randombytes(7)),'XXXXXXXXXXXXXX'),1e15),'FM000000000000000');
        end if;
        select count(*) into n from BankCards where card_number_hash=pkg_bank_crypto.compute_hmac(pan);
        if n>0 then raise_application_error(-20318,'Номер занят. Выберите другой.'); end if;
        insert into CardRequests(account_id,card_type_code,holder,payment_system,design,pan_enc,pin_hash,reserved_hash,issue_fee,monthly_fee)
        values(p_account,p_kind,h,p_network,p_design,pkg_bank_crypto.encrypt_aes256(pan),
            pkg_bank_crypto.compute_hmac(rawtohex(pkg_bank_crypto.compute_hmac(pan))||':'||pin_value),pkg_bank_crypto.compute_hmac(pan),tariff.issue_total,tariff.monthly_total)
        returning request_id into p_id;
        pkg_bank_audit.log_event(p_action_type=>'INSERT',p_user_id=>p_user,p_entity_name=>'CardRequests',p_entity_id=>p_id);
        commit;
    exception when dup_val_on_index then
        select count(*) into n from CardRequests where reserved_hash=pkg_bank_crypto.compute_hmac(pan);
        if n>0 then raise_application_error(-20318,'Номер занят. Выберите другой.'); end if;
        raise_application_error(-20313,'Заявка на такую карту уже рассматривается.');
    end;
    procedure list_cards(p_actor number,p_role varchar2,p_rows out sys_refcursor) is
    begin
        authorize(p_actor,p_role);
        open p_rows for
            select r.request_id,a.owner_id user_id,a.account_number,r.card_type_code,r.holder,r.payment_system,
                r.issue_fee,r.monthly_fee,r.next_fee_on,r.status,r.created_at,r.reason,r.card_id,case when r.design is null then 0 else 1 end custom_design,
                count(case when r.status='PENDING' then 1 end) over() pending_count
            from CardRequests r join BankAccounts a on a.account_id=r.account_id
            where p_role in ('EMPLOYEE','ADMIN') or a.owner_id=p_actor
            order by case when r.status='PENDING' then 0 else 1 end,r.request_id desc;
    end;
    procedure picture(p_actor number,p_role varchar2,p_request number,p_image out blob) is
    begin
        authorize(p_actor,p_role);
        select r.design into p_image from CardRequests r join BankAccounts a on a.account_id=r.account_id
        where r.request_id=p_request and (p_role in ('EMPLOYEE','ADMIN') or a.owner_id=p_actor);
    exception when no_data_found then raise_application_error(-20314,'Изображение недоступно.');
    end;
    procedure applicant(p_actor number,p_role varchar2,p_type varchar2,p_request number,p_rows out sys_refcursor) is
        uid_req number;
    begin
        authorize(p_actor,p_role);
        if p_role='CLIENT' then raise_application_error(-20120,'Нет доступа.'); end if;
        if p_type='account' then select user_id into uid_req from AccountRequests where request_id=p_request;
        elsif p_type='card' then
            select a.owner_id into uid_req from BankAccounts a join CardRequests r on r.account_id=a.account_id where r.request_id=p_request;
        else raise_application_error(-20314,'Неизвестный вид заявки.'); end if;
        open p_rows for
            select c.*,p.expiry_date passport_expiry_date,
                case when p.expiry_date>=trunc(sysdate) then 'Действует' when p.expiry_date is null then 'Нет данных' else 'Просрочен' end document_state,
                (select count(*) from BankAccounts a where a.owner_id=c.user_id and a.account_status='ACTIVE') active_accounts,
                (select count(*) from BankAccounts a where a.owner_id=c.user_id and a.balance<0 and a.debt_due_at<trunc(sysdate)) overdue_accounts,
                (select count(*) from BankCards b join BankAccounts a on b.account_id=a.account_id where a.owner_id=c.user_id and b.card_status='ACTIVE') active_cards_count
            from v_clients_masked c left join UserPassports p on p.user_id=c.user_id where c.user_id=uid_req;
    exception when no_data_found then raise_application_error(-20314,'Заявка не найдена.');
    end;
    procedure review(p_emp number,p_request number,p_decision varchar2,p_reason varchar2,p_id out number) is
        r CardRequests%rowtype;
        pan varchar2(16);
        uid_req number;
    begin
        savepoint card_review;
        authorize(p_emp,'EMPLOYEE');
        select * into r from CardRequests where request_id=p_request and status='PENDING' for update;
        if p_decision='APPROVED' then
            select owner_id into uid_req from BankAccounts where account_id=r.account_id;
            check_account(r.account_id,uid_req);
            pan:=pkg_bank_crypto.decrypt_aes256(r.pan_enc);
            if r.issue_fee>0 then
                update BankAccounts set balance=balance-r.issue_fee where account_id=r.account_id and balance>=r.issue_fee and currency_code='BYN';
                if sql%rowcount=0 then raise_application_error(-20319,'Недостаточно средств для выпуска карты. Пополните счёт.'); end if;
                insert into Operations(from_account_id,operation_type,amount,description)
                values(r.account_id,'PAYMENT',r.issue_fee,'Выпуск карты '||r.card_type_code||' •'||substr(pan,-4));
            end if;
            insert into BankCards(account_id,card_type_code,issued_by,card_number_enc,card_number_hash,card_last4,card_holder_name,payment_system,expiry_date,pin_hash)
            values(r.account_id,r.card_type_code,p_emp,r.pan_enc,pkg_bank_crypto.compute_hmac(pan),substr(pan,-4),r.holder,r.payment_system,add_months(trunc(sysdate,'MM'),36),r.pin_hash)
            returning card_id into p_id;
            pkg_bank_audit.log_event(p_action_type=>'INSERT',p_employee_id=>p_emp,p_entity_name=>'BankCards',p_entity_id=>p_id);
        elsif p_decision='REJECTED' then
            if trim(p_reason) is null or length(trim(p_reason))>250 then raise_application_error(-20315,'Укажите причину отказа до 250 символов.'); end if;
        else raise_application_error(-20314,'Неизвестное решение.'); end if;
        update CardRequests set status=p_decision,reviewed_by=p_emp,reviewed_at=systimestamp,card_id=p_id,
            reason=case when p_decision='REJECTED' then trim(p_reason) end,pan_enc=null,pin_hash=null,reserved_hash=null,
            next_fee_on=case when p_decision='APPROVED' and monthly_fee>0 then add_months(trunc(sysdate),1) end
        where request_id=p_request and status='PENDING';
        if sql%rowcount<>1 then raise_application_error(-20314,'Заявка уже рассмотрена.'); end if;
        pkg_bank_audit.log_event(p_action_type=>'UPDATE',p_employee_id=>p_emp,p_entity_name=>'CardRequests',p_entity_id=>p_request);
        commit;
    exception when no_data_found then rollback to card_review; raise_application_error(-20314,'Заявка не найдена или уже рассмотрена.');
        when others then rollback to card_review; raise;
    end;
end;
/
grant execute on pkg_card_requests to rl_bank_admin,rl_bank_emp,rl_bank_senior_emp,rl_bank_client;
