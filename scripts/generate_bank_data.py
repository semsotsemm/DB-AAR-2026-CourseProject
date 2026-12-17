import argparse
import datetime
import json
import os
import random
import re
from pathlib import Path

MALE_FIRST_NAMES = [
    "Александр", "Алексей", "Андрей", "Антон", "Аркадий", "Арсений", "Артём", "Артур", "Богдан", "Борис",
    "Вадим", "Валентин", "Валерий", "Василий", "Виктор", "Виталий", "Владимир", "Владислав", "Всеволод", "Вячеслав",
    "Геннадий", "Георгий", "Герман", "Глеб", "Григорий", "Давид", "Даниил", "Денис", "Дмитрий", "Евгений",
    "Егор", "Елизар", "Ефим", "Захар", "Иван", "Игнат", "Игорь", "Илья", "Иннокентий", "Иосиф",
    "Кирилл", "Клим", "Константин", "Корней", "Кузьма", "Лев", "Леонид", "Лука", "Макар", "Максим",
    "Марат", "Марк", "Матвей", "Мирон", "Михаил", "Назар", "Никита", "Николай", "Олег", "Павел",
    "Пётр", "Платон", "Прохор", "Радион", "Роман", "Ростислав", "Руслан", "Савелий", "Савва", "Семён",
    "Сергей", "Спартак", "Станислав", "Степан", "Тарас", "Тимофей", "Тимур", "Тихон", "Трофим", "Фёдор",
    "Феликс", "Филипп", "Фома", "Эдуард", "Эльдар", "Эмиль", "Эрик", "Юлиан", "Юрий", "Яков",
    "Ян", "Ярослав", "Альберт", "Анатолий", "Вениамин", "Викентий", "Демьян", "Игнатий", "Мирослав", "Святослав",
]

FEMALE_FIRST_NAMES = [
    "Августа", "Агата", "Аглая", "Агния", "Ада", "Аделина", "Аида", "Алевтина", "Александра", "Алёна",
    "Алина", "Алиса", "Алла", "Альбина", "Амалия", "Анастасия", "Ангелина", "Анжела", "Анжелика", "Анна",
    "Антонина", "Арина", "Белла", "Богдана", "Валентина", "Валерия", "Варвара", "Василиса", "Венера", "Вера",
    "Вероника", "Виктория", "Виолетта", "Виталина", "Владислава", "Галина", "Глафира", "Дана", "Дарья", "Диана",
    "Дина", "Ева", "Евгения", "Евдокия", "Екатерина", "Елена", "Елизавета", "Есения", "Жанна", "Зинаида",
    "Злата", "Зоя", "Иванна", "Ида", "Илона", "Инга", "Инесса", "Инна", "Ирина", "Ирма",
    "Камилла", "Капитолина", "Карина", "Каролина", "Кира", "Клавдия", "Клара", "Кристина", "Ксения", "Лада",
    "Лариса", "Лиана", "Лидия", "Лилия", "Лина", "Любовь", "Людмила", "Майя", "Маргарита", "Марина",
    "Мария", "Марта", "Мила", "Милана", "Мирослава", "Надежда", "Наталья", "Нелли", "Ника", "Нина",
    "Нонна", "Оксана", "Олеся", "Ольга", "Полина", "Раиса", "Регина", "Римма", "Светлана", "Татьяна",
]

MALE_LAST_NAMES = [
    "Абрамов", "Авдеев", "Агафонов", "Акимов", "Александров", "Алексеев", "Андреев", "Анисимов", "Антонов", "Артемьев",
    "Афанасьев", "Баранов", "Белов", "Беляев", "Березин", "Блинов", "Бобров", "Богданов", "Борисов", "Быков",
    "Васильев", "Виноградов", "Власов", "Волков", "Воробьёв", "Воронов", "Гаврилов", "Галкин", "Герасимов", "Глухов",
    "Голубев", "Горбачёв", "Горбунов", "Гордеев", "Грачёв", "Григорьев", "Громов", "Гуляев", "Гусев", "Давыдов",
    "Данилов", "Демидов", "Денисов", "Дмитриев", "Дорофеев", "Дроздов", "Дьяков", "Евдокимов", "Егоров", "Елисеев",
    "Емельянов", "Ермаков", "Ершов", "Ефимов", "Ефремов", "Жданов", "Жуков", "Журавлёв", "Зайцев", "Захаров",
    "Зимин", "Зуев", "Иванов", "Игнатов", "Игнатьев", "Ильин", "Исаев", "Казаков", "Калинин", "Капустин",
    "Карпов", "Кириллов", "Киселёв", "Климов", "Князев", "Ковалёв", "Козлов", "Колесников", "Колобов", "Комаров",
    "Комиссаров", "Кондратьев", "Коновалов", "Кононов", "Константинов", "Копылов", "Корнилов", "Королёв", "Костин", "Котов",
    "Кравченко", "Крылов", "Крюков", "Кудрявцев", "Кузнецов", "Кузьмин", "Куликов", "Лаврентьев", "Лазарев", "Лапин",
]

FEMALE_LAST_NAMES = [
    "Абрамова", "Авдеева", "Агафонова", "Акимова", "Александрова", "Алексеева", "Андреева", "Анисимова", "Антонова", "Артемьева",
    "Афанасьева", "Баранова", "Белова", "Беляева", "Березина", "Блинова", "Боброва", "Богданова", "Борисова", "Быкова",
    "Васильева", "Виноградова", "Власова", "Волкова", "Воробьёва", "Воронова", "Гаврилова", "Галкина", "Герасимова", "Глухова",
    "Голубева", "Горбачёва", "Горбунова", "Гордеева", "Грачёва", "Григорьева", "Громова", "Гуляева", "Гусева", "Давыдова",
    "Данилова", "Демидова", "Денисова", "Дмитриева", "Дорофеева", "Дроздова", "Дьякова", "Евдокимова", "Егорова", "Елисеева",
    "Емельянова", "Ермакова", "Ершова", "Ефимова", "Ефремова", "Жданова", "Жукова", "Журавлёва", "Зайцева", "Захарова",
    "Зимина", "Зуева", "Иванова", "Игнатова", "Игнатьева", "Ильина", "Исаева", "Казакова", "Калинина", "Капустина",
    "Карпова", "Кириллова", "Киселёва", "Климова", "Князева", "Ковалёва", "Козлова", "Колесникова", "Колобова", "Комарова",
    "Комиссарова", "Кондратьева", "Коновалова", "Кононова", "Константинова", "Копылова", "Корнилова", "Королёва", "Костина", "Котова",
    "Кулакова", "Крылова", "Крюкова", "Кудрявцева", "Кузнецова", "Кузьмина", "Куликова", "Лаврентьева", "Лазарева", "Лапина",
]

