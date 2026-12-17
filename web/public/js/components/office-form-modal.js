import {
  actions,
  employeeStatusLabels,
  officeSelectOptions,
  paymentServiceOptions,
  staffRoleLabels,
  status
} from '../../catalog.js';
import {
  defaultRecordRenderer,
  downloadJsonFile,
  downloadTextFile,
  escapeHtml,
  formatFieldValue,
  formatMoney,
  queryElement,
  renderIcon
} from '../dom-utils.js';
import { JsonUploadWidget } from './json-upload-widget.js';

export class OfficeLookupPicker {
  constructor(apiClient) {
    this.apiClient = apiClient;
  }

  attachAll(formElement, actionName) {
    const pickers = [...formElement.querySelectorAll('[data-lookup]')];
    const submitButton = formElement.querySelector('button.primary');
    const canSubmit = () =>
      pickers.every((picker) => {
        const select = picker.querySelector('select');
        return picker.hidden || (!select.disabled && select.value);
      });
    const updateSubmitState = () => {
      submitButton.disabled = !canSubmit();
    };

    for (const picker of pickers) {
      const select = picker.querySelector('select');
      const searchInput = picker.querySelector('input');
      const hint = picker.querySelector('small');
      const shouldFilterProduct = actionName === 'open-account' && select.name === 'product';
      let requestVersion = 0;
      let debounceTimer;

      const reloadOptions = async () => {
        const currentVersion = ++requestVersion;
        picker.hidden = shouldFilterProduct && !['SAVINGS', 'DEPOSIT'].includes(formElement.elements.kind.value);
        select.disabled = true;
        if (picker.hidden) {
          select.replaceChildren();
          updateSubmitState();
          return;
        }

        const previousSelection = select.value || select.dataset.default;
        select.replaceChildren(new Option('Загрузка…', ''));
        hint.textContent = '';
        updateSubmitState();

        try {
          const { rows } = await this.apiClient.runAction('office-lookup', {
            lookup: picker.dataset.lookup,
            search: searchInput?.value,
            kind: shouldFilterProduct ? formElement.elements.kind.value : undefined,
            currency: shouldFilterProduct ? formElement.elements.currency.value : undefined
          });
          if (currentVersion !== requestVersion || !formElement.isConnected) return;

          select.replaceChildren(new Option(rows.length ? 'Выберите из списка' : 'Совпадений нет', ''));
          for (const row of rows) {
            select.add(new Option(row.OPTION_LABEL, row.OPTION_ID));
          }
          if (rows.some((row) => row.OPTION_ID === previousSelection)) {
            select.value = previousSelection;
          }
          select.disabled = !rows.length;
          if (searchInput && rows.length === 50) {
            hint.textContent = 'Показаны первые 50 вариантов. Уточните поиск.';
          }
        } catch (error) {
          if (currentVersion !== requestVersion || !formElement.isConnected) return;
          select.replaceChildren(new Option('Список недоступен', ''));
          hint.textContent = error.message;
        } finally {
          if (currentVersion === requestVersion && formElement.isConnected) {
            updateSubmitState();
          }
        }
      };

      if (searchInput) {
        searchInput.oninput = () => {
          requestVersion++;
          select.disabled = true;
          updateSubmitState();
          clearTimeout(debounceTimer);
          debounceTimer = setTimeout(reloadOptions, 250);
        };
        searchInput.onkeydown = (event) => {
          if (event.key === 'Enter') {
            event.preventDefault();
            clearTimeout(debounceTimer);
            reloadOptions();
          }
        };
      }

      select.onchange = updateSubmitState;
      if (shouldFilterProduct) {
        for (const fieldName of ['kind', 'currency']) {
          formElement.elements[fieldName].addEventListener('change', reloadOptions);
        }
      }
      reloadOptions();
    }

    return canSubmit;
  }
}

export class OfficeFormModal {
  constructor({
    dialogElement,
    apiClient,
    role,
    getAccountOptionsHtml,
    getAccountById,
    getClientProfile,
    onClientActionComplete,
    onStaffUpdated,
    onTableUpdated
  }) {
    this.dialogElement = dialogElement;
    this.apiClient = apiClient;
    this.role = role;
    this.getAccountOptionsHtml = getAccountOptionsHtml;
    this.getAccountById = getAccountById;
    this.getClientProfile = getClientProfile;
    this.onClientActionComplete = onClientActionComplete;
    this.onStaffUpdated = onStaffUpdated;
    this.onTableUpdated = onTableUpdated;
    this.lookupPicker = new OfficeLookupPicker(apiClient);
    this.uploadWidget = new JsonUploadWidget();
  }

  showDialogPreservingScroll() {
    const savedScrollY = window.scrollY;
    this.dialogElement.showModal();
    this.dialogElement.querySelector('.dismiss')?.focus({ preventScroll: true });
    if (window.scrollY !== savedScrollY) {
      window.scrollTo(0, savedScrollY);
    }
    this.dialogElement.scrollTop = 0;
  }

