-- Стартовые учебные тарифы. Повторный запуск сохраняет настройки и даты ставок.
merge into InterestProducts p
using (
    select 'SAV_' || trim(currency_code) as product_code, currency_code from Currencies
) src on (p.product_code = src.product_code)
when not matched then insert (product_code, product_name, account_type, currency_code)
values (src.product_code, 'Сберегательный ' || trim(src.currency_code), 'SAVINGS', src.currency_code);

insert into InterestRates (product_code, effective_on, annual_rate)
select p.product_code, trunc(sysdate),
       case p.currency_code when 'BYN' then 5 when 'USD' then 3.5 else 3 end
from InterestProducts p
where p.account_type = 'SAVINGS' and p.product_code = 'SAV_' || trim(p.currency_code)
  and not exists (select 1 from InterestRates r where r.product_code = p.product_code);

merge into InterestProducts p
using (select currency_code from Currencies where currency_code = 'BYN') src
on (p.product_code = 'DEP_BYN_6')
when not matched then insert (product_code, product_name, account_type, currency_code, term_months, min_amount)
values ('DEP_BYN_6', 'Вклад на 6 месяцев', 'DEPOSIT', src.currency_code, 6, 500);

insert into InterestRates (product_code, effective_on, annual_rate)
select product_code, trunc(sysdate), 10
from InterestProducts p
where p.product_code = 'DEP_BYN_6'
  and not exists (select 1 from InterestRates r where r.product_code = p.product_code);

-- По старым сберегательным счетам начисление начинается с даты перехода.
update BankAccounts
set interest_product_code = 'SAV_' || trim(currency_code),
    interest_through = trunc(sysdate) - 1
where account_type = 'SAVINGS' and account_status <> 'CLOSED'
  and interest_product_code is null;

COMMIT;
