# База данных интернет-банка Oracle

## Запуск сайта и Oracle

Из корня проекта выполните `docker compose up -d --build --wait`. Откройте http://127.0.0.1:4180. Остановка обоих сервисов — `docker compose stop`. Остановка только сайта — `docker compose stop web`. Контейнер Oracle и его том общие с проектом aar-oracle-lab. Не удаляйте том.

На этом компьютере файлы окружения уже заполнены. На другом скопируйте `.env.example` и `web/.env.example` в соответствующие `.env`, укажите пароли и локальный IP для доступа с телефона. Для нового тома пароли BANK_OWNER и четырёх подключений сайта должны совпадать с db/03_CreateSchema.sql. Используйте только доверенную сеть, соединение по HTTP. Проверить готовность можно через `docker compose ps` и `docker compose logs setup web`.

При отсутствии AAR_BANK_PDB сервис setup создаёт её и выполняет установку. Существующая база сохраняется, при запуске проверяется наличие рабочих пакетов. Изменения SQL в существующую схему вносятся отдельно.

## Установка через SQL*Plus

Запускайте скрипты из корня проекта. Используйте отдельную PDB.

1. Под `SYS AS SYSDBA` в `CDB$ROOT` опционально выполните `@db/01_CreatePDB.sql`.
2. Под `SYS AS SYSDBA` переключитесь в целевую PDB, например `ALTER SESSION SET CONTAINER = AAR_BANK_PDB;`. Выполните `@db/02_CreateTablespaces.sql`, затем `@db/03_CreateSchema.sql`.
3. Откройте новое подключение `BANK_OWNER` к этой PDB и выполните `@db/00_CreateDataBase.sql`.
4. Под `SYS AS SYSDBA` в той же PDB выполните `@db/17_CreateSynonyms.sql`.

Начальные пароли Oracle заданы в `03_CreateSchema.sql`. Начальные данные и прикладные учётные записи находятся в `14_InsertValues.sql`. Для подключения указывайте сервис своей PDB. Роль Oracle разрешает вызов нужного пакета, а прикладной вход проверяет пароль и привязывает идентификатор к текущему подключению. В SQL Developer такой сценарий запускается через **Run Script (F5)**. Не выполняйте после входа действия из другой вкладки с отдельным подключением.

## Демонстрация

- **Клиент.** Подключитесь как `BANK_CLIENT` и вызовите `PKG_BANK_AUTH.LOGIN_CLIENT` с данными Иванова. Передайте возвращённый ID в `GET_MY_ACCOUNTS`, `TRANSFER_BY_ACCOUNT` или `EXPORT_MY_STATEMENT_JSON`. ID и номер счёта возьмите из курсора счетов. После `PKG_BANK_AUTH.LOGOUT` текущую сессию нужно повторно аутентифицировать.
- **Операционист.** Подключитесь как `BANK_EMP`. После `LOGIN_EMPLOYEE` используйте возвращённый ID в `OPEN_ACCOUNT`, `ISSUE_CARD` или `GET_ACCOUNT_LIMITS_INFO`.
- **Старший сотрудник.** Подключитесь как `BANK_SENIOR_EMP`, войдите через `LOGIN_EMPLOYEE` и вызовите `UPDATE_ACCOUNT_LIMITS`, `CLOSE_ACCOUNT` либо `VERIFY_CLIENT_KYC`.
- **Администратор.** Подключитесь как `BANK_ADMIN`. После `LOGIN_ADMIN` используйте `GET_CLIENTS_REPORT`, `UPDATE_CLIENT_PROFILE` или `SET_ORACLE_ROLE` из `PKG_BANK_ADMIN_API`. Например, `SET_ORACLE_ROLE(:admin_id, 'BANK_EMP', 'RL_BANK_SENIOR_EMP', 1)` выдаёт роль, а вызов с последним аргументом `0` отзывает её. Для проверки изменения переподключите `BANK_EMP`. Базовый аккаунт `BANK_ADMIN` управляется администратором Oracle. Выдачу и отзыв ролей выполняйте отдельно от незавершённых транзакций, поскольку это DDL.
- **JSON.** Сеанс администратора может получить CLOB через `EXPORT_OPERATIONS_JSON` и записать его в файл через `EXPORT_JSON_TO_FILE`. Для загрузки вызовите `IMPORT_JSON_FROM_FILE`, затем передайте CLOB в подходящую процедуру импорта. Файлы находятся на сервере Oracle в `BANK_JSON_DIR`. Экспорт истории предназначен для просмотра. Для импорта операций используйте поля и примеры из `tests/02_TestJson.sql`.

