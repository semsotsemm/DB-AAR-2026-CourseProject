import { actions, captions, status } from '../catalog.js';

export const queryElement = (selector, root = document) => root.querySelector(selector);

export function escapeHtml(value) {
  return String(value ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
}

export function renderIcon(iconName) {
  return `<i style="--icon:url('/vendor/icons/${iconName}.svg')"></i>`;
}

export function formatMoney(amount) {
  return Number(amount).toLocaleString('ru-RU', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2
  });
}

export function formatFieldValue(fieldKey, rawValue) {
  if (rawValue == null) return '—';
  if (typeof rawValue === 'string' && /^\d{4}-\d\d-\d\dT\d\d:/.test(rawValue)) {
    return new Date(rawValue).toLocaleDateString('ru-RU');
  }
  if (fieldKey === 'KYC_VERIFIED') return +rawValue ? 'Подтверждены' : 'На проверке';
  if (fieldKey === 'ACCOUNT_TYPE' && rawValue === 'DEPOSIT') return 'Вклад';
  if (fieldKey === 'DIRECTION' && rawValue === 'CREDIT') return 'Зачисление';
  if (['AMOUNT', 'BALANCE', 'DEBT_AMOUNT'].includes(fieldKey)) return formatMoney(rawValue);

  const shouldTranslate = /TYPE$|STATUS$|DIRECTION/.test(fieldKey) && Object.hasOwn(status, rawValue);
  return escapeHtml(shouldTranslate ? status[rawValue] : rawValue);
}

export function downloadJsonFile(jsonContent, fileName) {
  const objectUrl = URL.createObjectURL(new Blob([jsonContent], { type: 'application/json' }));
  const link = document.createElement('a');
  link.href = objectUrl;
  link.download = fileName;
  link.click();
  setTimeout(() => URL.revokeObjectURL(objectUrl), 5000);
}

export function downloadTextFile(textContent, fileName) {
  const objectUrl = URL.createObjectURL(new Blob([textContent], { type: 'text/plain;charset=utf-8' }));
  const link = document.createElement('a');
  link.href = objectUrl;
  link.download = fileName;
  link.click();
  setTimeout(() => URL.revokeObjectURL(objectUrl), 5000);
}

export function renderPeriodSelect(selectedDays, { className = 'period', id = '', ariaLabel = 'Период' } = {}) {
  const idAttribute = id ? `id="${id}" ` : '';
  const classAttribute = className ? `class="${className}" ` : '';
  const optionsHtml = [7, 30, 90]
    .map((dayCount) => `<option value="${dayCount}" ${dayCount === selectedDays ? 'selected' : ''}>${dayCount} дней</option>`)
    .join('');
  return `<select ${idAttribute}${classAttribute}aria-label="${ariaLabel}">${optionsHtml}</select>`;
}

export class RecordRenderer {
  static EMPTY_MESSAGE = '<p>Записей пока нет.</p>';

  renderRecords(rows) {
    return rows
      .map((row) => {
        const itemsHtml = Object.entries(row)
          .filter(([, value]) => value != null)
          .map(([key, value]) => `<div><dt>${captions[key] || key}</dt><dd>${formatFieldValue(key, value)}</dd></div>`)
          .join('');
        return `<dl>${itemsHtml}</dl>`;
      })
      .join('') || RecordRenderer.EMPTY_MESSAGE;
  }

  renderTable(rows) {
    if (!rows.length) return RecordRenderer.EMPTY_MESSAGE;
    if (rows.length === 1) return this.renderRecords(rows);

    const columns = Object.keys(rows[0]);
    const headerHtml = columns.map((key) => `<th>${captions[key] || key}</th>`).join('');
    const bodyHtml = rows
      .map((row) => `<tr>${columns.map((key) => `<td>${formatFieldValue(key, row[key])}</td>`).join('')}</tr>`)
      .join('');
    const limitNote = rows.length === 200 ? '<small>Показаны первые 200 записей</small>' : '';

    return `<div class="scroll"><table><thead><tr>${headerHtml}</tr></thead><tbody>${bodyHtml}</tbody></table></div>${limitNote}`;
  }

  renderActionButtons(actionKeys) {
    const buttonsHtml = actionKeys
      .map((actionKey) => `<button data-act="${actionKey}">${renderIcon(actions[actionKey].icon)}${actions[actionKey].title}</button>`)
      .join('');
    return `<div class="tools">${buttonsHtml}</div>`;
  }
}

export const defaultRecordRenderer = new RecordRenderer();
