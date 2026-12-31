// The web server: routes for the phones (Firebase sign-in) and for the admin console (laptop password).
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { AuthError } from './firebase.mjs';
import { cleanId, normalizeEmail, normalizeMobile, num, publicUser, sanitizeHierarchy, sanitizeOffice, sanitizeUser, str } from './validate.mjs';
import { decide, syncOwn, teamItems } from './sync.mjs';
import { importTsDirectory } from './import-ts.mjs';
import { buildDataWorkbook, buildSalaryWorkbook, istMonth, loadAll, salarySheetFor, writeExcelFiles } from './export.mjs';
import { isMonth } from './salary.mjs';
import { newPlantId, plantForAdmin, plantForPhone, plantKey, sanitizePlant } from './plants.mjs';
import { DOC_MIME, MAX_DOCS_PER_LEAD, MAX_FILES_PER_ITEM, PHASES, STATES, cleanFileName, cleanState, detectDocument, effectiveLists, sanitizeDocItems } from './docs.mjs';
import { MAX_MESSAGE_CHARS, askClaude, cleanTurns, systemPromptFor, toolsFor } from './veera.mjs';
import { projectsForCustomer } from './projects.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(here, '..', 'public');
const SESSION_MS = 12 * 60 * 60 * 1000;
const IMAGE_EXT = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };
const EXT_MIME = { jpg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };

class HttpError extends Error {
  constructor(status, code, message) {
    super(message || code);
    this.status = status;
    this.code = code;
  }
}

