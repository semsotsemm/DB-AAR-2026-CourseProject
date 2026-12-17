import { labels, nav } from './public/catalog.js';

export const products = {
  cards: {
    navLabel: 'Карты',
    title: 'Дебетовые карты',
    subtitle: 'Для покупок и переводов',
    description: 'Карта привязана к текущему счёту. Остаток и историю покупок можно посмотреть в личном кабинете.',
    targetTab: 'cards',
    faqItems: [
      {
        question: 'Как получить карту?',
        answer: 'Зарегистрируйтесь и дождитесь проверки паспортных данных. После открытия счёта выберите оформление и отправьте заявку в разделе «Карты».'
      },
      {
        question: 'Где посмотреть срок действия?',
        answer: 'В разделе «Карты» указаны платёжная система, последние цифры номера и срок действия каждой карты.'
      },
      {
        question: 'Как заблокировать карту?',
        answer: 'Обратитесь к менеджеру банка. Он изменит статус карты и укажет причину блокировки.'
      }
    ],
    highlights: [
      { icon: 'wallet', title: 'Счёт карты', description: 'Проверяйте остаток и валюту счёта перед оплатой.' },
      { icon: 'credit-card', title: 'Реквизиты', description: 'Сверяйте карту по последним четырём цифрам и сроку действия.' },
      { icon: 'lock-keyhole', title: 'Блокировка', description: 'При потере карты сразу обратитесь к менеджеру.' }
    ]
  },
  savings: {
    navLabel: 'Вклады',
    title: 'Вклады и счета',
    subtitle: 'Проценты на остаток',
    description: 'Сравните условия сберегательного счёта и срочного вклада. Актуальные ставки доступны в кабинете в разделе «Счета».',
    targetTab: 'accounts',
    faqItems: [
      {
        question: 'Сберегательный счёт',
        answer: 'Ставка может меняться. Для каждого дня банк применяет ставку, которая действовала в этот день.'
      },
      {
        question: 'Срочный вклад',
        answer: 'При открытии фиксируются условия тарифа. Для первого взноса действует минимальная сумма. Срок вклада отсчитывается с даты пополнения.'
      },
      {
        question: 'Как открыть вклад?',
        answer: 'В разделе «Счета» подайте заявку на выбранный тариф. После открытия пополните счёт.'
      }
    ],
    highlights: [
      { icon: 'trending-up', title: 'Гибкая ставка', description: 'На сберегательном счёте доход зависит от ставки за каждый день.' },
      { icon: 'calendar-days', title: 'Фиксированный срок', description: 'Условия вклада сохраняются на весь срок договора.' },
      { icon: 'coins', title: 'Первый взнос', description: 'Сравните минимальные суммы и валюты в списке тарифов.' }
    ]
  },
  credit: {
    navLabel: 'Кредиты',
    title: 'Кредитный счёт',
    subtitle: 'Покупки в пределах лимита',
    description: 'Если на счёте не хватает собственных средств, можно воспользоваться согласованным с банком лимитом.',
    targetTab: 'accounts',
    faqItems: [
      {
        question: 'Как узнать сумму долга?',
        answer: 'Откройте кредитный счёт в разделе «Счета». В реквизитах видны размер задолженности и срок погашения.'
      },
      {
        question: 'Как вернуть деньги?',
        answer: 'Пополните счёт переводом или через кассу. Для полного погашения остаток должен стать нулевым или положительным.'
      },
      {
        question: 'Кто устанавливает лимит?',
        answer: 'Сотрудник банка указывает доступную сумму при открытии кредитного счёта.'
      }
    ],
    highlights: [
      { icon: 'wallet', title: 'Доступный лимит', description: 'После расходования своих средств можно использовать деньги банка.' },
      { icon: 'calendar-clock', title: 'Срок погашения', description: 'Дата возврата появится в реквизитах счёта, когда возникнет долг.' },
      { icon: 'banknote', title: 'Пополнение', description: 'Погашайте долг частями переводом на кредитный счёт или через кассу.' }
    ]
  },
  transfers: {
    navLabel: 'Переводы',
    title: 'Переводы и платежи',
    subtitle: 'По телефону или счёту',
    description: 'Отправляйте деньги клиентам банка и оплачивайте услуги. Все операции сохраняются в выписке.',
    targetTab: 'operations',
    faqItems: [
      {
        question: 'Перевод по телефону',
        answer: 'Укажите номер телефона получателя, сумму и назначение. Банк найдёт счёт получателя в нужной валюте.'
      },
      {
        question: 'Перевод по номеру счёта',
        answer: 'Выберите счёт списания и введите IBAN получателя. Перед отправкой сверьте номер и сумму.'
      },
      {
        question: 'Где найти выписку?',
        answer: 'В разделе «Счета» выберите период выписки. Результат можно посмотреть в браузере или скачать в формате JSON.'
      }
    ],
    highlights: [
      { icon: 'smartphone', title: 'По телефону', description: 'Введите номер получателя, если он тоже клиент банка.' },
      { icon: 'landmark', title: 'По счёту', description: 'Укажите IBAN, чтобы отправить деньги на конкретный счёт.' },
      { icon: 'receipt', title: 'Оплата услуг', description: 'Укажите сумму и назначение платежа. Запись останется в истории.' }
    ]
  }
};

