import { defaultRecordRenderer, escapeHtml, queryElement } from '../dom-utils.js';
import { CardVisualRenderer } from './card-order-modal.js';

export class RequestModalController {
  constructor({ dialogElement, apiClient, cardOrderModal, formatRequestTitle, onRefresh }) {
    this.dialogElement = dialogElement;
    this.apiClient = apiClient;
    this.cardOrderModal = cardOrderModal;
    this.formatRequestTitle = formatRequestTitle;
    this.onRefresh = onRefresh;
  }

  async handleAction(action, requestId, { requests, orders, activeAccounts, prices }) {
    if (action === 'registration-history') return this.showRegistrationHistory();
    if (action === 'registration') return this.reviewRegistration(requestId);
    if (action === 'reload') return this.onRefresh();
    if (action.startsWith('info-')) {
      const entityType = action.slice(5);
      const sourceRow = (entityType === 'card' ? orders : requests).find((row) => row.REQUEST_ID == requestId);
      return this.showApplicant(entityType, requestId, sourceRow);
    }
    if (action.startsWith('card-')) {
      return this.cardOrderModal.open(action, requestId, { orders, activeAccounts, prices });
    }
    return this.openAccountRequestForm(action, requestId, requests);
  }

  showModalPreservingScroll() {
    const savedScrollY = window.scrollY;
    this.dialogElement.showModal();
    this.dialogElement.querySelector('.dismiss')?.focus({ preventScroll: true });
    if (window.scrollY !== savedScrollY) {
      window.scrollTo(0, savedScrollY);
    }
  }

  async showApplicant(entityType, requestId, sourceRow) {
    if (this.dialogElement.open) return;
    const formContainer = queryElement('#form');
    formContainer.innerHTML = '<h2>Клиент</h2><p>Загрузка…</p>';
    this.showModalPreservingScroll();

    const { rows } = await this.apiClient.runAction('applicant', { type: entityType, request: requestId });
    if (!this.dialogElement.open || formContainer.querySelector('p')?.textContent !== 'Загрузка…') return;

    const isCard = entityType === 'card';
    const subtitle = isCard
      ? `Выпуск карты · ${escapeHtml(sourceRow.HOLDER)}`
      : this.formatRequestTitle(sourceRow);
    const cardHtml = isCard
      ? CardVisualRenderer.renderCard(sourceRow, CardVisualRenderer.getDesignUrl(sourceRow))
      : '';

    formContainer.innerHTML = `<h2>Клиент № ${sourceRow.USER_ID}</h2><p>${subtitle}</p>${cardHtml}${defaultRecordRenderer.renderRecords(rows)}`;
  }

  async showRegistrationHistory() {
    if (this.dialogElement.open) return;
    const formContainer = queryElement('#form');
    formContainer.innerHTML = '<section class="identity"><h2>Последние обработанные регистрации</h2><p>Загрузка…</p></section>';
    this.showModalPreservingScroll();

    const historySection = formContainer.firstElementChild;
    const { rows } = await this.apiClient.runAction('registration-history');
    if (!this.dialogElement.open || formContainer.firstElementChild !== historySection) return;

    const heading = '<h2>Последние обработанные регистрации</h2>';
    if (!rows.length) {
      historySection.innerHTML = `${heading}<p>Обработанных анкет пока нет.</p>`;
      return;
    }

    const entriesHtml = rows
      .map((record) => `
        <tr>
          <td>${escapeHtml(record.USER_ID)}</td>
          <td>${escapeHtml([record.LAST_NAME, record.FIRST_NAME, record.FATHER_NAME].filter(Boolean).join(' '))}</td>
          <td>${record.DECISION === 'APPROVED' ? 'Подтверждена' : 'Отклонена'}</td>
          <td>${escapeHtml(record.REVIEWED_AT)}</td>
        </tr>`)
      .join('');

    historySection.innerHTML = `${heading}<div class="scroll"><table>
      <thead><tr><th>ID клиента</th><th>ФИО</th><th>Решение</th><th>Обработана</th></tr></thead>
      <tbody>${entriesHtml}</tbody>
    </table></div>`;
  }

