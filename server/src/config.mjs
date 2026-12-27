// Settings come from the environment, and from a ".env" file next to server.mjs.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
export const SERVER_ROOT = path.resolve(here, '..');

/** Reads KEY=VALUE lines. Real environment variables win over the file. */
export function parseEnvFile(text) {
  const out = {};
  for (const raw of String(text).split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq < 1) continue;
    const key = line.slice(0, eq).trim();
    let val = line.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) val = val.slice(1, -1);
    out[key] = val;
  }
  return out;
}

export function loadEnv(envFile = path.join(SERVER_ROOT, '.env'), base = process.env) {
  let fileVars = {};
  try {
    fileVars = parseEnvFile(fs.readFileSync(envFile, 'utf8'));
  } catch {
    /* no .env file: fine */
  }
  const merged = { ...fileVars };
  for (const [k, v] of Object.entries(base)) {
    if (v !== undefined && v !== '') merged[k] = v;
  }
  return merged;
}

function num(v, fallback, min, max) {
  const n = Number(v);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

export function buildConfig(env = loadEnv()) {
  const dataDir = path.resolve(env.SOLAR_DATA_DIR || path.join(SERVER_ROOT, 'data'));
  const backupDir = env.SOLAR_BACKUP_DIR ? path.resolve(env.SOLAR_BACKUP_DIR) : '';
  return {
    port: Math.round(num(env.PORT, 8000, 1, 65535)),
    host: env.HOST || '0.0.0.0',
    dataDir,
    backupDir,
    firebaseProjectId: (env.FIREBASE_PROJECT_ID || '').trim(),
    allowedOrigins: (env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean),
    adminPassword: env.ADMIN_PASSWORD || '',
    adminEmail: (env.ADMIN_EMAIL || '').trim().toLowerCase(),
    adminAllowRemote: env.ADMIN_ALLOW_REMOTE === '1',
    // Veera: the built-in answers need nothing. With a key, the laptop can ask Claude as well.
    anthropicApiKey: (env.ANTHROPIC_API_KEY || '').trim(),
    veeraModel: (env.VEERA_MODEL || 'claude-haiku-5-5').trim(),
    veeraDailyLimit: Math.round(num(env.VEERA_DAILY_LIMIT, 120, 1, 5000)),
    maxBodyBytes: Math.round(num(env.MAX_BODY_MB, 8, 1, 50) * 1024 * 1024),
    defaultOffice: {
      label: (env.OFFICE_LABEL || 'Hyderabad Regional Office').slice(0, 80),
      lat: num(env.OFFICE_LAT, 17.4126, -90, 90),
      lng: num(env.OFFICE_LNG, 78.4398, -180, 180),
      radiusM: Math.round(num(env.OFFICE_RADIUS_M, 50, 10, 1000)),
    },
    snapshotKeep: Math.round(num(env.SNAPSHOT_KEEP, 14, 1, 365)),
    version: '1.0.0',
  };
}
