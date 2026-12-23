import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { Store } from '../src/store.mjs';
import { normalizeMobile, sanitizeRecord } from '../src/validate.mjs';
import { parseEnvFile, buildConfig } from '../src/config.mjs';

test('store refuses paths outside the data folder and keeps a damaged file aside', async () => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'solar-store-'));
  try {
    const s = new Store({ dataDir: path.join(root, 'd') });
    await s.init();
    await assert.rejects(s.writeJson('../escape.json', {}), /outside/);
    await s.writeJson('a/b.json', { ok: 1 });
    assert.deepEqual(await s.readJson('a/b.json'), { ok: 1 });
    await fs.writeFile(path.join(root, 'd', 'a', 'b.json'), '{broken');
    assert.equal(await s.readJson('a/b.json', 'fallback'), 'fallback');
    const files = await fs.readdir(path.join(root, 'd', 'a'));
    assert.ok(files.some((f) => f.startsWith('b.json.damaged-')));
  } finally {
    await fs.rm(root, { recursive: true, force: true });
  }
});

test('snapshots copy the data and only the newest few are kept', async () => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'solar-snap-'));
  try {
    const s = new Store({ dataDir: path.join(root, 'd'), backupDir: path.join(root, 'b'), snapshotKeep: 2 });
    await s.init();
    await s.writeJson('directory.json', { v: 1 });
    for (let i = 1; i <= 4; i++) await s.snapshot(new Date(Date.UTC(2026, 11, i, 2, 0, 0)));
    const list = await s.listSnapshots();
    assert.deepEqual(list.map((x) => x.name), ['snapshot-20261204-020000', 'snapshot-20261203-020000']);
    assert.deepEqual(JSON.parse(await fs.readFile(path.join(root, 'b', 'snapshots', list[0].name, 'directory.json'), 'utf8')), { v: 1 });
  } finally {
    await fs.rm(root, { recursive: true, force: true });
  }
});

test('a failing backup drive never loses the main save', async () => {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), 'solar-mirror-'));
  try {
    const blocker = path.join(root, 'blocked');
    await fs.writeFile(blocker, 'a file, not a folder');
    const s = new Store({ dataDir: path.join(root, 'd'), backupDir: path.join(blocker, 'sub') });
    await fs.mkdir(path.join(root, 'd'), { recursive: true });
    await s.writeJson('x.json', { n: 1 });
    assert.deepEqual(await s.readJson('x.json'), { n: 1 });
    assert.ok(s.lastMirrorError);
  } finally {
    await fs.rm(root, { recursive: true, force: true });
  }
});

test('mobile numbers, env files and records are cleaned', () => {
  assert.equal(normalizeMobile('+91 95333 34645'), '9533334645');
  assert.equal(normalizeMobile('09533334645'), '9533334645');
  assert.equal(normalizeMobile('12345'), '');
  assert.equal(normalizeMobile(null), '');
  const env = parseEnvFile('# c\nFIREBASE_PROJECT_ID="my-proj"\nPORT=4000\nBAD LINE\nSOLAR_DATA_DIR=D:\\Data\n');
  assert.equal(env.FIREBASE_PROJECT_ID, 'my-proj');
  assert.equal(env.SOLAR_DATA_DIR, 'D:\\Data');
  const cfg = buildConfig({ PORT: '4000', OFFICE_RADIUS_M: '5' });
  assert.equal(cfg.port, 4000);
  assert.equal(cfg.defaultOffice.radiusM, 10, 'radius is kept within 10 to 1000 m');
  assert.equal(cfg.defaultOffice.lat, 17.4126);
  assert.equal(sanitizeRecord('leaves', { id: 'a b', from: '2026-01-01', to: '2026-01-01' }), null);
  assert.equal(sanitizeRecord('attendance', { id: 'a', day: 'today', inMs: 5 }), null);
});
