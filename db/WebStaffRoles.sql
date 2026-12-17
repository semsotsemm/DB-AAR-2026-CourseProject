create or replace package pkg_web_staff_roles authid definer as
    procedure list_staff(p_admin number, p_rows out sys_refcursor);
    procedure change_role(p_admin number, p_employee number, p_new_role varchar2);
    procedure create_staff(
        p_admin number,
        p_last_name varchar2,
        p_first_name varchar2,
        p_father_name varchar2,
        p_login varchar2,
        p_password varchar2,
        p_role varchar2,
        p_id out number
    );
    procedure update_staff(
        p_admin number,
        p_employee number,
        p_last_name varchar2,
        p_first_name varchar2,
        p_father_name varchar2,
        p_login varchar2,
        p_email varchar2,
        p_phone varchar2,
        p_role varchar2,
        p_password varchar2 default null
    );
    procedure check_staff_session(p_employee number);
end;
/
create or replace package body pkg_web_staff_roles as
    function staff_role(p_position varchar2) return varchar2 is
        v_position varchar2(50 char) := lower(trim(p_position));
    begin
        if v_position in ('операционист','менеджер','менеджер банка') then
            return 'manager';
        elsif v_position in ('старший операционист','директор','директор банка') then
            return 'director';
        end if;
        return null;
    end;

    procedure require_admin(p_admin number) is
    begin
        pkg_bank_session.require_identity('ADMIN',p_admin);
        pkg_bank_session.require_admin;
    end;

    procedure list_staff(p_admin number, p_rows out sys_refcursor) is
    begin
        require_admin(p_admin);
        open p_rows for
            select employee_id, last_name, first_name, father_name, web_login,
                   contact_email, contact_phone, employee_status,
                   case when lower(trim(position_name)) in ('директор','директор банка','старший операционист')
                        then 'director' else 'manager' end as staff_role
            from Employees
            where web_login is not null
              and lower(trim(position_name)) in
                  ('операционист','менеджер','менеджер банка','старший операционист','директор','директор банка')
            order by last_name,first_name,employee_id;
    end;

    procedure change_role(p_admin number, p_employee number, p_new_role varchar2) is
        old_position Employees.position_name%type;
        new_position Employees.position_name%type;
        previous_role varchar2(12);
    begin
        require_admin(p_admin);
        if p_new_role is null or p_new_role not in ('manager','director') then
            raise_application_error(-20421,'Выберите роль менеджера или директора.');
        end if;

        select position_name into old_position from Employees
        where employee_id=p_employee and employee_status='ACTIVE' and web_login is not null
        for update wait 5;
        previous_role:=staff_role(old_position);
        if previous_role is null then
            raise_application_error(-20422,'У этого сотрудника нет доступной для смены роли.');
        end if;
        if previous_role=p_new_role then
            raise_application_error(-20423,'У сотрудника уже назначена эта роль.');
        end if;

        new_position:=case p_new_role when 'director' then 'Директор банка' else 'Менеджер банка' end;
        update Employees set position_name=new_position where employee_id=p_employee;
        pkg_bank_audit.log_event(p_action_type=>'UPDATE', p_admin_id=>p_admin,
            p_entity_name=>'Employees', p_entity_id=>p_employee,
            p_details=>'Смена роли сотрудника: '||old_position||' → '||new_position);
        commit;
    exception
        when no_data_found then
            rollback;
            raise_application_error(-20422,'Активный сотрудник не найден.');
        when others then rollback; raise;
    end;

    procedure create_staff(
        p_admin number,
        p_last_name varchar2,
        p_first_name varchar2,
        p_father_name varchar2,
        p_login varchar2,
        p_password varchar2,
        p_role varchar2,
        p_id out number
    ) is
        v_first Employees.first_name%type := trim(p_first_name);
        v_last Employees.last_name%type := trim(p_last_name);
        v_father Employees.father_name%type := trim(p_father_name);
        v_login Employees.web_login%type := lower(trim(p_login));
        v_position Employees.position_name%type;
        v_email Employees.contact_email%type;
        v_phone Employees.contact_phone%type;
        v_salt raw(16);
        v_hash raw(32);
        v_exists number;
    begin
        require_admin(p_admin);
        if not pkg_bank_validate.valid_name(v_last)
           or not pkg_bank_validate.valid_name(v_first)
           or (v_father is not null and not pkg_bank_validate.valid_name(v_father)) then
            raise_application_error(-20406,'Укажите корректные фамилию, имя и отчество сотрудника.');
        end if;
        if v_login is null or not regexp_like(v_login, '^[a-z0-9._-]{3,64}$') then
            raise_application_error(-20425,'Логин должен содержать 3–64 символа: латинские буквы, цифры, точку, дефис или подчёркивание.');
        end if;
        select count(*) into v_exists from Employees where web_login=v_login;
        if v_exists > 0 then
            raise_application_error(-20425,'Сотрудник с таким логином уже существует.');
        end if;
        if p_password is null or length(p_password) < 8 or lengthb(p_password) > 256 or trim(p_password) is null then
            raise_application_error(-20402,'Пароль сотрудника должен содержать не менее 8 символов.');
        end if;
        if p_role is null or p_role not in ('manager','director') then
            raise_application_error(-20421,'Выберите должность менеджера или директора.');
        end if;

        v_position:=case p_role when 'director' then 'Директор банка' else 'Менеджер банка' end;
        v_email:=v_login||'@bank.by';
        select count(*) into v_exists from Employees where contact_email=v_email;
        if v_exists > 0 then
            v_email:=v_login||'_'||lower(substr(rawtohex(dbms_crypto.randombytes(3)),1,6))||'@bank.by';
        end if;

        loop
            v_phone:='+37517'||lpad(mod(abs(to_number(rawtohex(dbms_crypto.randombytes(4)),'XXXXXXXX')),10000000),7,'0');
            select count(*) into v_exists from Employees where contact_phone=v_phone;
            exit when v_exists=0;
        end loop;

        v_salt:=dbms_crypto.randombytes(16);
        v_hash:=pkg_bank_crypto.hash_staff_password(p_password,v_salt);

        insert into Employees (
            web_login, first_name, last_name, father_name, position_name,
            contact_email, contact_phone, password_hash, password_salt
        ) values (
            v_login, v_first, v_last, v_father, v_position,
            v_email, v_phone, v_hash, v_salt
        ) returning employee_id into p_id;

        pkg_bank_audit.log_event(p_action_type=>'INSERT', p_admin_id=>p_admin,
            p_entity_name=>'Employees', p_entity_id=>p_id,
            p_details=>'Добавлен сотрудник: '||v_last||' '||v_first||case when v_father is not null then ' '||v_father end||' ('||v_login||', '||v_position||')');
        commit;
    exception
        when others then rollback; raise;
    end;

    procedure update_staff(
        p_admin number,
        p_employee number,
        p_last_name varchar2,
        p_first_name varchar2,
        p_father_name varchar2,
        p_login varchar2,
        p_email varchar2,
        p_phone varchar2,
        p_role varchar2,
        p_password varchar2 default null
    ) is
        v_first Employees.first_name%type := trim(p_first_name);
        v_last Employees.last_name%type := trim(p_last_name);
        v_father Employees.father_name%type := trim(p_father_name);
        v_login Employees.web_login%type := lower(trim(p_login));
        v_email Employees.contact_email%type := lower(trim(p_email));
        v_phone Employees.contact_phone%type := trim(p_phone);
        v_position Employees.position_name%type;
        v_old_position Employees.position_name%type;
        v_old_login Employees.web_login%type;
        v_salt raw(16);
        v_hash raw(32);
    begin
        require_admin(p_admin);

        begin
            select position_name, web_login into v_old_position, v_old_login
            from Employees
            where employee_id=p_employee and web_login is not null
            for update wait 5;
        exception when no_data_found then
            raise_application_error(-20422,'Сотрудник не найден.');
        end;

        if not pkg_bank_validate.valid_name(v_last)
           or not pkg_bank_validate.valid_name(v_first)
           or (v_father is not null and not pkg_bank_validate.valid_name(v_father)) then
            raise_application_error(-20406,'Укажите корректные фамилию, имя и отчество сотрудника.');
        end if;
        if v_login is null or not regexp_like(v_login, '^[a-z0-9._-]{3,64}$') then
            raise_application_error(-20425,'Логин должен содержать 3–64 символа: латинские буквы, цифры, точку, дефис или подчёркивание.');
        end if;
        if not pkg_bank_validate.valid_email(v_email) then
            raise_application_error(-20406,'Некорректный формат e-mail сотрудника.');
        end if;
        if not pkg_bank_validate.valid_phone(v_phone) then
            raise_application_error(-20406,'Некорректный формат телефона сотрудника.');
        end if;
        if p_role is null or p_role not in ('manager','director') then
            raise_application_error(-20421,'Выберите должность менеджера или директора.');
        end if;

        v_position:=case p_role when 'director' then 'Директор банка' else 'Менеджер банка' end;

        if trim(p_password) is not null then
            if length(p_password) < 8 or lengthb(p_password) > 256 then
                raise_application_error(-20402,'Пароль сотрудника должен содержать не менее 8 символов.');
            end if;
            v_salt:=dbms_crypto.randombytes(16);
            v_hash:=pkg_bank_crypto.hash_staff_password(p_password,v_salt);
        end if;

        begin
            update Employees
            set last_name=v_last,
                first_name=v_first,
                father_name=v_father,
                web_login=v_login,
                contact_email=v_email,
                contact_phone=v_phone,
                position_name=v_position,
                password_salt=nvl(v_salt, password_salt),
                password_hash=nvl(v_hash, password_hash)
            where employee_id=p_employee;
        exception when dup_val_on_index then
            raise_application_error(-20425,'Логин, почта или телефон уже используются другим сотрудником.');
        end;

        pkg_bank_audit.log_event(p_action_type=>'UPDATE', p_admin_id=>p_admin,
            p_entity_name=>'Employees', p_entity_id=>p_employee,
            p_details=>'Обновлены данные сотрудника '||v_last||' '||v_first||' ('||v_login||', '||v_position||')'||case when v_salt is not null then ', пароль изменён' end);
        commit;
    exception
        when others then rollback; raise;
    end;

    procedure check_staff_session(p_employee number) is
        v_position Employees.position_name%type;
        v_expected_role varchar2(12);
    begin
        pkg_bank_session.require_identity('EMPLOYEE',p_employee);
        v_expected_role:=case sys_context('USERENV','SESSION_USER')
                             when 'BANK_EMP' then 'manager' when 'BANK_SENIOR_EMP' then 'director' end;
        select position_name into v_position from Employees
        where employee_id=p_employee and employee_status='ACTIVE';
        if v_expected_role is null or staff_role(v_position) is null or staff_role(v_position)<>v_expected_role then
            raise no_data_found;
        end if;
    exception when no_data_found then
        raise_application_error(-20424,'Роль сотрудника изменилась. Войдите в кабинет с новой ролью.');
    end;
end;
/
grant execute on pkg_web_staff_roles to rl_bank_admin,rl_bank_emp,rl_bank_senior_emp;
