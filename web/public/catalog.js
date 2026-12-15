export const labels = { client:'Клиент', manager:'Менеджер', director:'Директор', admin:'Администратор' };
const field = (key, label, placeholder = '', type = 'text') => ({key,label,placeholder,type});
const account = field('account','Счёт','ID счёта');
const client = field('client','Клиент','ID клиента');
const card = field('card','Карта','ID карты');
const reason = field('reason','Причина','Необязательно');
const amount = field('amount','Сумма','0.00');
const description = field('description','Назначение');
const daily = field('daily','Суточный лимит','5000');
const limit = field('limit','Разовый лимит','2000');
const currency = field('currency','Код валюты','BYN');
const kind = field('kind','Тип счёта','CURRENT / SAVINGS / DEPOSIT / CREDIT');
const product = field('product','Код тарифа','SAV_BYN');
const rate = field('rate','Ставка, % годовых','6.00');
const days = field('days','Дней в выписке','30');
const payload = field('payload','Содержимое JSON','[ { … } ]','textarea');
const action = (title, icon, fields, button='Выполнить', defaultValues={}) => ({title,icon,fields,button,defaultValues});
export const actions = {
  transfer:action('Перевод по счёту','arrow-up-right',[account,field('recipient','Счёт получателя','BY…'),amount,description],'Перевести'),
  'transfer-phone':action('Перевод по телефону','smartphone',[account,field('phone','Телефон получателя','+375…'),amount,description],'Перевести'),
  payment:action('Оплата услуг','receipt',[account,amount,description],'Оплатить'),
  withdraw:action('Снятие наличных','banknote',[account,amount],'Снять'),
  statement:action('Выписка по счёту','list',[account,days],'Показать выписку',{days:30}),
  'statement-export':action('Скачать выписку JSON','download',[account,days],'Скачать JSON',{days:30}),
  products:action('Тарифы по сбережениям и вкладам','landmark',[],'Показать тарифы'),
  'client-view':action('Профиль клиента','user',[client],'Показать профиль'),
  limits:action('Лимиты счёта','sliders-horizontal',[account],'Показать лимиты'),
  'account-cards':action('Карты по счёту','credit-card',[account],'Показать карты'),
  'open-account':action('Открытие счёта','wallet',[client,currency,kind,daily,limit,field('overdraft','Овердрафт','Для кредитного счёта'),product],'Открыть счёт',{currency:'BYN',kind:'CURRENT',daily:5000,limit:2000}),
  'card-status':action('Изменение статуса карты','lock-keyhole',[card,field('status','Новый статус','BLOCKED'),reason],'Сохранить статус'),
  'cash-withdraw':action('Выдача наличных в кассе','banknote',[account,amount],'Выдать наличные'),
  deposit:action('Пополнение через кассу','banknote',[account,amount,description],'Пополнить счёт'),
  rate:action('Изменение процентной ставки','trending-up',[product,rate,field('effective','Дата вступления в силу','ГГГГ-ММ-ДД')],'Назначить ставку'),
  'create-product':action('Создание тарифа','landmark',[product,field('name','Название'),kind,currency,rate,field('term','Срок в месяцах','Для вклада'),field('minimum','Минимальный взнос','Для вклада')],'Создать тариф',{currency:'BYN'}),
  'update-limits':action('Изменение лимитов','sliders-horizontal',[account,daily,limit],'Сохранить лимиты'),
  close:action('Закрытие счёта','lock-keyhole',[account,reason],'Закрыть счёт'),
  'set-role':action('Выдача или отзыв роли','shield',[field('username','Подключение','BANK_EMP'),field('roleCode','Код роли','RL_BANK_SENIOR_EMP'),field('enabled','Действие','1 — выдать · 0 — отозвать')],'Применить'),
  'export-json':action('Экспорт операций','download',[days],'Скачать JSON',{days:30}),
  'import-json':action('Импорт операций','upload',[payload],'Импортировать'),
  'import-currencies':action('Импорт валют','upload',[payload],'Импортировать'),
  'import-card-types':action('Импорт типов карт','upload',[payload],'Импортировать')
};


