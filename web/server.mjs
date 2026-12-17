import { fileURLToPath } from 'node:url';
import { defaultOracleGateway } from './db/oracle.mjs';
import { defaultProcedureCatalog } from './db/procedures.mjs';
import { defaultPageRenderer } from './pages.mjs';
import { defaultSessionManager } from './sessions.mjs';
import { createBankApplication } from './src/app.mjs';
import { BankService } from './src/services/bank-service.mjs';
import { CardDesignProcessor } from './src/services/card-design-service.mjs';
import { JsonImportResolver } from './src/services/json-import-resolver.mjs';

const projectRoot = fileURLToPath(new URL('.', import.meta.url));

const bankService = new BankService({
  oracleGateway: defaultOracleGateway,
  procedureCatalog: defaultProcedureCatalog,
  sessionManager: defaultSessionManager,
  cardDesignProcessor: new CardDesignProcessor(),
  jsonImportResolver: new JsonImportResolver(defaultProcedureCatalog)
});

const app = createBankApplication({
  bankService,
  sessionManager: defaultSessionManager,
  pageRenderer: defaultPageRenderer,
  projectRoot
});

const port = Number(process.env.PORT || 4180);
const hosts = new Set([process.env.HOST || '127.0.0.1', process.env.LAN_HOST].filter(Boolean));

for (const host of hosts) {
  const server = app.listen(port, host, () => console.log(`Интеграл · http://${host}:${port}`));
  server.on('error', (error) => console.error(`Listener ${host}: ${error.code}`));
}
