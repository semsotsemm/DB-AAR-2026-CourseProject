export class ErrorTranslator {
  static ORACLE_CODE_MESSAGES = {
    'ORA-01722': 'Проверьте сумму или идентификатор',
    'ORA-02291': 'Связанная запись отсутствует в базе',
    'ORA-00001': 'Такая запись уже существует',
    'ORA-01400': 'В базе отсутствует обязательное значение'
  };

  translate(error) {
    const message = String(error?.message || '');
    const customOracleMessage = message.match(/ORA-20\d{3}: [^\r\n]+/)?.[0];

    if (error?.publicStatus) {
      return { status: error.publicStatus, message, shouldLog: false };
    }
    if (customOracleMessage?.startsWith('ORA-20424:')) {
      return { status: 403, message: customOracleMessage.slice(11), shouldLog: false };
    }
    if (customOracleMessage) {
      return { status: 400, message: customOracleMessage.slice(11), shouldLog: false };
    }
    if (error?.code?.startsWith('ORA-018')) {
      return {
        status: 400,
        message: 'Проверьте даты. Укажите существующие день, месяц и четырёхзначный год.',
        shouldLog: false
      };
    }

    const mappedMessage = ErrorTranslator.ORACLE_CODE_MESSAGES[error?.code];
    if (mappedMessage) {
      return { status: 400, message: mappedMessage, shouldLog: false };
    }
    if (error?.status === 413) {
      return {
        status: 413,
        message: 'Слишком большой запрос. Разделите файл на части.',
        shouldLog: false
      };
    }
    if (error?.status === 400) {
      return { status: 400, message: 'Запрос не удалось прочитать', shouldLog: false };
    }

    return {
      status: 503,
      message: 'Сейчас не удалось выполнить запрос. Попробуйте позже.',
      shouldLog: true
    };
  }
}

export function createErrorHandlerMiddleware(translator = new ErrorTranslator(), logger = console) {
  return (error, request, response, _nextMiddleware) => {
    const { status, message, shouldLog } = translator.translate(error);
    if (shouldLog) {
      logger.error(new Date().toISOString(), error.code ?? error.name);
    }
    response.status(status).json({ error: message });
  };
}
