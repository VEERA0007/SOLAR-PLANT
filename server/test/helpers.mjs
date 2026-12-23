import http from 'node:http';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { buildConfig } from '../src/config.mjs';
import { Store } from '../src/store.mjs';
import { Db } from '../src/db.mjs';
import { FirebaseVerifier } from '../src/firebase.mjs';
import { createApp } from '../src/app.mjs';

export const PROJECT = 'test-project';
const { publicKey, privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const publicPem = publicKey.export({ type: 'spki', format: 'pem' });
export const KID = 'kid-1';

const b64u = (b) => Buffer.from(b).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

/** A Firebase-style ID token signed with the test key. */
export function makeToken({ phone = '+919533334645', aud = PROJECT, iss, exp, iat, kid = KID, key = privateKey, nowSec = Math.floor(Date.now() / 1000), omitPhone = false } = {}) {
  const header = b64u(JSON.stringify({ alg: 'RS256', kid, typ: 'JWT' }));
  const payload = {
    iss: iss || 'https://securetoken.google.com/' + aud,
    aud,
    sub: 'uid-' + phone,
    iat: iat ?? nowSec - 10,
    exp: exp ?? nowSec + 3600,
    auth_time: nowSec - 10,
    firebase: { sign_in_provider: 'phone' },
  };
  if (!omitPhone) payload.phone_number = phone;
  const body = b64u(JSON.stringify(payload));
  const sig = crypto.createSign('RSA-SHA256').update(header + '.' + body).sign(key);
  return header + '.' + body + '.' + b64u(sig);
}

export async function startTestServer({ withBackup = true, config: extra = {}, now, veeraFetch } = {}) {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'solar-test-'));
  const config = { ...buildConfig({ SOLAR_DATA_DIR: path.join(root, 'data'), SOLAR_BACKUP_DIR: withBackup ? path.join(root, 'backup') : '', FIREBASE_PROJECT_ID: PROJECT }), ...extra };
  const store = new Store({ dataDir: config.dataDir, backupDir: config.backupDir, snapshotKeep: 3 });
  const db = await new Db(store, config).init();
  const verifier = new FirebaseVerifier({ projectId: PROJECT, fetchCerts: async () => ({ certs: { [KID]: publicPem }, maxAgeSec: 3600 }) });
  const app = createApp({ config, db, store, verifier, ...(now ? { now } : {}), ...(veeraFetch ? { veeraFetch } : {}) });
  const server = http.createServer((req, res) => app.handle(req, res));
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const base = 'http://127.0.0.1:' + server.address().port;

  async function call(method, url, { token, admin, body, headers = {} } = {}) {
    const h = { ...headers };
    if (token) h.Authorization = 'Bearer ' + token;
    if (admin) h.Authorization = 'Bearer ' + admin;
    if (body !== undefined) h['Content-Type'] = 'application/json';
    const res = await fetch(base + url, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
    const type = res.headers.get('content-type') || '';
    const data = type.includes('json') ? await res.json() : Buffer.from(await res.arrayBuffer());
    return { status: res.status, data, headers: res.headers };
  }

  return {
    base, root, config, store, db, app, call,
    async close() {
      await new Promise((r) => server.close(r));
      await fs.rm(root, { recursive: true, force: true });
    },
  };
}

export const MANAGER = '+919533334645';
export const CUSTOMER = '+919052840543';
