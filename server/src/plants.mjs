// Inverter plants shared by the managers: a plant is added once (on any manager's phone) and then every manager's
// phone gets it, with its portal login, the next time it signs in or syncs.
import crypto from 'node:crypto';
import { str } from './validate.mjs';

/** Cleans what a phone sends. Throws a plain message when the plant cannot be used. */
export function sanitizePlant(input) {
  const c = input && typeof input.cfg === 'object' && input.cfg ? input.cfg : {};
  const cfg = {
    authMode: c.authMode === 'api' ? 'api' : 'website',
    brand: str(c.brand, 40),
    username: str(c.username, 120),
    apiKey: str(c.apiKey, 200),
    stationId: str(c.stationId, 80),
    loggerSerial: str(c.loggerSerial, 80),
    inverterSerial: str(c.inverterSerial, 80),
    customEndpoint: str(c.customEndpoint, 300),
  };
  if (!cfg.brand) throw new Error('Choose the inverter make.');
  if (!cfg.username && !cfg.apiKey && !cfg.customEndpoint) throw new Error('The inverter login is empty.');
  return {
    label: str(input?.label, 80),
    cfg,
    password: typeof input?.password === 'string' ? input.password.slice(0, 200) : '',
    apiSecret: typeof input?.apiSecret === 'string' ? input.apiSecret.slice(0, 300) : '',
  };
}

/** The same portal login and station is one plant, however many phones add it. */
export function plantKey(cfg) {
  return [cfg.brand, cfg.authMode, cfg.username.toLowerCase(), cfg.apiKey, cfg.stationId, cfg.customEndpoint].join('|');
}

export function newPlantId() {
  return 'p' + Date.now().toString(36) + crypto.randomBytes(3).toString('hex');
}

/** What a manager's phone receives (with the logins it needs to read the portal). */
export function plantForPhone(p) {
  return { id: p.id, label: p.label, cfg: p.cfg, password: p.password || '', apiSecret: p.apiSecret || '', addedBy: p.addedBy || '', addedByName: p.addedByName || '', updatedMs: p.updatedMs || 0 };
}

/** What the admin console shows: never the passwords. */
export function plantForAdmin(p) {
  return {
    id: p.id,
    label: p.label,
    brand: p.cfg.brand,
    authMode: p.cfg.authMode,
    account: p.cfg.username || (p.cfg.apiKey ? 'API key ...' + p.cfg.apiKey.slice(-4) : 'custom endpoint'),
    stationId: p.cfg.stationId,
    hasPassword: !!(p.password || p.apiSecret),
    addedBy: p.addedBy || '',
    addedByName: p.addedByName || '',
    addedMs: p.addedMs || 0,
    updatedMs: p.updatedMs || 0,
  };
}
