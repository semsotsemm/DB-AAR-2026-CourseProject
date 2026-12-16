create or replace package pkg_web_staff_roles authid definer as
    procedure list_staff(p_admin number, p_rows out sys_refcursor);
    procedure change_role(p_admin number, p_employee number, p_new_role varchar2);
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
                   case when lower(trim(position_name)) in ('директор','директор банка','старший операционист')
                        then 'director' else 'manager' end as staff_role
            from Employees
            where employee_status='ACTIVE' and web_login is not null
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
