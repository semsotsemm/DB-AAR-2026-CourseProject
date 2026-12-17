import { HttpError } from '../src/errors/http-error.mjs';

export const oracleConnectString = process.env.ORACLE_CONNECT || '127.0.0.1:1521/AAR_BANK_PDB';

export const databaseUsers = {
  client: 'BANK_CLIENT',
  manager: 'BANK_EMP',
  director: 'BANK_SENIOR_EMP',
  admin: 'BANK_ADMIN'
};

export class DatabaseConfig {
  constructor({
    connectString = oracleConnectString,
    roleUsers = databaseUsers,
    env = process.env
  } = {}) {
    this.connectString = connectString;
    this.roleUsers = { ...roleUsers };
    this.env = env;
  }

  getConnectionOptions(role) {
    const user = this.roleUsers[role];
    const password = this.env[`${user}_PASSWORD`];
    if (!password) {
      throw new HttpError(503, 'Подключение Oracle для этой роли не настроено');
    }

    return {
      user,
      password,
      connectString: this.connectString
    };
  }
}

export const defaultDatabaseConfig = new DatabaseConfig();

export function connectionOptions(role) {
  return defaultDatabaseConfig.getConnectionOptions(role);
}