export class PageRenderer {
  static HELP_FAQ_ITEMS = [
    {
      question: 'Как начать пользоваться банком?',
      answer: 'Заполните анкету в разделе «Стать клиентом». После подтверждения анкеты сотрудником банка войдите по почте и паролю. Для открытия счёта отправьте заявку в разделе «Счета».'
    },
    {
      question: 'Почему перевод отклонён?',
      answer: 'Проверьте статус счёта, валюту, сумму и доступный лимит. Причина отказа отображается под формой перевода.'
    },
    {
      question: 'Как сменить пользователя?',
      answer: 'Нажмите «Выйти» в кабинете и войдите с другой учётной записью. Неактивный сеанс завершается через 12 минут.'
    }
  ];

  constructor({
    productCatalog = products,
    roleLabels = labels,
    navigation = nav
  } = {}) {
    this.productCatalog = productCatalog;
    this.productEntries = Object.entries(productCatalog);
    this.roleLabels = roleLabels;
    this.navigation = navigation;
  }

  renderIcon(iconName) {
    return `<i aria-hidden="true" style="--icon:url('/vendor/icons/${iconName}.svg')"></i>`;
  }

  renderLogo(href = '/') {
    return `<a class="brand" href="${href}"><img src="/integral.svg" width="38" height="38" alt="">Интеграл</a>`;
  }

  renderFaq(items) {
    return items
      .map(({ question, answer }) => `<details><summary>${question}${this.renderIcon('plus')}</summary><p>${answer}</p></details>`)
      .join('');
  }

  renderProductTile([key, product], index) {
    return `<a class="tile" href="/${key}"><span class="art a${index}"></span><strong>${product.title}</strong><small>${product.subtitle}</small>${this.renderIcon('arrow-up-right')}</a>`;
  }

  renderProductHighlights(highlights) {
    const cards = highlights
      .map(({ icon, title, description }) => `<section>${this.renderIcon(icon)}<h3>${title}</h3><p>${description}</p></section>`)
      .join('');
    return `<div class="benefits">${cards}</div>`;
  }

  resolveCabinetLink(session, targetTab) {
    if (!session) return '/register';
    return session.role === 'client' ? `/bank/${targetTab}` : '/bank';
  }

  renderHomePage(session) {
    const tilesHtml = this.productEntries.map((entry, index) => this.renderProductTile(entry, index)).join('');
    return `<section class="hero"><div><h1>Банк на<br>каждый день</h1>
<p>Платите картой, переводите деньги<br>и получайте проценты на остаток</p>
<a class="primary" href="${this.resolveCabinetLink(session, 'overview')}">${session ? 'Личный кабинет' : 'Стать клиентом'}${this.renderIcon('arrow-right')}</a></div></section>
<section class="block"><h2>Продукты банка</h2><div class="tiles">${tilesHtml}</div></section>
<section class="block preview"><div><h2>Куда уходят деньги?</h2><p>Сравните платежи, переводы и пополнения. Нажмите на категории под графиком, чтобы оставить только нужные.</p><a class="primary" href="${session ? '/bank' : '/login'}">Мои операции ${this.renderIcon('arrow-up-right')}</a></div>
<div class="plot"><div class="line"><b>Операции за неделю</b><small>Пример · BYN</small></div><div id="graph"></div></div></section>`;
  }

