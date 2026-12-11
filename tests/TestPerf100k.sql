-- =============================================================================
-- tests/TestPerf100k.sql
-- Нагрузочное тестирование производительности на 100 000 записей в Operations:
--   1. Генерация 100 000 операций за несколько месяцев (секционирование TS_BANK_TX)
--   2. Сбор статистики DBMS_STATS
--   3. Сравнение планов (EXPLAIN PLAN + DBMS_XPLAN) и времени выполнения
--      БЕЗ пользовательских индексов и С индексами в TS_BANK_IDX
-- Выполнять под BANK_OWNER (SET SERVEROUTPUT ON).
-- =============================================================================

set serveroutput on size unlimited

DECLARE
    v_user_id  number;
    v_emp_id   number;
    v_acc1_id  number;
    v_acc2_id  number;
    v_acc1_no  varchar2(34);
    v_acc2_no  varchar2(34);
    v_op_id    number;
    v_t0       number;
    v_t1       number;

    procedure print_plan(p_tag varchar2) is
    begin
        DBMS_OUTPUT.PUT_LINE('--- План: ' || p_tag || ' ---');
        for r in (select plan_table_output from table(DBMS_XPLAN.DISPLAY(null, null, 'BASIC +COST +PARTITION'))) loop
            DBMS_OUTPUT.PUT_LINE(r.plan_table_output);
        end loop;
    end;

    procedure measure_queries(p_phase varchar2) is
        v_cnt   number;
        v_sum   number;
        v_start number;
        v_end   number;
    begin
        DBMS_OUTPUT.PUT_LINE('================ ' || p_phase || ' ================');

        -- Запрос 1: Расходная история счёта за последний месяц
        execute immediate 'explain plan for
            select count(*), nvl(sum(amount), 0)
            from Operations
            where from_account_id = ' || v_acc1_id || '
              and created_at >= SYSTIMESTAMP - 30';
        print_plan(p_phase || ' | История счёта за 30 дней');

        v_start := DBMS_UTILITY.GET_TIME;
        select count(*), nvl(sum(amount), 0) into v_cnt, v_sum
        from Operations
        where from_account_id = v_acc1_id
          and created_at >= SYSTIMESTAMP - 30;
        v_end := DBMS_UTILITY.GET_TIME;
        DBMS_OUTPUT.PUT_LINE('Время Q1: ' || ((v_end - v_start) * 10) || ' мс (строк=' || v_cnt || ', сумма=' || v_sum || ')');

        -- Запрос 2: Расчёт суточного расхода для контроля лимита
        execute immediate 'explain plan for
            select nvl(sum(amount), 0)
            from Operations
            where from_account_id = ' || v_acc1_id || '
              and operation_status = ''COMPLETED''
              and created_at >= trunc(systimestamp)
              and created_at < trunc(systimestamp) + 1';
        print_plan(p_phase || ' | Суточный расход');

        v_start := DBMS_UTILITY.GET_TIME;
        select nvl(sum(amount), 0) into v_sum
        from Operations
        where from_account_id = v_acc1_id
          and operation_status = 'COMPLETED'
          and created_at >= trunc(systimestamp)
          and created_at < trunc(systimestamp) + 1;
        v_end := DBMS_UTILITY.GET_TIME;
        DBMS_OUTPUT.PUT_LINE('Время Q2: ' || ((v_end - v_start) * 10) || ' мс (сумма=' || v_sum || ')');

        -- Запрос 3: Аналитика по типу операций за период (с отсечением секций)
        execute immediate 'explain plan for
            select count(*), nvl(sum(amount), 0)
            from Operations
            where created_at >= timestamp ''2026-10-01 00:00:00''
              and created_at < timestamp ''2026-11-01 00:00:00''
              and operation_type = ''TRANSFER''';
        print_plan(p_phase || ' | Сводка за месяц по типу (Partition Pruning)');

        v_start := DBMS_UTILITY.GET_TIME;
        select count(*), nvl(sum(amount), 0) into v_cnt, v_sum
        from Operations
        where created_at >= timestamp '2026-10-01 00:00:00'
          and created_at < timestamp '2026-11-01 00:00:00'
          and operation_type = 'TRANSFER';
        v_end := DBMS_UTILITY.GET_TIME;
        DBMS_OUTPUT.PUT_LINE('Время Q3: ' || ((v_end - v_start) * 10) || ' мс (строк=' || v_cnt || ', сумма=' || v_sum || ')');
    end;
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
           timestamp '2026-06-01 00:00:00' + numtodsinterval(mod(level * 17, 190 * 86400), 'SECOND')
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

    -- Фаза 1: С индексами в TS_BANK_IDX
    measure_queries('С ИНДЕКСАМИ (TS_BANK_IDX)');

    -- Фаза 2: Удаляем вторичные индексы Operations и измеряем без них
    execute immediate 'drop index ix_op_from_account_created';
    execute immediate 'drop index ix_op_to_account_created';
    execute immediate 'drop index ix_op_created_type';

    measure_queries('БЕЗ ВТОРИЧНЫХ ИНДЕКСОВ');

    -- Восстанавливаем индексы обратно в TS_BANK_IDX
    execute immediate 'CREATE Index ix_op_from_account_created on Operations(from_account_id, created_at) local tablespace TS_BANK_IDX';
    execute immediate 'CREATE Index ix_op_to_account_created on Operations(to_account_id, created_at) local tablespace TS_BANK_IDX';
    execute immediate 'CREATE Index ix_op_created_type on Operations(created_at, operation_type) local tablespace TS_BANK_IDX';
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'OPERATIONS');
    DBMS_OUTPUT.PUT_LINE('Индексы восстановлены в TS_BANK_IDX.');
END;
/
