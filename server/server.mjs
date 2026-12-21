// Solar Plant laptop server. Start it with:  node server.mjs
// (or double-click scripts/start-solar-server.bat on Windows).
import http from 'node:http';
import os from 'node:os';
import { buildConfig } from './src/config.mjs';
import { Store } from './src/store.mjs';
import { Db } from './src/db.mjs';
import { FirebaseVerifier } from './src/firebase.mjs';
import { createApp } from './src/app.mjs';
import { writeExcelFiles } from './src/export.mjs';

const config = buildConfig();
const store = new Store({ dataDir: config.dataDir, backupDir: config.backupDir, snapshotKeep: config.snapshotKeep });
const db = await new Db(store, config).init();
const verifier = new FirebaseVerifier({ projectId: config.firebaseProjectId });
const app = createApp({ config, db, store, verifier });

const server = http.createServer((req, res) => {
  app.handle(req, res);
});
server.requestTimeout = 60000;
server.headersTimeout = 20000;

function lanUrls() {
  const urls = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const i of list || []) {
      if (i.family === 'IPv4' && !i.internal) urls.push(`http://${i.address}:${config.port}`);
    }
  }
  return urls;
}

server.listen(config.port, config.host, () => {
  console.log('');
  console.log('Solar Plant server is running.');
  console.log('  Admin console (on this laptop):  http://localhost:' + config.port + '/admin');
  for (const u of lanUrls()) console.log('  Same Wi-Fi address for phones:   ' + u);
  console.log('  Data folder:    ' + config.dataDir);
  console.log('  Backup folder:  ' + (config.backupDir || '(not set - set SOLAR_BACKUP_DIR to a second drive)'));
  console.log('  Firebase project: ' + (config.firebaseProjectId || '(NOT SET - phones cannot sign in until FIREBASE_PROJECT_ID is set)'));
  console.log('  Veera AI: ' + (config.anthropicApiKey ? 'on (' + config.veeraModel + ')' : 'off - Veera answers from the app only. Put ANTHROPIC_API_KEY in .env to turn it on.'));
  console.log('');
});

// A snapshot of the whole data folder: at start-up if today has none, then every 6 hours.
async function maybeSnapshot() {
  try {
    const today = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    const have = (await store.listSnapshots()).some((s) => s.name.startsWith('snapshot-' + today));
    if (!have) console.log('Snapshot saved:', (await store.snapshot()).name);
  } catch (e) {
    console.error('Snapshot failed:', e.message);
  }
}
maybeSnapshot();
setInterval(maybeSnapshot, 6 * 3600 * 1000).unref();

// The Excel files (all data + this month's salary sheet) in <data folder>/excel and on the backup drive:
// at start-up, then every 6 hours. The admin console can also make them at any time.
async function writeExcel() {
  try {
    const r = await writeExcelFiles(db, store);
    console.log('Excel files saved:', r.files.join(', '));
  } catch (e) {
    console.error('Excel files failed:', e.message);
  }
}
writeExcel();
setInterval(writeExcel, 6 * 3600 * 1000).unref();

for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, () => {
    console.log('Stopping...');
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 3000).unref();
  });
}