  renderProductPage(productKey, product, session) {
    const artwork = productKey === 'cards'
      ? '<img class="cat-banner" src="/assets/cat.png" alt="Карта Интеграл с фотографией кота">'
      : `<span class="art a${this.productEntries.findIndex(([key]) => key === productKey)}"></span>`;

    return `<section class="detail"><div><h1>${product.title}</h1><p>${product.description}</p><a class="primary" href="${this.resolveCabinetLink(session, product.targetTab)}">${session ? 'В кабинет' : 'Стать клиентом'}${this.renderIcon('arrow-right')}</a></div>${artwork}</section>${this.renderProductHighlights(product.highlights)}<section class="questions product-faq"><h2>Частые вопросы</h2>${this.renderFaq(product.faqItems)}</section>`;
  }

  renderHelpPage() {
    const productLeadQuestions = this.productEntries.map(([, product]) => product.faqItems[0]);
    return `<section class="questions"><h1>Помощь</h1>${this.renderFaq([...PageRenderer.HELP_FAQ_ITEMS, ...productLeadQuestions])}</section>`;
  }

  renderLoginPage(isStaff) {
    const roleSelector = isStaff
      ? `<label>Кабинет<select name="role">${Object.entries(this.roleLabels).slice(1).map(([key, label]) => `<option value="${key}">${label}</option>`).join('')}</select></label>`
      : '<input type="hidden" name="role" value="client">';

    return `<section class="auth"><h1>${isStaff ? 'Вход для сотрудников' : 'Вход в банк'}</h1>
<form novalidate id="auth">
${roleSelector}
<label>${isStaff ? 'Логин' : 'Электронная почта'}<input name="login" autocomplete="username"></label><label>Пароль<input type="password" name="password" autocomplete="current-password"></label>
<button class="primary">Войти</button><output></output></form>
<a href="${isStaff ? '/login' : '/register'}">${isStaff ? 'Вход для клиентов' : 'Стать клиентом'}</a>${isStaff ? '' : '<a href="/employee">Вход для сотрудников</a>'}</section>`;
  }

  renderRegistrationPage() {
    return `<section class="signup">
<div class="line"><h1>Стать клиентом</h1><a href="/login">Уже есть аккаунт? <b>Войти</b></a></div>
<p>Заполните анкету по паспорту. Войти в банк можно после проверки данных сотрудником.</p>
<form novalidate id="auth">
<fieldset><legend>Личные данные</legend><div class="inputs">
<label>Фамилия<input name="last" autocomplete="family-name" placeholder="Иванов"></label>
<label>Имя<input name="first" autocomplete="given-name" placeholder="Иван"></label>
<label>Отчество<input name="father" autocomplete="additional-name" placeholder="Если есть"></label>
<label>Дата рождения<input type="date" name="birth" autocomplete="bday"></label>
<label>Пол<select name="gender"><option value="">Выберите</option><option value="M">Мужской</option><option value="F">Женский</option></select></label>
</div></fieldset>
<fieldset><legend>Паспорт</legend><div class="inputs">
<label>Страна выдачи<input name="country" value="BY" list="countries" placeholder="Код страны"><datalist id="countries"><option value="BY">Беларусь</option><option value="RU">Россия</option><option value="KZ">Казахстан</option><option value="PL">Польша</option></datalist></label>
<label>Номер паспорта<input name="passport" placeholder="MP1234567" autocapitalize="characters"></label>
<label>Личный номер<input name="personal" placeholder="3120495A001PB1" autocapitalize="characters"></label>
<label>Дата выдачи<input type="date" name="issued"></label>
<label>Действителен до<input type="date" name="expires"></label>
</div></fieldset>
<fieldset><legend>Контакты и пароль</legend><div class="inputs">
<label>Электронная почта<input type="email" name="email" autocomplete="email" placeholder="name@example.by"></label>
<label>Телефон<input type="tel" name="phone" autocomplete="tel" placeholder="+375291234567"></label>
<label>Пароль<span class="secret"><input type="password" name="password" autocomplete="new-password" placeholder="От 8 символов"><button type="button" aria-label="Показать пароль">${this.renderIcon('eye')}</button></span></label>
</div></fieldset>
<output role="status"></output><button type="submit" class="primary">Зарегистрироваться ${this.renderIcon('arrow-right')}</button>
</form></section>`;
  }

  renderBlockedClientPage() {
    return `<section class="blocked-notice"><article>
<h1>Ваш аккаунт был заблокирован</h1>
<p>Доступ к личному кабинету и банковским операциям ограничен. Для выяснения обстоятельств и вывода средств обратитесь в ближайшее отделение банка с паспортом.</p>
<button id="logout" class="primary">Выйти из аккаунта</button>
</article></section>`;
  }

