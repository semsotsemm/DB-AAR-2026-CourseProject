import oracle from 'oracledb';
import { connectionOptions } from './config.mjs';

const outputParameter = (type, maxSize) => ({ dir: oracle.BIND_OUT, type, ...(maxSize ? { maxSize } : {}) });
const outputParameters = {
  autoPin:outputParameter(oracle.STRING,4), image:outputParameter(oracle.BLOB), rows: outputParameter(oracle.CURSOR), id: outputParameter(oracle.NUMBER), iban: outputParameter(oracle.STRING, 128),
  clientCount: outputParameter(oracle.NUMBER), accountCount: outputParameter(oracle.NUMBER),
  total: outputParameter(oracle.NUMBER), count: outputParameter(oracle.NUMBER), json: outputParameter(oracle.CLOB)
};

// Oracle хранит контекст пользователя в подключении. Кабинет сохраняет его до выхода.
export async function openDatabaseConnection(role) {
  const connection = await oracle.getConnection(connectionOptions(role));
  try {
    await connection.execute("alter session set nls_numeric_characters = '.,'");
    connection.callTimeout = 20_000;
    return connection;
  } catch (error) {
    await connection.close().catch(() => {});
    throw error;
  }
}

function createProcedureBinds(parameters, values) {
  const binds = {};
  for (const [, name] of parameters.matchAll(/:(\w+)/g)) {
    const value = values[name] ?? null;
    if (Object.hasOwn(outputParameters, name)) {
      binds[name] = outputParameters[name];
    } else if (name === 'payload') {
      binds[name] = { type: oracle.CLOB, val: value };
    } else if (name === 'design') {
      binds[name] = { type: oracle.BLOB, val: value };
    } else if (name === 'actor') {
      binds[name] = value;
    } else {
      binds[name] = value === null ? null : String(value);
    }
  }
  return binds;
}

// Имя процедуры берётся из серверного каталога, а данные идут отдельными параметрами.
export async function executeProcedure(connection, procedure, values = {}) {
  const { name, parameters } = procedure;
  const binds = createProcedureBinds(parameters, values);
  const passwordCheck = Object.hasOwn(binds, 'password')
    ? "if :password is null then raise_application_error(-20103,'Введите пароль.'); end if; "
    : '';
  const statement = 'begin ' + passwordCheck + 'BANK_OWNER.' + name + '(' + parameters + '); end;';
  const previousTimeout = connection.callTimeout;
  if (name === 'web_import_demo_data') connection.callTimeout = 120_000;
  let result;
  try {
    result = await connection.execute(statement, binds, { outFormat: oracle.OUT_FORMAT_OBJECT });
  } finally {
    connection.callTimeout = previousTimeout;
  }
  const data = result.outBinds ?? {};

  if (data.rows) {
    const cursor = data.rows;
    try {
      data.rows = await cursor.getRows(200);
    } finally {
      await cursor.close();
    }
  }
  if (data.image) data.image = await data.image.getData();
  if (data.json) data.json = await data.json.getData();
  return data;
}

// Получить подключение для одной операции и закрыть его даже при ошибке.
export async function withDatabaseConnection(role, operation) {
  const connection = await openDatabaseConnection(role);
  try {
    return await operation(connection);
  } finally {
    await connection.close();
  }
}
