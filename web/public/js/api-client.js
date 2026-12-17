export class BankApiClient {
  static READ_ENDPOINTS = new Set([
    'overview',
    'action/report-page',
    'action/staff-report-page',
    'action/director-audit-page',
    'action/director-log-stats',
    'action/bank-stats',
    'action/log-stats',
    'action/admin-requests',
    'action/my-requests',
    'action/account-options',
    'action/office-lookup',
    'action/staff-roles',
    'action/staff-requests',
    'action/cards',
    'action/accounts',
    'action/profile'
  ]);

  static RETRY_DELAYS_MS = [500, 1250, 2500];

  constructor({ officeElement = null, role = undefined } = {}) {
    this.officeElement = officeElement;
    this.role = role;
  }

  async post(endpoint, payload = {}) {
    const isRead = BankApiClient.READ_ENDPOINTS.has(endpoint);
    const maxAttempts = isRead ? 4 : 1;
    let response;
    let result;

    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        response = await fetch(`/api/${endpoint}`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
        if (isRead && response.status >= 502 && attempt < 3) {
          throw Error();
        }
        result = await response.json();
        break;
      } catch {
        if (!isRead || attempt === 3) {
          throw Error(
            isRead
              ? 'Не удалось загрузить данные. Проверьте подключение.'
              : 'Ответ не получен. Проверьте результат действия перед повтором.'
          );
        }
        await new Promise((resolve) => setTimeout(resolve, BankApiClient.RETRY_DELAYS_MS[attempt]));
      }
    }

    if (response.status === 401 && this.officeElement) {
      const signInUrl = this.role === 'client' ? '/login' : '/employee';
      if (!document.querySelector('#session-expired')) {
        this.officeElement.insertAdjacentHTML(
          'afterbegin',
          `<p id="session-expired" role="alert">Сеанс завершён. <a href="${signInUrl}">Войти снова</a></p>`
        );
      }
      throw Error('Сеанс завершён. Войдите снова, чтобы продолжить.');
    }

    if (!response.ok) {
      throw Error(result.error);
    }
    return result;
  }

  runAction(actionName, payload) {
    return this.post(`action/${actionName}`, payload);
  }

  async submitForm(formElement, handler) {
    const submitButton = formElement.querySelector('button:not([type=button])');
    const output = formElement.querySelector('output');
    if (submitButton.disabled) return;

    submitButton.disabled = true;
    output.textContent = 'Выполняется…';
    output.className = '';
    try {
      await handler(Object.fromEntries(new FormData(formElement)), output);
    } catch (error) {
      output.className = 'error';
      output.textContent = error.message;
    } finally {
      submitButton.disabled = false;
    }
  }
}
