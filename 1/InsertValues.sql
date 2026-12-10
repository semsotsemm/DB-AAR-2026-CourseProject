DECLARE
    v_user_id    BankUser.user_id%TYPE;
    v_account_id BankAccount.account_id%TYPE;
BEGIN
    -- =========================================================================
    -- 1. Клиент 1: Антипов Алексей Романович (2 счета: BYN и USD + 2 карты)
    -- =========================================================================
    INSERT INTO BankUser (
        first_name, father_name, last_name, date_of_birth, 
        contact_email, contact_phone, password_hash
    ) VALUES (
        'Алексей', 'Романович', 'Антипов', DATE '2004-05-14',
        'a.antipov@example.by', '+375291112233', UTL_RAW.CAST_TO_RAW('argon2id$hash_sample_1')
    ) RETURNING user_id INTO v_user_id;

    -- Основной счет в BYN
    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY20OLMP30140000001000000933', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(180, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1000, 'DAY'),
        'BYN', 1, 2450.75
    ) RETURNING account_id INTO v_account_id;

    -- Карта к счету BYN
    INSERT INTO BankCard (
        account_id, card_number, card_verification_value, pin_code, status, opening_date, closing_date
    ) VALUES (
        v_account_id, '4255190011223344', '482', '1945', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(180, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1460, 'DAY')
    );

    -- Валютный счет в USD
    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY20OLMP30140000001000000840', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(90, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1000, 'DAY'),
        'USD', 1, 850.00
    ) RETURNING account_id INTO v_account_id;

    -- Виртуальная карта к счету USD
    INSERT INTO BankCard (
        account_id, card_number, card_verification_value, pin_code, status, opening_date, closing_date
    ) VALUES (
        v_account_id, '5351040099887766', '913', '8821', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(90, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1095, 'DAY')
    );

    -- =========================================================================
    -- 2. Клиент 2: Ковалёва Мария Сергеевна (1 счет BYN + 1 карта)
    -- =========================================================================
    INSERT INTO BankUser (
        first_name, father_name, last_name, date_of_birth, 
        contact_email, contact_phone, password_hash
    ) VALUES (
        'Мария', 'Сергеевна', 'Ковалёва', DATE '1999-11-23',
        'm.kovaleva@example.by', '+375334445566', UTL_RAW.CAST_TO_RAW('argon2id$hash_sample_2')
    ) RETURNING user_id INTO v_user_id;

    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY86AKBB30140000002000000933', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(365, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1000, 'DAY'),
        'BYN', 2, 12800.00
    ) RETURNING account_id INTO v_account_id;

    INSERT INTO BankCard (
        account_id, card_number, card_verification_value, pin_code, status, opening_date, closing_date
    ) VALUES (
        v_account_id, '4255190055667788', '107', '4321', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(365, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1095, 'DAY')
    );

    -- =========================================================================
    -- 3. Клиент 3: Смирнов Дмитрий Александрович (счет EUR + заблокированная карта)
    -- =========================================================================
    INSERT INTO BankUser (
        first_name, father_name, last_name, date_of_birth, 
        contact_email, contact_phone, password_hash
    ) VALUES (
        'Дмитрий', 'Александрович', 'Смирнов', DATE '1992-03-08',
        'd.smirnov@example.ru', '+79161234567', UTL_RAW.CAST_TO_RAW('argon2id$hash_sample_3')
    ) RETURNING user_id INTO v_user_id;

    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY11PRIOR30140000003000000978', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(200, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1000, 'DAY'),
        'EUR', 1, 315.40
    ) RETURNING account_id INTO v_account_id;

    INSERT INTO BankCard (
        account_id, card_number, card_verification_value, pin_code, status, opening_date, closing_date
    ) VALUES (
        v_account_id, '5351040022334455', '654', '0091', 'BLOCKED',
        SYSTIMESTAMP - NUMTODSINTERVAL(200, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1260, 'DAY')
    );

    -- =========================================================================
    -- 4. Клиент 4: Нерезидент без отчества — Джон Доу (счет RUB + карта)
    -- =========================================================================
    INSERT INTO BankUser (
        first_name, father_name, last_name, date_of_birth, 
        contact_email, contact_phone, password_hash
    ) VALUES (
        'John', NULL, 'Doe', DATE '1988-07-19',
        'john.doe@example.com', '+12025550143', UTL_RAW.CAST_TO_RAW('argon2id$hash_sample_4')
    ) RETURNING user_id INTO v_user_id;

    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY54ALFA30140000004000000643', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(45, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1000, 'DAY'),
        'RUB', 3, 154000.50
    ) RETURNING account_id INTO v_account_id;

    INSERT INTO BankCard (
        account_id, card_number, card_verification_value, pin_code, status, opening_date, closing_date
    ) VALUES (
        v_account_id, '4255190088776655', '329', '7744', 'ACTIVE',
        SYSTIMESTAMP - NUMTODSINTERVAL(45, 'DAY'),
        SYSTIMESTAMP + NUMTODSINTERVAL(1415, 'DAY')
    );

    -- =========================================================================
    -- 5. Клиент 5: Новик Елена Викторовна (закрытый счет без карты, баланс 0)
    -- =========================================================================
    INSERT INTO BankUser (
        first_name, father_name, last_name, date_of_birth, 
        contact_email, contact_phone, password_hash
    ) VALUES (
        'Елена', 'Викторовна', 'Новик', DATE '2001-12-30',
        'e.novik@example.by', '+375447778899', UTL_RAW.CAST_TO_RAW('argon2id$hash_sample_5')
    ) RETURNING user_id INTO v_user_id;

    INSERT INTO BankAccount (
        owner_id, account_number, status, opening_date, closing_date, 
        currency_code, opening_by, balance
    ) VALUES (
        v_user_id, 'BY90MTBK30140000005000000933', 'CLOSED',
        SYSTIMESTAMP - NUMTODSINTERVAL(500, 'DAY'),
        SYSTIMESTAMP - NUMTODSINTERVAL(10, 'DAY'),
        'BYN', 2, 0.00
    );

    COMMIT;
END;
/


SELECT 
    user_id       AS "ID пользователя",
    last_name     AS "Фамилия",
    first_name    AS "Имя",
    father_name   AS "Отчество",
    date_of_birth AS "Дата рождения",
    contact_email AS "Email",
    contact_phone AS "Телефон",
    password_hash AS "Хэш пароля"
FROM BankUser;


SELECT 
    account_id     AS "ID счёта",
    owner_id       AS "ID владельца",
    account_number AS "Номер счёта",
    balance        AS "Баланс",
    currency_code  AS "Код валюты",
    opening_date   AS "Открыт в",
    closing_date   AS "Закрыт в",
    opening_by     AS "Открыт (кем)",
    status         AS "Статус"
FROM BankAccount;



SELECT 
    card_id                 AS "ID карты",
    account_id              AS "ID счёта",
    card_number             AS "Номер карты",
    card_verification_value AS "CVV",
    pin_code                AS "PIN-код",
    status                  AS "Статус",
    opening_date            AS "Выпущена в",
    closing_date            AS "Действительна до"
FROM BankCard;