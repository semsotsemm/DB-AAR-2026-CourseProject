import { employeeStatusLabels, pageActions, staffRoleLabels, status } from '../../catalog.js';
import {
  AdminStatsCharts,
  AuditLogsCharts,
  OperationsLineChart
} from '../charts/operation-charts.js';
import { CardOrderModal, CardVisualRenderer } from '../components/card-order-modal.js';
import { OfficeFormModal } from '../components/office-form-modal.js';
import { ReportTableComponent } from '../components/report-table.js';
import { RequestModalController } from '../components/request-modals.js';
import {
  defaultRecordRenderer,
  downloadTextFile,
  escapeHtml,
  formatFieldValue,
  formatMoney,
  queryElement,
  renderIcon,
  renderPeriodSelect
} from '../dom-utils.js';

const NEW_ACCOUNT_REQUEST_BUTTON = '<button class="primary" data-request="new">Подать заявку на открытие счёта</button>';

export class CabinetController {
  static OVERVIEW_SECTION_TITLES = {
    clients: 'Клиенты',
    accounts: 'Счета',
    cards: 'Карты',
    rates: 'Тарифы'
  };

  static ACCOUNT_REQUEST_STATUS_LABELS = {
    APPROVED: 'Счёт открыт',
    PENDING: 'На рассмотрении',
    REJECTED: 'Отклонена'
  };

  static CARD_ORDER_STATUS_LABELS = {
    APPROVED: 'Карта выпущена',
    PENDING: 'На рассмотрении',
    REJECTED: 'Отклонена'
  };

  constructor({ officeElement, apiClient, themeManager }) {
    this.officeElement = officeElement;
    this.contentElement = queryElement('#content');
    this.dialogElement = queryElement('dialog');
    this.role = officeElement.dataset.role;
    this.page = officeElement.dataset.page;
    this.isClient = this.role === 'client';
    this.isAdmin = this.role === 'admin';

    this.apiClient = apiClient;
    this.themeManager = themeManager;

    this.accounts = [];
    this.profile = null;
    this.selectedAccountId = '';
    this.activeTableReload = null;
    this.selectedDays = 30;
    this.cardOrders = [];
    this.cardPrices = [];
    this.registrations = [];
    this.accountRequests = [];

    this.operationsLineChart = new OperationsLineChart(themeManager);
    this.auditLogsCharts = new AuditLogsCharts(themeManager);
    this.adminStatsCharts = new AdminStatsCharts(themeManager, this.operationsLineChart);

    this.reportTable = new ReportTableComponent({
      apiClient,
      getDays: () => this.selectedDays,
      setDays: (nextDays) => {
        this.selectedDays = nextDays;
      }
    });

    this.officeFormModal = new OfficeFormModal({
      dialogElement: this.dialogElement,
      apiClient,
      role: this.role,
      getAccountOptionsHtml: () => this.renderAccountOptionsHtml(),
      getAccountById: (accountId) => this.accounts.find((account) => String(account.ACCOUNT_ID) === String(accountId)),
      getClientProfile: () => this.profile,
      onClientActionComplete: () => this.load(),
      onStaffUpdated: () => (this.isAdmin && this.page === 'staff' ? this.loadAdminStaff(pageActions.admin.staff) : Promise.resolve()),
      onTableUpdated: () => this.activeTableReload?.()
    });

    this.cardOrderModal = new CardOrderModal({
      dialogElement: this.dialogElement,
      apiClient,
      getAccountOptionsHtml: () => this.renderAccountOptionsHtml(),
      onUpdated: () => this.refresh()
    });

    this.requestModals = new RequestModalController({
      dialogElement: this.dialogElement,
      apiClient,
      cardOrderModal: this.cardOrderModal,
      formatRequestTitle: (row) => this.formatRequestTitle(row),
      onRefresh: () => this.refresh()
    });
  }

