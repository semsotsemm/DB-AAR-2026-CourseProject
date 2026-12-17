import { BankApiClient } from './js/api-client.js';
import { OperationsLineChart } from './js/charts/operation-charts.js';
import { escapeHtml, queryElement, renderIcon } from './js/dom-utils.js';
import { CabinetController } from './js/pages/cabinet-controller.js';
import { ThemeManager } from './js/theme-manager.js';

const DEMO_HOME_LABELS = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
const DEMO_HOME_POINTS = [
  [23, 46, 132, 286, 185, 72, 42],
  [8, 32, 106, 218, 131, 48, 12],
  [14, 25, 78, 152, 98, 27, 16],
  [2, 14, 55, 92, 62, 26, 8],
  [0, 9, 16, 44, 25, 10, 6]
];

class BankFrontendApp {
  constructor() {
    this.themeManager = new ThemeManager();
    this.officeElement = queryElement('#office');
    this.apiClient = new BankApiClient({
      officeElement: this.officeElement,
      role: this.officeElement?.dataset.role
    });
  }

  start() {
    this.themeManager.bindToggleButton(queryElement('#theme'));
    this.bindMobileMenu();
    this.bindPasswordToggle();
    this.bindAuthForm();
    this.bindLogoutButton();

    if (this.officeElement) {
      const cabinet = new CabinetController({
        officeElement: this.officeElement,
        apiClient: this.apiClient,
        themeManager: this.themeManager
      });
      cabinet.init();
    } else if (queryElement('#graph')) {
      const sampleChart = new OperationsLineChart(this.themeManager);
      sampleChart.render(DEMO_HOME_LABELS, DEMO_HOME_POINTS, 'BYN');
      this.themeManager.subscribe(() => sampleChart.redraw());
    }

    window.onpageshow = (event) => {
      if (event.persisted) {
        location.reload();
      }
    };
  }

  bindMobileMenu() {
    const menuButton = queryElement('#menu');
    if (!menuButton) return;
    menuButton.onclick = (event) => {
      event.currentTarget.setAttribute('aria-expanded', queryElement('#links').classList.toggle('open'));
    };
  }

  bindPasswordToggle() {
    const toggleButton = queryElement('.secret button');
    if (!toggleButton) return;
    toggleButton.onclick = (event) => {
      const passwordInput = queryElement('.secret input');
      const shouldShow = passwordInput.type === 'password';
      passwordInput.type = shouldShow ? 'text' : 'password';
      event.currentTarget.setAttribute('aria-label', shouldShow ? 'Скрыть пароль' : 'Показать пароль');
      event.currentTarget.innerHTML = renderIcon(shouldShow ? 'eye-off' : 'eye');
    };
  }

  bindAuthForm() {
    const authForm = queryElement('#auth');
    if (!authForm) return;
    authForm.onsubmit = (event) => {
      event.preventDefault();
      const isRegistration = location.pathname === '/register';
      this.apiClient.submitForm(event.target, async (data) => {
        const result = await this.apiClient.post(isRegistration ? 'register' : 'login', data);
        if (!isRegistration) {
          location.assign('/bank');
          return;
        }
        queryElement('.signup').innerHTML =
          `<article><h1>Анкета № ${escapeHtml(result.id)} принята</h1><p>После проверки данных вы сможете войти по электронной почте и паролю.</p><a href="/login" class="primary">Ко входу</a></article>`;
        window.scrollTo(0, 0);
      });
    };
  }

  bindLogoutButton() {
    const logoutButton = queryElement('#logout');
    if (!logoutButton) return;
    logoutButton.onclick = async () => {
      try {
        await this.apiClient.post('logout');
        location.replace('/');
      } catch (error) {
        alert(error.message);
      }
    };
  }
}

new BankFrontendApp().start();
