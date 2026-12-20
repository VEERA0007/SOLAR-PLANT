// Rules for what a phone may write, and what only a manager may decide.
import { KINDS, sanitizeRecord } from './validate.mjs';

export function haversineM(lat1, lon1, lat2, lon2) {
  const r = 6371000;
  const rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(lat2 - lat1);
  const dLon = rad(lon2 - lon1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLon / 2) ** 2;
  return r * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export const LEAVE_DECISIONS = ['Approved', 'Rejected'];
export const TOUR_DECISIONS = ['Approved', 'Rejected', 'Reimbursed'];

/**
 * Decides what is stored when a phone sends one record.
 * Returns {item} to store (with `_ms` set by the caller), or {reason} when it is ignored.
 */
export function mergeIncoming(kind, existing, incoming, ctx) {
  const { office, nowMs } = ctx;
  const alive = existing && !existing._deleted ? existing : null;

  if (incoming._deleted) {
    if (kind === 'attendance') return { reason: 'Attendance cannot be deleted.' };
    if (kind === 'leaves') return { reason: 'Leave requests cannot be deleted. Cancel them instead.' };
    if (!alive) return { item: { id: incoming.id, _deleted: true } };
    if (kind === 'tours' && alive.status !== 'Submitted') return { reason: 'Only a bill that is still Submitted can be removed.' };
    return { item: { id: incoming.id, _deleted: true } };
  }

  switch (kind) {
    case 'attendance': {
      if (!alive) {
        let { inOffice, distanceM } = incoming;
        const hasPoint = incoming.lat !== 0 || incoming.lng !== 0;
        if (office && hasPoint) {
          distanceM = Math.round(haversineM(incoming.lat, incoming.lng, office.lat, office.lng));
          inOffice = distanceM <= office.radiusM;
        } else if (!office) {
          inOffice = false;
        }
        return { item: { ...incoming, inOffice, distanceM, clientInOffice: incoming.inOffice, receivedMs: nowMs, hasPhoto: false } };
      }
      // after the first save only the check-out can be added, once
      if (alive.outMs == null && incoming.outMs != null) {
        return { item: { ...alive, outMs: incoming.outMs, outLat: incoming.outLat, outLng: incoming.outLng } };
      }
      return { reason: 'Already saved.' };
    }
    case 'leaves': {
      if (!alive) return { item: { ...incoming, status: 'Pending' } };
      if (incoming.status === 'Cancelled' && alive.status === 'Pending') return { item: { ...alive, status: 'Cancelled' } };
      return { reason: 'Already saved.' };
    }
    case 'tours': {
      if (!alive) return { item: { ...incoming, status: 'Submitted' } };
      return { reason: 'Already saved.' };
    }
    case 'leads': {
      // the papers of a lead are kept by the server (uploads and removals have their own calls),
      // so an older copy of the lead on a phone can never bring back a removed paper
      if (!alive || incoming.updatedMs >= (alive.updatedMs || 0)) return { item: { ...incoming, docs: alive && Array.isArray(alive.docs) ? alive.docs : [] } };
      return { reason: 'A newer version is already saved.' };
    }
    case 'quotes': {
      if (!alive) return { item: incoming };
      return { reason: 'Already saved.' };
    }
    default:
      return { reason: 'Unknown kind.' };
  }
}

/** Saves what a phone pushed and returns what changed since `since`. */
export async function syncOwn(db, user, body, nowMs = Date.now()) {
  const push = body && typeof body.push === 'object' && body.push ? body.push : {};
  const since = Number.isFinite(Number(body?.since)) ? Number(body.since) : 0;
  const office = db.office();
  const rejected = [];
  let accepted = 0;
  const out = {};

  await db.mutateRecords(user.mobile, (rec) => {
    for (const kind of KINDS) {
      const list = Array.isArray(push[kind]) ? push[kind].slice(0, 500) : [];
      for (const raw of list) {
        const clean = sanitizeRecord(kind, raw);
        if (!clean) {
          rejected.push({ kind, id: String(raw?.id ?? ''), reason: 'Not a valid record.' });
          continue;
        }
        const res = mergeIncoming(kind, rec[kind][clean.id], clean, { office, nowMs });
        if (res.item) {
          rec[kind][clean.id] = { ...res.item, _ms: nowMs };
          accepted += 1;
        } else {
          rejected.push({ kind, id: clean.id, reason: res.reason });
        }
      }
      // tombstones are kept for 60 days so other phones of the same person learn about the removal
      for (const [id, item] of Object.entries(rec[kind])) {
        if (item._deleted && nowMs - (item._ms || 0) > 60 * 86400000) delete rec[kind][id];
      }
    }
    for (const kind of KINDS) {
      out[kind] = Object.values(rec[kind])
        .filter((it) => (it._ms || 0) > since)
        .sort((a, b) => (b._ms || 0) - (a._ms || 0))
        .slice(0, 2000);
    }
  });
  return { accepted, rejected, pull: out, cursor: nowMs };
}

/** All people who could have records: every employee in the directory. */
function employees(db) {
  return db.users().filter((u) => u.role === 'employee');
}

/** Requests from the team for a manager to look at. kind: leaves | tours | attendance | leads | quotes */
export async function teamItems(db, kind, { status = '', day = '', owner = '', limit = 300 } = {}) {
  if (!KINDS.includes(kind)) throw new Error('Unknown kind.');
  const rows = [];
  for (const u of employees(db)) {
    if (owner && u.mobile !== owner) continue;
    const rec = await db.records(u.mobile);
    for (const item of Object.values(rec[kind])) {
      if (item._deleted) continue;
      if (status && item.status !== status) continue;
      if (day && item.day !== day) continue;
      rows.push({ ...item, ownerMobile: u.mobile, ownerName: u.name || u.mobile, ownerDesignation: u.designation });
    }
  }
  rows.sort((a, b) => (b._ms || 0) - (a._ms || 0));
  return rows.slice(0, Math.min(1000, Math.max(1, limit)));
}

/** A manager (or the admin console) approves or rejects a leave request or a tour bill. */
export async function decide(db, { kind, owner, id, status, byMobile, byName, note }, nowMs = Date.now()) {
  if (kind !== 'leaves' && kind !== 'tours') throw new Error('Only leaves and tour bills need a decision.');
  const allowed = kind === 'leaves' ? LEAVE_DECISIONS : TOUR_DECISIONS;
  if (!allowed.includes(status)) throw new Error('Status must be one of: ' + allowed.join(', ') + '.');
  if (byMobile && byMobile === owner) throw new Error('You cannot decide your own request.');
  const person = db.user(owner);
  if (!person) throw new Error('That employee is not in the directory.');
  return db.mutateRecords(person.mobile, (rec) => {
    const item = rec[kind][id];
    if (!item || item._deleted) throw new Error('Request not found.');
    if (kind === 'leaves' && item.status !== 'Pending') throw new Error(`This request is already ${item.status}.`);
    if (kind === 'tours') {
      const ok =
        (item.status === 'Submitted' && (status === 'Approved' || status === 'Rejected')) ||
        (item.status === 'Approved' && status === 'Reimbursed');
      if (!ok) throw new Error(`A bill that is ${item.status} cannot be set to ${status}.`);
    }
    rec[kind][id] = { ...item, status, decidedBy: byName || byMobile || 'Admin', decidedByMobile: byMobile || '', decidedMs: nowMs, decisionNote: String(note || '').slice(0, 300), _ms: nowMs };
    return rec[kind][id];
  });
}