MALE_FATHER_NAMES = [
    "Александрович", "Алексеевич", "Анатольевич", "Андреевич", "Антонович", "Аркадьевич", "Арсеньевич", "Артёмович", "Артурович", "Богданович",
    "Борисович", "Вадимович", "Валентинович", "Валерьевич", "Васильевич", "Вениаминович", "Викторович", "Витальевич", "Владимирович", "Владиславович",
    "Всеволодович", "Вячеславович", "Геннадьевич", "Георгиевич", "Германович", "Глебович", "Григорьевич", "Давидович", "Даниилович", "Денисович",
    "Дмитриевич", "Евгеньевич", "Егорович", "Елизарович", "Ефимович", "Захарович", "Иванович", "Игнатьевич", "Игоревич", "Ильич",
    "Иннокентьевич", "Иосифович", "Кириллович", "Климович", "Константинович", "Корнеевич", "Кузьмич", "Львович", "Леонидович", "Лукич",
    "Макарович", "Максимович", "Маратович", "Маркович", "Матвеевич", "Миронович", "Михайлович", "Назарович", "Никитич", "Николаевич",
    "Олегович", "Павлович", "Петрович", "Платонович", "Прохорович", "Родионович", "Романович", "Ростиславович", "Русланович", "Савельевич",
    "Саввич", "Семёнович", "Сергеевич", "Станиславович", "Степанович", "Тарасович", "Тимофеевич", "Тимурович", "Тихонович", "Трофимович",
    "Фёдорович", "Феликсович", "Филиппович", "Фомич", "Эдуардович", "Эльдарович", "Эмильевич", "Эрикович", "Юлианович", "Юрьевич",
    "Яковлевич", "Янович", "Ярославович", "Альбертович", "Викентьевич", "Демьянович", "Мирославович", "Святославович", "Осипович", "Спартакович",
]

FEMALE_FATHER_NAMES = [
    "Александровна", "Алексеевна", "Анатольевна", "Андреевна", "Антоновна", "Аркадьевна", "Арсеньевна", "Артёмовна", "Артуровна", "Богдановна",
    "Борисовна", "Вадимовна", "Валентиновна", "Валерьевна", "Васильевна", "Вениаминовна", "Викторовна", "Витальевна", "Владимировна", "Владиславовна",
    "Всеволодовна", "Вячеславовна", "Геннадьевна", "Георгиевна", "Германовна", "Глебовна", "Григорьевна", "Давидовна", "Данииловна", "Денисовна",
    "Дмитриевна", "Евгеньевна", "Егоровна", "Елизаровна", "Ефимовна", "Захаровна", "Ивановна", "Игнатьевна", "Игоревна", "Ильинична",
    "Иннокентьевна", "Иосифовна", "Кирилловна", "Климовна", "Константиновна", "Корнеевна", "Кузьминична", "Львовна", "Леонидовна", "Лукинична",
    "Макаровна", "Максимовна", "Маратовна", "Марковна", "Матвеевна", "Мироновна", "Михайловна", "Назаровна", "Никитична", "Николаевна",
    "Олеговна", "Павловна", "Петровна", "Платоновна", "Прохоровна", "Родионовна", "Романовна", "Ростиславовна", "Руслановна", "Савельевна",
    "Саввична", "Семёновна", "Сергеевна", "Станиславовна", "Степановна", "Тарасовна", "Тимофеевна", "Тимуровна", "Тихоновна", "Трофимовна",
    "Фёдоровна", "Феликсовна", "Филипповна", "Фоминична", "Эдуардовна", "Эльдаровна", "Эмильевна", "Эриковна", "Юлиановна", "Юрьевна",
    "Яковлевна", "Яновна", "Ярославовна", "Альбертовна", "Викентьевна", "Демьяновна", "Мирославовна", "Святославовна", "Осиповна", "Спартаковна",
]

EMAIL_DOMAINS = [
    "gmail.com", "mail.by", "yandex.by", "tut.by", "bk.ru",
    "inbox.ru", "outlook.com", "icloud.com", "rambler.ru",
]

MOBILE_PREFIXES = ["+37529", "+37533", "+37544", "+37525"]
PASSPORT_SERIES = ["MP", "MC", "KH", "BM", "AB", "HB", "KB", "PP"]
REGION_CODES = ["A", "B", "C", "E", "H", "K", "M"]
CITIZENSHIP_CODE = "PB"

RESERVED_EMAILS = {
    "ivan.ivanov@mail.by", "anna.petrova@gmail.com", "pavel.sidorov@yandex.by",
    "e.kozlova@bank.by", "d.novikov@bank.by", "alexey@gmail.com",
}
RESERVED_PHONES = {
    "+375291112233", "+375447654321", "+375339998877",
    "+375172001010", "+375172001011", "+375251234567",
}
RESERVED_PASSPORTS = {"MP1234567", "MC7654321", "KH1122334"}
RESERVED_PERSONALS = {"3120495A001PB1", "4030998A002PB3", "3200101A003PB7"}

PAYMENT_DESCRIPTIONS = [
    "Оплата в магазине Евроопт", "Покупка в ТЦ Корона", "Оплата мобильной связи МТС",
    "Оплата связи A1", "Коммунальные платежи ЕРИП", "Интернет и ТВ Белтелеком",
    "Оплата топлива на АЗС Белнефтехим", "Аптека Планета Здоровья", "Заказ продуктов Яндекс Еда",
    "Покупка на Wildberries", "Заказ на маркетплейсе Ozon", "Поездка в Яндекс Go",
    "Оплата в кафе", "Магазин Соседи", "Магазин Остров чистоты",
    "Строительный гипермаркет ОМА", "Медицинский центр ЛОДЭ", "Оплата электроэнергии",
    "Оплата детского сада ЕРИП", "Покупка билетов на поезд БЖД",
]

