import express from 'express';
import { join } from 'node:path';
import { products as defaultProducts } from '../pages.mjs';
import { createApiGuardMiddleware, createRoleLimitedJsonParser } from './middleware/api-security.mjs';
import { createErrorHandlerMiddleware } from './middleware/error-handler.mjs';

export function createBankApplication({
  bankService,
  sessionManager,
  pageRenderer,
  projectRoot,
  productCatalog = defaultProducts,
  logger = console
}) {
  const app = express();
  app.disable('x-powered-by');

  app.post(
    ['/api/action/import-json', '/api/action/import-currencies', '/api/action/import-card-types'],
    createRoleLimitedJsonParser(sessionManager, 'admin', '45mb')
  );
  app.post('/api/action/request-card', createRoleLimitedJsonParser(sessionManager, 'client', '12mb'));

  app.use('/api', express.json({ limit: '1mb' }), createApiGuardMiddleware());

  app.use('/vendor/chart', express.static(join(projectRoot, 'node_modules/chart.js/dist')));
  app.use('/vendor/icons', express.static(join(projectRoot, 'node_modules/lucide-static/icons')));
  app.use('/vendor/manrope', express.static(join(projectRoot, 'node_modules/@fontsource-variable/manrope')));
  app.use(express.static(join(projectRoot, 'public')));

  const publicRoutes = [
    '/',
    '/login',
    '/register',
    '/employee',
    '/help',
    ...Object.keys(productCatalog).map((key) => `/${key}`),
    '/bank',
    '/bank/:tab'
  ];

  app.get(publicRoutes, async (request, response) => {
    const session = sessionManager.getSession(request);
    response.set('Cache-Control', 'no-store');
    if (request.path.startsWith('/bank') && !session) {
      return response.redirect('/login');
    }
    if (session?.role === 'client') {
      await bankService.syncClientSessionStatus(session);
    }
    if (session?.blocked && !request.path.startsWith('/bank')) {
      return response.redirect('/bank');
    }
    if (session && ['/login', '/register', '/employee'].includes(request.path)) {
      return response.redirect('/bank');
    }
    const html = pageRenderer.render(request.path, session);
    if (!html) {
      return response.redirect('/');
    }
    response.send(html);
  });

  app.get('/api/session', (request, response) => {
    const session = sessionManager.getSession(request);
    response.json(session ? session.toPublicInfo() : null);
  });

  app.post('/api/login', async (request, response) => {
    const { role, login, password } = request.body ?? {};
    const { sessionKey, user } = await bankService.login({
      role,
      login,
      password,
      currentSessionKey: sessionManager.extractSessionKey(request)
    });

    response.cookie('saldo', sessionKey, {
      httpOnly: true,
      sameSite: 'strict',
      path: '/',
      secure: request.secure
    });
    response.json(user);
  });

  app.post('/api/logout', async (request, response) => {
    await bankService.logout(sessionManager.extractSessionKey(request));
    response.clearCookie('saldo', { path: '/' }).json({});
  });

  app.get('/api/health', async (request, response) => {
    try {
      await bankService.checkHealth();
      response.json({ ok: true });
    } catch (error) {
      logger.error('Database health', error.code);
      response.status(503).json({ ok: false });
    }
  });

  app.post('/api/register', async (request, response) => {
    const result = await bankService.registerClient(request.body);
    response.json(result);
  });

  app.post('/api/overview', async (request, response) => {
    const session = sessionManager.getSession(request);
    if (!session) {
      return response.status(401).json({ error: 'Войдите в личный кабинет' });
    }

    const overview = await bankService.getOverview(session, {
      account: request.body?.account,
      days: request.body?.days
    });
    response.json(overview);
  });

  app.get('/api/card-design/:request', async (request, response) => {
    const session = sessionManager.getSession(request);
    if (!session) {
      return response.sendStatus(401);
    }

    const image = await bankService.getCardDesignImage(session, request.params.request);
    if (!image) {
      return response.sendStatus(404);
    }
    response.type('image/jpeg').send(image);
  });

  app.post('/api/action/:name', async (request, response) => {
    const session = sessionManager.getSession(request);
    if (!session) {
      return response.status(401).json({ error: 'Сеанс завершён. Войдите снова' });
    }

    const result = await bankService.executeAction(session, request.params.name, request.body);
    response.json(result);
  });

  app.use(createErrorHandlerMiddleware(undefined, logger));

  return app;
}
