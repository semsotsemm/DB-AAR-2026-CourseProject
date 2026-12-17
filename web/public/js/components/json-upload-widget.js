export class JsonUploadWidget {
  static MAX_FILE_BYTES = 30 * 1024 * 1024;

  attach(formElement) {
    const dropZone = formElement.querySelector('.drop');
    const fileInput = dropZone.querySelector('input');
    const payloadTextarea = formElement.querySelector('textarea');
    const fileInfoLabel = dropZone.querySelector('small');
    const output = formElement.querySelector('output');
    const submitButton = formElement.querySelector('.primary');
    let readRevision = 0;

    const readFiles = async (files) => {
      if (!files.length) return;
      const currentRevision = ++readRevision;
      const file = files[0];

      payloadTextarea.value = '';
      submitButton.disabled = true;
      submitButton.hidden = false;
      payloadTextarea.readOnly = true;
      output.textContent = '';
      fileInfoLabel.textContent = 'Чтение файла…';

      try {
        if (files.length !== 1) throw Error('Выберите один файл за раз.');
        if (file.size > JsonUploadWidget.MAX_FILE_BYTES) throw Error('Размер файла превышает 30 МБ.');
        const text = await file.text();
        if (currentRevision !== readRevision) return;
        payloadTextarea.value = text;
        fileInfoLabel.textContent = `${file.name} · ${Math.ceil(file.size / 1024)} КБ`;
      } catch (error) {
        fileInfoLabel.textContent = 'Выберите другой файл';
        output.className = 'error';
        output.textContent = error.message;
      } finally {
        if (currentRevision === readRevision) {
          submitButton.disabled = false;
          payloadTextarea.readOnly = false;
          fileInput.value = '';
        }
      }
    };

    fileInput.onchange = () => readFiles([...fileInput.files]);
    dropZone.ondragover = (event) => {
      event.preventDefault();
      dropZone.classList.add('drag');
    };
    dropZone.ondragleave = () => dropZone.classList.remove('drag');
    dropZone.ondrop = (event) => {
      event.preventDefault();
      dropZone.classList.remove('drag');
      if (!fileInput.disabled) {
        readFiles([...event.dataTransfer.files]);
      }
    };
    payloadTextarea.oninput = () => {
      fileInfoLabel.textContent = 'Ввод вручную';
      submitButton.hidden = false;
      output.textContent = '';
    };
  }
}
