import express from 'express';

export function createRoleLimitedJsonParser(sessionManager, allowedRole, bodyLimit) {
  const parseJson = express.json({ limit: bodyLimit });
  return (request, response, nextMiddleware) => {
    if (sessionManager.getSession(request)?.role !== allowedRole) {
      return nextMiddleware();
    }
    parseJson(request, response, nextMiddleware);
  };
}

export function createApiGuardMiddleware() {
  return (request, response, nextMiddleware) => {
    response.set('Cache-Control', 'no-store');
    if (request.method === 'POST') {
      const origin = request.get('origin');
      let hasForeignOrigin = false;
      if (origin) {
        try {
          hasForeignOrigin = new URL(origin).host !== request.get('host');
        } catch {
          hasForeignOrigin = true;
        }
      }

      if (!request.is('application/json') || hasForeignOrigin) {
        return response.status(403).json({ error: 'Запрос должен быть отправлен из кабинета' });
      }
    }
    nextMiddleware();
  };
}
