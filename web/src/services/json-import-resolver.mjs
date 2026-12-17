import { HttpError } from '../errors/http-error.mjs';

export class JsonImportResolver {
  static ENVELOPE_ACTION_MAP = {
    operations: 'import-json',
    currencies: 'import-currencies',
    cardTypes: 'import-card-types'
  };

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
    if (Array.isArray(parsed)) {
      return {
        procedure: this.procedureCatalog.getAction('import-json').procedure,
        payload: rawPayload
      };
    }

    const mappedActionName = parsed && Object.hasOwn(JsonImportResolver.ENVELOPE_ACTION_MAP, parsed.format)
      ? JsonImportResolver.ENVELOPE_ACTION_MAP[parsed.format]
      : null;

    if (!mappedActionName || !Array.isArray(parsed.data)) {
      throw new HttpError(400, 'Неизвестный формат JSON.');
    }

    return {
      procedure: this.procedureCatalog.getAction(mappedActionName).procedure,
      payload: JSON.stringify(parsed.data)
    };
  }
}
