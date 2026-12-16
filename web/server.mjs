import sharp from 'sharp';
import express from 'express';
import { openDatabaseConnection, withDatabaseConnection, executeProcedure } from './db/oracle.mjs';
import { bankActions, loginProcedures, registerClient, readCardDesign, importDemo, importDemoData, checkStaffSession } from './db/procedures.mjs';
import { getSession, sessionKey, sessionLimitReached, startSession, endSession, enqueueSessionOperation } from './sessions.mjs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

import { render, products } from './pages.mjs';
const root = fileURLToPath(new URL('.', import.meta.url));
const app = express();

app.disable('x-powered-by');
function parseLargeRequest(role, limit) {
  const parse = express.json({ limit });
  return (request, response, nextMiddleware) => {
    if (getSession(request)?.role !== role) return nextMiddleware();
    parse(request, response, nextMiddleware);
  };
}

app.post(
  ['/api/action/import-json', '/api/action/import-currencies', '/api/action/import-card-types'],
  parseLargeRequest('admin', '21mb')
);
app.post('/api/action/request-card', parseLargeRequest('client', '12mb'));
app.use('/api', express.json({ limit: '1mb' }), (request, response, nextMiddleware) => {
  response.set('Cache-Control', 'no-store');
  const origin = request.get('origin');
  if (request.method === 'POST' && (!request.is('application/json') || (origin && new URL(origin).host !== request.get('host')))) {
    return response.status(403).json({ error: 'Запрос должен быть отправлен из кабинета' });
  }
  nextMiddleware();
});
app.use('/vendor/chart', express.static(join(root, 'node_modules/chart.js/dist')));
app.use('/vendor/icons', express.static(join(root, 'node_modules/lucide-static/icons')));
app.use('/vendor/manrope', express.static(join(root, 'node_modules/@fontsource-variable/manrope')));
app.use(express.static(join(root, 'public')));

app.get(['/', '/login', '/register', '/employee', '/help', ...Object.keys(products).map(k=>'/'+k), '/bank', '/bank/:tab'], (request,response)=>{
  const session = getSession(request);
  response.set('Cache-Control','no-store');
  if (request.path.startsWith('/bank') && !session) return response.redirect('/login');
  if (session && ['/login','/register','/employee'].includes(request.path)) return response.redirect('/bank');
  const html = render(request.path, session);
  if (!html) return response.redirect('/');
  response.send(html);
});
app.get('/api/session', (request, response) => {
  const session = getSession(request);
  response.json(session ? { role: session.role, login: session.login, id: session.id } : null);
});
app.post('/api/login', async (request, response) => {
  const { role, login, password } = request.body ?? {};
  if (typeof role !== 'string' || !Object.hasOwn(loginProcedures, role)) return response.status(400).json({ error: 'Выберите кабинет' });
  await endSession(sessionKey(request));
  if (sessionLimitReached()) return response.status(503).json({ error: 'Слишком много открытых сеансов' });
  const connection = await openDatabaseConnection(role);
  try {
    const { id } = await executeProcedure(connection, loginProcedures[role], { login, password });
    const key = startSession(connection, role, login, id);
    response.cookie('saldo', key, { httpOnly: true, sameSite: 'strict', path: '/', secure: request.secure });
    response.json({ role, login, id });
  } catch (error) {
    await connection.close().catch(() => {});
    throw error;
  }
});
app.post('/api/logout', async (request, response) => {
  await endSession(sessionKey(request));
  response.clearCookie('saldo', { path: '/' }).json({});
});

app.get('/api/health', async (request, response) => {
  try {
    await withDatabaseConnection('client', connection => connection.ping());
    response.json({ ok: true });
  } catch (error) {
    console.error('Database health', error.code);
    response.status(503).json({ ok: false });
  }
});

app.post('/api/register', async (request, response) => {
  const result = await withDatabaseConnection('client', connection =>
    executeProcedure(connection, registerClient, request.body)
  );
  response.json(result);
});

const oracleSessionRoles = { client: 'CLIENT', admin: 'ADMIN', manager: 'EMPLOYEE', director: 'EMPLOYEE' };

async function executeForSession(session, procedure, values = {}) {
  if (oracleSessionRoles[session.role] === 'EMPLOYEE') {
    await executeProcedure(session.connection, checkStaffSession, { actor: session.id });
  }
  return executeProcedure(session.connection, procedure, {
    ...values,
    actor: session.id,
    sessionRole: oracleSessionRoles[session.role]
  });
}

app.post('/api/overview', async (request, response) => {
  const session = getSession(request);
  if (!session) return response.status(401).json({ error: 'Войдите в личный кабинет' });

  const overview = await enqueueSessionOperation(session, async () => {
    const executeAction = (name, parameters) =>
      executeForSession(session, bankActions[name].procedure, parameters);
    const days = request.body?.days ?? 30;

    if (session.role === 'client') {
      const { rows: accounts } = await executeAction('accounts');
      const requestedAccount = request.body?.account;
      const selectedAccount = accounts.find(row => String(row.ACCOUNT_ID) === String(requestedAccount));
      if (requestedAccount && !selectedAccount) {
        throw httpError(400, 'Счёт не найден в этом кабинете.');
      }
      const account = selectedAccount?.ACCOUNT_ID ?? null;
      const rows = accounts.length ? (await executeAction('activity', { account, days })).rows : [];
      const { rows: [profile] } = await executeAction('profile');
      return { accounts, rows, profile, account, currency: selectedAccount?.CURRENCY_CODE };
    }
    if (session.role === 'admin') {
      const { rows } = await executeAction('report', { days });
      return { rows, accounts: [], currency: 'BYN' };
    }
    return { rows: [], accounts: [] };
  });

  response.json(overview);
});

