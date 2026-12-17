import { HttpError } from '../errors/http-error.mjs';

export class JsonImportResolver {
  constructor(procedureCatalog) {
    this.procedureCatalog = procedureCatalog;
  }

  resolve(rawPayload) {
    let parsed;
    try {
      parsed = JSON.parse(rawPayload);
    } catch {
      throw new HttpError(400, 'Выберите корректный JSON-файл.');
    }

    if (parsed?.format === 'demo-bank-v2' || parsed?.format === 'bank-data-v3') {
      return { procedure: this.procedureCatalog.importDemoData, payload: rawPayload };
    }
    if (parsed?.format === 'demo-100k') {
      return { procedure: this.procedureCatalog.importDemo, payload: rawPayload };
    }

    throw new HttpError(400, 'Неизвестный формат JSON.');
  }
}