  init() {
    this.themeManager.subscribe(() => {
      if (this.auditLogsCharts.lastLogRows && queryElement('#plot-DAY')) {
        this.auditLogsCharts.redraw();
      } else if (this.adminStatsCharts.lastStatsRows && queryElement('.bars canvas')) {
        this.adminStatsCharts.redraw();
      } else {
        this.operationsLineChart.redraw();
      }
    });

    if (!this.isClient) {
      window.addEventListener('focus', () => {
        if (!this.dialogElement.open) {
          if (this.page === 'requests') {
            this.refresh({ silent: true });
          } else {
            this.loadPendingRequests().catch(() => {});
          }
        }
      });
    }

    this.dialogElement.addEventListener('close', () => {
      const formContainer = queryElement('#form');
      if (queryElement('.identity') || formContainer?.textContent.includes('ПИН карты Classic')) {
        formContainer.replaceChildren();
      }
    });

    queryElement('.dismiss').onclick = () => this.dialogElement.close();

    this.contentElement.onclick = (event) => {
      const requestButton = event.target.closest('[data-request]');
      if (requestButton) {
        this.requestModals
          .handleAction(requestButton.dataset.request, requestButton.dataset.id, {
            requests: this.accountRequests,
            orders: this.cardOrders,
            activeAccounts: this.accounts,
            prices: this.cardPrices
          })
          .catch((error) => {
            queryElement('#form').textContent = error.message;
          });
        return;
      }

      const actionButton = event.target.closest('[data-act]');
      if (actionButton) {
        this.officeFormModal.openActionForm(actionButton.dataset.act);
        return;
      }

      const reportButton = event.target.closest('[data-download-report]');
      if (reportButton) {
        const reportKey = reportButton.dataset.downloadReport;
        const statusOutput = this.contentElement.querySelector('.report-status');
        reportButton.disabled = true;
        if (statusOutput) {
          statusOutput.className = 'report-status';
          statusOutput.textContent = 'Формирование отчёта…';
        }
        this.apiClient
          .runAction('text-report', { report: reportKey, days: this.selectedDays })
          .then((result) => {
            const stamp = new Date().toISOString().slice(0, 10);
            downloadTextFile(result.text, `report-${reportKey}-${stamp}.txt`);
            if (statusOutput) {
              statusOutput.textContent = 'Отчёт сформирован и скачан.';
            }
          })
          .catch((error) => {
            if (statusOutput) {
              statusOutput.className = 'report-status error';
              statusOutput.textContent = error.message;
            }
          })
          .finally(() => {
            reportButton.disabled = false;
          });
      }
    };

    this.refresh();
  }

  renderAccountOptionsHtml() {
    return this.accounts
      .map((account) => (
        `<option value="${account.ACCOUNT_ID}" ${account.ACCOUNT_ID == this.selectedAccountId ? 'selected' : ''}>${escapeHtml(account.CURRENCY_CODE)} · ${escapeHtml(account.ACCOUNT_NUMBER)}</option>`
      ))
      .join('');
  }

  formatRequestTitle(requestRow) {
    return (
      `${formatFieldValue('ACCOUNT_TYPE', requestRow.ACCOUNT_TYPE)} · ${escapeHtml(requestRow.CURRENCY_CODE)}`
      + (requestRow.PRODUCT_NAME ? ` · ${escapeHtml(requestRow.PRODUCT_NAME)}` : '')
    );
  }

  renderApplicantInfoButton(record, entityType) {
    return `<button class="client-link" data-request="info-${entityType}" data-id="${record.REQUEST_ID}">${renderIcon('user-round')}Клиент № ${record.USER_ID}</button>`;
  }

  renderEmptyAccountsBlock() {
    return `<article class="welcome"><h2>У вас пока нет счетов</h2><p>Выберите тип счёта и валюту. Заявку увидят администратор и сотрудники банка. После одобрения менеджером или директором счёт появится здесь.</p>${NEW_ACCOUNT_REQUEST_BUTTON}</article>`;
  }

