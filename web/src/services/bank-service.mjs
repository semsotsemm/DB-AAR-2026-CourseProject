import { HttpError } from '../errors/http-error.mjs';

export class BankService {
  static ORACLE_SESSION_ROLES = {
    client: 'CLIENT',
    admin: 'ADMIN',
    manager: 'EMPLOYEE',
    director: 'EMPLOYEE'
  };

  constructor({
    oracleGateway,
    procedureCatalog,
    sessionManager,
    cardDesignProcessor,
    jsonImportResolver
  }) {
    this.oracleGateway = oracleGateway;
    this.procedureCatalog = procedureCatalog;
    this.sessionManager = sessionManager;
    this.cardDesignProcessor = cardDesignProcessor;
    this.jsonImportResolver = jsonImportResolver;
  }

  async login({ role, login, password, currentSessionKey }) {
    const loginProcedure = typeof role === 'string'
      ? this.procedureCatalog.getLoginProcedure(role)
      : null;
    if (!loginProcedure) {
      throw new HttpError(400, 'Выберите кабинет');
    }

    await this.sessionManager.endSession(currentSessionKey);
    if (this.sessionManager.isLimitReached()) {
      throw new HttpError(503, 'Слишком много открытых сеансов');
    }

    const connection = await this.oracleGateway.openConnection(role);
    try {
      const { id, accountStatus } = await this.oracleGateway.executeProcedure(connection, loginProcedure, {
        login,
        password
      });
      const blocked = role === 'client' && accountStatus === 'BLOCKED';
      const sessionKey = this.sessionManager.startSession(connection, role, login, id, blocked);
      return {
        sessionKey,
        user: blocked ? { role, login, id, blocked: true } : { role, login, id }
      };
    } catch (error) {
      await connection.close().catch(() => {});
      throw error;
    }
  }

  async syncClientSessionStatus(session) {
    if (!session || session.role !== 'client') return;
    try {
      const result = await session.enqueue(() =>
        this.oracleGateway.executeProcedure(
          session.connection,
          this.procedureCatalog.syncClientStatus,
          { actor: session.id }
        )
      );
      if (result && typeof result.accountStatus === 'string') {
        session.blocked = result.accountStatus === 'BLOCKED';
      }
    } catch {
    }
  }

  async logout(currentSessionKey) {
    await this.sessionManager.endSession(currentSessionKey);
  }

  async checkHealth() {
    await this.oracleGateway.withConnection('client', (connection) => connection.ping());
  }

  async registerClient(registrationData) {
    return this.oracleGateway.withConnection('client', (connection) =>
      this.oracleGateway.executeProcedure(connection, this.procedureCatalog.registerClient, registrationData)
    );
  }

  async executeForSession(session, procedure, values = {}) {
    const oracleRole = BankService.ORACLE_SESSION_ROLES[session.role];
    if (oracleRole === 'EMPLOYEE') {
      await this.oracleGateway.executeProcedure(
        session.connection,
        this.procedureCatalog.checkStaffSession,
        { actor: session.id }
      );
    }

    return this.oracleGateway.executeProcedure(session.connection, procedure, {
      ...values,
      actor: session.id,
      sessionRole: oracleRole
    });
  }

  async getOverview(session, { account: requestedAccount, days } = {}) {
    if (session.blocked) {
      throw new HttpError(403, 'Ваш аккаунт заблокирован');
    }
    const periodDays = days ?? 30;

    return session.enqueue(async () => {
      const runAction = (actionName, parameters) =>
        this.executeForSession(session, this.procedureCatalog.getAction(actionName).procedure, parameters);

      if (session.role === 'client') {
        const { rows: accounts } = await runAction('accounts');
        const selectedAccount = accounts.find(
          (row) => String(row.ACCOUNT_ID) === String(requestedAccount)
        );
        if (requestedAccount && !selectedAccount) {
          throw new HttpError(400, 'Счёт не найден в этом кабинете.');
        }

        const accountId = selectedAccount?.ACCOUNT_ID ?? null;
        const rows = accounts.length
          ? (await runAction('activity', { account: accountId, days: periodDays })).rows
          : [];
        const { rows: [profile] } = await runAction('profile');

        return {
          accounts,
          rows,
          profile,
          account: accountId,
          currency: selectedAccount?.CURRENCY_CODE
        };
      }

      if (session.role === 'admin') {
        const { rows } = await runAction('report', { days: periodDays });
        return { rows, accounts: [], currency: 'BYN' };
      }

      return { rows: [], accounts: [] };
    });
  }

  async getCardDesignImage(session, requestId) {
    if (session.blocked) {
      throw new HttpError(403, 'Ваш аккаунт заблокирован');
    }
    const { image } = await session.enqueue(() =>
      this.executeForSession(session, this.procedureCatalog.readCardDesign, { request: requestId })
    );
    return image ?? null;
  }

  async executeAction(session, actionName, rawPayload) {
    if (session.blocked) {
      throw new HttpError(403, 'Ваш аккаунт заблокирован');
    }
    const action = this.procedureCatalog.getAction(actionName);
    if (!action?.isAllowedForRole(session.role)) {
      throw new HttpError(403, 'В этом кабинете действие недоступно');
    }

    const values = { ...rawPayload };
    if (actionName === 'request-card' && values.design) {
      values.design = await this.cardDesignProcessor.processBase64Image(values.design);
    }

    let procedure = action.procedure;
    const isJsonImport = actionName === 'import-json';
    const startedAt = performance.now();

    if (isJsonImport) {
      const resolved = this.jsonImportResolver.resolve(values.payload);
      procedure = resolved.procedure;
      values.payload = resolved.payload;
    }

    const result = await session.enqueue(async () => {
      try {
        return await this.executeForSession(session, procedure, values);
      } catch (error) {
        await session.connection.rollback().catch(() => {});
        throw error;
      }
    });

    if (isJsonImport) {
      result.elapsed = Math.round(performance.now() - startedAt);
    }
    return result;
  }
}
