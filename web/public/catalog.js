export const labels = {
  client: 'Клиент',
  manager: 'Менеджер',
  director: 'Директор',
  admin: 'Администратор'
};

export const staffRoleLabels = {
  manager: 'Менеджер',
  director: 'Директор'
};

export const employeeStatusLabels = {
  ACTIVE: 'Активен',
  ON_LEAVE: 'В отпуске',
  DISMISSED: 'Заблокирован'
};

export const paymentServiceOptions = [
  'Ликвидация академической задолженности БГТУ',
  'Оплата штрафа за парковку',
  'Оплата мобильной связи (МТС / A1 / life:))',
  'Оплата коммунальных услуг (ЕРИП)',
  'Оплата интернета и ТВ (Белтелеком)',
  'Оплата обучения в БГТУ',
  'Оплата общежития БГТУ',
  'Оплата штрафа ГАИ'
];

const createField = (key, label, placeholder = '', type = 'text') => ({
  key,
  label,
  placeholder,
  type
});

const accountField = createField('account', 'Счёт', 'ID счёта');
const clientField = createField('client', 'Клиент', 'ID клиента');
const cardField = createField('card', 'Карта', 'ID карты');
const reasonField = createField('reason', 'Причина', 'Необязательно');
const amountField = createField('amount', 'Сумма', '0.00');
const descriptionField = createField('description', 'Назначение');
const dailyLimitField = createField('daily', 'Суточный лимит', '5000');
const operationLimitField = createField('limit', 'Разовый лимит', '2000');
const currencyField = createField('currency', 'Код валюты', 'BYN');
const accountKindField = createField('kind', 'Тип счёта', 'CURRENT / SAVINGS / DEPOSIT / CREDIT');
const productCodeField = createField('product', 'Код тарифа', 'SAV_BYN');
const rateField = createField('rate', 'Ставка, % годовых', '6.00');
const daysField = createField('days', 'Дней в выписке', '30');
const jsonPayloadField = createField('payload', 'Содержимое JSON', '[ { … } ]', 'textarea');

const createActionConfig = (title, icon, fields, button = 'Выполнить', defaultValues = {}) => ({
  title,
  icon,
  fields,
  button,
  defaultValues
});

export const actions = {
  transfer: createActionConfig(
    'Перевод по счёту',
    'arrow-up-right',
    [accountField, createField('recipient', 'Счёт получателя', 'BY…'), amountField, descriptionField],
    'Перевести'
  ),
  'transfer-phone': createActionConfig(
    'Перевод по телефону',
    'smartphone',
    [accountField, createField('phone', 'Телефон получателя', '+375…'), amountField, descriptionField],
    'Перевести'
  ),
  payment: createActionConfig(
    'Оплата услуг',
    'receipt',
    [accountField, amountField, descriptionField],
    'Оплатить'
  ),
  withdraw: createActionConfig(
    'Снятие наличных',
    'banknote',
    [accountField, amountField],
    'Снять'
  ),
  statement: createActionConfig(
    'Выписка по счёту',
    'list',
    [accountField, daysField],
    'Скачать выписку',
    { days: 30 }
  ),
  'statement-export': createActionConfig(
    'Скачать выписку JSON',
    'download',
    [accountField, daysField],
    'Скачать JSON',
    { days: 30 }
  ),
  products: createActionConfig('Тарифы по сбережениям и вкладам', 'landmark', [], 'Показать тарифы'),
  'client-view': createActionConfig('Профиль клиента', 'user', [clientField], 'Показать профиль'),
  limits: createActionConfig('Лимиты счёта', 'sliders-horizontal', [accountField], 'Показать лимиты'),
  'account-cards': createActionConfig('Карты по счёту', 'credit-card', [accountField], 'Показать карты'),
  'open-account': createActionConfig(
    'Открытие счёта',
    'wallet',
    [
      clientField,
      currencyField,
      accountKindField,
      dailyLimitField,
      operationLimitField,
      createField('overdraft', 'Овердрафт', 'Для кредитного счёта'),
      productCodeField
    ],
    'Открыть счёт',
    { currency: 'BYN', kind: 'CURRENT', daily: 5000, limit: 2000 }
  ),
  'card-status': createActionConfig(
    'Изменение статуса карты',
    'lock-keyhole',
    [cardField, createField('status', 'Новый статус', 'BLOCKED'), reasonField],
    'Сохранить статус'
  ),
  'cash-withdraw': createActionConfig(
    'Выдача наличных в кассе',
    'banknote',
    [accountField, amountField],
    'Выдать наличные'
  ),
  deposit: createActionConfig(
    'Пополнение через кассу',
    'banknote',
    [accountField, amountField, descriptionField],
    'Пополнить счёт'
  ),
  rate: createActionConfig(
    'Изменение процентной ставки',
    'trending-up',
    [productCodeField, rateField, createField('effective', 'Дата вступления в силу', 'ГГГГ-ММ-ДД')],
    'Назначить ставку'
  ),
  'create-product': createActionConfig(
    'Создание тарифа',
    'landmark',
    [
      productCodeField,
      createField('name', 'Название'),
      accountKindField,
      currencyField,
      rateField,
      createField('term', 'Срок в месяцах', 'Для вклада'),
      createField('minimum', 'Минимальный взнос', 'Для вклада')
    ],
    'Создать тариф',
    { currency: 'BYN' }
  ),
  'update-limits': createActionConfig(
    'Изменение лимитов',
    'sliders-horizontal',
    [accountField, dailyLimitField, operationLimitField],
    'Сохранить лимиты'
  ),
  close: createActionConfig('Закрытие счёта', 'lock-keyhole', [accountField, reasonField], 'Закрыть счёт'),
  'create-staff': createActionConfig('Добавить сотрудника', 'user-plus', [], 'Добавить сотрудника'),
  'set-role': createActionConfig('Смена роли сотрудника', 'shield', [], 'Назначить роль'),
  'export-json': createActionConfig('Экспорт операций', 'download', [daysField], 'Скачать JSON', { days: 30 }),
  'import-json': createActionConfig('Импорт операций', 'upload', [jsonPayloadField], 'Импортировать'),
  'import-currencies': createActionConfig('Импорт валют', 'upload', [jsonPayloadField], 'Импортировать'),
  'import-card-types': createActionConfig('Импорт типов карт', 'upload', [jsonPayloadField], 'Импортировать')
};

