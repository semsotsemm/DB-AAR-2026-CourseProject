import { cardGradeLabels } from '../../catalog.js';
import { escapeHtml, formatMoney, queryElement } from '../dom-utils.js';

export class CardVisualRenderer {
  static getDesignUrl(orderRecord) {
    return orderRecord?.CUSTOM_DESIGN ? `/api/card-design/${orderRecord.REQUEST_ID}` : '';
  }

  static renderCard(cardRecord = {}, imageUrl = '') {
    const gradeCode = cardRecord.CARD_TYPE_CODE || 'CLASSIC';
    const lastFour = cardRecord.CARD_MASKED ? `• ${escapeHtml(cardRecord.CARD_MASKED.slice(-4))}` : '';
    const network = escapeHtml(cardRecord.PAYMENT_SYSTEM || 'VISA');
    const backgroundImage = imageUrl ? `<img src="${escapeHtml(imageUrl)}" alt="">` : '';

    return `<div class="plastic ${escapeHtml(gradeCode)} ${imageUrl ? 'custom' : ''}">
${backgroundImage}
<div><img src="/integral.svg" alt=""></div>
<span class="chip"></span>
<div><b>${escapeHtml(cardGradeLabels[gradeCode] || gradeCode)} ${lastFour}</b><b>${network}</b></div></div>`;
  }
}

export class CardOrderModal {
  static MAX_IMAGE_BYTES = 8 * 1024 * 1024;
  static ALLOWED_IMAGE_TYPES = ['image/png', 'image/jpeg', 'image/webp'];

  constructor({ dialogElement, apiClient, getAccountOptionsHtml, onUpdated }) {
    this.dialogElement = dialogElement;
    this.apiClient = apiClient;
    this.getAccountOptionsHtml = getAccountOptionsHtml;
    this.onUpdated = onUpdated;
  }

  open(action, requestId, { orders, activeAccounts, prices }) {
    const formContainer = queryElement('#form');
    const isNewOrder = action === 'card-new';
    const isApprove = action === 'card-approve';
    const existingOrder = orders.find((order) => order.REQUEST_ID == requestId);
    const isPreviewOnly = isNewOrder && !activeAccounts.length;

    let customDesignDataUrl = '';
    let readToken = 0;

    const modalTitle = isPreviewOnly
      ? 'Примерить дизайн'
      : isNewOrder
        ? 'Заказать карту'
        : isApprove
          ? 'Выпустить карту'
          : 'Отклонить заявку';

    const newOrderBody = `<section class="sample"><div id="preview"></div>
<div class="grades">${Object.entries(cardGradeLabels).map(([code, label]) => `<label><input type="radio" name="kind" value="${code}" ${code === 'CLASSIC' ? 'checked' : ''}><span>${label}</span></label>`).join('')}</div>
<div id="tariff"></div></section><section class="customize">
<label class="drop"><input type="file" accept="image/jpeg,image/png,image/webp" aria-label="Выбрать картинку"><strong>Перетащите фото или выберите файл</strong><small>JPG, PNG или WebP до 8 МБ</small></label>
<button type="button" id="catChoice">Выбрать фото с котом</button><button type="button" class="clear" hidden>Вернуть стандартный дизайн</button>
<label>Счёт<select name="account">${this.getAccountOptionsHtml()}</select></label>
<label>Платёжная система<select name="network"><option>VISA</option><option>MASTERCARD</option><option>BELKART</option><option>MIR</option></select></label>
<label>Имя и фамилия латиницей<input name="holder" placeholder="ALEXEY IVANOV"></label>
<label>Придумайте ПИН-код<input name="pin" type="password" inputmode="numeric" autocomplete="new-password" placeholder="4 цифры"></label>
<label>Свой номер карты · по желанию<input name="pan" inputmode="numeric" autocomplete="off"><small></small></label></section>`;

    const reviewOrderBody = existingOrder
      ? `<p>Клиент № ${existingOrder.USER_ID} · ${escapeHtml(existingOrder.HOLDER)}<br>Счёт ${escapeHtml(existingOrder.ACCOUNT_NUMBER)}</p>${CardVisualRenderer.renderCard(existingOrder, CardVisualRenderer.getDesignUrl(existingOrder))}
${isApprove ? '' : '<label>Причина отказа<textarea name="reason"></textarea></label>'}`
      : '';

    formContainer.innerHTML = `<h2>${modalTitle}</h2><form novalidate>
${isNewOrder ? newOrderBody : reviewOrderBody}
<button type="submit" class="primary">${isNewOrder ? 'Отправить заявку' : modalTitle}</button><output role="status"></output></form>`;

    this.dialogElement.showModal();
    this.dialogElement.scrollTop = 0;

    const form = formContainer.querySelector('form');
    if (isNewOrder) {
      const dropZone = form.querySelector('.drop');
      const filePicker = dropZone.querySelector('input');
      const clearButton = form.querySelector('.clear');
      const submitButton = form.querySelector('[type=submit]');
      const output = form.querySelector('output');

      const updatePreview = () => {
        const gradeCode = form.elements.kind.value;
        const network = form.elements.network.value;
        const tariff = prices.find((item) => item.KIND === gradeCode && item.NETWORK === network);

        form.querySelector('#preview').innerHTML = CardVisualRenderer.renderCard(
          { CARD_TYPE_CODE: gradeCode, PAYMENT_SYSTEM: network },
          customDesignDataUrl
        );
        clearButton.hidden = !customDesignDataUrl;
        form.querySelector('#catChoice').hidden = Boolean(customDesignDataUrl);

        if (!isPreviewOnly) {
          for (const [fieldName, isVisible] of [['pin', gradeCode !== 'CLASSIC'], ['pan', gradeCode === 'PLATINUM']]) {
            const field = form.elements[fieldName];
            field.closest('label').hidden = field.disabled = !isVisible;
            if (!isVisible) field.value = '';
          }
          form.elements.pan.placeholder = `16 цифр, первая — ${tariff.PREFIX}`;
          form.elements.pan.nextElementSibling.textContent = 'Оставьте пустым, чтобы банк назначил номер.';
        }

        const renderTariffPart = (label, basePrice, extraPrice, total) =>
          `<div><strong>${label}</strong><strong>${total} BYN</strong><small>${cardGradeLabels[gradeCode]} · ${basePrice} BYN + ${network} · ${extraPrice} BYN</small></div>`;

        form.querySelector('#tariff').innerHTML =
          renderTariffPart('При выпуске', tariff.ISSUE, tariff.EXTRA, tariff.ISSUE_TOTAL)
          + renderTariffPart('В месяц', tariff.MONTHLY, tariff.SERVICE_FEE, tariff.MONTHLY_TOTAL)
          + `<p>${tariff.MONTHLY_TOTAL ? 'Списание со счёта в BYN при одобрении. Обслуживание — через месяц, затем ежемесячно.' : 'Выпуск и обслуживание бесплатны.'}</p>
<strong>Возможности ${cardGradeLabels[gradeCode]}</strong>
<p>Лимит на операцию — ${formatMoney(tariff.OPERATION_LIMIT)}, за день — ${formatMoney(tariff.DAILY_LIMIT)} в валюте счёта.</p>
<p>Свой дизайн без доплаты. ${gradeCode === 'CLASSIC' ? 'Банк покажет ПИН один раз после отправки заявки.' : gradeCode === 'GOLD' ? 'Вы выбираете ПИН.' : 'Вы выбираете ПИН и свободный номер карты.'}</p>`;
      };

      if (isPreviewOnly) {
        for (const fieldName of ['account', 'holder', 'pin', 'pan']) {
          form.elements[fieldName].closest('label').remove();
        }
        submitButton.remove();
        form.onsubmit = (event) => event.preventDefault();
        form.insertAdjacentHTML(
          'beforeend',
          '<p>Для заказа карты откройте счёт. Фото для примерки остаётся на вашем устройстве.</p><a class="primary" href="/bank/accounts">Перейти к счетам</a>'
        );
      }

      updatePreview();
      form.onchange = updatePreview;
      clearButton.onclick = () => {
        readToken++;
        customDesignDataUrl = '';
        filePicker.value = '';
        submitButton.disabled = false;
        output.textContent = '';
        updatePreview();
      };

      const loadImageFile = async (file) => {
        if (!file || filePicker.disabled) return;
        const currentToken = ++readToken;
        submitButton.disabled = true;
        output.textContent = '';

        try {
          if (file.size > CardOrderModal.MAX_IMAGE_BYTES || !CardOrderModal.ALLOWED_IMAGE_TYPES.includes(file.type)) {
            throw Error();
          }
          const dataUrl = await new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => resolve(reader.result);
            reader.onerror = reject;
            reader.readAsDataURL(file);
          });
          const image = new Image();
          image.src = dataUrl;
          await image.decode();
          if (currentToken === readToken) {
            customDesignDataUrl = dataUrl;
            updatePreview();
          }
        } catch {
          if (currentToken === readToken) {
            output.className = 'error';
            output.textContent = 'Выберите изображение JPG, PNG или WebP до 8 МБ.';
          }
        } finally {
          if (currentToken === readToken) {
            filePicker.value = '';
            submitButton.disabled = false;
          }
        }
      };

