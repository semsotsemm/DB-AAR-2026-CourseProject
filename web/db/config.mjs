// Docker Compose задаёт ORACLE_CONNECT в compose.yaml.
export const oracleConnectString = process.env.ORACLE_CONNECT || '127.0.0.1:1521/AAR_BANK_PDB';

export const databaseUsers = {
  client: 'BANK_CLIENT',
  manager: 'BANK_EMP',
  director: 'BANK_SENIOR_EMP',
  admin: 'BANK_ADMIN'
};

export function connectionOptions(role) {
  const user = databaseUsers[role];
  const password = process.env[user + '_PASSWORD'];
  if (!password) {
    const error = new Error('Подключение Oracle для этой роли не настроено');
    error.publicStatus = 503;
    throw error;
  }

  return { user, password, connectString: oracleConnectString };
}
