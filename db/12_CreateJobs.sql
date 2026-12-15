-- =============================================================================
-- 12_CreateJobs.sql
-- Фоновые задания DBMS_SCHEDULER для обслуживания банка (ЛР 14):
--   1. JOB_EXPIRE_OLD_CARDS   - перевод просроченных карт в статус EXPIRED
--   2. JOB_UNFREEZE_LOCKS     - снятие истёкших временных заморозок входа и PIN
--   3. JOB_REFRESH_DAILY_MV   - обновление материализованного представления статистики
--   4. JOB_ACCRUE_INTEREST    - начисление процентов и завершение срочных вкладов
-- =============================================================================

CREATE or REPLACE Package pkg_bank_jobs
    authid definer
as
    procedure expire_old_cards;
    procedure unfreeze_expired_locks;
    procedure refresh_daily_stats_mv;
    procedure accrue_interest;

    procedure setup_jobs;
    procedure run_job_now(p_job_name in varchar2);
    procedure pause_job(p_job_name in varchar2);
    procedure resume_job(p_job_name in varchar2);
    procedure drop_jobs;
    procedure get_jobs_status(p_cursor out sys_refcursor);
end pkg_bank_jobs;
/

CREATE or REPLACE Package Body pkg_bank_jobs
as
    procedure expire_old_cards is
        v_cnt number;
    begin
        pkg_bank_session.require_admin;
        update BankCards
        set card_status = 'EXPIRED'
        where card_status in ('ACTIVE', 'FROZEN')
          and expiry_date <= trunc(sysdate);

        v_cnt := sql%rowcount;
        if v_cnt > 0 then
            pkg_bank_audit.log_event(
                p_action_type => 'UPDATE',
                p_entity_name => 'BankCards',
                p_entity_id   => 0,
                p_details     => 'Регламентно переведено в EXPIRED карт: ' || v_cnt
            );
        end if;
        commit;
    end expire_old_cards;

    procedure unfreeze_expired_locks is
        v_users_cnt number;
        v_cards_cnt number;
    begin
        pkg_bank_session.require_admin;
        update BankUsers
        set user_status           = case when user_status = 'FROZEN' and kyc_verified = '1' then 'ACTIVE' else user_status end,
            failed_login_attempts = 0,
            login_locked_until    = null
        where login_locked_until is not null
          and login_locked_until <= SYSTIMESTAMP
          and user_status in ('ACTIVE', 'FROZEN');
        v_users_cnt := sql%rowcount;

        update BankCards
        set card_status         = case when card_status = 'FROZEN' then 'ACTIVE' else card_status end,
            failed_pin_attempts = 0,
            pin_locked_until    = null
        where pin_locked_until is not null
          and pin_locked_until <= SYSTIMESTAMP
          and card_status in ('ACTIVE', 'FROZEN');
        v_cards_cnt := sql%rowcount;

        if v_users_cnt + v_cards_cnt > 0 then
            pkg_bank_audit.log_event(
                p_action_type => 'UNBLOCK',
                p_entity_name => 'BankUsers',
                p_entity_id   => 0,
                p_details     => 'Авторазморозка: клиентов=' || v_users_cnt || ', карт=' || v_cards_cnt
            );
        end if;
        commit;
    end unfreeze_expired_locks;

    procedure refresh_daily_stats_mv is
    begin
        pkg_bank_session.require_admin;
        DBMS_MVIEW.REFRESH('MV_DAILY_OPERATIONS_STATS', 'C');
    end refresh_daily_stats_mv;

    procedure accrue_interest is
    begin
        pkg_bank_session.require_admin;
        pkg_bank_interest.accrue(trunc(sysdate));
    end accrue_interest;

    procedure drop_job_silent(p_job_name in varchar2) is
    begin
        DBMS_SCHEDULER.DROP_JOB(job_name => p_job_name, force => true);
    exception
        when others then
            if sqlcode <> -27475 then
                raise;
            end if;
    end drop_job_silent;

    procedure setup_jobs is
    begin
        pkg_bank_session.require_admin;
        drop_jobs;

        DBMS_SCHEDULER.CREATE_JOB(
            job_name        => 'JOB_EXPIRE_OLD_CARDS',
            job_type        => 'STORED_PROCEDURE',
            job_action      => 'PKG_BANK_JOBS.EXPIRE_OLD_CARDS',
            start_date      => SYSTIMESTAMP,
            repeat_interval => 'FREQ=DAILY;BYHOUR=0;BYMINUTE=5;BYSECOND=0',
            enabled         => true,
            comments        => 'Ежедневная проверка истёкших банковских карт'
        );

        DBMS_SCHEDULER.CREATE_JOB(
            job_name        => 'JOB_UNFREEZE_LOCKS',
            job_type        => 'STORED_PROCEDURE',
            job_action      => 'PKG_BANK_JOBS.UNFREEZE_EXPIRED_LOCKS',
            start_date      => SYSTIMESTAMP,
            repeat_interval => 'FREQ=MINUTELY;INTERVAL=15',
            enabled         => true,
            comments        => 'Снятие истёкших временных заморозок клиентов и карт'
        );

        DBMS_SCHEDULER.CREATE_JOB(
            job_name        => 'JOB_REFRESH_DAILY_MV',
            job_type        => 'STORED_PROCEDURE',
            job_action      => 'PKG_BANK_JOBS.REFRESH_DAILY_STATS_MV',
            start_date      => SYSTIMESTAMP,
            repeat_interval => 'FREQ=HOURLY;INTERVAL=1',
            enabled         => true,
            comments        => 'Обновление материализованного представления суточной статистики'
        );
        DBMS_SCHEDULER.CREATE_JOB(
            job_name        => 'JOB_ACCRUE_INTEREST',
            job_type        => 'STORED_PROCEDURE',
            job_action      => 'PKG_BANK_JOBS.ACCRUE_INTEREST',
            start_date      => SYSTIMESTAMP,
            repeat_interval => 'FREQ=DAILY;BYHOUR=0;BYMINUTE=10;BYSECOND=0',
            enabled         => true,
            comments        => 'Проценты по сберегательным счетам и срочным вкладам'
        );
    end setup_jobs;

    procedure run_job_now(p_job_name in varchar2) is
    begin
        pkg_bank_session.require_admin;
        DBMS_SCHEDULER.RUN_JOB(job_name => upper(trim(p_job_name)), use_current_session => false);
    end run_job_now;

    procedure pause_job(p_job_name in varchar2) is
    begin
        pkg_bank_session.require_admin;
        DBMS_SCHEDULER.DISABLE(name => upper(trim(p_job_name)), force => true);
    end pause_job;

    procedure resume_job(p_job_name in varchar2) is
    begin
        pkg_bank_session.require_admin;
        DBMS_SCHEDULER.ENABLE(name => upper(trim(p_job_name)));
    end resume_job;

    procedure drop_jobs is
    begin
        pkg_bank_session.require_admin;
        drop_job_silent('JOB_EXPIRE_OLD_CARDS');
        drop_job_silent('JOB_UNFREEZE_LOCKS');
        drop_job_silent('JOB_REFRESH_DAILY_MV');
        drop_job_silent('JOB_ACCRUE_INTEREST');
    end drop_jobs;

    procedure get_jobs_status(p_cursor out sys_refcursor) is
    begin
        pkg_bank_session.require_admin;
        open p_cursor for
            select j.job_name,
                   j.enabled,
                   j.state,
                   j.last_start_date,
                   j.next_run_date,
                   j.run_count,
                   j.failure_count
            from user_scheduler_jobs j
            where j.job_name like 'JOB_%'
            order by j.job_name;
    end get_jobs_status;
end pkg_bank_jobs;
/

BEGIN
    pkg_bank_jobs.setup_jobs;
END;
/