Клиентский пример для SQL*Plus и режима Run Script. Введите пароль учётной записи Иванова из `14_InsertValues.sql`.

```sql
SET DEFINE ON
SET VERIFY OFF
ACCEPT demo_password CHAR PROMPT 'Пароль Иванова: ' HIDE
VARIABLE user_id NUMBER
VARIABLE accounts REFCURSOR
EXEC pkg_bank_auth.login_client('ivan.ivanov@mail.by', '&demo_password', NULL, :user_id);
UNDEFINE demo_password
EXEC pkg_bank_client_api.get_my_accounts(:user_id, :accounts);
PRINT accounts
EXEC pkg_bank_auth.logout;
```

## Сберегательные счета и вклады

Для установленной БД выполните `@db/19_UpgradeInterest.sql` под `BANK_OWNER` в целевой PDB. Новая установка включает процентные счета автоматически. Начисление на существующие сберегательные счета начинается в день обновления. Для старых вкладов, открытых без тарифа, сохраняются прежние условия.

- Директор (`BANK_SENIOR_EMP`) добавляет тариф через `PKG_BANK_SENIOR_EMP_API.CREATE_INTEREST_PRODUCT` и назначает ставку через `SET_INTEREST_RATE` с завтрашнего или более позднего дня.
- Менеджер открывает счёт через `PKG_BANK_EMPLOYEE_API.OPEN_ACCOUNT`. Последний необязательный аргумент — код тарифа. Для BYN-сбережений по умолчанию используется `SAV_BYN` (5% годовых). Для вклада код указывается явно, например `DEP_BYN_6` (6 месяцев, 10% годовых, минимальный взнос 500 BYN).
- Клиент смотрит тарифы через `PKG_BANK_CLIENT_API.GET_INTEREST_PRODUCTS`, а счета, ставки и даты вкладов — через `GET_MY_ACCOUNTS`. Срок вклада начинается с первого взноса, ставка фиксируется при открытии. Доступ к взносу и процентам открывается после обработки срока заданием.
- `JOB_ACCRUE_INTEREST` запускается ежедневно в 00:10 по времени сервера. Для сберегательного счёта накопление считается на остаток за каждый законченный день по формуле «остаток × годовая ставка / 365 / 100». Доли копейки переносятся на следующий день. Для вклада проценты за фактическое число дней зачисляются в конце срока. Начисления видны в истории как операции `INTEREST`.

## Проверка и очистка

Под `BANK_OWNER` на отдельном стенде последовательно запустите `@tests/01_TestFoolProof.sql`, `@tests/02_TestJson.sql`, `@tests/03_TestInterest.sql` и `@tests/04_TestPerf100k.sql`. Тесты изменяют данные. Нагрузочный сценарий добавляет 100 000 операций и восстанавливает видимость индексов после замеров.

Чтобы удалить объекты проекта, запустите `@db/20_CleanupDataBase.sql` под `SYS AS SYSDBA` внутри целевой PDB. Сценарий можно выполнить повторно. Он сохраняет саму PDB и файлы на диске сервера. Удалите отдельно созданную для проекта PDB и тестовые файлы `clients_export.json`, `operations_export.json` и `operations_import_test.json`, если они больше не нужны.