  renderField(actionName, field, selectedValue) {
    const { key, label, type, placeholder } = field;
    if (key === 'payload') {
      return `<label class="drop"><input type="file" accept=".json,application/json" aria-label="Выбрать файл JSON">${renderIcon('upload')}<strong>Перетащите JSON сюда</strong><span>Выбрать файл</span><small>Один файл до 30 МБ</small></label><label>Содержимое JSON<textarea name="payload" rows="5" placeholder="Или вставьте JSON вручную" spellcheck="false"></textarea></label>`;
    }

    const isEmployee = ['manager', 'director'].includes(this.role);
    let lookupType = isEmployee && ['client', 'account', 'card', 'product', 'currency'].includes(key) ? key : '';
    if (key === 'client' && actionName === 'open-account') lookupType = 'active-client';
    if (key === 'account' && ['deposit', 'cash-withdraw'].includes(actionName)) lookupType = 'cash-account';
    if (key === 'account' && ['close', 'update-limits'].includes(actionName)) lookupType = 'active-account';
    if (actionName === 'create-product' && key === 'product') lookupType = '';

    if (lookupType) {
      const searchHint = key === 'account'
        ? 'Владелец, IBAN или ID'
        : key === 'card'
          ? 'Держатель, последние цифры или ID'
          : key === 'product'
            ? 'Название или код'
            : 'ФИО или ID';
      const searchBox = key === 'currency'
        ? ''
        : `<label>Поиск — ${label.toLowerCase()}<input type="search" placeholder="${searchHint}"></label>`;
      return `<div data-lookup="${lookupType}">${searchBox}<label>${label}<select name="${key}" data-default="${escapeHtml(selectedValue)}" disabled><option>Загрузка…</option></select></label><small aria-live="polite"></small></div>`;
    }

    let selectChoices = officeSelectOptions[key];
    if (actionName === 'create-product' && key === 'kind') {
      selectChoices = { SAVINGS: 'Сберегательный', DEPOSIT: 'Вклад' };
    }
    if (selectChoices) {
      const optionsHtml = Object.entries(selectChoices)
        .map(([id, title]) => `<option value="${id}" ${id === selectedValue ? 'selected' : ''}>${title}</option>`)
        .join('');
      return `<label>${label}<select name="${key}"><option value="">Выберите значение</option>${optionsHtml}</select></label>`;
    }

    if (actionName === 'payment' && key === 'description') {
      const serviceOptionsHtml = paymentServiceOptions
        .map((serviceName) => `<option value="${escapeHtml(serviceName)}">${escapeHtml(serviceName)}</option>`)
        .join('');
      return `<label>${label}<select name="description" required><option value="">Выберите услугу</option>${serviceOptionsHtml}</select></label>`;
    }

    const controlHtml = this.role === 'client' && key === 'account'
      ? `<select name="account">${this.getAccountOptionsHtml()}</select>`
      : `<input name="${key}" type="${type}" placeholder="${escapeHtml(placeholder)}" value="${escapeHtml(selectedValue)}">`;
    return `<label>${label}${controlHtml}</label>`;
  }

  formatDateInput(value) {
    if (!value) return '';
    const date = value instanceof Date ? value : new Date(value);
    if (Number.isNaN(date.getTime())) return '';
    const year = date.getFullYear();
    const month = String(date.getMonth() + 1).padStart(2, '0');
    const day = String(date.getDate()).padStart(2, '0');
    return `${year}-${month}-${day}`;
  }

  openStaffRoleForm(employee) {
    if (this.dialogElement.open || !employee) return;

    const formContainer = queryElement('#form');
    const knownStatuses = ['ACTIVE', 'ON_LEAVE', 'DISMISSED'];
    const currentStatus = employee.EMPLOYEE_STATUS || 'ACTIVE';
    const statusOptionsHtml = Object.entries(employeeStatusLabels)
      .map(([value, label]) => `<option value="${value}" ${currentStatus === value ? 'selected' : ''}>${label}</option>`)
      .join('');

    formContainer.innerHTML = `<h2>Сотрудник № ${escapeHtml(employee.EMPLOYEE_ID)}</h2>`
      + `<p data-staff-meta></p>`
      + `<form id="staff-profile-form" novalidate>`
      + `<label>Фамилия<input name="last" value="${escapeHtml(employee.LAST_NAME ?? '')}" required></label>`
      + `<label>Имя<input name="first" value="${escapeHtml(employee.FIRST_NAME ?? '')}" required></label>`
      + `<label>Отчество<input name="father" value="${escapeHtml(employee.FATHER_NAME ?? '')}"></label>`
      + `<label>Логин<input name="login" value="${escapeHtml(employee.WEB_LOGIN ?? '')}" required></label>`
      + `<label>Электронная почта<input name="email" type="email" value="${escapeHtml(employee.CONTACT_EMAIL ?? '')}" required></label>`
      + `<label>Телефон<input name="phone" type="tel" value="${escapeHtml(employee.CONTACT_PHONE ?? '')}" required></label>`
      + `<label>Должность<select name="role" required>`
      + `<option value="manager" ${employee.STAFF_ROLE === 'manager' ? 'selected' : ''}>Менеджер</option>`
      + `<option value="director" ${employee.STAFF_ROLE === 'director' ? 'selected' : ''}>Директор</option>`
      + `</select></label>`
      + `<label>Новый пароль<input name="password" type="password" autocomplete="new-password" placeholder="Оставьте пустым, чтобы не менять"><small>Пароль хранится в БД в виде необратимого хэша SHA-256 с солью и не расшифровывается — чтобы задать новый пароль, введите от 8 символов.</small></label>`
      + `<button type="submit" class="primary">Сохранить данные</button><output role="status"></output></form>`
      + `<hr class="modal-divider"><h3>Статус и блокировка сотрудника</h3>`
      + `<form id="staff-status-form" novalidate>`
      + `<label>Статус<select name="status">${knownStatuses.includes(currentStatus) ? '' : '<option value="">Выберите статус</option>'}${statusOptionsHtml}</select></label>`
      + `<label>Причина<input name="reason" placeholder="Необязательно"></label>`
      + `<button type="submit" class="primary">Сохранить статус</button>`
      + `<output role="status"></output></form>`;

    this.showDialogPreservingScroll();
    this.dialogElement.scrollTop = 0;

    const metaText = formContainer.querySelector('[data-staff-meta]');
    const profileForm = formContainer.querySelector('#staff-profile-form');
    const statusForm = formContainer.querySelector('#staff-status-form');
    const statusSelect = statusForm.elements.status;

    const updateStaffMeta = () => {
      const fullName = [employee.LAST_NAME, employee.FIRST_NAME, employee.FATHER_NAME].filter(Boolean).join(' ');
      const roleLabel = staffRoleLabels[employee.STAFF_ROLE] || employee.STAFF_ROLE;
      const statusLabel = employeeStatusLabels[employee.EMPLOYEE_STATUS || 'ACTIVE'] || employee.EMPLOYEE_STATUS;
      metaText.textContent = `${fullName} · ${employee.WEB_LOGIN} · ${roleLabel} · ${statusLabel}`;
      if (knownStatuses.includes(employee.EMPLOYEE_STATUS)) {
        statusSelect.value = employee.EMPLOYEE_STATUS;
      }
    };
    updateStaffMeta();

    profileForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(profileForm, async (data, output) => {
        await this.apiClient.runAction('update-staff', { employee: employee.EMPLOYEE_ID, ...data });
        employee.LAST_NAME = data.last.trim();
        employee.FIRST_NAME = data.first.trim();
        employee.FATHER_NAME = data.father.trim() || null;
        employee.WEB_LOGIN = data.login.trim().toLowerCase();
        employee.CONTACT_EMAIL = data.email.trim().toLowerCase();
        employee.CONTACT_PHONE = data.phone.trim();
        employee.STAFF_ROLE = data.role;
        profileForm.elements.password.value = '';
        updateStaffMeta();
        output.textContent = 'Данные сотрудника сохранены.';
        await this.onStaffUpdated?.();
      });
    };