DEPOSIT_DESCRIPTIONS = [
    "Зачисление заработной платы", "Пополнение через систему ЕРИП", "Внесение наличных через инфокиоск",
    "Перевод из стороннего банка", "Возврат денежных средств за покупку", "Зачисление премии",
    "Пополнение счёта через кассу", "Зачисление аванса", "Выплата по больничному листу",
    "Пенсионное начисление",
]

TRANSFER_DESCRIPTIONS = [
    "Личный перевод по реквизитам", "Перевод знакомому", "Возврат долга",
    "Семейный перевод", "Оплата аренды жилья", "Перевод за совместную покупку",
    "Перевод на расходы", "Подарок ко дню рождения",
]

WITHDRAWAL_DESCRIPTIONS = [
    "Снятие наличных в банкомате", "Выдача наличных в отделении банка",
    "Снятие наличных в банкомате партнёра",
]

TRANSLIT_MAP = {
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh",
    "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o",
    "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts",
    "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
}

PERSONAL_CHAR_WEIGHTS = {str(d): d for d in range(10)}
for idx, ch in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXYZ", start=10):
    PERSONAL_CHAR_WEIGHTS[ch] = idx


def transliterate(text: str) -> str:
    result = []
    for ch in text.lower():
        if ch in TRANSLIT_MAP:
            result.append(TRANSLIT_MAP[ch])
    return "".join(result)


def compute_personal_checksum(prefix13: str) -> str:
    weights = (7, 3, 1)
    total = sum(PERSONAL_CHAR_WEIGHTS[ch] * weights[idx % 3] for idx, ch in enumerate(prefix13))
    return str(total % 10)


def compute_belarus_iban(bban_code: str, account_digits16: str) -> str:
    bban = f"BNKB{bban_code}{account_digits16}"
    rearranged = bban + "BY00"
    numeric = "".join(ch if ch.isdigit() else str(ord(ch) - 55) for ch in rearranged)
    check_digits = 98 - (int(numeric) % 97)
    return f"BY{check_digits:02d}{bban}"


def validate_iban_mod97(iban: str) -> bool:
    rearranged = iban[4:] + iban[:4]
    numeric = "".join(ch if ch.isdigit() else str(ord(ch) - 55) for ch in rearranged)
    return int(numeric) % 97 == 1


def complete_luhn_pan(prefix15: str) -> str:
    digits = [int(c) for c in prefix15]
    total = 0
    for idx, d in enumerate(reversed(digits)):
        if idx % 2 == 0:
            doubled = d * 2
            total += doubled - 9 if doubled > 9 else doubled
        else:
            total += d
    check = (10 - (total % 10)) % 10
    return f"{prefix15}{check}"


def validate_luhn(pan: str) -> bool:
    digits = [int(c) for c in pan]
    checksum = 0
    parity = len(digits) % 2
    for idx, d in enumerate(digits):
        if idx % 2 == parity:
            d *= 2
            if d > 9:
                d -= 9
        checksum += d
    return checksum % 10 == 0


def random_date(rng: random.Random, start_date: datetime.date, end_date: datetime.date) -> datetime.date:
    delta = (end_date - start_date).days
    return start_date + datetime.timedelta(days=rng.randint(0, delta))


def add_years_safe(src: datetime.date, years: int) -> datetime.date:
    try:
        return src.replace(year=src.year + years)
    except ValueError:
        return src.replace(month=2, day=28, year=src.year + years)


