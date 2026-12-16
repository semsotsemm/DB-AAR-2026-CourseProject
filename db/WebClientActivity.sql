create or replace procedure web_client_activity(
    p_actor number, p_account number, p_from_date timestamp, p_to_date timestamp,
    p_rows out sys_refcursor
) authid definer is
begin
    pkg_bank_session.require_identity('CLIENT',p_actor);
    open p_rows for
        select h.operation_id, h.direction, h.operation_type, h.operation_status,
               h.amount, a.currency_code, a.account_id, a.account_number,
               h.description, h.created_at
        from BankAccounts a join v_account_history h on h.account_id=a.account_id
        where a.owner_id=p_actor
          and (p_account is null or a.account_id=p_account)
          and h.created_at>=p_from_date and h.created_at<p_to_date
        order by h.created_at desc, h.operation_id desc, a.account_id desc, h.direction;
end;
/
grant execute on web_client_activity to rl_bank_client;
