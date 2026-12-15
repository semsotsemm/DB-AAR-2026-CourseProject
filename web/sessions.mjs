import { randomBytes } from 'node:crypto';
import { executeProcedure } from './db/oracle.mjs';
import { logoutProcedure } from './db/procedures.mjs';

const sessions = new Map();
const idleTimeout = 12 * 60_000;
const maxSessions = 30;

export function sessionKey(request) {
  return /(?:^|;\s*)saldo=([a-f0-9]{64})(?:;|$)/.exec(request.headers.cookie ?? '')?.[1];
}

export function getSession(request) {
  const session = sessions.get(sessionKey(request));
  if (!session || session.expiresAt < Date.now()) return null;
  session.expiresAt = Date.now() + idleTimeout;
  return session;
}

export function sessionLimitReached() {
  return sessions.size >= maxSessions;
}

export function startSession(connection, role, login, id) {
  const key = randomBytes(32).toString('hex');
  sessions.set(key, {
    connection, role, login, id,
    expiresAt: Date.now() + idleTimeout,
    pendingOperation: Promise.resolve()
  });
  return key;
}

// Запросы одного кабинета выполняются последовательно на одном подключении.
export function enqueueSessionOperation(session, operation) {
  const result = session.pendingOperation.then(operation);
  session.pendingOperation = result.catch(() => {});
  return result;
}

export async function endSession(key) {
  const session = sessions.get(key);
  if (!session) return;
  sessions.delete(key);

  await enqueueSessionOperation(session, async () => {
    try {
      await executeProcedure(session.connection, logoutProcedure);
    } finally {
      await session.connection.close();
    }
  }).catch(() => {});
}

setInterval(() => {
  for (const [key, session] of sessions) {
    if (session.expiresAt < Date.now()) void endSession(key);
  }
}, 30_000).unref();