def generate_dataset(seed: int, today: datetime.date):
    rng = random.Random(seed)

    genders = (["M"] * 6000) + (["F"] * 4000)
    rng.shuffle(genders)

    statuses = (["ACTIVE"] * 9600) + (["FROZEN"] * 150) + (["BLOCKED"] * 150) + (["PENDING"] * 100)
    rng.shuffle(statuses)

    used_emails = set(RESERVED_EMAILS)
    used_phones = set(RESERVED_PHONES)
    used_passports = set(RESERVED_PASSPORTS)
    used_personals = set(RESERVED_PERSONALS)

    birth_start = datetime.date(1955, 1, 1)
    birth_end = datetime.date(2006, 12, 31)
    issue_max = min(datetime.date(2026, 6, 1), today - datetime.timedelta(days=1))

    clients = []
    for ref in range(1, 10001):
        gender = genders[ref - 1]
        status = statuses[ref - 1]
        if gender == "M":
            first_name = rng.choice(MALE_FIRST_NAMES)
            last_name = rng.choice(MALE_LAST_NAMES)
            father_name = rng.choice(MALE_FATHER_NAMES)
        else:
            first_name = rng.choice(FEMALE_FIRST_NAMES)
            last_name = rng.choice(FEMALE_LAST_NAMES)
            father_name = rng.choice(FEMALE_FATHER_NAMES)

        birth_date = random_date(rng, birth_start, birth_end)
        min_issue = max(datetime.date(2018, 1, 1), add_years_safe(birth_date, 14))
        if min_issue >= issue_max:
            issue_date = issue_max - datetime.timedelta(days=30)
        else:
            issue_date = random_date(rng, min_issue, issue_max)
        expiry_date = add_years_safe(issue_date, 10)
        if expiry_date <= today:
            expiry_date = today + datetime.timedelta(days=rng.randint(365, 3650))

        base_email_user = f"{transliterate(last_name)}.{transliterate(first_name)}"
        while True:
            digits4 = rng.randint(1000, 9999)
            domain = rng.choice(EMAIL_DOMAINS)
            email = f"{base_email_user}{digits4}@{domain}"
            if email not in used_emails:
                used_emails.add(email)
                break

        while True:
            phone = f"{rng.choice(MOBILE_PREFIXES)}{rng.randint(1000000, 9999999):07d}"
            if phone not in used_phones:
                used_phones.add(phone)
                break

        while True:
            passport_no = f"{rng.choice(PASSPORT_SERIES)}{rng.randint(1000000, 9999999):07d}"
            if passport_no not in used_passports:
                used_passports.add(passport_no)
                break

        century_digit = ("3" if gender == "M" else "4") if birth_date.year < 2000 else ("5" if gender == "M" else "6")
        ddmmyy = birth_date.strftime("%d%m%y")
        while True:
            prefix13 = f"{century_digit}{ddmmyy}{rng.choice(REGION_CODES)}{rng.randint(1, 999):03d}{CITIZENSHIP_CODE}"
            personal_no = prefix13 + compute_personal_checksum(prefix13)
            if personal_no not in used_personals:
                used_personals.add(personal_no)
                break

        reg_days_ago = rng.randint(96, 730)

        clients.append({
            "ref": ref,
            "firstName": first_name,
            "lastName": last_name,
            "fatherName": father_name,
            "birthDate": birth_date.isoformat(),
            "gender": gender,
            "email": email,
            "password": email.split("@", 1)[0],
            "phone": phone,
            "status": status,
            "passportNumber": passport_no,
            "personalNumber": personal_no,
            "issueDate": issue_date.isoformat(),
            "expiryDate": expiry_date.isoformat(),
            "registeredDaysAgo": reg_days_ago,
        })

    non_pending_clients = [c for c in clients if c["status"] != "PENDING"]
    assert len(non_pending_clients) == 9900

    # Target: 16,000 accounts = 10,400 CURRENT + 3,000 SAVINGS + 1,300 DEPOSIT + 1,300 CREDIT
    extra_slots = 16000 - len(non_pending_clients)
    account_types = (["CURRENT"] * 10400) + (["SAVINGS"] * 3000) + (["DEPOSIT"] * 1300) + (["CREDIT"] * 1300)
    rng.shuffle(account_types)

    # First 9,900 slots assign one primary account per non-pending client (preferring CURRENT/SAVINGS/CREDIT first)
    primary_types = []
    secondary_types = []
    for t in account_types:
        if len(primary_types) < len(non_pending_clients):
            primary_types.append(t)
        else:
            secondary_types.append(t)

    account_owner_list = list(non_pending_clients)
    rng.shuffle(account_owner_list)
    owner_assignments = list(zip(account_owner_list, primary_types))

    extra_owners = rng.choices(non_pending_clients, k=extra_slots)
    owner_assignments.extend(zip(extra_owners, secondary_types))

    # Track 200 CLOSED accounts exclusively on CURRENT accounts
    current_indices = [idx for idx, (_, t) in enumerate(owner_assignments) if t == "CURRENT"]
    closed_acc_indices = set(rng.sample(current_indices, 200))
    remaining_indices = [idx for idx in range(16000) if idx not in closed_acc_indices]
    frozen_acc_indices = set(rng.sample(remaining_indices, 220))
    remaining_indices = [idx for idx in remaining_indices if idx not in frozen_acc_indices]
    blocked_acc_indices = set(rng.sample(remaining_indices, 180))

    used_ibans = set()
    accounts = []
    savings_rates = {"BYN": 5.0, "USD": 3.5, "EUR": 3.0}
    credit_rates = [13.9, 14.9, 15.9, 16.9, 17.9, 18.9]

    for idx, (owner, acc_type) in enumerate(owner_assignments):
        ref = idx + 1
        if acc_type == "DEPOSIT":
            currency = "BYN"
        else:
            roll = rng.random()
            if roll < 0.72:
                currency = "BYN"
            elif roll < 0.90:
                currency = "USD"
            else:
                currency = "EUR"

        if idx in closed_acc_indices:
            acc_status = "CLOSED"
        elif idx in frozen_acc_indices:
            acc_status = "FROZEN"
        elif idx in blocked_acc_indices:
            acc_status = "BLOCKED"
        else:
            acc_status = "ACTIVE"

        bban_code = "2412" if acc_type == "CREDIT" else ("3404" if acc_type == "SAVINGS" else ("3414" if acc_type == "DEPOSIT" else "3014"))
        while True:
            digits16 = f"{rng.randint(1, 9)}{rng.randint(0, 999999999999999):015d}"
            iban = compute_belarus_iban(bban_code, digits16)
            if iban not in used_ibans:
                used_ibans.add(iban)
                break

        overdraft_limit = 0.0
        annual_rate = 0.0
        product_code = None

        if acc_type == "CREDIT":
            if currency == "BYN":
                overdraft_limit = float(rng.choice([1500, 2000, 3000, 5000, 7500, 10000, 15000]))
            else:
                overdraft_limit = float(rng.choice([500, 1000, 2000, 3000, 5000]))
            annual_rate = rng.choice(credit_rates)
        elif acc_type == "SAVINGS":
            product_code = f"SAV_{currency}"
            annual_rate = savings_rates[currency]
        elif acc_type == "DEPOSIT":
            product_code = "DEP_BYN_6"
            annual_rate = 10.0

        if currency == "BYN":
            op_limit = float(rng.choice([1000, 2000, 3000, 5000, 10000, 25000]))
            daily_limit = float(op_limit * rng.choice([2, 3, 4, 5]))
        else:
            op_limit = float(rng.choice([500, 1000, 2000, 5000, 10000]))
            daily_limit = float(op_limit * rng.choice([2, 3, 5]))

        opened_days_ago = rng.randint(92, min(365, owner["registeredDaysAgo"]))

        acc = {
            "ref": ref,
            "clientRef": owner["ref"],
            "number": iban,
            "currency": currency,
            "type": acc_type,
            "status": acc_status,
            "overdraftLimit": overdraft_limit,
            "annualRate": annual_rate,
            "dailyLimit": daily_limit,
            "operationLimit": op_limit,
            "openedDaysAgo": opened_days_ago,
        }
        if product_code is not None:
            acc["productCode"] = product_code
        accounts.append(acc)

    # Target: 9,000 BankCards attached to CURRENT and CREDIT accounts
    client_by_ref = {c["ref"]: c for c in clients}
    eligible_card_accounts = [a for a in accounts if a["type"] in ("CURRENT", "CREDIT") and a["status"] != "CLOSED"]
    closed_card_accounts = [a for a in accounts if a["status"] == "CLOSED"]

    card_account_pool = rng.sample(eligible_card_accounts, min(8850, len(eligible_card_accounts)))
    while len(card_account_pool) < 8850:
        card_account_pool.append(rng.choice(eligible_card_accounts))
    closed_pool = rng.sample(closed_card_accounts, min(150, len(closed_card_accounts)))
    while len(closed_pool) < 150:
        closed_pool.append(rng.choice(eligible_card_accounts))

    card_target_accounts = card_account_pool + closed_pool
    assert len(card_target_accounts) == 9000

    card_statuses_active_pool = (["ACTIVE"] * 8300) + (["FROZEN"] * 250) + (["BLOCKED"] * 200) + (["EXPIRED"] * 100)
    rng.shuffle(card_statuses_active_pool)
    all_card_statuses = card_statuses_active_pool + (["CLOSED"] * 150)

    card_type_pool = (["CLASSIC"] * 5400) + (["GOLD"] * 2700) + (["PLATINUM"] * 900)
    rng.shuffle(card_type_pool)

    payment_systems = ["VISA", "MASTERCARD", "BELKART", "MIR"]
    used_pans = set()
    cards = []
    cards_by_acc_ref = {}

    for idx, acc in enumerate(card_target_accounts):
        ref = idx + 1
        card_status = all_card_statuses[idx]
        card_type = card_type_pool[idx]
        pay_sys = rng.choices(payment_systems, weights=[40, 30, 20, 10], k=1)[0]

        while True:
            if pay_sys == "VISA":
                p15 = f"4{rng.randint(10000, 99999)}{rng.randint(0, 999999999):09d}"
            elif pay_sys == "MASTERCARD":
                p15 = f"{rng.randint(51, 55)}{rng.randint(100, 999)}{rng.randint(0, 9999999999):010d}"
            elif pay_sys == "BELKART":
                p15 = f"9112{rng.randint(100, 999)}{rng.randint(0, 99999999):08d}"
            else:
                p15 = f"2200{rng.randint(100, 999)}{rng.randint(0, 99999999):08d}"
            pan = complete_luhn_pan(p15)
            if pan not in used_pans:
                used_pans.add(pan)
                break

        owner = client_by_ref[acc["clientRef"]]
        holder_raw = f"{transliterate(owner['firstName']).upper()} {transliterate(owner['lastName']).upper()}"
        holder_name = re.sub(r"[^A-Z ]", "", holder_raw)[:40].strip()

        while True:
            pin_num = rng.randint(100, 9999)
            pin = f"{pin_num:04d}"
            if pin not in ("0000", "1111", "1234", "4321", "9999"):
                break

        if card_status == "EXPIRED":
            issued_days_ago = rng.randint(1100, 1500)
            expiry_date = today - datetime.timedelta(days=rng.randint(5, 120))
        else:
            issued_days_ago = rng.randint(92, acc["openedDaysAgo"])
            expiry_date = today + datetime.timedelta(days=rng.randint(180, 1460))

        card_obj = {
            "ref": ref,
            "accountRef": acc["ref"],
            "cardType": card_type,
            "cardNumber": pan,
            "holderName": holder_name,
            "paymentSystem": pay_sys,
            "pin": pin,
            "status": card_status,
            "issuedDaysAgo": issued_days_ago,
            "expiryDate": expiry_date.isoformat(),
        }
        cards.append(card_obj)
        if card_status in ("ACTIVE", "FROZEN", "BLOCKED"):
            cards_by_acc_ref.setdefault(acc["ref"], []).append(ref)

    # Operations: 45,000 total, 10,000 with cardRef
    acc_by_ref = {a["ref"]: a for a in accounts}
    balances_cents = {a["ref"]: 0 for a in accounts}
    overdrafts_cents = {a["ref"]: int(round(a["overdraftLimit"] * 100)) for a in accounts}

    # Group non-deposit, non-closed accounts by currency for same-currency transfers and general activity
    open_non_deposit = [a for a in accounts if a["type"] != "DEPOSIT" and a["status"] != "CLOSED"]
    open_by_currency = {"BYN": [], "USD": [], "EUR": []}
    for a in open_non_deposit:
        open_by_currency[a["currency"]].append(a)

    savings_accounts = [a for a in accounts if a["type"] == "SAVINGS" and a["status"] != "CLOSED"]
    deposit_accounts = [a for a in accounts if a["type"] == "DEPOSIT"]
    closed_accounts = [a for a in accounts if a["status"] == "CLOSED"]
    carded_open_accounts = [a for a in open_non_deposit if a["ref"] in cards_by_acc_ref]

    raw_ops = []

    def append_op(op_type, from_ref, to_ref, cents, day, sec, desc, card_ref=None):
        if from_ref is not None:
            balances_cents[from_ref] -= cents
        if to_ref is not None:
            balances_cents[to_ref] += cents
        op = {
            "type": op_type,
            "amount": round(cents / 100.0, 2),
            "day": day,
            "sec": sec,
            "description": desc,
        }
        if from_ref is not None:
            op["fromRef"] = from_ref
        if to_ref is not None:
            op["toRef"] = to_ref
        if card_ref is not None:
            op["cardRef"] = card_ref
        raw_ops.append(op)

    # 1. Exact 1 initial DEPOSIT >= 500 BYN for each of 1,300 DEPOSIT accounts (spread across days 0..45)
    for idx, acc in enumerate(deposit_accounts):
        cents = rng.randint(50000, 1500000)
        day = rng.randint(0, 45)
        sec = rng.randint(32400, 68400)
        append_op("DEPOSIT", None, acc["ref"], cents, day, sec, "Первоначальный взнос по срочному вкладу")

    # 2. Pre-funded lifecycle for 200 CLOSED accounts: 1 DEPOSIT + 1 closing PAYMENT/WITHDRAWAL returning balance to 0
    for acc in closed_accounts:
        cents = rng.randint(25000, 300000)
        dep_day = rng.randint(1, 35)
        close_day = rng.randint(dep_day + 5, 85)
        append_op("DEPOSIT", None, acc["ref"], cents, dep_day, rng.randint(32400, 64800), rng.choice(DEPOSIT_DESCRIPTIONS))
        close_type = "PAYMENT" if rng.random() < 0.6 else "WITHDRAWAL"
        close_desc = rng.choice(PAYMENT_DESCRIPTIONS) if close_type == "PAYMENT" else rng.choice(WITHDRAWAL_DESCRIPTIONS)
        append_op(close_type, acc["ref"], None, cents, close_day, rng.randint(32400, 75600), close_desc)

    # 3. Ensure every open non-deposit account gets an initial funding deposit in early days so later payments/transfers succeed
    early_deposit_count = 0
    for acc in open_non_deposit:
        if acc["currency"] == "BYN":
            cents = rng.randint(150000, 950000)
        else:
            cents = rng.randint(50000, 450000)
        day = rng.randint(0, 15)
        sec = rng.randint(28800, 79200)
        append_op("DEPOSIT", None, acc["ref"], cents, day, sec, rng.choice(DEPOSIT_DESCRIPTIONS))
        early_deposit_count += 1

    # Current ops count: 1300 + 400 + 14500 = 16,200
    # 4. Generate 1,500 INTEREST operations across days 15..89 on SAVINGS accounts
    for _ in range(1500):
        acc = rng.choice(savings_accounts)
        cents = rng.randint(25, 12500)
        day = rng.randint(15, 89)
        sec = rng.randint(1800, 21600)
        append_op("INTEREST", None, acc["ref"], cents, day, sec, "Капитализация процентов по сберегательному счёту")

    # 5. Generate remaining DEPOSITs so total DEPOSIT = 14,000
    # Total DEPOSIT so far = 1300 + 200 + 14500 = 16,000? Wait: 14,500 open_non_deposit!
    # Check count: 9900 non-pending + 6100 = 16000; - 1300 DEPOSIT - 200 CLOSED = 14500 open_non_deposit!
    # Wait: if open_non_deposit has 14,500 accounts, doing 1 early DEPOSIT per account gives 14,500 + 1300 + 200 = 16,000 deposits!
    # We still have 45,000 - (1300 + 400 + 14500 + 1500) = 27,300 slots left for TRANSFER, PAYMENT, WITHDRAWAL (plus carded ops)!
    # That's awesome and ensures every open account has positive balance for operations across all 90 days!
    remaining_ops = 45000 - len(raw_ops)
    # Split remaining 27,300 into:
    # - 10,000 carded PAYMENT/WITHDRAWAL (gives exact 10,000 CardOperations!)
    # - 10,000 TRANSFER (strictly same currency)
    # - 7,300 non-card PAYMENT/WITHDRAWAL (~5,000 PAYMENT, ~2,300 WITHDRAWAL) or top-up DEPOSITs if needed
    # Total ops will be: 16,000 DEPOSIT + 1,500 INTEREST + 10,000 TRANSFER + ~13,000 PAYMENT + ~4,500 WITHDRAWAL = 45,000!

    card_ops_needed = 10000
    transfers_needed = 10000
    other_spend_needed = remaining_ops - card_ops_needed - transfers_needed
    assert other_spend_needed > 0

    def try_spend_amount(acc, min_cents, max_cents):
        avail = balances_cents[acc["ref"]] + overdrafts_cents[acc["ref"]]
        if avail < min_cents:
            return None
        cap = min(max_cents, avail // 2 if avail > min_cents * 2 else avail)
        if cap < min_cents:
            cap = avail
        return rng.randint(min_cents, cap)

    # Sort generated mid-period operations by day, EXCEPT we know deposits already ran on days 0..15.
    # Wait: if we generate remaining 27,300 ops on days 16..89, running balance at any day >= 16 is ALWAYS guaranteed valid
    # as long as every withdrawal/transfer happens after day 15!
    # Even better: also scatter ~1,500 of the early open_non_deposit deposits across days 0..15 (above), AND put some additional deposits on days 16..88?
    # Wait: to cover days 0..15 with PAYMENT/TRANSFER/WITHDRAWAL too so days 0..15 don't ONLY have DEPOSITs,
    # let's track chronological simulation OR assign half of open_non_deposit initial deposits on day 0..3,
    # then generate days 4..89 chronologically! Wait: let's think!
    # Look how clean a chronological day-by-day schedule (day 0..89) is:
    # - On day 0..2: initial deposits for most open accounts so they have funds from day 0!
    # - On day 0..89: ~500 ops/day across all types, strictly advancing day = 0..89!
    # Let's check: if we reset `raw_ops` and `balances_cents`? Wait — `deposit_accounts` only needed 1 DEPOSIT >= 500 BYN.
    # Doing day 0..2 initial deposits gives balances immediately, AND then we can generate day 0..89 mixed operations chronologically!

    # Reset and run chronologically so days 0..89 ALL have a realistic mix of DEPOSIT, PAYMENT, TRANSFER, WITHDRAWAL, INTEREST!
    raw_ops.clear()
    balances_cents = {a["ref"]: 0 for a in accounts}

    # Pre-plan closed account lifecycles: deposit day in 1..30, zero-out close day in 40..84
    closed_schedule = {}
    for acc in closed_accounts:
        c_cents = rng.randint(30000, 280000)
        d_day = rng.randint(0, 30)
        c_day = rng.randint(d_day + 10, 84)
        closed_schedule.setdefault(d_day, []).append(("DEP", acc, c_cents))
        closed_schedule.setdefault(c_day, []).append(("CLOSE", acc, c_cents))

    # Day 0: seed initial balances on 4,000 open accounts so transfers/payments can happen starting right on Day 0!
    # Remaining 10,500 open_non_deposit accounts get their initial salary/deposit across days 0..25!
    open_shuffled = list(open_non_deposit)
    rng.shuffle(open_shuffled)
    day0_seed_accounts = open_shuffled[:4000]
    later_seed_accounts = open_shuffled[4000:]

    funded_refs = set()
    for acc in day0_seed_accounts:
        cents = rng.randint(150000, 950000) if acc["currency"] == "BYN" else rng.randint(50000, 450000)
        append_op("DEPOSIT", None, acc["ref"], cents, 0, rng.randint(25200, 36000), rng.choice(DEPOSIT_DESCRIPTIONS))
        funded_refs.add(acc["ref"])

    later_by_day = {d: [] for d in range(1, 26)}
    for idx, acc in enumerate(later_seed_accounts):
        later_by_day[(idx % 25) + 1].append(acc)

    deposit_by_day = {d: [] for d in range(0, 65)}
    for idx, acc in enumerate(deposit_accounts):
        deposit_by_day[idx % 65].append(acc)

    # Fixed budgets to hit EXACT 45,000 total operations and 10,000 CardOperations:
    # Already added:
    #   day0_seed: 4,000 DEPOSIT
    #   later_seed: 10,500 DEPOSIT (total 14,500)
    #   deposit_accounts: 1,300 DEPOSIT (total 15,800)
    #   closed_accounts: 200 DEPOSIT + 200 PAYMENT/WITHDRAWAL (total 400)
    # Fixed total so far = 16,200 ops.
    # Remaining budget = 45,000 - 16,200 = 28,800 ops:
    #   - 1,500 INTEREST
    #   - 10,000 CARDED (PAYMENT ~7,500 / WITHDRAWAL ~2,500 -> exactly 10,000 CardOperations)
    #   - 10,000 TRANSFER (same currency)
    #   - 7,300 NON-CARD PAYMENT/WITHDRAWAL (~5,300 PAYMENT, ~2,000 WITHDRAWAL)
    budget = []
    budget.extend(["INTEREST"] * 1500)
    budget.extend(["CARD_PAYMENT"] * 7500)
    budget.extend(["CARD_WITHDRAWAL"] * 2500)
    budget.extend(["TRANSFER"] * 10000)
    budget.extend(["PAYMENT"] * 5300)
    budget.extend(["WITHDRAWAL"] * 2000)
    assert len(budget) == 28800
    rng.shuffle(budget)

    day_budgets = [budget[d * 320:(d + 1) * 320] for d in range(90)]
    assert sum(len(x) for x in day_budgets) == 28800

    carded_funded = []
    funded_by_currency = {"BYN": [], "USD": [], "EUR": []}
    for acc in day0_seed_accounts:
        funded_by_currency[acc["currency"]].append(acc)
        if acc["ref"] in cards_by_acc_ref:
            carded_funded.append(acc)

    for day in range(90):
        day_ops = []

        # Scheduled initial deposits for open accounts
        for acc in later_by_day.get(day, []):
            cents = rng.randint(150000, 950000) if acc["currency"] == "BYN" else rng.randint(50000, 450000)
            balances_cents[acc["ref"]] += cents
            day_ops.append(("DEPOSIT", None, acc["ref"], cents, rng.randint(21600, 28799), rng.choice(DEPOSIT_DESCRIPTIONS), None))
            funded_refs.add(acc["ref"])
            funded_by_currency[acc["currency"]].append(acc)
            if acc["ref"] in cards_by_acc_ref:
                carded_funded.append(acc)

        # Scheduled term deposits
        for acc in deposit_by_day.get(day, []):
            cents = rng.randint(50000, 1500000)
            balances_cents[acc["ref"]] += cents
            day_ops.append(("DEPOSIT", None, acc["ref"], cents, rng.randint(32400, 64800), "Первоначальный взнос по срочному вкладу", None))

        # Scheduled closed accounts lifecycle
        for kind, acc, cents in closed_schedule.get(day, []):
            if kind == "DEP":
                balances_cents[acc["ref"]] += cents
                day_ops.append(("DEPOSIT", None, acc["ref"], cents, rng.randint(32400, 50400), rng.choice(DEPOSIT_DESCRIPTIONS), None))
            else:
                balances_cents[acc["ref"]] -= cents
                close_type = "PAYMENT" if rng.random() < 0.6 else "WITHDRAWAL"
                close_desc = rng.choice(PAYMENT_DESCRIPTIONS) if close_type == "PAYMENT" else rng.choice(WITHDRAWAL_DESCRIPTIONS)
                day_ops.append((close_type, acc["ref"], None, cents, rng.randint(50401, 79200), close_desc, None))

        # Random operations for this day (executed after day's scheduled deposits so balance is available)
        for task in day_budgets[day]:
            sec = rng.randint(28800, 85500)
            if task == "INTEREST":
                acc = rng.choice(savings_accounts)
                cents = rng.randint(15, 12500)
                balances_cents[acc["ref"]] += cents
                day_ops.append(("INTEREST", None, acc["ref"], cents, rng.randint(1800, 21600), "Капитализация процентов по сберегательному счёту", None))
            elif task in ("CARD_PAYMENT", "CARD_WITHDRAWAL"):
                for _ in range(40):
                    acc = rng.choice(carded_funded)
                    min_c = 500 if acc["currency"] == "BYN" else 200
                    max_c = 45000 if acc["currency"] == "BYN" else 15000
                    cents = try_spend_amount(acc, min_c, max_c)
                    if cents is not None:
                        balances_cents[acc["ref"]] -= cents
                        card_ref = rng.choice(cards_by_acc_ref[acc["ref"]])
                        op_t = "PAYMENT" if task == "CARD_PAYMENT" else "WITHDRAWAL"
                        desc = rng.choice(PAYMENT_DESCRIPTIONS if op_t == "PAYMENT" else WITHDRAWAL_DESCRIPTIONS)
                        day_ops.append((op_t, acc["ref"], None, cents, sec, desc, card_ref))
                        break
                else:
                    raise RuntimeError("Could not find funded carded account for card operation")
            elif task in ("PAYMENT", "WITHDRAWAL"):
                for _ in range(40):
                    curr = rng.choices(["BYN", "USD", "EUR"], weights=[72, 18, 10], k=1)[0]
                    acc = rng.choice(funded_by_currency[curr])
                    min_c = 500 if curr == "BYN" else 200
                    max_c = 50000 if curr == "BYN" else 18000
                    cents = try_spend_amount(acc, min_c, max_c)
                    if cents is not None:
                        balances_cents[acc["ref"]] -= cents
                        desc = rng.choice(PAYMENT_DESCRIPTIONS if task == "PAYMENT" else WITHDRAWAL_DESCRIPTIONS)
                        day_ops.append((task, acc["ref"], None, cents, sec, desc, None))
                        break
                else:
                    raise RuntimeError("Could not find funded account for spend operation")
            elif task == "TRANSFER":
                for _ in range(40):
                    curr = rng.choices(["BYN", "USD", "EUR"], weights=[72, 18, 10], k=1)[0]
                    pool = funded_by_currency[curr]
                    if len(pool) < 2:
                        continue
                    src = rng.choice(pool)
                    min_c = 1000 if curr == "BYN" else 500
                    max_c = 60000 if curr == "BYN" else 20000
                    cents = try_spend_amount(src, min_c, max_c)
                    if cents is not None:
                        dst = rng.choice(pool)
                        if dst["ref"] == src["ref"]:
                            continue
                        balances_cents[src["ref"]] -= cents
                        balances_cents[dst["ref"]] += cents
                        day_ops.append(("TRANSFER", src["ref"], dst["ref"], cents, sec, rng.choice(TRANSFER_DESCRIPTIONS), None))
                        break
                else:
                    raise RuntimeError("Could not find accounts for transfer")

        day_ops.sort(key=lambda item: item[4])
        for op_type, from_ref, to_ref, cents, sec, desc, card_ref in day_ops:
            op = {
                "type": op_type,
                "amount": round(cents / 100.0, 2),
                "day": day,
                "sec": sec,
                "description": desc,
            }
            if from_ref is not None:
                op["fromRef"] = from_ref
            if to_ref is not None:
                op["toRef"] = to_ref
            if card_ref is not None:
                op["cardRef"] = card_ref
            raw_ops.append(op)

    return clients, accounts, cards, raw_ops


def verify_dataset(clients, accounts, cards, operations):
    assert len(clients) == 10000, f"Expected 10000 clients, got {len(clients)}"
    assert len(accounts) == 16000, f"Expected 16000 accounts, got {len(accounts)}"
    assert len(cards) == 9000, f"Expected 9000 cards, got {len(cards)}"
    assert len(operations) == 45000, f"Expected 45000 operations, got {len(operations)}"

    card_ops_count = sum(1 for o in operations if "cardRef" in o)
    assert card_ops_count == 10000, f"Expected 10000 cardOps, got {card_ops_count}"

    total_rows = len(clients) * 2 + len(accounts) + len(cards) + len(operations) + card_ops_count
    assert total_rows == 100000, f"Expected 100000 total DB rows, got {total_rows}"

    males = sum(1 for c in clients if c["gender"] == "M")
    females = sum(1 for c in clients if c["gender"] == "F")
    assert males == 6000 and females == 4000, f"Gender mismatch: M={males}, F={females}"

    assert len({c["email"] for c in clients}) == 10000
    assert len({c["phone"] for c in clients}) == 10000
    assert len({c["passportNumber"] for c in clients}) == 10000
    assert len({c["personalNumber"] for c in clients}) == 10000
    assert all(c["password"] == c["email"].split("@", 1)[0] for c in clients)
    assert all("example.invalid" not in c["email"] and "+1202555" not in c["phone"] and not c["passportNumber"].startswith("ZZ") for c in clients)

    assert len({a["number"] for a in accounts}) == 16000
    assert all("DEMO" not in a["number"] and validate_iban_mod97(a["number"]) for a in accounts)
    assert {a["type"] for a in accounts} == {"CURRENT", "SAVINGS", "DEPOSIT", "CREDIT"}
    assert {a["currency"] for a in accounts} == {"BYN", "USD", "EUR"}

    assert len({k["cardNumber"] for k in cards}) == 9000
    assert all(validate_luhn(k["cardNumber"]) for k in cards)
    assert {k["cardType"] for k in cards} == {"CLASSIC", "GOLD", "PLATINUM"}
    assert {k["paymentSystem"] for k in cards} == {"VISA", "MASTERCARD", "BELKART", "MIR"}

    acc_map = {a["ref"]: a for a in accounts}
    bal_cents = {a["ref"]: 0 for a in accounts}
    over_cents = {a["ref"]: int(round(a["overdraftLimit"] * 100)) for a in accounts}
    prev_day = -1
    days_seen = set()
    op_types = set()

    for o in operations:
        assert 0 <= o["day"] <= 89 and o["day"] >= prev_day
        prev_day = o["day"]
        days_seen.add(o["day"])
        op_types.add(o["type"])
        cents = int(round(o["amount"] * 100))
        assert cents > 0
        if "fromRef" in o:
            bal_cents[o["fromRef"]] -= cents
            assert bal_cents[o["fromRef"]] >= -over_cents[o["fromRef"]], f"Overdrawn {o}"
        if "toRef" in o:
            bal_cents[o["toRef"]] += cents
        if o["type"] == "TRANSFER":
            assert acc_map[o["fromRef"]]["currency"] == acc_map[o["toRef"]]["currency"]

    assert len(days_seen) == 90, f"Expected all 90 days covered, got {len(days_seen)}"
    assert op_types == {"DEPOSIT", "PAYMENT", "TRANSFER", "WITHDRAWAL", "INTEREST"}
    for a in accounts:
        if a["status"] == "CLOSED":
            assert bal_cents[a["ref"]] == 0, f"CLOSED account {a['ref']} non-zero balance {bal_cents[a['ref']]}"


def write_json(output_path: Path, clients, accounts, cards, operations):
    output_path.parent.mkdir(parents=True, exist_ok=True)
    sections = [
        ("clients", clients),
        ("accounts", accounts),
        ("cards", cards),
        ("operations", operations),
    ]
    with output_path.open("w", encoding="utf-8", newline="\n") as fh:
        fh.write('{"format":"demo-bank-v2"')
        for name, items in sections:
            fh.write(f',"{name}":[\n')
            last_idx = len(items) - 1
            for idx, item in enumerate(items):
                line = json.dumps(item, ensure_ascii=False, separators=(",", ":"))
                fh.write(line + (",\n" if idx < last_idx else "\n"))
            fh.write("]")
        fh.write("}\n")


def main():
    default_out = Path(__file__).resolve().parent.parent / "Материалы" / "Демонстрационные клиенты и операции.json"
    parser = argparse.ArgumentParser(description="Generate 100,000 realistic banking records for JSON import.")
    parser.add_argument("--output", type=Path, default=default_out)
    parser.add_argument("--seed", type=int, default=20260416)
    args = parser.parse_args()

    today = datetime.date.today()
    clients, accounts, cards, operations = generate_dataset(args.seed, today)
    verify_dataset(clients, accounts, cards, operations)
    write_json(args.output, clients, accounts, cards, operations)

    size_mb = os.path.getsize(args.output) / (1024 * 1024)
    assert size_mb < 28.0, f"File too large: {size_mb:.2f} MB"
    card_ops = sum(1 for o in operations if "cardRef" in o)
    print(
        f"Generated {args.output} ({size_mb:.2f} MB): "
        f"BankUsers={len(clients)}, UserPassports={len(clients)}, BankAccounts={len(accounts)}, "
        f"BankCards={len(cards)}, Operations={len(operations)}, CardOperations={card_ops}, "
        f"TotalRows={len(clients)*2 + len(accounts) + len(cards) + len(operations) + card_ops}"
    )


if __name__ == "__main__":
    main()
