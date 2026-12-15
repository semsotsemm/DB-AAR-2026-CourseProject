-- =============================================================================
-- tests/04_TestPerf100k.sql
-- Нагрузочное тестирование производительности на 100 000 записей в Operations:
--   1. Генерация 100 000 операций за несколько месяцев (секционирование TS_BANK_TX)
--   2. Сбор статистики DBMS_STATS
--   3. Сравнение планов (EXPLAIN PLAN + DBMS_XPLAN) и времени выполнения
--      БЕЗ пользовательских индексов и С индексами в TS_BANK_IDX
-- Выполнять под BANK_OWNER на отдельной учебной БД. Тестовые строки остаются.
-- =============================================================================

whenever sqlerror exit sql.sqlcode rollback
set serveroutput on size unlimited

DECLARE
    v_user_id  number;
    v_emp_id   number;
    v_acc1_id  number;
    v_acc2_id  number;
    v_acc1_no  varchar2(34);
    v_acc2_no  varchar2(34);
    v_t0       number;
    v_t1       number;

    c_repetitions constant pls_integer := 100;
    c_indexes constant sys.odcivarchar2list := sys.odcivarchar2list(
        'IX_OP_FROM_ACCOUNT_CREATED', 'IX_OP_TO_ACCOUNT_CREATED', 'IX_OP_CREATED_TYPE'
    );
    v_hidden pls_integer := 0;

    procedure measure_query(p_name varchar2, p_query varchar2) is
        v_cnt   number;
        v_sum   number;
        v_start timestamp with time zone;
        v_elapsed interval day to second;
        v_ms    number;
    begin
        DBMS_OUTPUT.PUT_LINE('--- ' || p_name || ' ---');
        execute immediate 'explain plan for ' || p_query;
        for r in (select plan_table_output from table(DBMS_XPLAN.DISPLAY(null, null, 'BASIC +COST +PARTITION'))) loop
            DBMS_OUTPUT.PUT_LINE(r.plan_table_output);
        end loop;

        -- Один прогрев, затем одинаковый SQL для всех повторений и обеих фаз.
        execute immediate p_query into v_cnt, v_sum;
        if v_cnt = 0 then
            RAISE_APPLICATION_ERROR(-20912, p_name || ': тестовый диапазон не содержит записей.');
        end if;

        v_start := SYSTIMESTAMP;
        for i in 1 .. c_repetitions loop
            execute immediate p_query into v_cnt, v_sum;
        end loop;
        v_elapsed := SYSTIMESTAMP - v_start;
        v_ms := (extract(day from v_elapsed) * 86400 + extract(hour from v_elapsed) * 3600
            + extract(minute from v_elapsed) * 60 + extract(second from v_elapsed)) * 1000 / c_repetitions;
        DBMS_OUTPUT.PUT_LINE(p_name || ': строк=' || v_cnt || ', сумма=' || v_sum
            || ', среднее=' || round(v_ms, 3) || ' мс (' || c_repetitions || ' повторов)');
    end measure_query;

    procedure measure_queries(p_phase varchar2) is
    begin
        DBMS_OUTPUT.PUT_LINE('================ ' || p_phase || ' ================');
        measure_query('Q1. Расходная история за месяц',
            'select count(*), nvl(sum(amount), 0) from Operations where from_account_id = ' || v_acc1_id ||
            q'[ and created_at >= timestamp '2026-10-01 00:00:00'
                and created_at < timestamp '2026-11-01 00:00:00']');

        measure_query('Q2. Суточный расход',
            'select count(*), nvl(sum(amount), 0) from Operations where from_account_id = ' || v_acc1_id ||
            q'[ and operation_status = 'COMPLETED'
                and created_at >= timestamp '2026-10-15 00:00:00'
                and created_at < timestamp '2026-10-16 00:00:00']');

        measure_query('Q3. Сводка по типу за месяц',
            q'[select count(*), nvl(sum(amount), 0) from Operations
               where created_at >= timestamp '2026-10-01 00:00:00'
                 and created_at < timestamp '2026-11-01 00:00:00'
                 and operation_type = 'TRANSFER']');
    end measure_queries;

    procedure restore_indexes is
    begin
        while v_hidden > 0 loop
            execute immediate 'alter index ' || c_indexes(v_hidden) || ' visible';
            v_hidden := v_hidden - 1;
        end loop;
    end restore_indexes;

BEGIN
    select user_id into v_user_id from BankUsers where contact_email = 'ivan.ivanov@mail.by';
    select employee_id into v_emp_id from Employees where contact_email = 'e.kozlova@bank.by';

    -- Создаём 2 отдельных счёта для нагрузочного теста (взаимные переводы по 1.00 сохраняют баланс = 0)
    pkg_bank_employee_api.open_account(v_emp_id, v_user_id, 'BYN', 'CURRENT', 1000000, 100000, 0, 0, v_acc1_id, v_acc1_no);
    pkg_bank_employee_api.open_account(v_emp_id, v_user_id, 'BYN', 'CURRENT', 1000000, 100000, 0, 0, v_acc2_id, v_acc2_no);

    v_t0 := DBMS_UTILITY.GET_TIME;
    insert /*+ APPEND */ into Operations (
        from_account_id, to_account_id, operation_type, operation_status,
        amount, description, created_at
    )
    select case when mod(level, 2) = 0 then v_acc1_id else v_acc2_id end,
           case when mod(level, 2) = 0 then v_acc2_id else v_acc1_id end,
           'TRANSFER',
           'COMPLETED',
           1.00,
           'Нагрузочный тест #' || level,
           timestamp '2026-06-01 00:00:00' + NUMTODSINTERVAL((level - 1) * 151, 'SECOND')
    from dual
    connect by level <= 100000;
    commit;
    v_t1 := DBMS_UTILITY.GET_TIME;
    DBMS_OUTPUT.PUT_LINE('Загружено 100 000 строк в Operations за ' || ((v_t1 - v_t0) * 10) || ' мс.');

    DBMS_STATS.GATHER_TABLE_STATS(USER, 'OPERATIONS');

    DBMS_OUTPUT.PUT_LINE('Созданные секции Operations в TS_BANK_TX:');
    for p in (
        select partition_name, tablespace_name, num_rows
        from user_tab_partitions
        where table_name = 'OPERATIONS'
        order by partition_position
    ) loop
        DBMS_OUTPUT.PUT_LINE('  ' || p.partition_name || ' | TS=' || p.tablespace_name || ' | rows=' || p.num_rows);
    end loop;

    execute immediate 'alter session set optimizer_use_invisible_indexes = false';
    measure_queries('С ВИДИМЫМИ ИНДЕКСАМИ');

    for i in 1 .. c_indexes.count loop
        execute immediate 'alter index ' || c_indexes(i) || ' invisible';
        v_hidden := i;
    end loop;
    measure_queries('СО СКРЫТЫМИ ВТОРИЧНЫМИ ИНДЕКСАМИ');

    restore_indexes;
    DBMS_OUTPUT.PUT_LINE('Индексы снова видимы.');
EXCEPTION
    when others then
        restore_indexes;
        raise;
END;
/
