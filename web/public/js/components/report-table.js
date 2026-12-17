import { auditActionLabels, captions, operationSeries, status } from '../../catalog.js';
import { escapeHtml, formatFieldValue, queryElement, renderIcon, renderPeriodSelect } from '../dom-utils.js';

export class ReportTableComponent {
  static FILTER_CONFIGS = {
    clients: { hint: 'Все статусы', options: ['ACTIVE', 'PENDING', 'CLOSED', 'FROZEN', 'BLOCKED'] },
    audit: { hint: 'Все действия', options: Object.keys(auditActionLabels) },
    operations: { hint: 'Все операции', options: operationSeries.map((item) => item.type) },
    accounts: { hint: 'Все типы', options: ['CURRENT', 'SAVINGS', 'CREDIT', 'DEPOSIT'] },
    rates: { hint: 'Все типы', options: ['SAVINGS', 'DEPOSIT'] },
    cards: { hint: 'Все статусы', options: ['ACTIVE', 'FROZEN', 'BLOCKED', 'EXPIRED', 'CLOSED'] },
    balances: { hint: 'Все валюты', options: ['BYN', 'USD', 'EUR', 'RUB'] }
  };

  constructor({ apiClient, getDays, setDays }) {
    this.apiClient = apiClient;
    this.getDays = getDays;
    this.setDays = setDays;
  }

  formatCellValue(reportName, fieldKey, rawValue, row) {
    if (fieldKey === 'KYC_VERIFIED' && rawValue === '0' && row.USER_STATUS === 'CLOSED') {
      return 'Не подтверждены';
    }
    if (fieldKey === 'ACTION_TYPE') {
      return auditActionLabels[rawValue] || escapeHtml(rawValue);
    }
    if (fieldKey === 'PASSWORD_STATE') {
      if (rawValue === 'Нет' || rawValue === 'Скрыто') return escapeHtml(rawValue);
      return `<span class="hash-preview" tabindex="0" title="Фрагмент SHA-256 с солью"><span>••••••••</span><code>${escapeHtml(rawValue)}</code></span>`;
    }
    if (fieldKey === 'GENDER') {
      return rawValue === 'M' ? 'Мужской' : 'Женский';
    }
    if (rawValue && ['ACTION_TIMESTAMP', 'CREATED_AT', 'LOGIN_LOCKED_UNTIL', 'REGISTERED_AT', 'ISSUED_AT'].includes(fieldKey)) {
      return new Date(rawValue).toLocaleString('ru-RU');
    }
    if (['accounts', 'rates'].includes(reportName) && fieldKey === 'ACCOUNT_TYPE' && rawValue === 'DEPOSIT') {
      return 'Вклад';
    }
    return formatFieldValue(fieldKey, rawValue);
  }