const navItem = (id, label, icon) => ({ id, label, icon });

export const nav = {
  client: [
    navItem('overview', 'Обзор', 'layout-grid'),
    navItem('accounts', 'Счета', 'wallet'),
    navItem('operations', 'Операции', 'arrow-left-right'),
    navItem('cards', 'Карты', 'credit-card'),
    navItem('profile', 'Профиль', 'user-round')
  ],
  manager: [
    navItem('overview', 'Обзор', 'layout-grid'),
    navItem('requests', 'Заявки', 'inbox'),
    navItem('clients', 'Клиенты', 'users'),
    navItem('accounts', 'Счета', 'wallet'),
    navItem('cards', 'Карты', 'credit-card')
  ],
  director: [
    navItem('overview', 'Обзор', 'layout-grid'),
    navItem('rates', 'Тарифы', 'trending-up'),
    navItem('requests', 'Заявки', 'inbox'),
    navItem('clients', 'Клиенты', 'users'),
    navItem('accounts', 'Счета', 'wallet'),
    navItem('cards', 'Карты', 'credit-card')
  ],
  admin: [
    navItem('overview', 'Обзор', 'layout-grid'),
    navItem('requests', 'Заявки', 'inbox'),
    navItem('clients', 'Клиенты', 'users'),
    navItem('staff', 'Сотрудники', 'user-cog'),
    navItem('accounts', 'Счета', 'wallet'),
    navItem('operations', 'Операции', 'arrow-left-right'),
    navItem('audit', 'Логи', 'shield'),
    navItem('exchange', 'Экспорт/Импорт', 'file-json')
  ]
};

export const pageActions = {
  client: {
    accounts: ['products', 'statement'],
    operations: ['transfer', 'transfer-phone', 'payment', 'withdraw', 'statement']
  },
  manager: {
    clients: [],
    accounts: ['open-account'],
    cards: ['account-cards']
  },
  director: {
    clients: [],
    accounts: ['open-account'],
    rates: ['create-product'],
    cards: ['account-cards']
  },
  admin: {
    staff: ['create-staff'],
    accounts: [],
    audit: [],
    exchange: []
  }
};