  renderAccountCard(account) {
    return `<article class="account-detail">
<header><div><h3>${formatFieldValue('ACCOUNT_TYPE', account.ACCOUNT_TYPE)} · ${escapeHtml(account.CURRENCY_CODE)}</h3>
<small>Счёт № ${escapeHtml(account.ACCOUNT_ID)} · ${escapeHtml(account.ACCOUNT_NUMBER)}</small></div>
<strong>${formatMoney(account.BALANCE)} ${escapeHtml(account.CURRENCY_CODE)}</strong></header>
${defaultRecordRenderer.renderRecords([account])}
</article>`;
  }

  renderTotalBalancesHtml() {
    const centsByCurrency = new Map();
    for (const account of this.accounts) {
      if (account.ACCOUNT_STATUS === 'CLOSED') continue;
      const currency = account.CURRENCY_CODE;
      centsByCurrency.set(
        currency,
        (centsByCurrency.get(currency) ?? 0) + Math.round(Number(account.BALANCE) * 100)
      );
    }

    return [...centsByCurrency]
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([currency, cents]) => `<span>${formatMoney(cents / 100)} ${escapeHtml(currency)}</span>`)
      .join('');
  }

  renderRegistrationQueueHtml() {
    const ticketsHtml = this.registrations
      .map((row) => `<div class="ticket"><div><small>Анкета № ${row.USER_ID} · ${formatFieldValue('REGISTERED_AT', row.REGISTERED_AT)}</small>
<strong>${escapeHtml([row.LAST_NAME, row.FIRST_NAME, row.FATHER_NAME].filter(Boolean).join(' '))}</strong></div>
<button type="button" class="primary" data-request="registration" data-id="${row.USER_ID}">Проверить анкету</button></div>`)
      .join('') || '<p>Новых анкет нет.</p>';

    return `<article class="queue"><div class="line"><h3>Подтверждение регистрации · ${this.registrations[0]?.TOTAL || 0}</h3>
<div class="line">
  <button type="button" data-request="registration-history">Последние обработанные</button>
  <button type="button" data-request="reload">${renderIcon('refresh-cw')} Обновить</button>
</div></div><div class="queue-list">${ticketsHtml}</div></article>`;
  }

  renderAccountRequestQueueHtml() {
    const header = `<div class="line"><h3>${this.isClient ? 'Мои заявки' : 'Заявки на открытие счёта'}</h3><button data-request="reload">${renderIcon('refresh-cw')} Обновить</button></div>`;
    const ticketsHtml = this.accountRequests
      .map((row) => {
        const decisionButtons = !this.isClient && !this.isAdmin && row.STATUS === 'PENDING'
          ? `<button data-request="decline" data-id="${row.REQUEST_ID}">Отклонить</button><button class="primary" data-request="approve" data-id="${row.REQUEST_ID}">Открыть счёт</button>`
          : '';
        return `<div class="ticket">
<div><small>№ ${row.REQUEST_ID} · ${formatFieldValue('CREATED_AT', row.CREATED_AT)}${this.isClient ? '' : this.renderApplicantInfoButton(row, 'account')}</small>
<strong>${this.formatRequestTitle(row)}</strong>
${row.REASON ? `<small>Причина отказа · ${escapeHtml(row.REASON)}</small>` : ''}
${row.ACCOUNT_NUMBER ? `<small>${escapeHtml(row.ACCOUNT_NUMBER)}</small>` : ''}</div>
<div class="line"><b>${CabinetController.ACCOUNT_REQUEST_STATUS_LABELS[row.STATUS]}</b>${decisionButtons}</div>
</div>`;
      })
      .join('') || '<p>Заявок пока нет.</p>';

    return `<article class="queue">${header}${ticketsHtml}</article>`;
  }

  renderCardOrderQueueHtml() {
    const ticketsHtml = this.cardOrders
      .map((row) => {
        const decisionButtons = !this.isClient && !this.isAdmin && row.STATUS === 'PENDING'
          ? `<button data-request="card-decline" data-id="${row.REQUEST_ID}">Отклонить</button><button class="primary" data-request="card-approve" data-id="${row.REQUEST_ID}">Выпустить карту</button>`
          : '';
        return `<div class="ticket">
<div class="thumb">${CardVisualRenderer.renderCard(row, CardVisualRenderer.getDesignUrl(row))}</div><div><small>№ ${row.REQUEST_ID} · ${formatFieldValue('CREATED_AT', row.CREATED_AT)}</small>
${this.isClient ? '' : this.renderApplicantInfoButton(row, 'card')}<strong>${escapeHtml(row.HOLDER)} · счёт …${escapeHtml(row.ACCOUNT_NUMBER.slice(-6))}</strong><small>Выпуск ${row.ISSUE_FEE} BYN · ${row.MONTHLY_FEE} BYN/мес.${row.NEXT_FEE_ON ? ` · Списание ${formatFieldValue('CREATED_AT', row.NEXT_FEE_ON)}` : ''}</small>
${row.REASON ? `<small>Причина отказа · ${escapeHtml(row.REASON)}</small>` : ''}</div>
<div class="line"><b>${CabinetController.CARD_ORDER_STATUS_LABELS[row.STATUS]}</b>${decisionButtons}</div></div>`;
      })
      .join('') || '<p>Заявок пока нет.</p>';

    return `<article class="queue"><div class="line"><h3>Заявки на выпуск карт</h3><button data-request="reload">${renderIcon('refresh-cw')} Обновить</button></div>${ticketsHtml}</article>`;
  }

  async loadCardOrders() {
    this.cardOrders = (await this.apiClient.runAction('card-orders')).rows;
    return this.cardOrders;
  }

  async loadPendingRequests() {
    const actionName = this.isClient ? 'my-requests' : this.isAdmin ? 'admin-requests' : 'staff-requests';
    this.accountRequests = (await this.apiClient.runAction(actionName)).rows;

    if (!this.isClient) {
      this.registrations = (await this.apiClient.runAction('registrations')).rows;
      await this.loadCardOrders();
    }

    const totalPending = (this.registrations[0]?.TOTAL || 0)
      + (this.accountRequests[0]?.PENDING_COUNT || 0)
      + (this.isClient ? 0 : this.cardOrders[0]?.PENDING_COUNT || 0);

    const requestsNavLink = queryElement('aside a[href="/bank/requests"]');
    if (requestsNavLink) {
      requestsNavLink.querySelector('b')?.remove();
      if (totalPending) {
        requestsNavLink.insertAdjacentHTML('beforeend', `<b>${totalPending}</b>`);
      }
    }
    return totalPending;
  }

  async loadClientOverview(actionTools) {
    const data = await this.apiClient.post('overview', {
      account: this.selectedAccountId || undefined,
      days: this.selectedDays
    });
    this.accounts = data.accounts;
    this.profile = data.profile ?? this.profile;
    this.selectedAccountId = data.account ?? '';

    if (!this.accounts.length) {
      await this.loadPendingRequests();
      this.contentElement.innerHTML =
        this.renderEmptyAccountsBlock()
        + (this.accountRequests.length ? this.renderAccountRequestQueueHtml() : '');
      return;
    }

    const operations = data.rows;
    const chartCurrencies = data.currency
      ? [data.currency]
      : [...new Set(this.accounts.map((account) => account.CURRENCY_CODE))].sort();
    const defaultCurrency = chartCurrencies.includes('BYN') ? 'BYN' : chartCurrencies[0];

    const chartCurrencyOptions = chartCurrencies
      .map((currency) => `<option value="${escapeHtml(currency)}" ${currency === defaultCurrency ? 'selected' : ''}>${escapeHtml(currency)}</option>`)
      .join('');
    const movementsHtml = operations
      .map((row) => `<div class="movement">${renderIcon(row.DIRECTION === 'CREDIT' ? 'arrow-down-left' : 'arrow-up-right')}
<div>${escapeHtml(row.DESCRIPTION || status[row.OPERATION_TYPE])}
<small>${formatFieldValue('CREATED_AT', row.CREATED_AT)} · ${formatFieldValue('OPERATION_STATUS', row.OPERATION_STATUS)} · Счёт № ${escapeHtml(row.ACCOUNT_ID)}</small></div>
<b>${row.DIRECTION === 'CREDIT' ? '+' : '−'}${formatMoney(row.AMOUNT)} ${escapeHtml(row.CURRENCY_CODE)}</b></div>`)
      .join('') || '<p>Записей пока нет.</p>';

    this.contentElement.innerHTML = `<article class="balance"><small>Общий остаток по счетам</small>
<h2 class="balance-totals">${this.renderTotalBalancesHtml() || '—'}</h2>
<label class="history-filter">Счёт для истории
<select id="account"><option value="">Все счета</option>${this.renderAccountOptionsHtml()}</select></label></article>
${defaultRecordRenderer.renderActionButtons(actionTools.length ? actionTools : ['transfer', 'transfer-phone', 'payment'])}
<article><div class="line"><h3>Обороты</h3>
<div class="line"><select id="chart-currency" aria-label="Валюта графика">${chartCurrencyOptions}</select>
${renderPeriodSelect(this.selectedDays, { className: '', id: 'days' })}</div>
</div><div id="graph"></div></article>
<article><h3>История операций</h3>${movementsHtml}
${operations.length === 200 ? '<p>График и история учитывают первые 200 записей.</p>' : ''}</article>`;

    const accountFilter = queryElement('#account');
    accountFilter.value = String(this.selectedAccountId);
    accountFilter.onchange = (event) => {
      this.selectedAccountId = event.target.value;
      this.refresh();
    };
    queryElement('#days').onchange = (event) => {
      this.selectedDays = Number(event.target.value);
      this.refresh();
    };

    const drawCurrencyChart = (currency) =>
      this.operationsLineChart.renderFromOperations(
        operations.filter((row) => row.CURRENCY_CODE === currency),
        currency,
        this.selectedDays
      );

    queryElement('#chart-currency').onchange = (event) => drawCurrencyChart(event.target.value);
    drawCurrencyChart(defaultCurrency);
  }

  async loadClientCards() {
    const [accountsResponse, cardsResponse, pricesResponse] = await Promise.all([
      this.apiClient.runAction('accounts'),
      this.apiClient.runAction('cards'),
      this.apiClient.runAction('card-prices'),
      this.loadCardOrders()
    ]);

    this.cardPrices = pricesResponse.rows;
    this.accounts = accountsResponse.rows.filter((account) => account.ACCOUNT_STATUS === 'ACTIVE');
    this.selectedAccountId = this.accounts.find(
      (account) => account.CURRENCY_CODE === 'BYN' && account.ACCOUNT_TYPE !== 'DEPOSIT'
    )?.ACCOUNT_ID;

    const offerActionHtml = this.accounts.length
      ? '<button class="primary" data-request="card-new">Заказать карту</button>'
      : '<p>Для выпуска нужен активный счёт.</p><button class="clear" data-request="card-new">Примерить дизайн</button> <a class="primary" href="/bank/accounts">Перейти к счетам</a>';

    const ownedCardsHtml = cardsResponse.rows
      .map((card) => {
        const orderWithDesign = this.cardOrders.find((order) => order.CARD_ID === card.CARD_ID);
        return `<article class="owned">${CardVisualRenderer.renderCard(card, CardVisualRenderer.getDesignUrl(orderWithDesign))}
<div><h3>${escapeHtml(card.CARD_TYPE_NAME)} · ${formatFieldValue('CARD_STATUS', card.CARD_STATUS)}</h3>
${defaultRecordRenderer.renderRecords([{
  CARD_HOLDER_NAME: card.CARD_HOLDER_NAME,
  ACCOUNT_NUMBER: card.ACCOUNT_NUMBER,
  EXPIRY_DATE: card.EXPIRY_DATE,
  CARD_DAILY_LIMIT: card.CARD_DAILY_LIMIT
}])}</div></article>`;
      })
      .join('');

    this.contentElement.innerHTML = `<article class="offer"><div><h2>Карта с вашим дизайном</h2><p>Выберите Classic, Gold или Platinum. Оставьте фирменное оформление или загрузите свою фотографию.</p>
${offerActionHtml}</div>
<img class="cat-banner" src="/assets/cat.png" alt="Карта с котом"></article>
${this.cardOrders.length ? this.renderCardOrderQueueHtml() : ''}
${ownedCardsHtml}`;
  }

  async loadAdminOverview() {
    this.contentElement.innerHTML = `<article class="trend"><div class="line"><h3>Обороты в BYN</h3>${renderPeriodSelect(this.selectedDays, { className: '', id: 'range', ariaLabel: 'Период графиков' })}</div><div id="graph"></div></article>
<div class="breakdown"><article><h3>Операции по дням</h3><small id="total"></small><div class="bars"><canvas aria-label="Количество операций по дням"></canvas></div></article>
<article><h3>Активные счета</h3><small>На текущую дату</small><div class="mix"><div class="disc"><canvas aria-label="Счета по типам"></canvas></div><div id="types"></div></div></article></div>
<article><h3>Сверка остатков</h3><div id="report"></div></article>`;

    this.reportTable.mount('balances');
    try {
      const { rows } = await this.apiClient.runAction('bank-stats', { days: this.selectedDays });
      this.adminStatsCharts.render(rows);
    } catch (error) {
      queryElement('#graph').textContent = error.message;
      queryElement('.breakdown').hidden = true;
    }

    queryElement('#range').onchange = async (event) => {
      const select = event.target;
      select.disabled = true;
      try {
        const result = await this.apiClient.runAction('bank-stats', { days: select.value });
        this.selectedDays = Number(select.value);
        this.adminStatsCharts.render(result.rows);
      } catch (error) {
        this.contentElement.textContent = error.message;
      } finally {
        select.disabled = false;
      }
    };
  }

  async loadAuditView({ reportAction = 'report-page', statsAction = 'log-stats' } = {}) {
    const graphEntries = Object.entries(AuditLogsCharts.GRAPH_TITLES);
    const savedPlots = localStorage.getItem('integral.logCharts')?.split(',') || graphEntries.map(([key]) => key);

    const plotButtonsHtml = graphEntries
      .map(([key, title]) => `<button data-plot="${key}" aria-pressed="${savedPlots.includes(key)}">${title}</button>`)
      .join('');
    const plotPanelsHtml = graphEntries
      .map(([key]) => `<article id="plot-${key}" ${savedPlots.includes(key) ? '' : 'hidden'}></article>`)
      .join('');

    this.contentElement.insertAdjacentHTML(
      'beforeend',
      `<div class="log-controls">${renderPeriodSelect(this.selectedDays)}${plotButtonsHtml}</div><div class="log-charts">${plotPanelsHtml}</div><article><h3>События</h3><div id="report"></div></article>`
    );

    const periodSelect = queryElement('.log-controls select');
    const updateAuditView = async () => {
      periodSelect.disabled = true;
      this.reportTable.mount('audit', { actionName: reportAction });
      try {
        const { rows } = await this.apiClient.runAction(statsAction, { days: this.selectedDays });
        this.auditLogsCharts.render(rows);
      } finally {
        periodSelect.disabled = false;
      }
    };

    periodSelect.onchange = () => {
      this.selectedDays = Number(periodSelect.value);
      updateAuditView().catch((error) => {
        this.contentElement.textContent = error.message;
      });
    };

    for (const button of document.querySelectorAll('[data-plot]')) {
      button.onclick = () => {
        const panel = queryElement(`#plot-${button.dataset.plot}`);
        panel.hidden = !panel.hidden;
        button.setAttribute('aria-pressed', !panel.hidden);
        const visiblePlots = graphEntries
          .map(([key]) => key)
          .filter((key) => !queryElement(`#plot-${key}`).hidden);
        localStorage.setItem('integral.logCharts', visiblePlots.join(','));
        this.auditLogsCharts.redraw();
      };
    }

    await updateAuditView();
  }

  async loadAdminStaff(actionTools) {
    const { rows } = await this.apiClient.runAction('staff-roles');
    this.staffRows = rows;
    const bodyHtml = rows.length
      ? `<p><small>Нажмите на сотрудника в таблице, чтобы изменить его данные, роль, пароль или статус.</small></p><div class="scroll"><table><thead><tr><th>ID</th><th>Сотрудник</th><th>Логин</th><th>Должность</th><th>Статус</th></tr></thead><tbody>${rows.map((row) => `<tr class="clickable-row" data-staff-id="${escapeHtml(row.EMPLOYEE_ID)}" tabindex="0"><td>${escapeHtml(row.EMPLOYEE_ID)}</td><td>${escapeHtml([row.LAST_NAME, row.FIRST_NAME, row.FATHER_NAME].filter(Boolean).join(' '))}</td><td>${escapeHtml(row.WEB_LOGIN)}</td><td>${escapeHtml(staffRoleLabels[row.STAFF_ROLE] || row.STAFF_ROLE)}</td><td>${escapeHtml(employeeStatusLabels[row.EMPLOYEE_STATUS] || row.EMPLOYEE_STATUS || 'Активен')}</td></tr>`).join('')}</tbody></table></div>`
      : '<p>Сотрудников с доступом к сайту пока нет.</p>';

    this.contentElement.innerHTML =
      defaultRecordRenderer.renderActionButtons(actionTools)
      + `<article><h3>Сотрудники с доступом к сайту</h3>${bodyHtml}</article>`;

    const tableBody = this.contentElement.querySelector('tbody');
    if (tableBody) {
      const openRow = (rowEl) => {
        const employee = this.staffRows.find((item) => String(item.EMPLOYEE_ID) === rowEl.dataset.staffId);
        if (employee) this.officeFormModal.openStaffRoleForm(employee);
      };
      tableBody.onclick = (event) => {
        const rowEl = event.target.closest('tr[data-staff-id]');
        if (rowEl) openRow(rowEl);
      };
      tableBody.onkeydown = (event) => {
        if (event.key !== 'Enter') return;
        const rowEl = event.target.closest('tr[data-staff-id]');
        if (rowEl) {
          event.preventDefault();
          openRow(rowEl);
        }
      };
    }
  }

  async load() {
    this.activeTableReload = null;
    if (this.isClient && this.page === 'cards') {
      return this.loadClientCards();
    }

    if (!this.isClient) {
      if (this.page === 'requests') {
        await this.loadPendingRequests();
        this.contentElement.innerHTML =
          this.renderRegistrationQueueHtml()
          + this.renderAccountRequestQueueHtml()
          + this.renderCardOrderQueueHtml();
        return;
      }
      this.loadPendingRequests().catch(() => {});
    }

    if (this.isAdmin && this.page === 'overview') {
      return this.loadAdminOverview();
    }

    const actionTools = pageActions[this.role][this.page] || [];

    if (this.isClient && ['overview', 'operations'].includes(this.page)) {
      return this.loadClientOverview(actionTools);
    }

    if (this.isClient) {
      const { rows } = await this.apiClient.runAction(this.page);
      if (this.page === 'accounts') {
        this.accounts = rows;
        await this.loadPendingRequests();
        this.contentElement.innerHTML =
          (rows.length ? NEW_ACCOUNT_REQUEST_BUTTON : this.renderEmptyAccountsBlock())
          + defaultRecordRenderer.renderActionButtons(rows.length ? actionTools : ['products'])
          + (this.accountRequests.length ? this.renderAccountRequestQueueHtml() : '')
          + rows.map((account) => this.renderAccountCard(account)).join('');
        return;
      }

      this.contentElement.innerHTML =
        defaultRecordRenderer.renderActionButtons(actionTools)
        + `<article>${defaultRecordRenderer.renderRecords(rows)}</article>`;
      return;
    }

    if (this.role === 'director' && this.page === 'overview') {
      this.contentElement.replaceChildren();
      return this.loadAuditView({
        reportAction: 'director-audit-page',
        statsAction: 'director-log-stats'
      });
    }

    if (this.page === 'overview' && !this.isAdmin) {
      this.contentElement.innerHTML = Object.entries(pageActions[this.role])
        .filter(([, keys]) => keys.length)
        .map(([sectionKey, keys]) => `<h3>${CabinetController.OVERVIEW_SECTION_TITLES[sectionKey]}</h3>${defaultRecordRenderer.renderActionButtons(keys)}`)
        .join('');
      return;
    }

    this.contentElement.innerHTML = actionTools.length
      ? defaultRecordRenderer.renderActionButtons(actionTools)
      : '';

    if (this.isAdmin && this.page === 'staff') {
      return this.loadAdminStaff(actionTools);
    }

    if (this.isAdmin && this.page === 'exchange') {
      this.contentElement.innerHTML = '<article class="exchange-panel"><h2>Обмен данными JSON</h2><button class="primary" data-act="import-json">Импорт и экспорт</button></article>';
      return;
    }

    if (this.isAdmin) {
      if (this.page === 'audit') {
        return this.loadAuditView();
      }
      if (['clients', 'accounts', 'operations'].includes(this.page)) {
        this.contentElement.insertAdjacentHTML(
          'beforeend',
          `<div class="tools"><button type="button" data-download-report="${this.page}">${renderIcon('file-text')}Сформировать отчёт</button></div><output class="report-status" role="status"></output>`
        );
      }
      this.contentElement.insertAdjacentHTML('beforeend', '<article><div id="report"></div></article>');
      if (this.page === 'clients') {
        this.reportTable.mount('clients', {
          onRowClick: (row, reload) => this.officeFormModal.openClientEditForm(row, reload)
        });
      } else {
        this.reportTable.mount(this.page);
      }
      return;
    }

    if (this.role === 'manager' && ['clients', 'accounts', 'cards'].includes(this.page)) {
      this.contentElement.insertAdjacentHTML('beforeend', '<article><div id="report"></div></article>');
      const handlers = {
        clients: (row) => this.officeFormModal.openClientViewModal(row),
        accounts: (row, reload) => this.officeFormModal.openManagerAccountModal(row, reload),
        cards: (row, reload) => this.officeFormModal.openCardStatusModal(row, reload)
      };
      this.activeTableReload = this.reportTable.mount(this.page, {
        actionName: 'staff-report-page',
        onRowClick: handlers[this.page]
      }).reload;
      return;
    }

    if (this.role === 'director' && ['clients', 'accounts', 'cards', 'rates'].includes(this.page)) {
      this.contentElement.insertAdjacentHTML('beforeend', '<article><div id="report"></div></article>');
      const handlers = {
        clients: (row) => this.officeFormModal.openClientViewModal(row),
        accounts: (row, reload) => this.officeFormModal.openDirectorAccountModal(row, reload),
        cards: (row, reload) => this.officeFormModal.openCardStatusModal(row, reload),
        rates: (row, reload) => this.officeFormModal.openRateEditModal(row, reload)
      };
      this.activeTableReload = this.reportTable.mount(this.page, {
        actionName: 'staff-report-page',
        onRowClick: handlers[this.page]
      }).reload;
    }
  }

  refresh({ silent = false } = {}) {
    if (!silent) {
      this.contentElement.textContent = 'Загрузка…';
    }
    this.load().catch((error) => {
      if (silent) return;
      this.contentElement.innerHTML = `<article><p>${escapeHtml(error.message)}</p><button class="primary">Повторить загрузку</button></article>`;
      this.contentElement.querySelector('button').onclick = () => this.refresh();
    });
  }
}
