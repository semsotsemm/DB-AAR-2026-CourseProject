import oracle from 'oracledb';
import { defaultDatabaseConfig } from './config.mjs';

export class OracleBindFactory {
  constructor(driver = oracle) {
    this.driver = driver;
    const outputParam = (type, maxSize) => ({
      dir: driver.BIND_OUT,
      type,
      ...(maxSize ? { maxSize } : {})
    });

    this.outputParameters = {
      autoPin: outputParam(driver.STRING, 4),
      image: outputParam(driver.BLOB),
      rows: outputParam(driver.CURSOR),
      id: outputParam(driver.NUMBER),
      iban: outputParam(driver.STRING, 128),
      clientCount: outputParam(driver.NUMBER),
      accountCount: outputParam(driver.NUMBER),
      total: outputParam(driver.NUMBER),
      count: outputParam(driver.NUMBER),
      json: outputParam(driver.CLOB),
      text: outputParam(driver.CLOB),
      accountStatus: outputParam(driver.STRING, 32)
    };
  }

  createBinds(parameterTemplate, values = {}) {
    const binds = {};
    for (const [, paramName] of parameterTemplate.matchAll(/:(\w+)/g)) {
      const value = values[paramName] ?? null;
      if (Object.hasOwn(this.outputParameters, paramName)) {
        binds[paramName] = this.outputParameters[paramName];
      } else if (paramName === 'payload') {
        binds[paramName] = { type: this.driver.CLOB, val: value };
      } else if (paramName === 'design') {
        binds[paramName] = { type: this.driver.BLOB, val: value };
      } else if (paramName === 'actor') {
        binds[paramName] = value;
      } else {
        binds[paramName] = value === null ? null : String(value);
      }
    }
    return binds;
  }
}

export class OracleGateway {
  static DEFAULT_CALL_TIMEOUT_MS = 20_000;
  static DEMO_IMPORT_TIMEOUT_MS = 240_000;
  static MAX_CURSOR_ROWS = 200;
  static DEMO_IMPORT_PROCEDURE = 'pkg_bank_json_api.import_demo_data';
  static OPTIONAL_PASSWORD_PROCEDURES = new Set([
    'pkg_web_staff_roles.update_staff',
    'pkg_web_reports.update_client'
  ]);

  constructor({
    driver = oracle,
    config = defaultDatabaseConfig,
    bindFactory = new OracleBindFactory(driver)
  } = {}) {
    this.driver = driver;
    this.config = config;
    this.bindFactory = bindFactory;
  }

  async openConnection(role) {
    const connection = await this.driver.getConnection(this.config.getConnectionOptions(role));
    try {
      await connection.execute("alter session set nls_numeric_characters = '.,'");
      connection.callTimeout = OracleGateway.DEFAULT_CALL_TIMEOUT_MS;
      return connection;
    } catch (error) {
      await connection.close().catch(() => {});
      throw error;
    }
  }

  async executeProcedure(connection, procedure, values = {}) {
    const { name, parameters } = procedure;
    const binds = this.bindFactory.createBinds(parameters, values);
    const passwordCheck = Object.hasOwn(binds, 'password') && !OracleGateway.OPTIONAL_PASSWORD_PROCEDURES.has(name)
      ? "if :password is null then raise_application_error(-20103,'Введите пароль.'); end if; "
      : '';
    const statement = `begin ${passwordCheck}BANK_OWNER.${name}(${parameters}); end;`;

    const previousTimeout = connection.callTimeout;
    if (name === OracleGateway.DEMO_IMPORT_PROCEDURE) {
      connection.callTimeout = OracleGateway.DEMO_IMPORT_TIMEOUT_MS;
    }

    let result;
    try {
      result = await connection.execute(statement, binds, {
        outFormat: this.driver.OUT_FORMAT_OBJECT
      });
    } finally {
      connection.callTimeout = previousTimeout;
    }

    const output = result.outBinds ?? {};
    if (output.rows) {
      const cursor = output.rows;
      try {
        output.rows = await cursor.getRows(OracleGateway.MAX_CURSOR_ROWS);
      } finally {
        await cursor.close();
      }
    }
    if (output.image) {
      output.image = await output.image.getData();
    }
    if (output.json) {
      output.json = await output.json.getData();
    }
    if (output.text) {
      output.text = await output.text.getData();
    }
    return output;
  }

  async withConnection(role, operation) {
    const connection = await this.openConnection(role);
    try {
      return await operation(connection);
    } finally {
      await connection.close();
    }
  }
}

export const defaultOracleGateway = new OracleGateway();

export function openDatabaseConnection(role) {
  return defaultOracleGateway.openConnection(role);
}

export function executeProcedure(connection, procedure, values = {}) {
  return defaultOracleGateway.executeProcedure(connection, procedure, values);
}

export function withDatabaseConnection(role, operation) {
  return defaultOracleGateway.withConnection(role, operation);
}
