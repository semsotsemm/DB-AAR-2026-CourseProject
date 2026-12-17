import { randomBytes } from 'node:crypto';
import { defaultOracleGateway } from './db/oracle.mjs';
import { logoutProcedure as defaultLogoutProcedure } from './db/procedures.mjs';

export class UserSession {
  constructor({ connection, role, login, id, expiresAt, blocked = false }) {
    this.connection = connection;
    this.role = role;
    this.login = login;
    this.id = id;
    this.expiresAt = expiresAt;
    this.blocked = blocked;
    this.pendingOperation = Promise.resolve();
  }

  isExpired(now = Date.now()) {
    return this.expiresAt < now;
  }

  touch(idleTimeoutMs, now = Date.now()) {
    this.expiresAt = now + idleTimeoutMs;
  }

  enqueue(operation) {
    const result = this.pendingOperation.then(operation);
    this.pendingOperation = result.catch(() => {});
    return result;
  }

  toPublicInfo() {
    if (this.blocked) {
      return {
        role: this.role,
        login: this.login,
        id: this.id,
        blocked: true
      };
    }
    return {
      role: this.role,
      login: this.login,
      id: this.id
    };
  }
}

export class SessionManager {
  static DEFAULT_IDLE_TIMEOUT_MS = 12 * 60_000;
  static DEFAULT_MAX_SESSIONS = 30;
  static DEFAULT_SWEEP_INTERVAL_MS = 30_000;
  static COOKIE_NAME = 'saldo';
  static COOKIE_PATTERN = /(?:^|;\s*)saldo=([a-f0-9]{64})(?:;|$)/;

  constructor({
    oracleGateway = defaultOracleGateway,
    logoutProcedure = defaultLogoutProcedure,
    idleTimeoutMs = SessionManager.DEFAULT_IDLE_TIMEOUT_MS,
    maxSessions = SessionManager.DEFAULT_MAX_SESSIONS,
    sweepIntervalMs = SessionManager.DEFAULT_SWEEP_INTERVAL_MS
  } = {}) {
    this.oracleGateway = oracleGateway;
    this.logoutProcedure = logoutProcedure;
    this.idleTimeoutMs = idleTimeoutMs;
    this.maxSessions = maxSessions;
    this.sessions = new Map();

    this.sweepTimer = sweepIntervalMs > 0
      ? setInterval(() => this.sweepExpiredSessions(), sweepIntervalMs)
      : null;
    this.sweepTimer?.unref();
  }

  extractSessionKey(request) {
    return SessionManager.COOKIE_PATTERN.exec(request.headers.cookie ?? '')?.[1];
  }

  getSession(request) {
    const session = this.sessions.get(this.extractSessionKey(request));
    if (!session || session.isExpired()) return null;
    session.touch(this.idleTimeoutMs);
    return session;
  }

  isLimitReached() {
    return this.sessions.size >= this.maxSessions;
  }

  startSession(connection, role, login, id, blocked = false) {
    const key = randomBytes(32).toString('hex');
    this.sessions.set(
      key,
      new UserSession({
        connection,
        role,
        login,
        id,
        expiresAt: Date.now() + this.idleTimeoutMs,
        blocked
      })
    );
    return key;
  }

  async endSession(key) {
    const session = this.sessions.get(key);
    if (!session) return;
    this.sessions.delete(key);

    await session.enqueue(async () => {
      try {
        await this.oracleGateway.executeProcedure(session.connection, this.logoutProcedure);
      } finally {
        await session.connection.close();
      }
    }).catch(() => {});
  }

  sweepExpiredSessions(now = Date.now()) {
    for (const [key, session] of this.sessions) {
      if (session.isExpired(now)) {
        void this.endSession(key);
      }
    }
  }

  dispose() {
    if (this.sweepTimer) {
      clearInterval(this.sweepTimer);
      this.sweepTimer = null;
    }
  }
}

export const defaultSessionManager = new SessionManager();

export function sessionKey(request) {
  return defaultSessionManager.extractSessionKey(request);
}

export function getSession(request) {
  return defaultSessionManager.getSession(request);
}

export function sessionLimitReached() {
  return defaultSessionManager.isLimitReached();
}

export function startSession(connection, role, login, id, blocked = false) {
  return defaultSessionManager.startSession(connection, role, login, id, blocked);
}

export function enqueueSessionOperation(session, operation) {
  return session.enqueue(operation);
}

export function endSession(key) {
  return defaultSessionManager.endSession(key);
}