  mount(reportName, { onRowClick, actionName = 'report-page' } = {}) {
    const host = queryElement('#report');
    if (!host) return;

    const { hint, options } = ReportTableComponent.FILTER_CONFIGS[reportName];
    const getOptionLabel = (optionKey) =>
      auditActionLabels[optionKey]
      || (['accounts', 'rates'].includes(reportName) && optionKey === 'DEPOSIT' ? 'Вклад' : status[optionKey] || optionKey);

    const periodSelectorHtml = reportName === 'operations' ? renderPeriodSelect(this.getDays()) : '';
    const optionsHtml = options
      .map((optionKey) => `<option value="${optionKey}">${getOptionLabel(optionKey)}</option>`)
      .join('');

    host.innerHTML = `<div class="filters"><input type="search" placeholder="Поиск по таблице" aria-label="Поиск по таблице"><select aria-label="Фильтр"><option value="">${hint}</option>${optionsHtml}</select>${periodSelectorHtml}<button class="reset">Сбросить</button></div><div class="results" aria-live="polite"></div>`;

    const resultsArea = host.querySelector('.results');
    const searchInput = host.querySelector('input');
    const filterSelect = host.querySelector('select');
    const initialDirection = ['operations', 'audit'].includes(reportName) ? 'desc' : 'asc';

    let sortColumn = '';
    let sortDirection = initialDirection;
    let skipCount = 0;
    let searchTimer;
    let requestVersion = 0;
    let currentRows = [];

    const reload = async () => {
      const currentVersion = ++requestVersion;
      resultsArea.setAttribute('aria-busy', 'true');
      try {
        const requestPayload = {
          report: reportName,
          skip: skipCount,
          sort: sortColumn,
          direction: sortDirection,
          query: searchInput.value,
          filter: filterSelect.value,
          ...(actionName === 'report-page' || actionName === 'director-audit-page' ? { days: this.getDays() } : {})
        };
        const { rows } = await this.apiClient.runAction(actionName, requestPayload);
        if (requestVersion !== currentVersion) return;
        currentRows = rows;
        if (!rows.length) {
          resultsArea.innerHTML = '<p>Нет записей по заданным условиям.</p>';
          return;
        }

        const columns = Object.keys(rows[0]).filter((key) => key !== 'TOTAL_ROWS');
        const totalRows = rows[0].TOTAL_ROWS;
        if (!sortColumn) sortColumn = columns[0];

        const previousScrollLeft = resultsArea.querySelector('.scroll')?.scrollLeft || 0;
        const headerCells = columns
          .map((column) => {
            const isActiveSort = column === sortColumn;
            const ariaSort = isActiveSort ? (sortDirection === 'asc' ? 'ascending' : 'descending') : 'none';
            const sortIcon = isActiveSort ? (sortDirection === 'asc' ? 'arrow-up' : 'arrow-down') : 'arrow-up-down';
            return `<th aria-sort="${ariaSort}"><button data-sort="${column}">${captions[column] || column} ${renderIcon(sortIcon)}</button></th>`;
          })
          .join('');

        const bodyRows = rows
          .map((row, index) => `<tr${onRowClick ? ` class="clickable-row" data-row-index="${index}" tabindex="0"` : ''}>${columns.map((column) => `<td>${this.formatCellValue(reportName, column, row[column], row)}</td>`).join('')}</tr>`)
          .join('');

        resultsArea.innerHTML = `<div class="scroll"><table><thead><tr>${headerCells}</tr></thead><tbody>${bodyRows}</tbody></table></div><div class="pager"><small>${skipCount + 1}–${skipCount + rows.length} из ${totalRows.toLocaleString('ru-RU')}</small><button data-step="-25" ${skipCount ? '' : 'disabled'}>Назад</button><button data-step="25" ${skipCount + rows.length >= totalRows ? 'disabled' : ''}>Далее</button></div>`;
        resultsArea.querySelector('.scroll').scrollLeft = previousScrollLeft;
      } catch (error) {
        if (currentVersion === requestVersion) {
          resultsArea.textContent = error.message;
        }
      } finally {
        if (currentVersion === requestVersion) {
          resultsArea.removeAttribute('aria-busy');
        }
      }
    };

    resultsArea.onclick = (event) => {
      const button = event.target.closest('button');
      if (button) {
        if (button.dataset.sort) {
          sortDirection = sortColumn === button.dataset.sort && sortDirection === 'asc' ? 'desc' : 'asc';
          sortColumn = button.dataset.sort;
          skipCount = 0;
        } else {
          skipCount += Number(button.dataset.step);
        }
        reload();
        return;
      }

      if (onRowClick && !event.target.closest('.hash-preview')) {
        const rowEl = event.target.closest('tr[data-row-index]');
        if (rowEl) {
          const row = currentRows[Number(rowEl.dataset.rowIndex)];
          if (row) onRowClick(row, reload);
        }
      }
    };

    if (onRowClick) {
      resultsArea.onkeydown = (event) => {
        if (event.key !== 'Enter') return;
        const rowEl = event.target.closest('tr[data-row-index]');
        if (rowEl) {
          event.preventDefault();
          const row = currentRows[Number(rowEl.dataset.rowIndex)];
          if (row) onRowClick(row, reload);
        }
      };
    }

    searchInput.oninput = () => {
      clearTimeout(searchTimer);
      skipCount = 0;
      searchTimer = setTimeout(reload, 300);
    };
    filterSelect.onchange = () => {
      skipCount = 0;
      reload();
    };

    const periodSelect = host.querySelector('.period');
    if (periodSelect) {
      periodSelect.onchange = () => {
        this.setDays(Number(periodSelect.value));
        skipCount = 0;
        reload();
      };
    }

    host.querySelector('.reset').onclick = () => {
      searchInput.value = '';
      filterSelect.value = '';
      sortColumn = '';
      skipCount = 0;
      sortDirection = initialDirection;
      reload();
    };

    reload();
    return { reload };
  }
}
