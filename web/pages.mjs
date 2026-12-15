import { labels, nav } from './public/catalog.js';

export const products = {
 cards:['Карты','Дебетовые карты','Для покупок и переводов','Карта привязана к текущему счёту. Остаток и историю покупок можно посмотреть в личном кабинете.',[
 ['Как получить карту?','Зарегистрируйтесь и дождитесь проверки паспортных данных. После открытия счёта выберите оформление и отправьте заявку в разделе «Карты».'],
 ['Где посмотреть срок действия?','В разделе «Карты» указаны платёжная система, последние цифры номера и срок действия каждой карты.'],
 ['Как заблокировать карту?','Обратитесь к менеджеру банка. Он изменит статус карты и укажет причину блокировки.']],'cards'],
 savings:['Вклады','Вклады и счета','Проценты на остаток','Сравните условия сберегательного счёта и срочного вклада. Актуальные ставки доступны в кабинете в разделе «Счета».',[
 ['Сберегательный счёт','Ставка может меняться. Для каждого дня банк применяет ставку, которая действовала в этот день.'],
 ['Срочный вклад','При открытии фиксируются условия тарифа. Для первого взноса действует минимальная сумма. Срок вклада отсчитывается с даты пополнения.'],
 ['Как открыть вклад?','В разделе «Счета» подайте заявку на выбранный тариф. После открытия пополните счёт.']],'accounts'],
 credit:['Кредиты','Кредитный счёт','Покупки в пределах лимита','Если на счёте не хватает собственных средств, можно воспользоваться согласованным с банком лимитом.',[
 ['Как узнать сумму долга?','Откройте кредитный счёт в разделе «Счета». В реквизитах видны размер задолженности и срок погашения.'],
 ['Как вернуть деньги?','Пополните счёт переводом или через кассу. Для полного погашения остаток должен стать нулевым или положительным.'],
 ['Кто устанавливает лимит?','Сотрудник банка указывает доступную сумму при открытии кредитного счёта.']],'accounts'],
 transfers:['Переводы','Переводы и платежи','По телефону или счёту','Отправляйте деньги клиентам банка и оплачивайте услуги. Все операции сохраняются в выписке.',[
 ['Перевод по телефону','Укажите номер телефона получателя, сумму и назначение. Банк найдёт счёт получателя в нужной валюте.'],
 ['Перевод по номеру счёта','Выберите счёт списания и введите IBAN получателя. Перед отправкой сверьте номер и сумму.'],
 ['Где найти выписку?','В разделе «Счета» выберите период выписки. Результат можно посмотреть в браузере или скачать в формате JSON.']],'operations']
};
const icon=n=>`<i aria-hidden="true" style="--icon:url('/vendor/icons/${n}.svg')"></i>`;
const logo=`<a class="brand" href="/"><img src="/integral.svg" width="38" height="38" alt="">Интеграл</a>`;
const list=Object.entries(products);
const highlights={
 cards:[['wallet','Счёт карты','Проверяйте остаток и валюту счёта перед оплатой.'],['credit-card','Реквизиты','Сверяйте карту по последним четырём цифрам и сроку действия.'],['lock-keyhole','Блокировка','При потере карты сразу обратитесь к менеджеру.']],
 savings:[['trending-up','Гибкая ставка','На сберегательном счёте доход зависит от ставки за каждый день.'],['calendar-days','Фиксированный срок','Условия вклада сохраняются на весь срок договора.'],['coins','Первый взнос','Сравните минимальные суммы и валюты в списке тарифов.']],
 credit:[['wallet','Доступный лимит','После расходования своих средств можно использовать деньги банка.'],['calendar-clock','Срок погашения','Дата возврата появится в реквизитах счёта, когда возникнет долг.'],['banknote','Пополнение','Погашайте долг частями переводом на кредитный счёт или через кассу.']],
 transfers:[['smartphone','По телефону','Введите номер получателя, если он тоже клиент банка.'],['landmark','По счёту','Укажите IBAN, чтобы отправить деньги на конкретный счёт.'],['receipt','Оплата услуг','Укажите сумму и назначение платежа. Запись останется в истории.']]
};
function benefits(key){
 return `<div class="benefits">${highlights[key].map(([i,n,t])=>`<section>${icon(i)}<h3>${n}</h3><p>${t}</p></section>`).join('')}</div>`;
}
const faq=items=>items.map(([q,a])=>`<details><summary>${q}${icon('plus')}</summary><p>${a}</p></details>`).join('');
const tile=([k,p],i)=>`<a class="tile" href="/${k}"><span class="art a${i}"></span><strong>${p[1]}</strong><small>${p[2]}</small>${icon('arrow-up-right')}</a>`;
const link=(s,tab)=>s?s.role==='client'?'/bank/'+tab:'/bank':'/register';
function home(s){return `<section class="hero"><div><h1>Банк на<br>каждый день</h1>
<p>Платите картой, переводите деньги<br>и получайте проценты на остаток</p>
<a class="primary" href="${link(s,'overview')}">${s?'Личный кабинет':'Стать клиентом'}${icon('arrow-right')}</a></div></section>
<section class="block"><h2>Продукты банка</h2><div class="tiles">${list.map(tile).join('')}</div></section>
<section class="block preview"><div><h2>Куда уходят деньги?</h2><p>Сравните платежи, переводы и пополнения. Нажмите на категории под графиком, чтобы оставить только нужные.</p><a class="primary" href="${s?'/bank':'/login'}">Мои операции ${icon('arrow-up-right')}</a></div>
<div class="plot"><div class="line"><b>Операции за неделю</b><small>Пример · BYN</small></div><div id="graph"></div></div></section>`}
function auth(reg,staff){
 if(reg)return registration();
 return `<section class="auth"><h1>${staff?'Вход для сотрудников':'Вход в банк'}</h1>
 <form novalidate id="auth">
 ${staff?'<label>Кабинет<select name="role">'+Object.entries(labels).slice(1).map(([k,v])=>`<option value="${k}">${v}</option>`).join('')+'</select></label>':'<input type="hidden" name="role" value="client">'}
 <label>${staff?'Логин':'Электронная почта'}<input name="login" autocomplete="username"></label><label>Пароль<input type="password" name="password" autocomplete="current-password"></label>
 <button class="primary">Войти</button><output></output></form>
 <a href="${staff?'/login':'/register'}">${staff?'Вход для клиентов':'Стать клиентом'}</a>${staff?'':'<a href="/employee">Вход для сотрудников</a>'}</section>`
}
function registration(){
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
 <label>Пароль<span class="secret"><input type="password" name="password" autocomplete="new-password" placeholder="От 8 символов"><button type="button" aria-label="Показать пароль">${icon('eye')}</button></span></label>
 </div></fieldset>
 <output role="status"></output><button type="submit" class="primary">Зарегистрироваться ${icon('arrow-right')}</button>
 </form></section>`
}
export function render(url,s){
 const key=url.split('/')[1], tab=url.split('/')[2]||'overview', p=Object.hasOwn(products,key)&&products[key];
 const bank=key==='bank', current=bank&&nav[s.role].find(t=>t[0]===tab);
 const internal=s&&s.role!=='client';
 let body, title='Банк на каждый день';
 if(!key) body=home(s);
 else if(p){
 title=p[1];body=`<section class="detail"><div><h1>${title}</h1><p>${p[3]}</p><a class="primary" href="${link(s,p[5])}">${s?'В кабинет':'Стать клиентом'}${icon('arrow-right')}</a></div>${key==="cards"?'<img class="cat-banner" src="/assets/cat.png" alt="Карта Интеграл с фотографией кота">':`<span class="art a${list.findIndex(([k])=>k===key)}"></span>`}</section>${benefits(key)}<section class="questions product-faq"><h2>Частые вопросы</h2>${faq(p[4])}</section>`;
 }else if(key==='help'){
 title='Помощь';body=`<section class="questions"><h1>Помощь</h1>${faq([['Как начать пользоваться банком?','Заполните анкету в разделе «Стать клиентом». После подтверждения анкеты сотрудником банка войдите по почте и паролю. Для открытия счёта отправьте заявку в разделе «Счета».'],['Почему перевод отклонён?','Проверьте статус счёта, валюту, сумму и доступный лимит. Причина отказа отображается под формой перевода.'],['Как сменить пользователя?','Нажмите «Выйти» в кабинете и войдите с другой учётной записью. Неактивный сеанс завершается через 12 минут.'],...list.map(([,v])=>v[4][0])])}</section>`
 }else if(!bank){title=key==='register'?'Регистрация':'Вход';body=auth(key==='register',key==='employee')}
 else{
 if(!current)return null;
 title=current[1];body=`<div class="workspace"><aside><b>${labels[s.role]} · № ${s.id}</b><nav>${nav[s.role].map(([k,n,i])=>`<a href="/bank/${k}" class="${k===tab?'active':''}">${icon(i)}${n}</a>`).join('')}</nav></aside>
 <section id="office" data-role="${s.role}" data-page="${tab}"><div class="line"><h1>${title}</h1></div><div id="content" aria-live="polite">Загрузка…</div></section></div><dialog><button class="dismiss" aria-label="Закрыть">${icon('x')}</button><div id="form"></div></dialog>`;
 }
 return `<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="icon" href="/integral.svg"><title>${title} · Интеграл</title>
 <script>document.documentElement.dataset.mode=localStorage.lugMode||'light'</script><link rel="stylesheet" href="/vendor/manrope/index.css"><link rel="stylesheet" href="/bank.css">
 ${!key||bank?'<script defer src="/vendor/chart/chart.umd.js"></script>':''}<script type="module" src="/main.js"></script></head>
 <body><header><div class="wrap">${internal?logo.replace('href="/"','href="/bank"'):logo}${internal?'':`<nav id="links">${[...list,['help',['Помощь']]].map(([k,v])=>`<a class="${k===key?'selected':''}" href="/${k}">${v[0]}</a>`).join('')}</nav>`}
 ${!internal?`<button id="menu" aria-label="Меню" aria-expanded="false">${icon('menu')}</button>`:''}
 ${s&&!bank&&!internal?'<a class="cabinet" href="/bank">Кабинет</a>':''}
 <button id="theme" aria-label="Сменить тему">${icon('moon')}${icon('sun')}</button>
 ${s?`<button id="logout">Выйти ${icon('log-out')}</button>`:`<a class="enter" href="/login">Войти ${icon('user-round')}</a>`}</div></header>
 <main class="wrap">${body}</main></body></html>`;
}