  async reviewRegistration(clientId) {
    if (this.dialogElement.open) return;
    const formContainer = queryElement('#form');
    formContainer.innerHTML = '<h2>Загрузка анкеты…</h2>';
    this.showModalPreservingScroll();

    const loadingHeading = formContainer.firstChild;
    const { rows } = await this.apiClient.runAction('registration-info', { client: clientId });
    if (!this.dialogElement.open || loadingHeading !== formContainer.firstChild) return;

    if (!rows.length) {
      formContainer.textContent = 'Анкета уже рассмотрена.';
      this.onRefresh();
      return;
    }

    const renderFieldGroup = (fieldLabels) =>
      `<dl>${Object.entries(fieldLabels).map(([key, label]) => `<div><dt>${label}</dt><dd>${escapeHtml(rows[0][key] ?? '—')}</dd></div>`).join('')}</dl>`;

    formContainer.innerHTML = `<section class="identity"><h2>Анкета № ${escapeHtml(clientId)}</h2>
${renderFieldGroup({
  LAST_NAME: 'Фамилия',
  FIRST_NAME: 'Имя',
  FATHER_NAME: 'Отчество',
  BIRTH: 'Дата рождения',
  GENDER: 'Пол',
  CONTACT_PHONE: 'Телефон',
  CONTACT_EMAIL: 'Электронная почта'
})}
<h3>Паспорт</h3>
${renderFieldGroup({
  ISSUING_COUNTRY: 'Страна выдачи',
  PASSPORT_NO: 'Номер паспорта',
  PERSONAL_NO: 'Личный номер',
  ISSUED: 'Дата выдачи',
  EXPIRES: 'Действителен до'
})}
<form><label hidden>Причина отказа<textarea name="reason" rows="2" placeholder="Какие данные не прошли проверку?"></textarea></label>
<div class="line"><button type="button">Отклонить</button><button class="primary" type="submit">Подтвердить</button></div><output role="status"></output></form></section>`;

    this.dialogElement.scrollTop = 0;

    const form = formContainer.querySelector('form');
    const reasonLabel = form.querySelector('label');
    const toggleButton = form.querySelector('[type=button]');
    const saveButton = form.querySelector('[type=submit]');

    toggleButton.onclick = () => {
      reasonLabel.hidden = !reasonLabel.hidden;
      toggleButton.textContent = reasonLabel.hidden ? 'Отклонить' : 'Отмена';
      saveButton.textContent = reasonLabel.hidden ? 'Подтвердить' : 'Подтвердить отказ';
      form.querySelector('output').textContent = '';
      if (!reasonLabel.hidden) {
        form.elements.reason.focus();
        this.dialogElement.scrollTop = this.dialogElement.scrollHeight;
      }
    };

    form.onsubmit = (event) => {
      event.preventDefault();
      const isApprove = reasonLabel.hidden;
      this.apiClient.submitForm(form, async (data) => {
        toggleButton.disabled = true;
        try {
          await this.apiClient.runAction('registration-review', {
            client: clientId,
            decision: isApprove ? 'APPROVE' : 'REJECT',
            reason: isApprove ? null : data.reason
          });
          if (formContainer.contains(form)) {
            formContainer.innerHTML = isApprove
              ? '<h2>Регистрация подтверждена</h2><p>Клиент может войти в кабинет.</p>'
              : '<h2>Анкета отклонена</h2><p>Учётная запись закрыта. Причина сохранена в логах.</p>';
          }
          this.onRefresh();
        } finally {
          toggleButton.disabled = false;
        }
      });
    };
  }

  async openAccountRequestForm(action, requestId, requests) {
    if (this.dialogElement.open) return;

    const requestRow = requests.find((row) => row.REQUEST_ID == requestId);
    const formContainer = queryElement('#form');
    const isNewRequest = action === 'new';
    const isApprove = action === 'approve';
    const modalTitle = isNewRequest ? 'Открытие счёта' : isApprove ? 'Открыть счёт' : 'Отклонить заявку';

    formContainer.innerHTML = `<h2>${modalTitle}</h2><p>Загрузка…</p>`;
    this.dialogElement.showModal();
    const loadingElement = formContainer.firstElementChild;

    let fieldsHtml;
    if (isNewRequest) {
      const { rows } = await this.apiClient.runAction('account-options');
      if (!this.dialogElement.open || formContainer.firstElementChild !== loadingElement) return;
      if (!rows.length) {
        formContainer.innerHTML = '<h2>Открытие счёта</h2><p>Сейчас нет доступных счетов или тарифов.</p>';
        return;
      }

      rows.sort((a, b) => (b.CHOICE === 'CURRENT:BYN') - (a.CHOICE === 'CURRENT:BYN'));
      const optionsHtml = rows
        .map((option) => (
          `<option value="${escapeHtml(option.CHOICE)}">${this.formatRequestTitle(option)}${option.RATE != null ? ` · ${option.RATE}% годовых` : ''}${option.MIN_AMOUNT ? ` · от ${option.MIN_AMOUNT} ${escapeHtml(option.CURRENCY_CODE)}` : ''}</option>`
        ))
        .join('');
      fieldsHtml = `<label>Тип счёта и валюта<select name="choice">${optionsHtml}</select></label><p>Заявку рассмотрит сотрудник банка. Статус можно проверить в разделе «Счета».</p>`;
    } else {
      fieldsHtml = `<p>Заявка № ${requestRow.REQUEST_ID} · Клиент № ${requestRow.USER_ID}<br>${this.formatRequestTitle(requestRow)}</p>`;
      fieldsHtml += isApprove
        ? `<label>Суточный лимит<input name="daily" value="5000"></label><label>Лимит на операцию<input name="limit" value="2000"></label>${requestRow.ACCOUNT_TYPE === 'CREDIT' ? '<label>Кредитный лимит<input name="credit"></label>' : ''}`
        : '<label>Причина отказа для клиента<textarea name="reason"></textarea></label>';
    }

    if (!this.dialogElement.open) return;

    formContainer.innerHTML = `<h2>${modalTitle}</h2><form novalidate>${fieldsHtml}<button class="primary">${isNewRequest ? 'Отправить заявку' : modalTitle}</button><output role="status"></output></form>`;
    const form = formContainer.querySelector('form');
    form.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(form, async (data, output) => {
        const targetAction = isNewRequest ? 'request-account' : isApprove ? 'approve-request' : 'reject-request';
        const result = await this.apiClient.runAction(targetAction, { ...data, request: requestId });
        form.querySelector('button').hidden = true;
        output.textContent = isNewRequest
          ? `Заявка № ${result.id} на рассмотрении`
          : isApprove
            ? `Счёт открыт · ${result.iban}`
            : 'Заявка отклонена';
        this.onRefresh();
      });
    };
  }
}