export const nav = {
  client:[['overview','Обзор','layout-grid'],['accounts','Счета','wallet'],['operations','Операции','arrow-left-right'],['cards','Карты','credit-card'],['profile','Профиль','user-round']],
  manager:[['overview','Обзор','layout-grid'],['requests','Заявки','inbox'],['clients','Клиенты','users'],['accounts','Счета','wallet'],['cards','Карты','credit-card']],
  director:[['overview','Обзор','layout-grid'],['requests','Заявки','inbox'],['clients','Клиенты','users'],['accounts','Счета','wallet'],['rates','Тарифы','trending-up'],['cards','Карты','credit-card']],
  admin:[['overview','Обзор','layout-grid'],['requests','Заявки','inbox'],['clients','Клиенты','users'],['accounts','Счета','wallet'],['operations','Операции','arrow-left-right'],['audit','Логи','shield'],['exchange','Экспорт/Импорт','file-json']]
};
export const pageActions = {
  client:{accounts:['products','statement','statement-export'], operations:['transfer','transfer-phone','payment','withdraw','statement']},
  manager:{clients:['client-view'],accounts:['open-account','cash-withdraw','limits'],cards:['card-status','account-cards']},
  director:{clients:['client-view'],accounts:['open-account','deposit','update-limits','limits','close'],rates:['rate','create-product'],cards:['card-status','account-cards']},
  admin:{accounts:['set-role'],audit:['set-role'],exchange:[]}
};
export const captions = {
  ACCOUNT_ID:'ID счёта', ACCOUNT_NUMBER:'Номер счёта', ACCOUNT_TYPE:'Тип счёта', ACCOUNT_STATUS:'Статус', BALANCE:'Остаток',
  CURRENCY_CODE:'Валюта', ANNUAL_INTEREST_RATE:'Годовая ставка, %', OPENED_AT:'Открыт', CLOSED_AT:'Закрыт', DEPOSIT_FUNDED_ON:'Первый взнос', DEPOSIT_DUE_ON:'Окончание вклада',
  DAILY_LIMIT:'Суточный лимит', OPERATION_LIMIT:'Разовый лимит', DEBT_AMOUNT:'Долг', DEBT_DUE_AT:'Срок погашения',
  CARD_ID:'ID карты', CARD_MASKED:'Номер карты', CARD_TYPE_CODE:'Тип карты', CARD_STATUS:'Статус', PAYMENT_SYSTEM:'Система',
  EXPIRY_DATE:'Действительно до', CARD_HOLDER_NAME:'Держатель', ISSUED_AT:'Выпущена',
  USER_ID:'ID клиента', FULL_NAME_MASKED:'Клиент', FIRST_NAME:'Имя', LAST_NAME:'Фамилия', FATHER_NAME:'Отчество',
  EMAIL_MASKED:'Почта', PHONE_MASKED:'Телефон', CONTACT_EMAIL:'Почта', CONTACT_PHONE:'Телефон',
  USER_STATUS:'Статус', KYC_VERIFIED:'Проверка данных', PASSPORT_NUMBER_MASKED:'Паспорт', REGISTERED_AT:'Регистрация',
  OPERATION_ID:'Операция', OPERATION_TYPE:'Тип операции', CREATED_AT:'Дата', AMOUNT:'Сумма', DESCRIPTION:'Назначение',
  OPERATION_STATUS:'Статус', DIRECTION:'Направление', ADMIN_ID:'ID администратора', LOG_ID:'ID записи', ACTION_TYPE:'Действие',
  ACTION_TIMESTAMP:'Время записи', ENTITY_NAME:'Объект', DETAILS:'Подробности', PRODUCT_CODE:'Код тарифа', PRODUCT_NAME:'Тариф'
};
export const status = {
  ACTIVE:'Активен', CLOSED:'Закрыт', PENDING:'На проверке', COMPLETED:'Выполнено', BLOCKED:'Заблокировано', EXPIRED:'Истёк срок',
  FROZEN:'Приостановлено', DEBIT:'Списание', CREDIT:'Кредитный', CURRENT:'Текущий', SAVINGS:'Сберегательный', DEPOSIT:'Пополнение',
  PAYMENT:'Оплата', TRANSFER:'Перевод', WITHDRAWAL:'Снятие', INTEREST:'Проценты'
};