export const captions = {
  ACCOUNT_ID: 'ID счёта',
  ACCOUNT_NUMBER: 'Номер счёта',
  ACCOUNT_TYPE: 'Тип счёта',
  ACCOUNT_STATUS: 'Статус',
  BALANCE: 'Остаток',
  CURRENCY_CODE: 'Валюта',
  ANNUAL_INTEREST_RATE: 'Годовая ставка, %',
  OPENED_AT: 'Открыт',
  CLOSED_AT: 'Закрыт',
  DEPOSIT_FUNDED_ON: 'Первый взнос',
  DEPOSIT_DUE_ON: 'Окончание вклада',
  DAILY_LIMIT: 'Суточный лимит',
  OPERATION_LIMIT: 'Разовый лимит',
  DEBT_AMOUNT: 'Долг',
  DEBT_DUE_AT: 'Срок погашения',
  CARD_ID: 'ID карты',
  CARD_MASKED: 'Номер карты',
  CARD_TYPE_CODE: 'Тип карты',
  CARD_STATUS: 'Статус',
  PAYMENT_SYSTEM: 'Система',
  EXPIRY_DATE: 'Действительно до',
  CARD_HOLDER_NAME: 'Держатель',
  ISSUED_AT: 'Выпущена',
  USER_ID: 'ID клиента',
  FULL_NAME_MASKED: 'Клиент',
  FIRST_NAME: 'Имя',
  LAST_NAME: 'Фамилия',
  FATHER_NAME: 'Отчество',
  EMAIL_MASKED: 'Почта',
  PHONE_MASKED: 'Телефон',
  CONTACT_EMAIL: 'Почта',
  CONTACT_PHONE: 'Телефон',
  USER_STATUS: 'Статус',
  KYC_VERIFIED: 'Проверка данных',
  PASSPORT_NUMBER_MASKED: 'Паспорт',
  REGISTERED_AT: 'Регистрация',
  OPERATION_ID: 'Операция',
  OPERATION_TYPE: 'Тип операции',
  CREATED_AT: 'Дата',
  AMOUNT: 'Сумма',
  DESCRIPTION: 'Назначение',
  OPERATION_STATUS: 'Статус',
  DIRECTION: 'Направление',
  ADMIN_ID: 'ID администратора',
  LOG_ID: 'ID записи',
  ACTION_TYPE: 'Действие',
  ACTION_TIMESTAMP: 'Время записи',
  ENTITY_NAME: 'Объект',
  DETAILS: 'Подробности',
  PRODUCT_CODE: 'Код тарифа',
  PRODUCT_NAME: 'Тариф',
  CURRENT_BALANCE: 'Остаток',
  CALCULATED_BALANCE: 'По операциям',
  BALANCE_DIFF: 'Расхождение',
  OWNER_NAME_MASKED: 'Владелец',
  FROM_ACCOUNT_NUMBER: 'Со счёта',
  TO_ACCOUNT_NUMBER: 'На счёт',
  ISSUING_COUNTRY: 'Страна выдачи',
  PASSPORT_EXPIRY_DATE: 'Паспорт действителен до',
  DATE_OF_BIRTH: 'Дата рождения',
  GENDER: 'Пол',
  OVERDRAFT_LIMIT: 'Овердрафт',
  TERM_MONTHS: 'Срок, мес.',
  MIN_AMOUNT: 'Минимальный взнос',
  CARD_TYPE_NAME: 'Название',
  CARD_DAILY_LIMIT: 'Лимит в сутки',
  CARD_OPERATION_LIMIT: 'Лимит операции',
  COUNTERPARTY_ACCOUNT_ID: 'Второй счёт',
  DEBT_STARTED_AT: 'Возникновение долга',
  IP_ADDRESS: 'IP',
  ENTITY_ID: 'Объект №',
  EMPLOYEE_ID: 'Сотрудник',
  INTEREST_PRODUCT_CODE: 'Тариф',
  INTEREST_THROUGH: 'Проценты начислены по',
  PASSPORT_MASKED: 'Паспорт',
  COUNTRY_CODE: 'Страна',
  PASSPORT_COUNTRY: 'Страна',
  PASSWORD_STATE: 'Хеш пароля',
  FAILED_LOGIN_ATTEMPTS: 'Ошибок входа',
  LOGIN_LOCKED_UNTIL: 'Блокировка до',
  ACTIVE_CARDS_COUNT: 'Активных карт',
  ACTIVE_ACCOUNTS: 'Активных счетов',
  OVERDUE_ACCOUNTS: 'Счетов с просрочкой',
  DOCUMENT_STATE: 'Паспорт',
  SPENT_TODAY: 'Потрачено сегодня',
  REMAINING_DAILY_LIMIT: 'Доступно сегодня',
  EFFECTIVE_ON: 'Действует с'
};

export const status = {
  ACTIVE: 'Активен',
  CLOSED: 'Закрыт',
  PENDING: 'На проверке',
  COMPLETED: 'Выполнено',
  BLOCKED: 'Заблокировано',
  EXPIRED: 'Истёк срок',
  FROZEN: 'Приостановлено',
  DEBIT: 'Списание',
  CREDIT: 'Кредитный',
  CURRENT: 'Текущий',
  SAVINGS: 'Сберегательный',
  DEPOSIT: 'Пополнение',
  PAYMENT: 'Оплата',
  TRANSFER: 'Перевод',
  WITHDRAWAL: 'Снятие',
  INTEREST: 'Проценты'
};

export const auditActionLabels = {
  INSERT: 'Добавление',
  UPDATE: 'Изменение',
  DELETE: 'Удаление',
  LOGIN_SUCCESS: 'Успешный вход',
  LOGIN_FAILED: 'Ошибка входа',
  FREEZE: 'Заморозка',
  BLOCK: 'Блокировка',
  UNBLOCK: 'Разблокировка'
};

export const officeSelectOptions = {
  kind: {
    CURRENT: 'Текущий',
    SAVINGS: 'Сберегательный',
    DEPOSIT: 'Вклад',
    CREDIT: 'Кредитный'
  },
  status: {
    ACTIVE: 'Действует',
    FROZEN: 'Заморожена',
    BLOCKED: 'Заблокирована',
    CLOSED: 'Закрыта'
  }
};

export const cardGradeLabels = {
  CLASSIC: 'Classic',
  GOLD: 'Gold',
  PLATINUM: 'Platinum'
};

export const operationSeries = [
  { type: 'DEPOSIT', label: 'Пополнения', color: '#e6a40b' },
  { type: 'TRANSFER', label: 'Переводы', color: '#11b889' },
  { type: 'PAYMENT', label: 'Платежи', color: '#518df2' },
  { type: 'WITHDRAWAL', label: 'Снятие', color: '#eb7197' },
  { type: 'INTEREST', label: 'Проценты', color: '#f67738' }
];