      form.querySelector('#catChoice').onclick = async () => {
        try {
          const response = await fetch('/assets/cat-photo.png');
          await loadImageFile(await response.blob());
        } catch {
          output.textContent = 'Не удалось загрузить фото.';
        }
      };

      filePicker.onchange = () => loadImageFile(filePicker.files[0]);
      dropZone.ondragover = (event) => {
        event.preventDefault();
        dropZone.classList.add('drag');
      };
      dropZone.ondragleave = () => dropZone.classList.remove('drag');
      dropZone.ondrop = (event) => {
        event.preventDefault();
        dropZone.classList.remove('drag');
        loadImageFile(event.dataTransfer.files[0]);
      };

      if (isPreviewOnly) return;
    }

    form.onsubmit = (event) => {
      event.preventDefault();
      this.apiClient.submitForm(form, async (data) => {
        const filePicker = form.querySelector('[type=file]');
        if (filePicker) filePicker.disabled = true;
        try {
          const actionName = isNewOrder ? 'request-card' : isApprove ? 'approve-card' : 'decline-card';
          const result = await this.apiClient.runAction(actionName, {
            ...data,
            request: requestId,
            design: customDesignDataUrl.split(',')[1]
          });
          const headerText = isNewOrder
            ? `Заявка № ${result.id} отправлена`
            : isApprove
              ? 'Карта выпущена'
              : 'Заявка отклонена';
          const autoPinNotice = result.autoPin
            ? `<p>ПИН карты Classic</p><h2>${escapeHtml(result.autoPin)}</h2><p>Запомните ПИН. После закрытия окна он больше не отобразится.</p>`
            : '';
          formContainer.innerHTML = `<h2>${headerText}</h2>${autoPinNotice}`;
          this.onUpdated();
        } finally {
          if (filePicker) filePicker.disabled = false;
        }
      });
    };
  }
}