  renderWorkspacePage(session, activeTab, pageTitle) {
    const navItemsHtml = this.navigation[session.role]
      .map((item) => `<a href="/bank/${item.id}" class="${item.id === activeTab ? 'active' : ''}">${this.renderIcon(item.icon)}${item.label}</a>`)
      .join('');

    return `<div class="workspace"><aside><b>${this.roleLabels[session.role]} · № ${session.id}</b><nav>${navItemsHtml}</nav></aside>
<section id="office" data-role="${session.role}" data-page="${activeTab}"><div class="line"><h1>${pageTitle}</h1></div><div id="content" aria-live="polite">Загрузка…</div></section></div><dialog><button class="dismiss" aria-label="Закрыть">${this.renderIcon('x')}</button><div id="form"></div></dialog>`;
  }

  renderDocumentLayout({ title, routeKey, includeChartLibrary, session, body, isBlockedClient = false }) {
    const isInternalStaff = Boolean(session && session.role !== 'client');
    const isCabinetRoute = routeKey === 'bank';
    const hideTopNav = isInternalStaff || isBlockedClient;
    const topLinksHtml = [...this.productEntries, ['help', { navLabel: 'Помощь' }]]
      .map(([key, item]) => `<a class="${key === routeKey ? 'selected' : ''}" href="/${key}">${item.navLabel}</a>`)
      .join('');

    return `<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="icon" href="/integral.svg"><title>${title} · Интеграл</title>
<script>document.documentElement.dataset.mode=localStorage.lugMode||'light'</script><link rel="stylesheet" href="/vendor/manrope/index.css"><link rel="stylesheet" href="/bank.css">
${includeChartLibrary ? '<script defer src="/vendor/chart/chart.umd.js"></script>' : ''}<script type="module" src="/main.js"></script></head>
<body><header><div class="wrap">${this.renderLogo(hideTopNav ? '/bank' : '/')}${hideTopNav ? '' : `<nav id="links">${topLinksHtml}</nav>`}
${hideTopNav ? '' : `<button id="menu" aria-label="Меню" aria-expanded="false">${this.renderIcon('menu')}</button>`}
${session && !isCabinetRoute && !hideTopNav ? '<a class="cabinet" href="/bank">Кабинет</a>' : ''}
<button id="theme" aria-label="Сменить тему">${this.renderIcon('moon')}${this.renderIcon('sun')}</button>
${isBlockedClient ? '' : session ? `<button id="logout">Выйти ${this.renderIcon('log-out')}</button>` : `<a class="enter" href="/login">Войти ${this.renderIcon('user-round')}</a>`}</div></header>
<main class="wrap">${body}</main></body></html>`;
  }

  render(urlPath, session) {
    const segments = urlPath.split('/');
    const routeKey = segments[1];
    const activeTab = segments[2] || 'overview';
    const product = Object.hasOwn(this.productCatalog, routeKey) ? this.productCatalog[routeKey] : null;
    const isCabinetRoute = routeKey === 'bank';

    let title = 'Банк на каждый день';
    let body;
    let isBlockedClient = false;
    let includeChartLibrary = !routeKey || isCabinetRoute;

    if (!routeKey) {
      body = this.renderHomePage(session);
    } else if (product) {
      title = product.title;
      body = this.renderProductPage(routeKey, product, session);
    } else if (routeKey === 'help') {
      title = 'Помощь';
      body = this.renderHelpPage();
    } else if (!isCabinetRoute) {
      title = routeKey === 'register' ? 'Регистрация' : 'Вход';
      body = routeKey === 'register'
        ? this.renderRegistrationPage()
        : this.renderLoginPage(routeKey === 'employee');
    } else if (session.role === 'client' && session.blocked) {
      isBlockedClient = true;
      includeChartLibrary = false;
      title = 'Аккаунт заблокирован';
      body = this.renderBlockedClientPage();
    } else {
      const currentNavItem = this.navigation[session.role]?.find((item) => item.id === activeTab);
      if (!currentNavItem) {
        return null;
      }
      title = currentNavItem.label;
      body = this.renderWorkspacePage(session, activeTab, title);
    }

    return this.renderDocumentLayout({
      title,
      routeKey,
      includeChartLibrary,
      session,
      body,
      isBlockedClient
    });
  }
}

export const defaultPageRenderer = new PageRenderer();

export function render(urlPath, session) {
  return defaultPageRenderer.render(urlPath, session);
}