    statusForm.onsubmit = (event) => {
      event.preventDefault();
      const nextStatus = statusSelect.value;
      this.apiClient.submitForm(statusForm, async (data, output) => {
        if (!nextStatus) throw Error('Выберите статус.');
        statusSelect.disabled = true;
        try {
          await this.apiClient.runAction('set-employee-status', {
            employee: employee.EMPLOYEE_ID,
            status: nextStatus,
            reason: data.reason
          });
          employee.EMPLOYEE_STATUS = nextStatus;
          updateStaffMeta();
          output.textContent = nextStatus === 'DISMISSED'
            ? 'Сотрудник заблокирован.'
            : `Статус обновлён: ${employeeStatusLabels[nextStatus] || nextStatus}.`;
          await this.onStaffUpdated?.();
        } finally {
          statusSelect.disabled = false;
        }
      });
    };
  }

  openClientEditForm(clientRow, onUpdated) {
    if (this.dialogElement.open || !clientRow) return;

    const formContainer = queryElement('#form');
    const birthValue = this.formatDateInput(clientRow.DATE_OF_BIRTH);
    const knownStatuses = ['ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED'];
    const statusOptionsHtml = [
      ['ACTIVE', 'Активен'],
      ['FROZEN', 'Приостановлено'],
      ['BLOCKED', 'Заблокировано'],
      ['CLOSED', 'Закрыт']
    ]
      .map(([value, label]) => `<option value="${value}" ${clientRow.USER_STATUS === value ? 'selected' : ''}>${label}</option>`)
      .join('');

    formContainer.innerHTML = `<h2>Клиент № ${escapeHtml(clientRow.USER_ID)}</h2>`
      + `<p data-client-meta></p>`
      + `<form id="client-profile-form" novalidate>`
      + `<label>Фамилия<input name="last" value="${escapeHtml(clientRow.LAST_NAME ?? '')}" required></label>`
      + `<label>Имя<input name="first" value="${escapeHtml(clientRow.FIRST_NAME ?? '')}" required></label>`
      + `<label>Отчество<input name="father" value="${escapeHtml(clientRow.FATHER_NAME ?? '')}"></label>`
      + `<label>Электронная почта<input name="email" type="email" value="${escapeHtml(clientRow.CONTACT_EMAIL ?? '')}" required></label>`
      + `<label>Телефон<input name="phone" type="tel" value="${escapeHtml(clientRow.CONTACT_PHONE ?? '')}" required></label>`
      + `<label>Дата рождения<input name="birth" type="date" value="${escapeHtml(birthValue)}" required></label>`
      + `<label>Пол<select name="gender" required><option value="M" ${clientRow.GENDER === 'M' ? 'selected' : ''}>Мужской</option><option value="F" ${clientRow.GENDER === 'F' ? 'selected' : ''}>Женский</option></select></label>`
      + `<label>Новый пароль<input name="password" type="password" autocomplete="new-password" placeholder="Оставьте пустым, чтобы не менять"><small>При сохранении новый пароль автоматически хэшируется (SHA-256 с солью).</small></label>`
      + `<label>Причина изменения<input name="reason" placeholder="Необязательно"></label>`
      + `<button type="submit" class="primary">Сохранить данные</button><output role="status"></output></form>`
      + `<hr class="modal-divider"><h3>Статус аккаунта</h3>`
      + `<form id="client-status-form" novalidate>`
      + `<label>Статус<select name="status">${knownStatuses.includes(clientRow.USER_STATUS) ? '' : '<option value="">Выберите статус</option>'}${statusOptionsHtml}</select></label>`
      + `<label>Причина<input name="reason" placeholder="Необязательно"></label>`
      + `<button type="submit" class="primary">Сохранить статус</button>`
      + `<output role="status"></output></form>`;

    this.showDialogPreservingScroll();
    this.dialogElement.scrollTop = 0;

    const metaText = formContainer.querySelector('[data-client-meta]');
    const profileForm = formContainer.querySelector('#client-profile-form');
    const statusForm = formContainer.querySelector('#client-status-form');
    const statusSelect = statusForm.elements.status;

    const updateStatusUi = () => {
      const statusLabel = status[clientRow.USER_STATUS] || clientRow.USER_STATUS;
      const kycLabel = clientRow.KYC_VERIFIED === '1' ? 'Подтверждены' : 'На проверке';
      metaText.textContent = `Статус: ${statusLabel} · Проверка данных: ${kycLabel}`;
      if (knownStatuses.includes(clientRow.USER_STATUS)) {
        statusSelect.value = clientRow.USER_STATUS;
      }
    };
    updateStatusUi();

    profileForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(profileForm, async (data, output) => {
        await this.apiClient.runAction('update-client', { client: clientRow.USER_ID, ...data });
        clientRow.LAST_NAME = data.last.trim();
        clientRow.FIRST_NAME = data.first.trim();
        clientRow.FATHER_NAME = data.father.trim() || null;
        clientRow.CONTACT_EMAIL = data.email.trim().toLowerCase();
        clientRow.CONTACT_PHONE = data.phone.trim();
        clientRow.DATE_OF_BIRTH = data.birth;
        clientRow.GENDER = data.gender;
        profileForm.elements.password.value = '';
        output.textContent = 'Данные клиента сохранены.';
        await onUpdated?.();
      });
    };

    statusForm.onsubmit = (event) => {
      event.preventDefault();
      const nextStatus = statusSelect.value;
      this.apiClient.submitForm(statusForm, async (data, output) => {
        if (!nextStatus) throw Error('Выберите статус.');
        statusSelect.disabled = true;
        try {
          await this.apiClient.runAction('set-client-status', {
            client: clientRow.USER_ID,
            status: nextStatus,
            reason: data.reason
          });
          clientRow.USER_STATUS = nextStatus;
          updateStatusUi();
          output.textContent = nextStatus === 'BLOCKED'
            ? 'Аккаунт клиента заблокирован.'
            : `Статус обновлён: ${status[nextStatus] || nextStatus}.`;
          await onUpdated?.();
        } finally {
          statusSelect.disabled = false;
        }
      });
    };
  }

  openClientViewModal(clientRow) {
    if (this.dialogElement.open || !clientRow) return;

    const formContainer = queryElement('#form');
    const formatDateTime = (value) => (value ? new Date(value).toLocaleString('ru-RU') : '—');
    const kycText = clientRow.KYC_VERIFIED === '1'
      ? 'Подтверждены'
      : clientRow.USER_STATUS === 'CLOSED'
        ? 'Не подтверждены'
        : 'На проверке';
    const genderText = clientRow.GENDER === 'F' ? 'Женский' : 'Мужской';

    const viewRecord = {
      USER_ID: clientRow.USER_ID,
      LAST_NAME: clientRow.LAST_NAME,
      FIRST_NAME: clientRow.FIRST_NAME,
      FATHER_NAME: clientRow.FATHER_NAME || '—',
      CONTACT_EMAIL: clientRow.CONTACT_EMAIL,
      CONTACT_PHONE: clientRow.CONTACT_PHONE,
      USER_STATUS: status[clientRow.USER_STATUS] || clientRow.USER_STATUS,
      KYC_VERIFIED: kycText,
      DATE_OF_BIRTH: formatFieldValue('DATE_OF_BIRTH', clientRow.DATE_OF_BIRTH),
      GENDER: genderText,
      REGISTERED_AT: formatDateTime(clientRow.REGISTERED_AT),
      FAILED_LOGIN_ATTEMPTS: clientRow.FAILED_LOGIN_ATTEMPTS ?? 0,
      LOGIN_LOCKED_UNTIL: formatDateTime(clientRow.LOGIN_LOCKED_UNTIL)
    };

    formContainer.innerHTML = `<h2>Клиент № ${escapeHtml(clientRow.USER_ID)}</h2>`
      + `<p>${escapeHtml([clientRow.LAST_NAME, clientRow.FIRST_NAME, clientRow.FATHER_NAME].filter(Boolean).join(' '))}</p>`
      + `<dl>${Object.entries(viewRecord).map(([key, value]) => `<div><dt>${escapeHtml({
        USER_ID: 'ID клиента',
        LAST_NAME: 'Фамилия',
        FIRST_NAME: 'Имя',
        FATHER_NAME: 'Отчество',
        CONTACT_EMAIL: 'Почта',
        CONTACT_PHONE: 'Телефон',
        USER_STATUS: 'Статус',
        KYC_VERIFIED: 'Проверка данных',
        DATE_OF_BIRTH: 'Дата рождения',
        GENDER: 'Пол',
        REGISTERED_AT: 'Регистрация',
        FAILED_LOGIN_ATTEMPTS: 'Ошибок входа',
        LOGIN_LOCKED_UNTIL: 'Блокировка до'
      }[key] || key)}</dt><dd>${escapeHtml(value ?? '—')}</dd></div>`).join('')}</dl>`;

    this.showDialogPreservingScroll();
    this.dialogElement.scrollTop = 0;
  }

  openManagerAccountModal(accountRow, onUpdated) {
    if (this.dialogElement.open || !accountRow) return;

    const formContainer = queryElement('#form');
    const accountTypeLabel = accountRow.ACCOUNT_TYPE === 'DEPOSIT'
      ? 'Вклад'
      : status[accountRow.ACCOUNT_TYPE] || accountRow.ACCOUNT_TYPE;
    const statusLabel = status[accountRow.ACCOUNT_STATUS] || accountRow.ACCOUNT_STATUS;

    formContainer.innerHTML = `<h2>Счёт № ${escapeHtml(accountRow.ACCOUNT_ID)}</h2>`
      + `<p data-account-meta>${escapeHtml(accountRow.OWNER_NAME_MASKED)} · ${escapeHtml(accountRow.ACCOUNT_NUMBER)}<br>${escapeHtml(accountTypeLabel)} · ${escapeHtml(accountRow.CURRENCY_CODE)} · ${escapeHtml(statusLabel)} · Остаток: ${escapeHtml(formatMoney(accountRow.BALANCE))} ${escapeHtml(accountRow.CURRENCY_CODE)}</p>`
      + `<div data-limits-info><small>Загрузка актуальных лимитов…</small></div>`
      + `<hr class="modal-divider"><h3>Выдача наличных в кассе</h3>`
      + `<form id="account-cash-form" novalidate>`
      + `<label>Сумма<input name="amount" placeholder="0.00" required></label>`
      + `<button type="submit" class="primary">Выдать наличные</button><output role="status"></output></form>`
      + `<hr class="modal-divider"><h3>Лимиты счёта</h3>`
      + `<form id="account-limits-form" novalidate>`
      + `<label>Суточный лимит<input name="daily" value="${escapeHtml(accountRow.DAILY_LIMIT ?? '')}" required></label>`
      + `<label>Лимит на операцию<input name="limit" value="${escapeHtml(accountRow.OPERATION_LIMIT ?? '')}" required></label>`
      + `<button type="submit" class="primary">Сохранить лимиты</button><output role="status"></output></form>`;

    this.showDialogPreservingScroll();
    this.dialogElement.scrollTop = 0;

    const metaElement = formContainer.querySelector('[data-account-meta]');
    const limitsBox = formContainer.querySelector('[data-limits-info]');
    const cashForm = formContainer.querySelector('#account-cash-form');
    const limitsForm = formContainer.querySelector('#account-limits-form');

    const loadLimits = async () => {
      try {
        const { rows } = await this.apiClient.runAction('limits', { account: accountRow.ACCOUNT_ID });
        if (!formContainer.contains(limitsBox)) return;
        const info = rows[0];
        if (!info) {
          limitsBox.innerHTML = '';
          return;
        }
        accountRow.BALANCE = info.BALANCE;
        accountRow.DAILY_LIMIT = info.DAILY_LIMIT;
        accountRow.OPERATION_LIMIT = info.OPERATION_LIMIT;
        metaElement.innerHTML = `${escapeHtml(accountRow.OWNER_NAME_MASKED)} · ${escapeHtml(accountRow.ACCOUNT_NUMBER)}<br>${escapeHtml(accountTypeLabel)} · ${escapeHtml(accountRow.CURRENCY_CODE)} · ${escapeHtml(status[info.ACCOUNT_STATUS] || info.ACCOUNT_STATUS)} · Остаток: ${escapeHtml(formatMoney(info.BALANCE))} ${escapeHtml(accountRow.CURRENCY_CODE)}`;
        limitsBox.innerHTML = `<dl><div><dt>Суточный лимит</dt><dd>${escapeHtml(formatMoney(info.DAILY_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Разовый лимит</dt><dd>${escapeHtml(formatMoney(info.OPERATION_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Потрачено сегодня</dt><dd>${escapeHtml(formatMoney(info.SPENT_TODAY))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Доступно сегодня</dt><dd>${escapeHtml(formatMoney(info.REMAINING_DAILY_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div></dl>`;
      } catch (error) {
        if (formContainer.contains(limitsBox)) {
          limitsBox.innerHTML = `<small>${escapeHtml(error.message)}</small>`;
        }
      }
    };
    void loadLimits();

    cashForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(cashForm, async (data, output) => {
        const result = await this.apiClient.runAction('cash-withdraw', {
          account: accountRow.ACCOUNT_ID,
          amount: data.amount
        });
        cashForm.elements.amount.value = '';
        output.textContent = `Выдано · Операция № ${result.id}`;
        await loadLimits();
        await onUpdated?.();
      });
    };

    limitsForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(limitsForm, async (data, output) => {
        await this.apiClient.runAction('manager-update-limits', {
          account: accountRow.ACCOUNT_ID,
          daily: data.daily,
          limit: data.limit
        });
        output.textContent = 'Лимиты счёта обновлены.';
        await loadLimits();
        await onUpdated?.();
      });
    };
  }

  openDirectorAccountModal(accountRow, onUpdated) {
    if (this.dialogElement.open || !accountRow) return;

    const formContainer = queryElement('#form');
    const accountTypeLabel = accountRow.ACCOUNT_TYPE === 'DEPOSIT'
      ? 'Вклад'
      : status[accountRow.ACCOUNT_TYPE] || accountRow.ACCOUNT_TYPE;
    const knownStatuses = ['ACTIVE', 'FROZEN', 'BLOCKED', 'CLOSED'];
    const statusLabels = {
      ACTIVE: 'Активен',
      FROZEN: 'Приостановлен',
      BLOCKED: 'Заблокирован',
      CLOSED: 'Закрыт'
    };
    const statusOptionsHtml = Object.entries(statusLabels)
      .map(([value, label]) => `<option value="${value}" ${accountRow.ACCOUNT_STATUS === value ? 'selected' : ''}>${label}</option>`)
      .join('');

    formContainer.innerHTML = `<h2>Счёт № ${escapeHtml(accountRow.ACCOUNT_ID)}</h2>`
      + `<p data-account-meta></p>`
      + `<div data-limits-info><small>Загрузка актуальных лимитов…</small></div>`
      + `<hr class="modal-divider"><h3>Пополнение через кассу</h3>`
      + `<form id="director-deposit-form" novalidate>`
      + `<label>Сумма<input name="amount" placeholder="0.00" required></label>`
      + `<label>Назначение<input name="description" value="Пополнение через кассу" required></label>`
      + `<button type="submit" class="primary">Пополнить счёт</button><output role="status"></output></form>`
      + `<hr class="modal-divider"><h3>Лимиты счёта</h3>`
      + `<form id="director-limits-form" novalidate>`
      + `<label>Суточный лимит<input name="daily" value="${escapeHtml(accountRow.DAILY_LIMIT ?? '')}" required></label>`
      + `<label>Лимит на операцию<input name="limit" value="${escapeHtml(accountRow.OPERATION_LIMIT ?? '')}" required></label>`
      + `<button type="submit" class="primary">Сохранить лимиты</button><output role="status"></output></form>`
      + `<hr class="modal-divider"><h3>Статус счёта</h3>`
      + `<form id="director-account-status-form" novalidate>`
      + `<label>Новый статус<select name="status" required>${knownStatuses.includes(accountRow.ACCOUNT_STATUS) ? '' : '<option value="">Выберите статус</option>'}${statusOptionsHtml}</select></label>`
      + `<label>Причина<input name="reason" placeholder="Необязательно"></label>`
      + `<button type="submit" class="primary">Сохранить статус</button><output role="status"></output></form>`;

    this.showDialogPreservingScroll();

    const metaElement = formContainer.querySelector('[data-account-meta]');
    const limitsBox = formContainer.querySelector('[data-limits-info]');
    const depositForm = formContainer.querySelector('#director-deposit-form');
    const limitsForm = formContainer.querySelector('#director-limits-form');
    const statusForm = formContainer.querySelector('#director-account-status-form');
    const statusSelect = statusForm.elements.status;

    const renderMeta = () => {
      const currentStatusLabel = statusLabels[accountRow.ACCOUNT_STATUS] || status[accountRow.ACCOUNT_STATUS] || accountRow.ACCOUNT_STATUS;
      metaElement.innerHTML = `${escapeHtml(accountRow.OWNER_NAME_MASKED)} · ${escapeHtml(accountRow.ACCOUNT_NUMBER)}<br>${escapeHtml(accountTypeLabel)} · ${escapeHtml(accountRow.CURRENCY_CODE)} · ${escapeHtml(currentStatusLabel)} · Остаток: ${escapeHtml(formatMoney(accountRow.BALANCE))} ${escapeHtml(accountRow.CURRENCY_CODE)}`;
    };
    renderMeta();

    const loadLimits = async () => {
      try {
        const { rows } = await this.apiClient.runAction('limits', { account: accountRow.ACCOUNT_ID });
        if (!formContainer.contains(limitsBox)) return;
        const info = rows[0];
        if (!info) {
          limitsBox.innerHTML = '';
          return;
        }
        accountRow.BALANCE = info.BALANCE;
        accountRow.DAILY_LIMIT = info.DAILY_LIMIT;
        accountRow.OPERATION_LIMIT = info.OPERATION_LIMIT;
        accountRow.ACCOUNT_STATUS = info.ACCOUNT_STATUS;
        renderMeta();
        limitsBox.innerHTML = `<dl><div><dt>Суточный лимит</dt><dd>${escapeHtml(formatMoney(info.DAILY_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Разовый лимит</dt><dd>${escapeHtml(formatMoney(info.OPERATION_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Потрачено сегодня</dt><dd>${escapeHtml(formatMoney(info.SPENT_TODAY))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div><div><dt>Доступно сегодня</dt><dd>${escapeHtml(formatMoney(info.REMAINING_DAILY_LIMIT))} ${escapeHtml(info.CURRENCY_CODE)}</dd></div></dl>`;
      } catch (error) {
        if (formContainer.contains(limitsBox)) {
          limitsBox.innerHTML = `<small>${escapeHtml(error.message)}</small>`;
        }
      }
    };
    void loadLimits();

    depositForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(depositForm, async (data, output) => {
        const result = await this.apiClient.runAction('deposit', {
          account: accountRow.ACCOUNT_ID,
          amount: data.amount,
          description: data.description
        });
        depositForm.elements.amount.value = '';
        output.textContent = `Счёт пополнен · Операция № ${result.id}`;
        await loadLimits();
        await onUpdated?.();
      });
    };

    limitsForm.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(limitsForm, async (data, output) => {
        await this.apiClient.runAction('update-limits', {
          account: accountRow.ACCOUNT_ID,
          daily: data.daily,
          limit: data.limit
        });
        output.textContent = 'Лимиты счёта обновлены.';
        await loadLimits();
        await onUpdated?.();
      });
    };

    statusForm.onsubmit = (event) => {
      event.preventDefault();
      const nextStatus = statusSelect.value;
      this.apiClient.submitForm(statusForm, async (data, output) => {
        if (!nextStatus) throw Error('Выберите статус счёта.');
        statusSelect.disabled = true;
        try {
          await this.apiClient.runAction('set-account-status', {
            account: accountRow.ACCOUNT_ID,
            status: nextStatus,
            reason: data.reason
          });
          accountRow.ACCOUNT_STATUS = nextStatus;
          renderMeta();
          output.textContent = nextStatus === 'BLOCKED'
            ? 'Счёт заблокирован.'
            : `Статус счёта обновлён: ${statusLabels[nextStatus] || nextStatus}.`;
          await onUpdated?.();
        } finally {
          statusSelect.disabled = false;
        }
      });
    };
  }

  openRateEditModal(rateRow, onUpdated) {
    if (this.dialogElement.open || !rateRow) return;

    const formContainer = queryElement('#form');
    const tomorrow = new Date();
    tomorrow.setDate(tomorrow.getDate() + 1);
    const defaultEffective = this.formatDateInput(tomorrow);
    const kindLabel = rateRow.ACCOUNT_TYPE === 'DEPOSIT'
      ? 'Вклад'
      : status[rateRow.ACCOUNT_TYPE] || rateRow.ACCOUNT_TYPE;

    formContainer.innerHTML = `<h2>Тариф ${escapeHtml(rateRow.PRODUCT_CODE)}</h2>`
      + `<p>${escapeHtml(rateRow.PRODUCT_NAME)} · ${escapeHtml(kindLabel)} · ${escapeHtml(rateRow.CURRENCY_CODE)}<br>Текущая ставка: ${escapeHtml(rateRow.ANNUAL_INTEREST_RATE ?? '—')}% годовых</p>`
      + `<form id="rate-edit-form" novalidate>`
      + `<label>Новая ставка, % годовых<input name="rate" value="${escapeHtml(rateRow.ANNUAL_INTEREST_RATE ?? '')}" required></label>`
      + `<label>Дата вступления в силу<input name="effective" type="date" value="${escapeHtml(defaultEffective)}" min="${escapeHtml(defaultEffective)}" required><small>Новую ставку можно назначить начиная с завтрашнего дня.</small></label>`
      + `<button type="submit" class="primary">Назначить ставку</button><output role="status"></output></form>`;

    this.showDialogPreservingScroll();

    const form = formContainer.querySelector('#rate-edit-form');
    form.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(form, async (data, output) => {
        await this.apiClient.runAction('rate', {
          product: rateRow.PRODUCT_CODE,
          rate: data.rate,
          effective: data.effective
        });
        output.textContent = `Ставка ${data.rate}% назначена с ${data.effective}.`;
        await onUpdated?.();
      });
    };
  }

  openCardStatusModal(cardRow, onUpdated) {
    if (this.dialogElement.open || !cardRow) return;

    const formContainer = queryElement('#form');
    const knownStatuses = Object.keys(officeSelectOptions.status);
    const statusOptionsHtml = Object.entries(officeSelectOptions.status)
      .map(([value, label]) => `<option value="${value}" ${cardRow.CARD_STATUS === value ? 'selected' : ''}>${label}</option>`)
      .join('');

    formContainer.innerHTML = `<h2>Карта № ${escapeHtml(cardRow.CARD_ID)}</h2>`
      + `<p data-card-meta></p>`
      + `<form id="card-status-modal-form" novalidate>`
      + `<label>Новый статус<select name="status" required>${knownStatuses.includes(cardRow.CARD_STATUS) ? '' : '<option value="">Выберите статус</option>'}${statusOptionsHtml}</select></label>`
      + `<label>Причина<input name="reason" placeholder="Необязательно"></label>`
      + `<button type="submit" class="primary">Сохранить статус</button><output role="status"></output></form>`;

    this.showDialogPreservingScroll();
    this.dialogElement.scrollTop = 0;

    const metaElement = formContainer.querySelector('[data-card-meta]');
    const form = formContainer.querySelector('#card-status-modal-form');
    const statusSelect = form.elements.status;

    const updateCardMeta = () => {
      const currentStatusLabel = status[cardRow.CARD_STATUS] || cardRow.CARD_STATUS;
      metaElement.innerHTML = `${escapeHtml(cardRow.CARD_MASKED)} · ${escapeHtml(cardRow.CARD_HOLDER_NAME)}<br>Счёт ${escapeHtml(cardRow.ACCOUNT_NUMBER)} · ${escapeHtml(cardRow.CARD_TYPE_NAME)} · ${escapeHtml(cardRow.PAYMENT_SYSTEM)} · Статус: ${escapeHtml(currentStatusLabel)}`;
    };
    updateCardMeta();

    form.onsubmit = (event) => {
      event.preventDefault();
      const nextStatus = statusSelect.value;
      this.apiClient.submitForm(form, async (data, output) => {
        if (!nextStatus) throw Error('Выберите статус карты.');
        statusSelect.disabled = true;
        try {
          await this.apiClient.runAction('card-status', {
            card: cardRow.CARD_ID,
            status: nextStatus,
            reason: data.reason
          });
          cardRow.CARD_STATUS = nextStatus;
          updateCardMeta();
          output.textContent = `Статус карты обновлён: ${officeSelectOptions.status[nextStatus] || nextStatus}.`;
          await onUpdated?.();
        } finally {
          statusSelect.disabled = false;
        }
      });
    };
  }

  openCreateStaffForm() {
    const formContainer = queryElement('#form');
    formContainer.innerHTML = '<h2>Добавить сотрудника</h2><form novalidate>'
      + '<label>Фамилия<input name="last" autocomplete="family-name" placeholder="Иванов" required></label>'
      + '<label>Имя<input name="first" autocomplete="given-name" placeholder="Иван" required></label>'
      + '<label>Отчество<input name="father" autocomplete="additional-name" placeholder="Необязательно"></label>'
      + '<label>Логин<input name="login" autocomplete="off" placeholder="ManagerIvan" required></label>'
      + '<label>Пароль<input name="password" type="password" autocomplete="new-password" placeholder="От 8 символов" required></label>'
      + '<label>Должность<select name="role" required><option value="">Выберите должность</option>'
      + '<option value="manager">Менеджер</option><option value="director">Директор</option></select></label>'
      + '<p>После добавления сотрудник сможет войти во вкладке для сотрудников с указанным логином, паролем и должностью.</p>'
      + '<button type="submit" class="primary">Добавить сотрудника</button><output role="status"></output></form>';

    this.showDialogPreservingScroll();
    const form = formContainer.querySelector('form');
    form.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(form, async (data, output) => {
        const result = await this.apiClient.runAction('create-staff', data);
        form.querySelector('button[type=submit]').hidden = true;
        output.textContent = `Сотрудник добавлен · № ${result.id}`;
        await this.onStaffUpdated?.();
      });
    };
  }

  formatAccountStatementText(rows, account, daysValue) {
    const periodDays = Math.max(1, Number(daysValue) || 30);
    const now = new Date();
    const fromDate = new Date(now.getTime() - (periodDays - 1) * 86_400_000);
    const profile = this.getClientProfile?.();
    const ownerName = profile
      ? [profile.LAST_NAME, profile.FIRST_NAME, profile.FATHER_NAME].filter(Boolean).join(' ')
      : '';
    const currency = account?.CURRENCY_CODE || rows[0]?.CURRENCY_CODE || 'BYN';
    const accountTypeLabel = account?.ACCOUNT_TYPE
      ? (account.ACCOUNT_TYPE === 'DEPOSIT' ? 'Вклад' : status[account.ACCOUNT_TYPE] || account.ACCOUNT_TYPE)
      : '—';
    const accountStatusLabel = account?.ACCOUNT_STATUS
      ? (status[account.ACCOUNT_STATUS] || account.ACCOUNT_STATUS)
      : '—';

    let creditCents = 0;
    let debitCents = 0;
    let creditCount = 0;
    let debitCount = 0;
    for (const row of rows) {
      if (row.OPERATION_STATUS !== 'COMPLETED') continue;
      const cents = Math.round(Number(row.AMOUNT || 0) * 100);
      if (row.DIRECTION === 'CREDIT') {
        creditCents += cents;
        creditCount++;
      } else {
        debitCents += cents;
        debitCount++;
      }
    }

    const lines = [
      '========================================================================',
      'ОАО «БАНК ИНТЕГРАЛ» (БИК BNKB)',
      'ВЫПИСКА ПО БАНКОВСКОМУ СЧЁТУ',
      `Дата и время формирования: ${now.toLocaleString('ru-RU')}`,
      `Период выписки:            с ${fromDate.toLocaleDateString('ru-RU')} по ${now.toLocaleDateString('ru-RU')} (${periodDays} дн.)`,
      '========================================================================',
      ''
    ];

    if (ownerName) {
      lines.push(`Владелец счёта:   ${ownerName}`);
    }
    if (account?.ACCOUNT_NUMBER) {
      lines.push(`Номер счёта IBAN: ${account.ACCOUNT_NUMBER}`);
    } else if (account?.ACCOUNT_ID) {
      lines.push(`Счёт №:           ${account.ACCOUNT_ID}`);
    }
    lines.push(`Тип счёта:        ${accountTypeLabel}`);
    lines.push(`Валюта счёта:     ${currency}`);
    lines.push(`Статус счёта:     ${accountStatusLabel}`);
    lines.push('');
    lines.push('СВОДКА ОБОРОТОВ ЗА ПЕРИОД (ВЫПОЛНЕННЫЕ ОПЕРАЦИИ)');

    if (account && account.BALANCE != null) {
      const closingCents = Math.round(Number(account.BALANCE) * 100);
      const openingCents = closingCents - creditCents + debitCents;
      lines.push(`Расчётный остаток на начало периода: ${formatMoney(openingCents / 100)} ${currency}`);
      lines.push(`Всего зачислено (${creditCount} опер.):          +${formatMoney(creditCents / 100)} ${currency}`);
      lines.push(`Всего списано (${debitCount} опер.):            -${formatMoney(debitCents / 100)} ${currency}`);
      lines.push(`Исходящий остаток на дату выписки:   ${formatMoney(closingCents / 100)} ${currency}`);
    } else {
      lines.push(`Всего зачислено (${creditCount} опер.): +${formatMoney(creditCents / 100)} ${currency}`);
      lines.push(`Всего списано (${debitCount} опер.):   -${formatMoney(debitCents / 100)} ${currency}`);
    }

    lines.push('');
    lines.push(`ОПЕРАЦИИ ЗА ПЕРИОД (${rows.length})`);
    lines.push('------------------------------------------------------------------------');

    if (!rows.length) {
      lines.push('За указанный период операций по счёту не найдено.');
    } else {
      for (const row of rows) {
        const timestamp = row.CREATED_AT ? new Date(row.CREATED_AT).toLocaleString('ru-RU') : '—';
        const opType = status[row.OPERATION_TYPE] || row.OPERATION_TYPE;
        const directionLabel = row.DIRECTION === 'CREDIT' ? 'Зачисление' : 'Списание';
        const sign = row.DIRECTION === 'CREDIT' ? '+' : '-';
        const rowCurrency = row.CURRENCY_CODE || currency;
        const opStatus = status[row.OPERATION_STATUS] || row.OPERATION_STATUS;
        lines.push(`${timestamp} | № ${row.OPERATION_ID} | ${opType} (${directionLabel}) | ${sign}${formatMoney(row.AMOUNT)} ${rowCurrency} | ${opStatus}`);
        if (row.COUNTERPARTY_ACCOUNT_ID) {
          lines.push(`  Счёт контрагента №: ${row.COUNTERPARTY_ACCOUNT_ID}`);
        }
        if (row.DESCRIPTION) {
          lines.push(`  Назначение: ${row.DESCRIPTION}`);
        }
      }
    }

    lines.push('------------------------------------------------------------------------');
    lines.push('Документ сформирован в системе «Интеграл Онлайн».');
    return `${lines.join('\n')}\n`;
  }

  openActionForm(actionKey) {
    if (this.dialogElement.open) return;
    if (actionKey === 'create-staff') {
      this.openCreateStaffForm();
      return;
    }
    if (actionKey === 'set-role') {
      void this.openStaffRoleForm();
      return;
    }

    const actionConfig = actions[actionKey];
    const formContainer = queryElement('#form');
    const fieldsHtml = actionConfig.fields
      .map((field) => this.renderField(actionKey, field, actionConfig.defaultValues[field.key] ?? ''))
      .join('');
    formContainer.innerHTML = `<h2>${actionConfig.title}</h2><form novalidate>${fieldsHtml}<button class="primary">${actionConfig.button}</button><output></output></form>`;

    const form = formContainer.querySelector('form');
    if (actionKey === 'transfer' || actionKey === 'transfer-phone') {
      form.insertAdjacentHTML('afterbegin', '<p>Перевод доступен только между счетами в одной валюте.</p>');
    }
    if (form.querySelector('.drop')) {
      this.uploadWidget.attach(form);
    }

    if (actionKey === 'import-json') {
      formContainer.querySelector('h2').textContent = 'Импорт и экспорт JSON';
      form.insertAdjacentHTML(
        'beforebegin',
        '<div class="line"><small>Выгрузка операций за последние 90 дней</small><button type="button" class="snapshot">Скачать JSON</button></div><output class="exchange-message"></output>'
      );
      const snapshotButton = formContainer.querySelector('.snapshot');
      snapshotButton.onclick = async () => {
        snapshotButton.disabled = true;
        try {
          const result = await this.apiClient.runAction('export-json', { days: 90 });
          downloadJsonFile(result.json, 'operations.json');
        } catch (error) {
          formContainer.querySelector('.exchange-message').textContent = error.message;
        } finally {
          snapshotButton.disabled = false;
        }
      };
    }

    this.showDialogPreservingScroll();
    const canSubmit = this.lookupPicker.attachAll(form, actionKey);

    form.onsubmit = (event) => {
      event.preventDefault();
      if (!canSubmit()) return;

      this.apiClient.submitForm(form, async (data, output) => {
        if (actionKey === 'payment' && !String(data.description || '').trim()) {
          throw Error('Выберите услугу из списка.');
        }

        const filePicker = form.querySelector('[type=file]');
        if (filePicker) {
          filePicker.disabled = true;
          form.elements.payload.readOnly = true;
        }

        let result;
        try {
          result = await this.apiClient.runAction(actionKey, data);
        } finally {
          if (filePicker) {
            filePicker.disabled = false;
            form.elements.payload.readOnly = false;
          }
        }

        if (result.rows) {
          if (actionKey === 'statement') {
            const account = this.getAccountById?.(data.account);
            const statementText = this.formatAccountStatementText(result.rows, account, data.days);
            const stamp = new Date().toISOString().slice(0, 10);
            const accountNumber = account?.ACCOUNT_NUMBER || `account-${data.account}`;
            downloadTextFile(statementText, `statement-${accountNumber}-${stamp}.txt`);
            output.textContent = `Выписка сформирована и скачана (${result.rows.length} опер.).`;
            return;
          }
          output.innerHTML = defaultRecordRenderer.renderTable(result.rows);
          return;
        }
        if (result.json != null) {
          downloadJsonFile(result.json, `${actionKey}.json`);
          output.textContent = 'Выписка скачана';
          return;
        }

        output.textContent = 'Готово'
          + (result.id ? ` · № ${result.id}` : '')
          + (result.iban ? ` · ${result.iban}` : '')
          + (result.count != null ? ` · Загружено записей: ${result.count}` : '');
        form.querySelector('button').hidden = true;

        if (result.clientCount != null) {
          output.textContent = `Импорт завершён. Клиенты — ${result.clientCount.toLocaleString('ru-RU')} · Счета — ${result.accountCount.toLocaleString('ru-RU')} · Операции — ${result.count.toLocaleString('ru-RU')}`;
        }
        if (result.total != null) {
          output.textContent += ` · Всего строк в базе на момент импорта: ${result.total.toLocaleString('ru-RU')}`;
        }
        if (result.elapsed != null) {
          output.textContent += ` · ${(result.elapsed / 1000).toFixed(2)} с`;
        }
        if (this.role === 'client') {
          await this.onClientActionComplete();
        } else if (['open-account', 'create-product'].includes(actionKey)) {
          await this.onTableUpdated?.();
        }
      });
    };
  }
}