app.get('/api/card-design/:request', async (request, response) => {
  const session = getSession(request);
  if (!session) return response.sendStatus(401);
  const { image } = await enqueueSessionOperation(session, () =>
    executeForSession(session, readCardDesign, { request: request.params.request })
  );
  if (!image) return response.sendStatus(404);
  response.type('image/jpeg').send(image);
});

function httpError(status, message) {
  const error = new Error(message);
  error.publicStatus = status;
  return error;
}

async function prepareCardDesign(encodedImage) {
  const bytes = Buffer.from(encodedImage, 'base64');
  if (bytes.length > 8 * 1024 * 1024) throw httpError(413, 'Выберите изображение до 8 МБ.');

  const image = sharp(bytes, { limitInputPixels: 40_000_000 });
  const { format } = await image.metadata();
  if (!['png', 'jpeg', 'webp'].includes(format)) throw new Error('Неподдерживаемый формат');
  return image.rotate().resize(1080, 680, { fit: 'cover' }).jpeg({ quality: 90 }).toBuffer();
}

function prepareJsonImport(payload) {
  let file;
  try {
    file = JSON.parse(payload);
  } catch {
    throw httpError(400, 'Выберите корректный JSON-файл.');
  }

  if (file?.format === 'demo-bank-v2') return { procedure: importDemoData, payload };
  if (file?.format === 'demo-100k') return { procedure: importDemo, payload };
  if (Array.isArray(file)) return { procedure: bankActions['import-json'].procedure, payload };

  const importActions = {
    operations: 'import-json',
    currencies: 'import-currencies',
    cardTypes: 'import-card-types'
  };
  if (!file || !Object.hasOwn(importActions, file.format) || !Array.isArray(file.data)) {
    throw httpError(400, 'Неизвестный формат JSON.');
  }

  return {
    procedure: bankActions[importActions[file.format]].procedure,
    payload: JSON.stringify(file.data)
  };
}

app.post('/api/action/:name', async (request, response) => {
  const session = getSession(request);
  if (!session) return response.status(401).json({ error: 'Сеанс завершён. Войдите снова' });

  const actionName = request.params.name;
  const action = Object.hasOwn(bankActions, actionName) ? bankActions[actionName] : null;
  if (!action?.allowedRoles.includes(session.role)) {
    return response.status(403).json({ error: 'В этом кабинете действие недоступно' });
  }

  const values = { ...request.body };
  if (actionName === 'request-card' && values.design) {
    try {
      values.design = await prepareCardDesign(values.design);
    } catch (error) {
      if (error.publicStatus === 413) throw error;
      throw httpError(400, 'Выберите изображение JPG, PNG или WebP.');
    }
  }

  let procedure = action.procedure;
  const isImport = actionName === 'import-json';
  const startedAt = performance.now();
  if (isImport) {
    const jsonImport = prepareJsonImport(values.payload);
    procedure = jsonImport.procedure;
    values.payload = jsonImport.payload;
  }

  const result = await enqueueSessionOperation(session, async () => {
    try {
      return await executeForSession(session, procedure, values);
    } catch (error) {
      await session.connection.rollback().catch(() => {});
      throw error;
    }
  });

  if (isImport) result.elapsed = Math.round(performance.now() - startedAt);
  response.json(result);
});

app.use((error, request, response, nextMiddleware) => {
  const message = String(error.message || '');
  const oracleMessage = message.match(/ORA-20\d{3}: [^\r\n]+/)?.[0];
  if (error.publicStatus) return response.status(error.publicStatus).json({ error: message });
  if (oracleMessage?.startsWith('ORA-20424:')) return response.status(403).json({ error: oracleMessage.slice(11) });
  if (oracleMessage) return response.status(400).json({ error: oracleMessage.slice(11) });
  if(error.code?.startsWith('ORA-018'))return response.status(400).json({error:'Проверьте даты. Укажите существующие день, месяц и четырёхзначный год.'});
  const mapped = {
    'ORA-01722': 'Проверьте сумму или идентификатор',
    'ORA-02291': 'Связанная запись отсутствует в базе',
    'ORA-00001': 'Такая запись уже существует',
    'ORA-01400': 'В базе отсутствует обязательное значение'
  };
  const known = mapped[error.code];
  if (known) return response.status(400).json({ error: known });
  if(error.status===413)return response.status(413).json({error:'Слишком большой запрос. Разделите файл на части.'});
  if (error.status === 400) return response.status(error.status).json({ error: 'Запрос не удалось прочитать' });
  console.error(new Date().toISOString(), error.code ?? error.name);
  response.status(503).json({ error: 'Сейчас не удалось выполнить запрос. Попробуйте позже.' });
});

const port = Number(process.env.PORT || 4180);
const hosts = new Set([process.env.HOST || '127.0.0.1', process.env.LAN_HOST].filter(Boolean));
for (const host of hosts) {
  const server = app.listen(port, host, () => console.log('Интеграл · http://' + host + ':' + port));
  server.on('error', (error) => console.error('Listener ' + host + ': ' + error.code));
}