function looksLikeImage(buf) {
  if (buf.length < 12) return '';
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return 'image/jpeg';
  if (buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) return 'image/png';
  if (buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP') return 'image/webp';
  return '';
}

function isPrivateAddress(a) {
  if (!a) return false;
  const ip = a.replace(/^::ffff:/, '');
  if (ip === '::1' || ip === '127.0.0.1') return true;
  if (/^10\./.test(ip) || /^192\.168\./.test(ip)) return true;
  const m = /^172\.(\d+)\./.exec(ip);
  if (m && Number(m[1]) >= 16 && Number(m[1]) <= 31) return true;
  if (/^(fe80|fc|fd)/i.test(ip)) return true;
  return false;
}

const FORWARD_HEADERS = ['x-forwarded-for', 'forwarded', 'cf-connecting-ip', 'cf-ray', 'x-real-ip', 'tailscale-user-login'];

export function createApp({ config, db, store, verifier, now = () => Date.now(), veeraFetch = globalThis.fetch }) {
  const adminSessions = new Map();
  const buckets = new Map();
  const veeraUse = new Map();

  // ---------- helpers ----------
  function clientKey(req) {
    const h = req.headers;
    const f = h['cf-connecting-ip'] || (typeof h['x-forwarded-for'] === 'string' ? h['x-forwarded-for'].split(',')[0] : '') || req.socket.remoteAddress;
    return String(f || 'unknown').trim();
  }

  function limit(key, max, windowMs) {
    const t = now();
    const b = buckets.get(key);
    if (!b || t > b.reset) {
      buckets.set(key, { n: 1, reset: t + windowMs });
      if (buckets.size > 5000) for (const [k, v] of buckets) if (t > v.reset) buckets.delete(k);
      return;
    }
    if (b.n >= max) throw new HttpError(429, 'too_many_requests', 'Too many requests. Please wait a moment and try again.');
    b.n += 1;
  }

  function send(res, status, body, headers = {}) {
    const isBuf = Buffer.isBuffer(body);
    const payload = isBuf ? body : JSON.stringify(body);
    res.writeHead(status, {
      'Content-Type': isBuf ? headers['Content-Type'] || 'application/octet-stream' : 'application/json; charset=utf-8',
      'Content-Length': Buffer.byteLength(payload),
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
      ...headers,
    });
    res.end(payload);
  }

  async function readJsonBody(req) {
    const chunks = [];
    let size = 0;
    for await (const c of req) {
      size += c.length;
      if (size > config.maxBodyBytes) throw new HttpError(413, 'too_large', 'That upload is too large.');
      chunks.push(c);
    }
    if (!size) return {};
    try {
      const v = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      return v && typeof v === 'object' ? v : {};
    } catch {
      throw new HttpError(400, 'bad_json', 'The request body is not valid JSON.');
    }
  }

  // ---------- phone sign-in ----------
  async function authUser(req) {
    const header = req.headers.authorization || '';
    if (!header.startsWith('Bearer ')) throw new HttpError(401, 'sign_in_required', 'Sign in first.');
    let who;
    try {
      who = await verifier.verify(header.slice(7).trim());
    } catch (e) {
      if (e instanceof AuthError) {
        const status = e.code === 'not_configured' || e.code === 'certs_unavailable' ? 503 : 401;
        throw new HttpError(status, e.code, e.message);
      }
      throw e;
    }
    const mobile = normalizeMobile(who.phone);
    const user = mobile ? db.user(mobile) : null;
    if (!user) throw new HttpError(403, 'not_registered', 'This mobile number is not registered. Ask the office to add it.');
    if (!user.active) throw new HttpError(403, 'deactivated', 'This account has been switched off. Contact the office.');
    limit('user:' + user.mobile, 240, 60000);
    return user;
  }

  function requireEmployee(user) {
    if (user.role !== 'employee') throw new HttpError(403, 'employees_only', 'Only employees can use this.');
  }

  function requireManager(user) {
    requireEmployee(user);
    if (!user.isManager) throw new HttpError(403, 'managers_only', 'Only managers can use this.');
  }

  /** Managers are told when the shared inverter plants change, so their phones can fetch them. */
  function plantsRevFor(user) {
    return user && user.role === 'employee' && user.isManager ? { plantsRev: db.dir.plantsRev || 0 } : {};
  }

  /** Adds a plant, or updates the one that already has this portal login (the same plant is never listed twice). */
  async function savePlant(user, id, body) {
    let clean;
    try {
      clean = sanitizePlant(body);
    } catch (e) {
      throw new HttpError(400, 'bad_plant', e.message);
    }
    return db.mutateDirectory((dir) => {
      const list = Array.isArray(dir.plants) ? dir.plants : (dir.plants = []);
      const key = plantKey(clean.cfg);
      let at = id ? list.findIndex((x) => x.id === id) : -1;
      if (id && at < 0) throw new HttpError(404, 'no_plant', 'This plant was removed by someone else.');
      if (at < 0) at = list.findIndex((x) => plantKey(x.cfg) === key);
      const stamp = now();
      let plant;
      if (at >= 0) {
        plant = { ...list[at], label: clean.label, cfg: clean.cfg, password: clean.password || list[at].password || '', apiSecret: clean.apiSecret || list[at].apiSecret || '', updatedMs: stamp };
        list[at] = plant;
      } else {
        plant = { id: newPlantId(), ...clean, addedBy: user.mobile, addedByName: user.name || '', addedMs: stamp, updatedMs: stamp };
        list.push(plant);
      }
      dir.plantsRev = (dir.plantsRev || 0) + 1;
      return plant;
    });
  }

  function officeForPhone() {
    const o = db.office();
    return { label: o.label, lat: o.lat, lng: o.lng, radiusM: o.radiusM };
  }

  // ---------- admin console ----------
  function adminLocalOnly(req) {
    if (config.adminAllowRemote) return;
    const viaProxy = FORWARD_HEADERS.some((h) => req.headers[h] !== undefined);
    if (viaProxy || !isPrivateAddress(req.socket.remoteAddress)) {
      throw new HttpError(403, 'admin_local_only', 'The admin console only works on the laptop or on its own Wi-Fi network.');
    }
  }

  function scryptHash(password, saltHex) {
    const salt = saltHex || crypto.randomBytes(16).toString('hex');
    return { saltHex: salt, hashHex: crypto.scryptSync(password, salt, 64).toString('hex') };
  }

  function checkAdminPassword(password) {
    if (config.adminPassword) {
      const a = crypto.createHash('sha256').update(password).digest();
      const b = crypto.createHash('sha256').update(config.adminPassword).digest();
      return crypto.timingSafeEqual(a, b);
    }
    const rec = db.dir.adminAuth;
    if (!rec) return false;
    const derived = crypto.scryptSync(password, rec.saltHex, 64);
    const stored = Buffer.from(rec.hashHex, 'hex');
    return derived.length === stored.length && crypto.timingSafeEqual(derived, stored);
  }

  function sha(text) {
    return crypto.createHash('sha256').update(String(text)).digest();
  }

  /** The admin e-mail, from .env or from the first-time setup. '' on an old install that never set one. */
  function adminEmail() {
    return config.adminEmail || (db.dir.adminAuth && db.dir.adminAuth.email) || '';
  }

  function checkAdminEmail(email) {
    const want = adminEmail();
    if (!want) return true;
    return crypto.timingSafeEqual(sha(normalizeEmail(email)), sha(want));
  }

  function issueAdminToken() {
    const t = now();
    for (const [k, v] of adminSessions) if (v < t) adminSessions.delete(k);
    const token = crypto.randomBytes(32).toString('hex');
    adminSessions.set(token, t + SESSION_MS);
    return { token, expiresAtIso: new Date(t + SESSION_MS).toISOString() };
  }

  function requireAdmin(req) {
    adminLocalOnly(req);
    const header = req.headers.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    const exp = token ? adminSessions.get(token) : 0;
    if (!exp || exp < now()) throw new HttpError(401, 'admin_sign_in_required', 'Sign in to the admin console first.');
    return token;
  }

  async function adminOverview() {
    const users = db.users().sort((a, b) => (a.role + a.name).localeCompare(b.role + b.name));
    const pendingLeaves = await teamItems(db, 'leaves', { status: 'Pending', limit: 200 });
    const pendingTours = await teamItems(db, 'tours', { status: 'Submitted', limit: 200 });
    return {
      ok: true,
      users,
      office: { ...db.office() },
      hierarchy: db.dir.hierarchy,
      pendingLeaves,
      pendingTours,
      storage: await store.storageInfo(),
      snapshots: (await store.listSnapshots()).slice(0, 20),
      serverVersion: config.version,
      firebaseProjectId: config.firebaseProjectId,
      adminEmail: adminEmail(),
      excel: await store.stat('excel/Solar Plant data.xlsx'),
      time: new Date(now()).toISOString(),
    };
  }

  /** Sends one stored lead document (used by the phones and by the admin console). */
  async function sendLeadDoc(res, owner, leadId, docId) {
    const rec = await db.records(owner);
    const lead = rec.leads[leadId];
    const doc = lead && !lead._deleted && Array.isArray(lead.docs) ? lead.docs.find((x) => x.id === docId) : null;
    const buf = doc ? await store.readBytes(`docs/${owner}/${leadId}/${docId}.${doc.ext}`) : null;
    if (!doc || !buf) throw new HttpError(404, 'not_found', 'That document is not on the server.');
    return send(res, 200, buf, {
      'Content-Type': DOC_MIME[doc.ext] || 'application/octet-stream',
      'Content-Disposition': `inline; filename="${cleanFileName(doc.name, doc.ext).replace(/"/g, '')}"`,
      'Cache-Control': 'private, max-age=300',
    });
  }

  // ---------- static admin page ----------
  async function serveStatic(res, file, type) {
    try {
      const buf = await fs.readFile(path.join(PUBLIC_DIR, file));
      send(res, 200, buf, {
        'Content-Type': type,
        'Content-Security-Policy': "default-src 'self'; img-src 'self' data: blob:; style-src 'self'; script-src 'self'; frame-ancestors 'none'",
      });
    } catch {
      throw new HttpError(404, 'not_found', 'Not found.');
    }
  }

  // ---------- routing ----------
  async function route(req, res) {
    const url = new URL(req.url || '/', 'http://localhost');
    const p = url.pathname.replace(/\/+$/, '') || '/';
    const method = req.method || 'GET';

    const origin = req.headers.origin;
    if (origin && config.allowedOrigins.includes(origin)) {
      res.setHeader('Access-Control-Allow-Origin', origin);
      res.setHeader('Vary', 'Origin');
      res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
      res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
    }
    if (method === 'OPTIONS') return send(res, 204, Buffer.alloc(0));

    limit('ip:' + clientKey(req), 600, 60000);

    // --- pages ---
    if (method === 'GET' && p === '/') {
      const html = '<!doctype html><meta charset="utf-8"><title>Solar Plant server</title><body style="font-family:sans-serif;padding:24px"><h2>Solar Plant server is running</h2><p>Phones connect to this address. The admin console is on the laptop at <a href="/admin">/admin</a>.</p>';
      return send(res, 200, Buffer.from(html), { 'Content-Type': 'text/html; charset=utf-8' });
    }
    if (method === 'GET' && p === '/admin') return serveStatic(res, 'admin.html', 'text/html; charset=utf-8');
    if (method === 'GET' && p === '/admin/admin.js') return serveStatic(res, 'admin.js', 'text/javascript; charset=utf-8');
    if (method === 'GET' && p === '/admin/admin.css') return serveStatic(res, 'admin.css', 'text/css; charset=utf-8');

    // --- open ---
    if (method === 'GET' && p === '/api/health') {
      return send(res, 200, { ok: true, name: 'solar-plant-server', version: config.version, time: new Date(now()).toISOString(), firebaseConfigured: Boolean(config.firebaseProjectId) });
    }

    // --- admin ---
    if (p.startsWith('/api/admin/')) return adminRoute(req, res, p, method, url);

    // --- phones ---
    if (method === 'GET' && p === '/api/session') {
      const user = await authUser(req);
      return send(res, 200, { ok: true, user: publicUser(user), office: officeForPhone(), hierarchy: db.dir.hierarchy, serverTime: now(), serverVersion: config.version, docRev: db.dir.docRev || 0, veeraAi: Boolean(config.anthropicApiKey), ...plantsRevFor(user) });
    }

    if (method === 'POST' && p === '/api/sync') {
      const user = await authUser(req);
      requireEmployee(user);
      const body = await readJsonBody(req);
      const r = await syncOwn(db, user, body, now());
      return send(res, 200, { ok: true, ...r, office: officeForPhone(), docRev: db.dir.docRev || 0, ...plantsRevFor(user) });
    }

    if (method === 'GET' && p === '/api/my-project') {
      const user = await authUser(req);
      if (user.role !== 'customer') throw new HttpError(403, 'customers_only', 'Only customers have a project status.');
      limit('project:' + user.mobile, 30, 60000);
      return send(res, 200, { ok: true, projects: await projectsForCustomer(db, user.mobile) });
    }

    if (method === 'POST' && p === '/api/veera') {
      const user = await authUser(req);
      if (!config.anthropicApiKey) throw new HttpError(503, 'veera_ai_off', 'Veera answers from the app only for now.');
      limit('veera:' + user.mobile, 15, 60000);
      const body = await readJsonBody(req);
      const message = String(body.message ?? '').trim();
      if (!message) throw new HttpError(400, 'empty_message', 'Type a question first.');
      if (message.length > MAX_MESSAGE_CHARS) throw new HttpError(400, 'message_too_long', 'Please keep the question shorter.');
      // a daily ceiling per person, so a loop or a mistake cannot run up the bill
      const day = new Date(now() + 5.5 * 3600000).toISOString().slice(0, 10);
      const used = veeraUse.get(user.mobile);
      const count = used && used.day === day ? used.n : 0;
      if (count >= config.veeraDailyLimit) throw new HttpError(429, 'veera_daily_limit', 'Veera has answered a lot today. Please try again tomorrow, or use the app\'s own help.');
      veeraUse.set(user.mobile, { day, n: count + 1 });
      let answer;
      try {
        answer = await askClaude({ apiKey: config.anthropicApiKey, model: config.veeraModel, system: systemPromptFor(user), turns: cleanTurns(body.history, message), tools: toolsFor(user), fetchFn: veeraFetch });
      } catch (e) {
        veeraUse.set(user.mobile, { day, n: count }); // a failed try does not count
        throw new HttpError(502, 'veera_ai_failed', 'Veera could not reach the AI just now.');
      }
      // a quotation request only ever goes to staff (toolsFor gives customers no tool)
      return send(res, 200, { ok: true, reply: answer.text, role: user.role === 'customer' ? 'customer' : 'employee', source: 'ai', ...(answer.quotation ? { quotation: answer.quotation } : {}) });
    }

    if (method === 'POST' && p === '/api/quote-number') {
      const user = await authUser(req);
      requireEmployee(user);
      return send(res, 200, { ok: true, number: await db.nextQuoteNumber(new Date(now())) });
    }

    let m = /^\/api\/photo\/([A-Za-z0-9_-]{1,70})$/.exec(p);
    if (method === 'PUT' && m) {
      const user = await authUser(req);
      requireEmployee(user);
      const name = m[1];
      if (name !== 'profile' && !(name.startsWith('att-') && cleanId(name.slice(4))) && !/^tour-[A-Za-z0-9_]{1,40}-[0-5]$/.test(name)) throw new HttpError(400, 'bad_name', 'Bad photo name.');
      const body = await readJsonBody(req);
      const buf = Buffer.from(typeof body.dataBase64 === 'string' ? body.dataBase64 : '', 'base64');
      const mime = looksLikeImage(buf);
      if (!mime || buf.length > 3 * 1024 * 1024) throw new HttpError(400, 'bad_image', 'Send a JPEG, PNG or WebP picture under 3 MB.');
      for (const ext of Object.keys(EXT_MIME)) await store.remove(`photos/${user.mobile}/${name}.${ext}`);
      await store.writeBytes(`photos/${user.mobile}/${name}.${IMAGE_EXT[mime]}`, buf);
      if (name.startsWith('att-')) {
        const id = name.slice(4);
        await db.mutateRecords(user.mobile, (rec) => {
          if (rec.attendance[id] && !rec.attendance[id]._deleted) rec.attendance[id] = { ...rec.attendance[id], hasPhoto: true, _ms: now() };
        });
      }
      return send(res, 200, { ok: true });
    }

    m = /^\/api\/photo\/(\d{10})\/([A-Za-z0-9_-]{1,70})$/.exec(p);
    if (method === 'GET' && m) {
      const user = await authUser(req);
      requireEmployee(user);
      if (m[1] !== user.mobile && !user.isManager) throw new HttpError(403, 'managers_only', 'You can only see your own pictures.');
      for (const ext of Object.keys(EXT_MIME)) {
        const buf = await store.readBytes(`photos/${m[1]}/${m[2]}.${ext}`);
        if (buf) return send(res, 200, buf, { 'Content-Type': EXT_MIME[ext], 'Cache-Control': 'private, max-age=300' });
      }
      throw new HttpError(404, 'not_found', 'No picture.');
    }

    // --- lead documents ---
    if (method === 'GET' && p === '/api/doc-lists') {
      const user = await authUser(req);
      requireEmployee(user);
      return send(res, 200, { ok: true, rev: db.dir.docRev || 0, states: STATES, phases: PHASES, lists: effectiveLists(db.dir) });
    }

    m = /^\/api\/lead-doc\/([A-Za-z0-9_-]{1,64})\/([A-Za-z0-9_-]{1,64})$/.exec(p);
    if (method === 'PUT' && m) {
      const user = await authUser(req);
      requireEmployee(user);
      const [, leadId, docId] = m;
      const body = await readJsonBody(req);
      const buf = Buffer.from(typeof body.dataBase64 === 'string' ? body.dataBase64 : '', 'base64');
      const kind = detectDocument(buf, body.fileName);
      if (!kind) throw new HttpError(400, 'bad_document', 'Send a PDF, a picture (JPEG, PNG or WebP) or a Word or Excel file.');
      const maxBytes = Math.floor(config.maxBodyBytes * 0.72);
      if (buf.length > maxBytes) throw new HttpError(413, 'too_large', `That file is too big. Send one under ${Math.floor(maxBytes / 1048576)} MB.`);
      const key = cleanId(body.key) || 'other';
      const entry = { id: docId, key, name: cleanFileName(body.fileName, kind.ext), size: buf.length, mime: kind.mime, ext: kind.ext, ms: now(), by: user.mobile };
      await db.mutateRecords(user.mobile, async (rec) => {
        const lead = rec.leads[leadId];
        if (!lead || lead._deleted) throw new HttpError(404, 'no_lead', 'This lead is not saved on the server yet. It will go after the next sync.');
        const docs = Array.isArray(lead.docs) ? lead.docs.slice() : [];
        const at = docs.findIndex((x) => x.id === docId);
        if (at < 0) {
          if (docs.length >= MAX_DOCS_PER_LEAD) throw new HttpError(400, 'too_many_documents', 'This lead already has the most documents it can hold.');
          if (docs.filter((x) => x.key === key).length >= MAX_FILES_PER_ITEM) throw new HttpError(400, 'too_many_documents', 'This document already has the most files it can hold.');
        }
        await store.writeBytes(`docs/${user.mobile}/${leadId}/${docId}.${kind.ext}`, buf);
        if (at >= 0) {
          if (docs[at].ext !== kind.ext) await store.remove(`docs/${user.mobile}/${leadId}/${docId}.${docs[at].ext}`);
          docs[at] = entry;
        } else {
          docs.push(entry);
        }
        rec.leads[leadId] = { ...lead, docs, _ms: now() };
      });
      return send(res, 200, { ok: true, doc: entry });
    }

    if (method === 'DELETE' && m) {
      const user = await authUser(req);
      requireEmployee(user);
      const [, leadId, docId] = m;
      const removed = await db.mutateRecords(user.mobile, async (rec) => {
        const lead = rec.leads[leadId];
        if (!lead || lead._deleted || !Array.isArray(lead.docs)) return false;
        const at = lead.docs.findIndex((x) => x.id === docId);
        if (at < 0) return false;
        const [gone] = lead.docs.splice(at, 1);
        await store.remove(`docs/${user.mobile}/${leadId}/${docId}.${gone.ext}`);
        rec.leads[leadId] = { ...lead, docs: lead.docs, _ms: now() };
        return true;
      });
      return send(res, 200, { ok: true, removed });
    }

    m = /^\/api\/lead-doc\/(\d{10})\/([A-Za-z0-9_-]{1,64})\/([A-Za-z0-9_-]{1,64})$/.exec(p);
    if (method === 'GET' && m) {
      const user = await authUser(req);
      requireEmployee(user);
      if (m[1] !== user.mobile && !user.isManager) throw new HttpError(403, 'managers_only', 'You can only open the documents of your own leads.');
      return sendLeadDoc(res, m[1], m[2], m[3]);
    }

    // --- shared inverter plants (managers and above) ---
    if (method === 'GET' && p === '/api/plants') {
      const user = await authUser(req);
      requireManager(user);
      const list = Array.isArray(db.dir.plants) ? db.dir.plants : [];
      return send(res, 200, { ok: true, rev: db.dir.plantsRev || 0, plants: list.map(plantForPhone) });
    }

    if (method === 'POST' && p === '/api/plants') {
      const user = await authUser(req);
      requireManager(user);
      const plant = await savePlant(user, '', await readJsonBody(req));
      return send(res, 200, { ok: true, rev: db.dir.plantsRev || 0, plant: plantForPhone(plant) });
    }

    m = /^\/api\/plants\/([A-Za-z0-9_-]{1,40})$/.exec(p);
    if (method === 'PUT' && m) {
      const user = await authUser(req);
      requireManager(user);
      const plant = await savePlant(user, m[1], await readJsonBody(req));
      return send(res, 200, { ok: true, rev: db.dir.plantsRev || 0, plant: plantForPhone(plant) });
    }
    if (method === 'DELETE' && m) {
      const user = await authUser(req);
      requireManager(user);
      const removed = await db.mutateDirectory((dir) => {
        const list = Array.isArray(dir.plants) ? dir.plants : [];
        const at = list.findIndex((x) => x.id === m[1]);
        if (at < 0) return false;
        list.splice(at, 1);
        dir.plantsRev = (dir.plantsRev || 0) + 1;
        return true;
      });
      return send(res, 200, { ok: true, removed, rev: db.dir.plantsRev || 0 });
    }

    m = /^\/api\/team\/(attendance|leaves|tours|leads|quotes)$/.exec(p);
    if (method === 'GET' && m) {
      const user = await authUser(req);
      requireManager(user);
      const rows = await teamItems(db, m[1], {
        status: str(url.searchParams.get('status') || '', 20),
        day: str(url.searchParams.get('day') || '', 10),
        owner: normalizeMobile(url.searchParams.get('owner') || ''),
        limit: Number(url.searchParams.get('limit')) || 300,
      });
      return send(res, 200, { ok: true, items: rows });
    }

    if (method === 'POST' && p === '/api/team/decide') {
      const user = await authUser(req);
      requireManager(user);
      const b = await readJsonBody(req);
      try {
        const item = await decide(db, { kind: String(b.kind || ''), owner: normalizeMobile(b.owner || ''), id: cleanId(b.id || ''), status: String(b.status || ''), byMobile: user.mobile, byName: user.name || user.mobile, note: b.note });
        return send(res, 200, { ok: true, item });
      } catch (e) {
        throw new HttpError(400, 'cannot_decide', e.message);
      }
    }

    throw new HttpError(404, 'not_found', 'Unknown address.');
  }

  async function adminRoute(req, res, p, method, url) {
    adminLocalOnly(req);

    if (method === 'GET' && p === '/api/admin/status') {
      return send(res, 200, { ok: true, adminConfigured: Boolean(config.adminPassword || db.dir.adminAuth), emailRequired: Boolean(adminEmail()) });
    }

    if (method === 'POST' && p === '/api/admin/setup') {
      limit('adminsetup:' + clientKey(req), 10, 15 * 60000);
      if (config.adminPassword || db.dir.adminAuth) throw new HttpError(409, 'already_set', 'The admin password is already set.');
      const body = await readJsonBody(req);
      const pw = typeof body.password === 'string' ? body.password.trim() : '';
      const email = normalizeEmail(body.email);
      if (!email) throw new HttpError(400, 'bad_email', 'Enter the admin e-mail address, for example name@company.com.');
      if (pw.length < 8 || pw.length > 128) throw new HttpError(400, 'weak_password', 'Choose a password of 8 to 128 characters.');
      await db.mutateDirectory((dir) => {
        dir.adminAuth = { ...scryptHash(pw), email, createdAtIso: new Date(now()).toISOString() };
      });
      return send(res, 200, { ok: true, ...issueAdminToken() });
    }

    if (method === 'POST' && p === '/api/admin/login') {
      limit('adminlogin:' + clientKey(req), 15, 10 * 60000);
      const body = await readJsonBody(req);
      const pw = typeof body.password === 'string' ? body.password.trim() : '';
      if (!config.adminPassword && !db.dir.adminAuth) throw new HttpError(409, 'needs_setup', 'Set the admin e-mail and password first.');
      // both are always checked, so the answer does not say which one was wrong
      const passwordOk = Boolean(pw) && checkAdminPassword(pw);
      const emailOk = checkAdminEmail(typeof body.email === 'string' ? body.email : '');
      if (!passwordOk || !emailOk) throw new HttpError(401, 'wrong_login', 'Wrong admin e-mail or password.');
      return send(res, 200, { ok: true, ...issueAdminToken() });
    }

    const token = requireAdmin(req);

    if (method === 'POST' && p === '/api/admin/logout') {
      adminSessions.delete(token);
      return send(res, 200, { ok: true });
    }
    if (method === 'GET' && p === '/api/admin/overview') return send(res, 200, await adminOverview());

    if (method === 'PUT' && p === '/api/admin/users') {
      const body = await readJsonBody(req);
      try {
        const mobile = normalizeMobile(body.mobile || '');
        const saved = await db.mutateDirectory((dir) => {
          const u = sanitizeUser(body, dir.users[mobile] || null);
          dir.users[u.mobile] = u;
          return u;
        });
        return send(res, 200, { ok: true, user: saved });
      } catch (e) {
        throw new HttpError(400, 'bad_user', e.message);
      }
    }

    let m = /^\/api\/admin\/users\/(\d{10})$/.exec(p);
    if (method === 'DELETE' && m) {
      await db.mutateDirectory((dir) => {
        delete dir.users[m[1]];
      });
      return send(res, 200, { ok: true });
    }

    if (method === 'PUT' && p === '/api/admin/office') {
      const body = await readJsonBody(req);
      try {
        const office = sanitizeOffice(body);
        await db.mutateDirectory((dir) => {
          dir.office = office;
        });
        return send(res, 200, { ok: true, office });
      } catch (e) {
        throw new HttpError(400, 'bad_office', e.message);
      }
    }
    if (method === 'DELETE' && p === '/api/admin/office') {
      await db.mutateDirectory((dir) => {
        dir.office = null;
      });
      return send(res, 200, { ok: true, office: db.office() });
    }

    if (method === 'PUT' && p === '/api/admin/hierarchy') {
      const body = await readJsonBody(req);
      try {
        const list = sanitizeHierarchy(body.hierarchy);
        await db.mutateDirectory((dir) => {
          dir.hierarchy = list;
        });
        return send(res, 200, { ok: true, hierarchy: list });
      } catch (e) {
        throw new HttpError(400, 'bad_hierarchy', e.message);
      }
    }

    m = /^\/api\/admin\/team\/(attendance|leaves|tours|leads|quotes)$/.exec(p);
    if (method === 'GET' && m) {
      const rows = await teamItems(db, m[1], {
        status: str(url.searchParams.get('status') || '', 20),
        day: str(url.searchParams.get('day') || '', 10),
        owner: normalizeMobile(url.searchParams.get('owner') || ''),
        limit: Number(url.searchParams.get('limit')) || 300,
      });
      return send(res, 200, { ok: true, items: rows });
    }

    if (method === 'POST' && p === '/api/admin/decide') {
      const b = await readJsonBody(req);
      try {
        const item = await decide(db, { kind: String(b.kind || ''), owner: normalizeMobile(b.owner || ''), id: cleanId(b.id || ''), status: String(b.status || ''), byMobile: '', byName: 'Admin console', note: b.note });
        return send(res, 200, { ok: true, item });
      } catch (e) {
        throw new HttpError(400, 'cannot_decide', e.message);
      }
    }

    if (method === 'GET' && p === '/api/admin/plants') {
      const list = Array.isArray(db.dir.plants) ? db.dir.plants : [];
      return send(res, 200, { ok: true, rev: db.dir.plantsRev || 0, plants: list.map(plantForAdmin) });
    }
    m = /^\/api\/admin\/plants\/([A-Za-z0-9_-]{1,40})$/.exec(p);
    if (method === 'DELETE' && m) {
      const removed = await db.mutateDirectory((dir) => {
        const list = Array.isArray(dir.plants) ? dir.plants : [];
        const at = list.findIndex((x) => x.id === m[1]);
        if (at < 0) return false;
        list.splice(at, 1);
        dir.plantsRev = (dir.plantsRev || 0) + 1;
        return true;
      });
      return send(res, 200, { ok: true, removed });
    }

    if (method === 'GET' && p === '/api/admin/doc-lists') {
      const over = db.dir.docLists && typeof db.dir.docLists === 'object' ? Object.keys(db.dir.docLists) : [];
      return send(res, 200, { ok: true, rev: db.dir.docRev || 0, states: STATES, phases: PHASES, custom: over, lists: effectiveLists(db.dir) });
    }

    if (method === 'PUT' && p === '/api/admin/doc-lists') {
      const body = await readJsonBody(req);
      const state = body.state === '*' ? '*' : cleanState(body.state);
      if (!state) throw new HttpError(400, 'bad_state', 'Choose a state.');
      try {
        const items = sanitizeDocItems(body.items);
        await db.mutateDirectory((dir) => {
          dir.docLists = dir.docLists && typeof dir.docLists === 'object' ? dir.docLists : {};
          dir.docLists[state] = items;
          dir.docRev = (dir.docRev || 0) + 1;
        });
        return send(res, 200, { ok: true, state, items, rev: db.dir.docRev });
      } catch (e) {
        if (e instanceof HttpError) throw e;
        throw new HttpError(400, 'bad_list', e.message);
      }
    }

    if (method === 'DELETE' && p === '/api/admin/doc-lists') {
      const state = url.searchParams.get('state') === '*' ? '*' : cleanState(url.searchParams.get('state') || '');
      if (!state) throw new HttpError(400, 'bad_state', 'Choose a state.');
      await db.mutateDirectory((dir) => {
        if (dir.docLists && dir.docLists[state]) {
          delete dir.docLists[state];
          dir.docRev = (dir.docRev || 0) + 1;
        }
      });
      return send(res, 200, { ok: true, state, items: effectiveLists(db.dir)[state === '*' ? '*' : state], rev: db.dir.docRev || 0 });
    }

    m = /^\/api\/admin\/lead-doc\/(\d{10})\/([A-Za-z0-9_-]{1,64})\/([A-Za-z0-9_-]{1,64})$/.exec(p);
    if (method === 'GET' && m) return sendLeadDoc(res, m[1], m[2], m[3]);

    m = /^\/api\/admin\/photo\/(\d{10})\/([A-Za-z0-9_-]{1,70})$/.exec(p);
    if (method === 'GET' && m) {
      for (const ext of Object.keys(EXT_MIME)) {
        const buf = await store.readBytes(`photos/${m[1]}/${m[2]}.${ext}`);
        if (buf) return send(res, 200, buf, { 'Content-Type': EXT_MIME[ext], 'Cache-Control': 'no-store' });
      }
      throw new HttpError(404, 'not_found', 'No picture.');
    }

    if (method === 'PUT' && p === '/api/admin/account') {
      const body = await readJsonBody(req);
      const wantsEmail = typeof body.email === 'string' && body.email.trim() !== '';
      const wantsPassword = typeof body.newPassword === 'string' && body.newPassword !== '';
      if (config.adminPassword && wantsPassword) {
        throw new HttpError(400, 'set_in_env', "The admin password is set in the server's .env file (ADMIN_PASSWORD). Change it there.");
      }
      if (config.adminEmail && wantsEmail) {
        throw new HttpError(400, 'set_in_env', "The admin e-mail is set in the server's .env file (ADMIN_EMAIL). Change it there.");
      }
      const email = wantsEmail ? normalizeEmail(body.email) : '';
      if (wantsEmail && !email) throw new HttpError(400, 'bad_email', 'That does not look like an e-mail address.');
      if (wantsPassword) {
        const cur = typeof body.currentPassword === 'string' ? body.currentPassword.trim() : '';
        const next = body.newPassword.trim();
        if (!cur || !checkAdminPassword(cur)) throw new HttpError(401, 'wrong_login', 'The current password is wrong.');
        if (next.length < 8 || next.length > 128) throw new HttpError(400, 'weak_password', 'Choose a password of 8 to 128 characters.');
        await db.mutateDirectory((dir) => {
          dir.adminAuth = { ...(dir.adminAuth || {}), ...scryptHash(next), changedAtIso: new Date(now()).toISOString() };
        });
      }
      if (wantsEmail) {
        await db.mutateDirectory((dir) => {
          dir.adminAuth = { ...(dir.adminAuth || {}), email };
        });
      }
      return send(res, 200, { ok: true, adminEmail: adminEmail() });
    }

    if (method === 'GET' && p === '/api/admin/salary') {
      const q = url.searchParams.get('month') || '';
      const month = isMonth(q) ? q : istMonth(now());
      const sheet = salarySheetFor(db, await loadAll(db), month, now());
      return send(res, 200, { ok: true, ...sheet });
    }

    if (method === 'PUT' && p === '/api/admin/salary/adjust') {
      const body = await readJsonBody(req);
      const month = typeof body.month === 'string' ? body.month : '';
      const mobile = normalizeMobile(body.mobile || '');
      if (!isMonth(month)) throw new HttpError(400, 'bad_month', 'Month must look like 2026-12.');
      const person = db.user(mobile);
      if (!person || person.role !== 'employee') throw new HttpError(400, 'bad_employee', 'That employee is not in the directory.');
      const adjustment = Math.round(num(body.adjustment, -100000000, 100000000, 0));
      const note = str(body.note, 120);
      await db.mutateDirectory((dir) => {
        dir.salaryAdj = dir.salaryAdj && typeof dir.salaryAdj === 'object' ? dir.salaryAdj : {};
        const m = (dir.salaryAdj[month] = dir.salaryAdj[month] || {});
        if (adjustment === 0 && !note) delete m[mobile];
        else m[mobile] = { adjustment, note };
        if (!Object.keys(m).length) delete dir.salaryAdj[month];
      });
      const sheet = salarySheetFor(db, await loadAll(db), month, now());
      return send(res, 200, { ok: true, ...sheet });
    }

    if (method === 'POST' && p === '/api/admin/export') {
      const body = await readJsonBody(req).catch(() => ({}));
      const result = await writeExcelFiles(db, store, { month: typeof body.month === 'string' ? body.month : '', nowMs: now() });
      return send(res, 200, { ok: true, ...result, dataDir: store.dataDir, backupDir: store.backupDir });
    }

    m = /^\/api\/admin\/export\/(data|salary)\.xlsx$/.exec(p);
    if (method === 'GET' && m) {
      const month = url.searchParams.get('month') || '';
      const built = m[1] === 'data' ? await buildDataWorkbook(db, { month, nowMs: now() }) : await buildSalaryWorkbook(db, { month, nowMs: now() });
      const fileName = m[1] === 'data' ? 'Solar Plant data.xlsx' : `Salary ${built.month}.xlsx`;
      return send(res, 200, built.buffer, {
        'Content-Type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'Content-Disposition': `attachment; filename="${fileName}"`,
        'Cache-Control': 'no-store',
      });
    }

    if (method === 'POST' && p === '/api/admin/snapshot') {
      const snap = await store.snapshot(new Date(now()));
      return send(res, 200, { ok: true, snapshot: snap });
    }

    if (method === 'POST' && p === '/api/admin/import-ts') {
      const body = await readJsonBody(req);
      const result = await db.mutateDirectory((dir) => importTsDirectory(dir, body.data, { overwrite: body.overwrite === true }));
      return send(res, 200, { ok: true, ...result });
    }

    throw new HttpError(404, 'not_found', 'Unknown admin address.');
  }

  async function handle(req, res) {
    try {
      await route(req, res);
    } catch (e) {
      if (e instanceof HttpError) {
        if (!res.headersSent) send(res, e.status, { ok: false, error: e.code, message: e.message });
        return;
      }
      console.error('Server error:', e);
      if (!res.headersSent) send(res, 500, { ok: false, error: 'server_error', message: 'Something went wrong on the server.' });
    }
  }

  return { handle, adminSessions };
}
