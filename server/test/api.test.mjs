import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import { CUSTOMER, MANAGER, makeToken, startTestServer } from './helpers.mjs';

const OFFICE = { lat: 17.4126, lng: 78.4398 };
const att = (id, lat, lng, extra = {}) => ({ id, day: '2026-12-08', inMs: Date.now() - 3600000, outMs: null, inOffice: true, distanceM: 0, lat, lng, ...extra });

async function addEmployee(s, adminToken, mobile, extra = {}) {
  const r = await s.call('PUT', '/api/admin/users', { admin: adminToken, body: { mobile, role: 'employee', name: 'Emp ' + mobile.slice(-4), designation: 'Executive', ...extra } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
}

async function adminLogin(s) {
  const r = await s.call('POST', '/api/admin/setup', { body: { email: 'Admin@Company.com', password: 'a-long-password' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  return r.data.token;
}

test('health is open; everything else needs a Firebase sign-in', async () => {
  const s = await startTestServer();
  try {
    const h = await s.call('GET', '/api/health');
    assert.equal(h.status, 200);
    assert.equal(h.data.firebaseConfigured, true);
    assert.equal((await s.call('GET', '/api/session')).status, 401);
    assert.equal((await s.call('GET', '/api/session', { token: 'junk' })).status, 401);
    assert.equal((await s.call('POST', '/api/sync', { body: {} })).status, 401);
  } finally {
    await s.close();
  }
});

test('session: registered people get their record and the office; others are refused', async () => {
  const s = await startTestServer();
  try {
    const r = await s.call('GET', '/api/session', { token: makeToken({ phone: MANAGER }) });
    assert.equal(r.status, 200);
    assert.equal(r.data.user.role, 'employee');
    assert.equal(r.data.user.isManager, true);
    assert.equal(r.data.user.designation, 'Sales Manager');
    assert.equal(r.data.office.radiusM, 50);
    assert.equal(r.data.user.notes, undefined);

    const c = await s.call('GET', '/api/session', { token: makeToken({ phone: CUSTOMER }) });
    assert.equal(c.data.user.role, 'customer');

    const x = await s.call('GET', '/api/session', { token: makeToken({ phone: '+919999999999' }) });
    assert.equal(x.status, 403);
    assert.equal(x.data.error, 'not_registered');

    const w = await s.call('GET', '/api/session', { token: makeToken({ phone: MANAGER, aud: 'someone-else' }) });
    assert.equal(w.status, 401);
  } finally {
    await s.close();
  }
});

test('customers cannot use employee data routes', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: CUSTOMER });
    assert.equal((await s.call('POST', '/api/sync', { token: t, body: {} })).status, 403);
    assert.equal((await s.call('POST', '/api/quote-number', { token: t })).status, 403);
  } finally {
    await s.close();
  }
});

test('the office position comes from the server and the server judges the check-in distance', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    const near = att('a1', OFFICE.lat + 0.0002, OFFICE.lng); // about 22 m
    const far = att('a2', OFFICE.lat + 0.01, OFFICE.lng, { inOffice: true }); // phone lies: says in office
    const r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: { attendance: [near, far] } } });
    assert.equal(r.status, 200);
    const byId = Object.fromEntries(r.data.pull.attendance.map((a) => [a.id, a]));
    assert.equal(byId.a1.inOffice, true);
    assert.ok(byId.a1.distanceM < 50);
    assert.equal(byId.a2.inOffice, false);
    assert.equal(byId.a2.clientInOffice, true);
    assert.ok(byId.a2.distanceM > 1000);
  } finally {
    await s.close();
  }
});

test('attendance: check-out is added once, nothing else can be changed afterwards', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    const a = att('b1', OFFICE.lat, OFFICE.lng);
    await s.call('POST', '/api/sync', { token: t, body: { push: { attendance: [a] } } });
    const out = { ...a, outMs: a.inMs + 7200000, outLat: 1, outLng: 2 };
    let r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: { attendance: [out] } } });
    assert.equal(r.data.pull.attendance[0].outMs, out.outMs);
    // tampering: change the check-in time and position, push a different check-out
    const tamper = { ...out, inMs: a.inMs - 5000000, lat: 5, lng: 5, outMs: out.outMs + 99999 };
    r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: { attendance: [tamper] } } });
    assert.equal(r.data.rejected.length, 1);
    const kept = r.data.pull.attendance[0];
    assert.equal(kept.inMs, a.inMs);
    assert.equal(kept.outMs, out.outMs);
    // attendance cannot be deleted
    r = await s.call('POST', '/api/sync', { token: t, body: { push: { attendance: [{ id: 'b1', _deleted: true }] } } });
    assert.match(r.data.rejected[0].reason, /cannot be deleted/);
  } finally {
    await s.close();
  }
});

test('invalid records are rejected and fields are cleaned', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    const r = await s.call('POST', '/api/sync', {
      token: t,
      body: { push: { leaves: [{ id: '../../evil', type: 'x', from: '2026-12-10', to: '2026-12-11' }, { id: 'l1', type: 'Sick leave', from: '2026-12-10', to: '2026-12-11', reason: 'Fever', status: 'Approved', admin: true }], leads: [{ id: 'ld1', name: 'A'.repeat(500), kwp: -4 }] } },
    });
    assert.equal(r.data.rejected.length, 1);
    const leave = r.data.pull.leaves.find((l) => l.id === 'l1');
    assert.equal(leave.status, 'Pending', 'a phone cannot approve its own leave');
    assert.equal(leave.admin, undefined);
    const lead = r.data.pull.leads[0];
    assert.equal(lead.name.length, 120);
    assert.equal(lead.kwp, 0);
  } finally {
    await s.close();
  }
});

test('leaves and tour bills: manager decides, the owner sees it on the next pull', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    const emp = makeToken({ phone: '+919111111111' });
    const mgr = makeToken({ phone: MANAGER });
    await s.call('POST', '/api/sync', { token: emp, body: { push: { leaves: [{ id: 'l1', type: 'Casual leave', from: '2026-12-10', to: '2026-12-11', reason: 'Trip' }], tours: [{ id: 't1', date: '2026-12-09', site: 'Site A', category: 'Travel / fuel', km: 30, amount: 450 }] } } });

    // an ordinary employee cannot see the team or decide
    assert.equal((await s.call('GET', '/api/team/leaves', { token: emp })).status, 403);
    assert.equal((await s.call('POST', '/api/team/decide', { token: emp, body: { kind: 'leaves', owner: '9111111111', id: 'l1', status: 'Approved' } })).status, 403);

    const list = await s.call('GET', '/api/team/leaves?status=Pending', { token: mgr });
    assert.equal(list.data.items.length, 1);
    assert.equal(list.data.items[0].ownerMobile, '9111111111');

    let d = await s.call('POST', '/api/team/decide', { token: mgr, body: { kind: 'leaves', owner: '9111111111', id: 'l1', status: 'Approved', note: 'ok' } });
    assert.equal(d.status, 200);
    d = await s.call('POST', '/api/team/decide', { token: mgr, body: { kind: 'leaves', owner: '9111111111', id: 'l1', status: 'Rejected' } });
    assert.equal(d.status, 400, 'a decided request cannot be decided again');

    d = await s.call('POST', '/api/team/decide', { token: mgr, body: { kind: 'tours', owner: '9111111111', id: 't1', status: 'Reimbursed' } });
    assert.equal(d.status, 400, 'a bill must be approved before it is reimbursed');
    for (const status of ['Approved', 'Reimbursed']) {
      d = await s.call('POST', '/api/team/decide', { token: mgr, body: { kind: 'tours', owner: '9111111111', id: 't1', status } });
      assert.equal(d.status, 200);
    }

    const pull = await s.call('POST', '/api/sync', { token: emp, body: { since: 0, push: {} } });
    assert.equal(pull.data.pull.leaves[0].status, 'Approved');
    assert.equal(pull.data.pull.leaves[0].decidedBy, 'Veera Prasad');
    assert.equal(pull.data.pull.tours[0].status, 'Reimbursed');

    // the owner cannot undo it, and an approved bill cannot be removed
    const undo = await s.call('POST', '/api/sync', { token: emp, body: { push: { leaves: [{ id: 'l1', type: 'Casual leave', from: '2026-12-10', to: '2026-12-11', status: 'Cancelled' }], tours: [{ id: 't1', _deleted: true }] } } });
    assert.equal(undo.data.rejected.length, 2);

    // managers cannot decide their own requests
    await s.call('POST', '/api/sync', { token: mgr, body: { push: { leaves: [{ id: 'm1', type: 'Casual leave', from: '2026-12-12', to: '2026-12-12' }] } } });
    const self = await s.call('POST', '/api/team/decide', { token: mgr, body: { kind: 'leaves', owner: '9533334645', id: 'm1', status: 'Approved' } });
    assert.equal(self.status, 400);
  } finally {
    await s.close();
  }
});

test('an employee can cancel a pending leave and remove a submitted bill; deletes reach other devices', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    await s.call('POST', '/api/sync', { token: t, body: { push: { leaves: [{ id: 'l1', type: 'Casual leave', from: '2026-12-10', to: '2026-12-10' }], tours: [{ id: 't1', date: '2026-12-09', site: 'S', amount: 10 }], leads: [{ id: 'ld1', name: 'Ravi', mobile: '9000000000' }] } } });
    const r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: { leaves: [{ id: 'l1', type: 'Casual leave', from: '2026-12-10', to: '2026-12-10', status: 'Cancelled' }], tours: [{ id: 't1', _deleted: true }], leads: [{ id: 'ld1', _deleted: true }] } } });
    assert.equal(r.data.rejected.length, 0);
    assert.equal(r.data.pull.leaves[0].status, 'Cancelled');
    assert.equal(r.data.pull.tours[0]._deleted, true);
    assert.equal(r.data.pull.leads[0]._deleted, true);
  } finally {
    await s.close();
  }
});

test('leads keep the newest version', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    const base = { id: 'ld1', name: 'Ravi', mobile: '9000000000', createdMs: 1_800_000_000_000, updatedMs: 1_800_000_100_000, stage: 'New' };
    await s.call('POST', '/api/sync', { token: t, body: { push: { leads: [{ ...base, stage: 'Won', updatedMs: 1_800_000_900_000 }] } } });
    const r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: { leads: [base] } } });
    assert.equal(r.data.rejected.length, 1);
    assert.equal(r.data.pull.leads[0].stage, 'Won');
  } finally {
    await s.close();
  }
});

test('quote numbers are issued in order and are not repeated', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    const a = await s.call('POST', '/api/quote-number', { token: t });
    const b = await s.call('POST', '/api/quote-number', { token: t });
    assert.match(a.data.number, /^GS-\d{6}-001$/);
    assert.match(b.data.number, /^GS-\d{6}-002$/);
  } finally {
    await s.close();
  }
});

const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(40, 1)]);

test('photos: stored per person, only an image is accepted, only the owner or a manager can read', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    await addEmployee(s, admin, '9222222222');
    const mgr = makeToken({ phone: MANAGER });
    const e1 = makeToken({ phone: '+919111111111' });
    const e2 = makeToken({ phone: '+919222222222' });

    await s.call('POST', '/api/sync', { token: e1, body: { push: { attendance: [att('p1', OFFICE.lat + 0.01, OFFICE.lng)] } } });
    assert.equal((await s.call('PUT', '/api/photo/att-p1', { token: e1, body: { dataBase64: Buffer.from('not an image at all').toString('base64') } })).status, 400);
    assert.equal((await s.call('PUT', '/api/photo/..%2Fx', { token: e1, body: { dataBase64: JPEG.toString('base64') } })).status, 404);
    assert.equal((await s.call('PUT', '/api/photo/att-p1', { token: e1, body: { dataBase64: JPEG.toString('base64') } })).status, 200);
    assert.equal((await s.call('PUT', '/api/photo/profile', { token: e1, body: { dataBase64: JPEG.toString('base64') } })).status, 200);

    const own = await s.call('GET', '/api/photo/9111111111/att-p1', { token: e1 });
    assert.equal(own.status, 200);
    assert.equal(own.headers.get('content-type'), 'image/jpeg');
    assert.equal((await s.call('GET', '/api/photo/9111111111/att-p1', { token: mgr })).status, 200);
    assert.equal((await s.call('GET', '/api/photo/9111111111/att-p1', { token: e2 })).status, 403);

    const pull = await s.call('POST', '/api/sync', { token: e1, body: { since: 0, push: {} } });
    assert.equal(pull.data.pull.attendance[0].hasPhoto, true);
  } finally {
    await s.close();
  }
});

test('admin console: local only, password setup and login, then people, office and hierarchy', async () => {
  const s = await startTestServer();
  try {
    // through a proxy / the internet the console is closed
    const viaProxy = await s.call('GET', '/api/admin/status', { headers: { 'x-forwarded-for': '203.0.113.9' } });
    assert.equal(viaProxy.status, 403);

    assert.equal((await s.call('GET', '/api/admin/status')).data.adminConfigured, false);
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { email: 'admin@company.com', password: 'short' } })).status, 400);
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { email: 'not-an-email', password: 'a-long-password' } })).status, 400);
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { password: 'a-long-password' } })).status, 400);
    const token = await adminLogin(s);
    assert.equal((await s.call('GET', '/api/admin/status')).data.emailRequired, true);
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { email: 'x@y.com', password: 'another-long-one' } })).status, 409);
    // e-mail AND password are both needed; the e-mail is not case sensitive; the answer never says which one was wrong
    const bad1 = await s.call('POST', '/api/admin/login', { body: { email: 'admin@company.com', password: 'wrong-password' } });
    const bad2 = await s.call('POST', '/api/admin/login', { body: { email: 'other@company.com', password: 'a-long-password' } });
    const bad3 = await s.call('POST', '/api/admin/login', { body: { password: 'a-long-password' } });
    assert.deepEqual([bad1.status, bad2.status, bad3.status], [401, 401, 401]);
    assert.equal(bad1.data.message, bad2.data.message);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: ' ADMIN@company.com ', password: 'a-long-password' } })).status, 200);
    assert.equal((await s.call('GET', '/api/admin/overview')).status, 401);

    const ov = await s.call('GET', '/api/admin/overview', { admin: token });
    assert.equal(ov.data.users.length, 2);
    assert.equal(ov.data.office.isDefault, true);

    // office: only the admin console changes it; phones see the new value
    assert.equal((await s.call('PUT', '/api/admin/office', { admin: token, body: { lat: 200, lng: 78 } })).status, 400);
    const o = await s.call('PUT', '/api/admin/office', { admin: token, body: { label: 'Head Office', lat: 17.5, lng: 78.5, radiusM: 75 } });
    assert.equal(o.status, 200);
    const sess = await s.call('GET', '/api/session', { token: makeToken({ phone: MANAGER }) });
    assert.deepEqual(sess.data.office, { label: 'Head Office', lat: 17.5, lng: 78.5, radiusM: 75 });
    await s.call('DELETE', '/api/admin/office', { admin: token });
    assert.equal((await s.call('GET', '/api/session', { token: makeToken({ phone: MANAGER }) })).data.office.radiusM, 50);

    // people
    assert.equal((await s.call('PUT', '/api/admin/users', { admin: token, body: { mobile: '12345', role: 'employee' } })).status, 400);
    await addEmployee(s, token, '+91 98765 43210', { isManager: true });
    assert.equal((await s.call('GET', '/api/session', { token: makeToken({ phone: '+919876543210' }) })).data.user.isManager, true);
    await s.call('PUT', '/api/admin/users', { admin: token, body: { mobile: '9876543210', role: 'employee', active: false } });
    assert.equal((await s.call('GET', '/api/session', { token: makeToken({ phone: '+919876543210' }) })).data.error, 'deactivated');
    await s.call('DELETE', '/api/admin/users/9876543210', { admin: token });
    assert.equal((await s.call('GET', '/api/session', { token: makeToken({ phone: '+919876543210' }) })).data.error, 'not_registered');

    // hierarchy
    await s.call('PUT', '/api/admin/hierarchy', { admin: token, body: { hierarchy: [{ designation: 'Director', name: 'A' }, { designation: '' }] } });
    assert.deepEqual((await s.call('GET', '/api/session', { token: makeToken({ phone: MANAGER }) })).data.hierarchy, [{ designation: 'Director', name: 'A' }]);

    // the data survives a restart
    const saved = JSON.parse(await fs.readFile(path.join(s.config.dataDir, 'directory.json'), 'utf8'));
    assert.ok(saved.adminAuth.hashHex);
    assert.equal(saved.users['9533334645'].designation, 'Sales Manager');
  } finally {
    await s.close();
  }
});

test('admin can decide requests, import the old TypeScript directory, and take a snapshot', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    const emp = makeToken({ phone: '+919111111111' });
    await s.call('POST', '/api/sync', { token: emp, body: { push: { leaves: [{ id: 'l1', type: 'Casual leave', from: '2026-12-10', to: '2026-12-10' }] } } });
    const ov = await s.call('GET', '/api/admin/overview', { admin });
    assert.equal(ov.data.pendingLeaves.length, 1);
    assert.equal((await s.call('POST', '/api/admin/decide', { admin, body: { kind: 'leaves', owner: '9111111111', id: 'l1', status: 'Rejected' } })).status, 200);

    const imp = await s.call('POST', '/api/admin/import-ts', {
      admin,
      body: {
        data: {
          customers: { 9876500001: { mobileNumber: '9876500001', displayName: 'Ravi', city: 'Hyderabad', consumerNumber: '1234567', ticketHash: 'x'.repeat(64), assignedPlant: { brand: 'growatt', plantName: 'Ravi home', installedCapacityKwp: 5 }, active: true } },
          employees: { 9533334645: { mobileNumber: '9533334645', fullName: 'Someone Else', designation: 'Engineer', active: true }, 9876500002: { mobileNumber: '9876500002', fullName: 'Sita', designation: 'Regional Manager', active: true } },
        },
      },
    });
    assert.equal(imp.data.added, 2);
    assert.equal(imp.data.skipped, 1, 'an existing person is not overwritten');
    const ov2 = await s.call('GET', '/api/admin/overview', { admin });
    const ravi = ov2.data.users.find((u) => u.mobile === '9876500001');
    assert.equal(ravi.usc, '1234567');
    assert.equal(ravi.plant.capacityKwp, 5);
    assert.equal(ravi.ticketHash, undefined, 'login hashes are never copied');
    assert.equal(ov2.data.users.find((u) => u.mobile === '9876500002').isManager, true);

    const snap = await s.call('POST', '/api/admin/snapshot', { admin });
    assert.equal(snap.status, 200);
    const dir = path.join(s.config.backupDir, 'snapshots', snap.data.snapshot.name);
    assert.ok((await fs.readdir(dir)).includes('directory.json'));
  } finally {
    await s.close();
  }
});

test('every save is mirrored to the backup folder', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    await s.call('POST', '/api/sync', { token: t, body: { push: { leads: [{ id: 'ld1', name: 'Ravi', mobile: '9000000000' }] } } });
    const a = await fs.readFile(path.join(s.config.dataDir, 'records', '9533334645.json'), 'utf8');
    const b = await fs.readFile(path.join(s.config.backupDir, 'records', '9533334645.json'), 'utf8');
    assert.equal(a, b);
    assert.match(a, /Ravi/);
  } finally {
    await s.close();
  }
});

test('simultaneous syncs from one person do not lose records', async () => {
  const s = await startTestServer();
  try {
    const t = makeToken({ phone: MANAGER });
    await Promise.all(Array.from({ length: 12 }, (_, i) => s.call('POST', '/api/sync', { token: t, body: { push: { leads: [{ id: 'ld' + i, name: 'Lead ' + i, mobile: '9000000000' }] } } })));
    const r = await s.call('POST', '/api/sync', { token: t, body: { since: 0, push: {} } });
    assert.equal(r.data.pull.leads.length, 12);
    const onDisk = JSON.parse(await fs.readFile(path.join(s.config.dataDir, 'records', '9533334645.json'), 'utf8'));
    assert.equal(Object.keys(onDisk.leads).length, 12);
  } finally {
    await s.close();
  }
});

test('too many wrong admin passwords are slowed down, and a huge upload is refused', async () => {
  const s = await startTestServer({ config: { maxBodyBytes: 2000 } });
  try {
    await adminLogin(s);
    let last = 0;
    for (let i = 0; i < 17; i++) last = (await s.call('POST', '/api/admin/login', { body: { email: 'admin@company.com', password: 'nope-nope-nope' } })).status;
    assert.equal(last, 429);
    const big = await s.call('POST', '/api/sync', { token: makeToken({ phone: MANAGER }), body: { push: { leads: [{ id: 'x', name: 'y'.repeat(5000) }] } } });
    assert.equal(big.status, 413);
  } finally {
    await s.close();
  }
});

test('the admin page is served with a strict content policy', async () => {
  const s = await startTestServer();
  try {
    for (const p of ['/admin', '/admin/admin.js', '/admin/admin.css']) {
      const r = await fetch(s.base + p);
      assert.equal(r.status, 200, p);
      if (p === '/admin') assert.match(r.headers.get('content-security-policy'), /script-src 'self'/);
    }
    const page = await (await fetch(s.base + '/admin')).text();
    assert.doesNotMatch(page, /<script>[^<]/, 'no inline script');
  } finally {
    await s.close();
  }
});

test('tour bills keep their rate and proof count, and proof pictures can be stored for a manager', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    const mgr = makeToken({ phone: MANAGER });
    const e1 = makeToken({ phone: '+919111111111' });
    await s.call('POST', '/api/sync', { token: e1, body: { push: { tours: [{ id: 'tb1', date: '2026-12-09', site: 'Site A', km: 40, amount: 120, rate: 3, proofs: 2 }] } } });
    const pull = await s.call('POST', '/api/sync', { token: e1, body: { since: 0, push: {} } });
    assert.equal(pull.data.pull.tours[0].rate, 3);
    assert.equal(pull.data.pull.tours[0].proofs, 2);
    assert.equal((await s.call('PUT', '/api/photo/tour-tb1-0', { token: e1, body: { dataBase64: JPEG.toString('base64') } })).status, 200);
    assert.equal((await s.call('PUT', '/api/photo/tour-tb1-9', { token: e1, body: { dataBase64: JPEG.toString('base64') } })).status, 400);
    assert.equal((await s.call('GET', '/api/photo/9111111111/tour-tb1-0', { token: mgr })).status, 200);
  } finally {
    await s.close();
  }
});

test('the admin console can fetch a check-in photo', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    const t = makeToken({ phone: MANAGER });
    await s.call('POST', '/api/sync', { token: t, body: { push: { attendance: [att('ph1', OFFICE.lat, OFFICE.lng)] } } });
    await s.call('PUT', '/api/photo/att-ph1', { token: t, body: { dataBase64: JPEG.toString('base64') } });
    const r = await fetch(s.base + '/api/admin/photo/9533334645/att-ph1', { headers: { Authorization: 'Bearer ' + admin } });
    assert.equal(r.status, 200);
    assert.equal(r.headers.get('content-type'), 'image/jpeg');
    const noAuth = await fetch(s.base + '/api/admin/photo/9533334645/att-ph1');
    assert.equal(noAuth.status, 401);
  } finally {
    await s.close();
  }
});

test('salary: only the admin console sees it, the sheet is worked out from approved leaves and bills', async () => {
  const s = await startTestServer({ now: () => Date.parse('2026-12-18T06:00:00Z') });
  try {
    const token = await adminLogin(s);
    await addEmployee(s, token, '9876543210', { salary: 36000, joined: '2026-01-01' });
    // a phone never gets the salary; an update without it keeps it
    const sess = await s.call('GET', '/api/session', { token: makeToken({ phone: '+919876543210' }) });
    assert.equal(sess.data.user.salary, undefined);
    await s.call('PUT', '/api/admin/users', { admin: token, body: { mobile: '9876543210', role: 'employee', name: 'Renamed' } });
    const ov = await s.call('GET', '/api/admin/overview', { admin: token });
    assert.equal(ov.data.users.find((u) => u.mobile === '9876543210').salary, 36000);

    const phone = makeToken({ phone: '+919876543210' });
    await s.call('POST', '/api/sync', { token: phone, body: { push: {
      attendance: [att('a1', OFFICE.lat, OFFICE.lng, { day: '2026-11-03' })],
      leaves: [{ id: 'l1', type: 'Loss of pay', from: '2026-11-05', to: '2026-11-06', reason: 'x', status: 'Pending' }, { id: 'l2', type: 'Casual leave', from: '2026-11-09', to: '2026-11-09', reason: 'y', status: 'Pending' }],
      tours: [{ id: 't1', date: '2026-11-04', site: 'Site', km: 10, amount: 800, category: 'Travel / fuel', status: 'Submitted' }],
    } } });
    // nothing is taken off until the requests are approved
    let sheet = await s.call('GET', '/api/admin/salary?month=2026-11', { admin: token });
    assert.equal(sheet.status, 200);
    assert.equal(sheet.data.rows.find((r) => r.mobile === '9876543210').deduction, 0);
    assert.equal((await s.call('POST', '/api/admin/decide', { admin: token, body: { kind: 'leaves', owner: '9876543210', id: 'l1', status: 'Approved' } })).status, 200);
    assert.equal((await s.call('POST', '/api/admin/decide', { admin: token, body: { kind: 'leaves', owner: '9876543210', id: 'l2', status: 'Approved' } })).status, 200);
    assert.equal((await s.call('POST', '/api/admin/decide', { admin: token, body: { kind: 'tours', owner: '9876543210', id: 't1', status: 'Approved' } })).status, 200);
    sheet = await s.call('GET', '/api/admin/salary?month=2026-11', { admin: token });
    let r = sheet.data.rows.find((x) => x.mobile === '9876543210');
    assert.equal(r.perDay, 1200);
    assert.equal(r.deduction, 2400);
    assert.equal(r.tourToReimburse, 800);
    assert.equal(r.netSalary, 33600);
    assert.equal(r.totalToPay, 34400);

    // an adjustment for the month, then removed again
    assert.equal((await s.call('PUT', '/api/admin/salary/adjust', { admin: token, body: { month: '2026-11', mobile: '9876543210', adjustment: -600, note: 'Advance' } })).status, 200);
    sheet = await s.call('GET', '/api/admin/salary?month=2026-11', { admin: token });
    r = sheet.data.rows.find((x) => x.mobile === '9876543210');
    assert.equal(r.netSalary, 33000);
    assert.equal(r.adjustmentNote, 'Advance');
    assert.equal((await s.call('PUT', '/api/admin/salary/adjust', { admin: token, body: { month: '2026-13', mobile: '9876543210', adjustment: 1 } })).status, 400);
    assert.equal((await s.call('PUT', '/api/admin/salary/adjust', { admin: token, body: { month: '2026-11', mobile: '9999999999', adjustment: 1 } })).status, 400);
    await s.call('PUT', '/api/admin/salary/adjust', { admin: token, body: { month: '2026-11', mobile: '9876543210', adjustment: 0, note: '' } });
    const saved = JSON.parse(await fs.readFile(path.join(s.config.dataDir, 'directory.json'), 'utf8'));
    assert.deepEqual(saved.salaryAdj, {});

    // the salary needs the admin sign-in
    assert.equal((await s.call('GET', '/api/admin/salary?month=2026-11')).status, 401);
  } finally {
    await s.close();
  }
});

test('Excel files: written into the data and backup folders, downloadable by the admin only', async () => {
  const s = await startTestServer({ now: () => Date.parse('2026-12-18T06:00:00Z') });
  try {
    const token = await adminLogin(s);
    await addEmployee(s, token, '9876543210', { salary: 30000 });
    const phone = makeToken({ phone: '+919876543210' });
    await s.call('POST', '/api/sync', { token: phone, body: { push: {
      attendance: [att('a1', OFFICE.lat, OFFICE.lng, { day: '2026-12-08' })],
      leads: [{ id: 'ld1', name: 'Ravi & Sons', mobile: '9000011111', stage: 'New', kwp: 5 }],
    } } });

    const made = await s.call('POST', '/api/admin/export', { admin: token, body: { month: '2026-12' } });
    assert.equal(made.status, 200, JSON.stringify(made.data));
    assert.deepEqual(made.data.files, ['excel/Solar Plant data.xlsx', 'excel/Salary 2026-12.xlsx']);
    for (const root of [s.config.dataDir, s.config.backupDir]) {
      const file = await fs.readFile(path.join(root, 'excel', 'Solar Plant data.xlsx'));
      assert.equal(file.subarray(0, 2).toString(), 'PK');
    }

    const dl = await s.call('GET', '/api/admin/export/data.xlsx?month=2026-12', { admin: token });
    assert.equal(dl.status, 200);
    assert.match(dl.headers.get('content-type'), /spreadsheetml\.sheet/);
    assert.match(dl.headers.get('content-disposition'), /attachment; filename="Solar Plant data.xlsx"/);
    const { unzip } = await import('../src/xlsx.mjs');
    const parts = unzip(dl.data);
    const wb = parts['xl/workbook.xml'].toString();
    for (const name of ['People', 'Attendance', 'Leaves', 'Tour bills', 'Leads', 'Quotations', 'Salary 2026-12']) assert.ok(wb.includes(`name="${name}"`), name);
    const sheets = Object.keys(parts).filter((n) => n.startsWith('xl/worksheets/')).map((n) => parts[n].toString()).join('\n');
    assert.ok(sheets.includes('Ravi &amp; Sons'));
    assert.ok(sheets.includes('2026-12-08'));

    const sal = await s.call('GET', '/api/admin/export/salary.xlsx?month=2026-12', { admin: token });
    assert.match(sal.headers.get('content-disposition'), /Salary 2026-12\.xlsx/);
    assert.equal((await s.call('GET', '/api/admin/export/data.xlsx')).status, 401);
    assert.equal((await s.call('POST', '/api/admin/export', { body: {} })).status, 401);
    // a phone token is not an admin token
    assert.equal((await s.call('GET', '/api/admin/export/data.xlsx', { token: phone })).status, 401);
  } finally {
    await s.close();
  }
});

test('admin account: set an e-mail on an old install, change the password', async () => {
  const s = await startTestServer();
  try {
    // an old install: a password but no e-mail yet
    const crypto = await import('node:crypto');
    const salt = 'ab'.repeat(16);
    await s.db.mutateDirectory((dir) => {
      dir.adminAuth = { saltHex: salt, hashHex: crypto.scryptSync('old-password-1', salt, 64).toString('hex') };
    });
    assert.equal((await s.call('GET', '/api/admin/status')).data.emailRequired, false);
    const first = await s.call('POST', '/api/admin/login', { body: { password: 'old-password-1' } });
    assert.equal(first.status, 200, 'password alone still works until an e-mail is set');
    const token = first.data.token;
    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { email: 'nope' } })).status, 400);
    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { email: 'Boss@Company.com' } })).status, 200);
    assert.equal((await s.call('GET', '/api/admin/status')).data.emailRequired, true);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { password: 'old-password-1' } })).status, 401);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: 'boss@company.com', password: 'old-password-1' } })).status, 200);

    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { currentPassword: 'wrong', newPassword: 'new-password-22' } })).status, 401);
    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { currentPassword: 'old-password-1', newPassword: 'short' } })).status, 400);
    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { currentPassword: 'old-password-1', newPassword: 'new-password-22' } })).status, 200);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: 'boss@company.com', password: 'old-password-1' } })).status, 401);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: 'boss@company.com', password: 'new-password-22' } })).status, 200);
  } finally {
    await s.close();
  }
});

test('ADMIN_PASSWORD and ADMIN_EMAIL in .env are used as they are', async () => {
  const s = await startTestServer({ config: { adminPassword: 'env-password-1', adminEmail: 'owner@company.com' } });
  try {
    assert.equal((await s.call('GET', '/api/admin/status')).data.emailRequired, true);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: 'owner@company.com', password: 'env-password-1' } })).status, 200);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { email: 'x@company.com', password: 'env-password-1' } })).status, 401);
    const token = (await s.call('POST', '/api/admin/login', { body: { email: 'OWNER@company.com', password: 'env-password-1' } })).data.token;
    assert.equal((await s.call('PUT', '/api/admin/account', { admin: token, body: { currentPassword: 'env-password-1', newPassword: 'another-pass-9' } })).status, 400);
  } finally {
    await s.close();
  }
});

const PDF = Buffer.concat([Buffer.from('%PDF-1.4\n'), Buffer.alloc(60, 2)]);

test('lead documents: stored per employee and lead, owner uploads, manager reads, nobody else', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    await addEmployee(s, admin, '9222222222');
    const mgr = makeToken({ phone: MANAGER });
    const e1 = makeToken({ phone: '+919111111111' });
    const e2 = makeToken({ phone: '+919222222222' });
    const put = (tok, lead, doc, body) => s.call('PUT', `/api/lead-doc/${lead}/${doc}`, { token: tok, body });

    // the lead must be on the server first
    assert.equal((await put(e1, 'ld1', 'd1', { key: 'aadhaar', fileName: 'a.pdf', dataBase64: PDF.toString('base64') })).status, 404);
    await s.call('POST', '/api/sync', { token: e1, body: { push: { leads: [{ id: 'ld1', name: 'Ravi', mobile: '9000000000', state: 'Telangana' }] } } });

    assert.equal((await put(e1, 'ld1', 'd1', { key: 'aadhaar', fileName: 'a.pdf', dataBase64: Buffer.from('plain text, not a document').toString('base64') })).status, 400);
    const ok = await put(e1, 'ld1', 'd1', { key: 'aadhaar', fileName: 'Aadhaar front.pdf', dataBase64: PDF.toString('base64') });
    assert.equal(ok.status, 200, JSON.stringify(ok.data));
    assert.equal(ok.data.doc.name, 'Aadhaar front.pdf');
    await put(e1, 'ld1', 'd2', { key: 'site_photos', fileName: 'roof.jpg', dataBase64: JPEG.toString('base64') });

    // stored by employee, then lead
    const onDisk = await fs.readdir(path.join(s.config.dataDir, 'docs', '9111111111', 'ld1'));
    assert.deepEqual(onDisk.sort(), ['d1.pdf', 'd2.jpg']);
    assert.ok((await fs.readdir(path.join(s.config.backupDir, 'docs', '9111111111', 'ld1'))).length === 2, 'mirrored to the backup folder');

    // the list comes back with the lead
    const pull = await s.call('POST', '/api/sync', { token: e1, body: { since: 0, push: {} } });
    assert.equal(pull.data.pull.leads[0].state, 'Telangana');
    assert.deepEqual(pull.data.pull.leads[0].docs.map((d) => d.id).sort(), ['d1', 'd2']);

    // an old copy of the lead from a phone cannot bring back or drop documents
    const resend = await s.call('POST', '/api/sync', { token: e1, body: { since: 0, push: { leads: [{ id: 'ld1', name: 'Ravi', mobile: '9000000000', state: 'Telangana', stage: 'Won', updatedMs: Date.now() + 1000, docs: [] }] } } });
    assert.equal(resend.data.pull.leads[0].stage, 'Won');
    assert.equal(resend.data.pull.leads[0].docs.length, 2);

    // read: owner and managers yes, another employee no
    const own = await s.call('GET', '/api/lead-doc/9111111111/ld1/d1', { token: e1 });
    assert.equal(own.status, 200);
    assert.equal(own.headers.get('content-type'), 'application/pdf');
    assert.equal(Buffer.compare(own.data, PDF), 0);
    assert.equal((await s.call('GET', '/api/lead-doc/9111111111/ld1/d1', { token: mgr })).status, 200);
    assert.equal((await s.call('GET', '/api/lead-doc/9111111111/ld1/d1', { token: e2 })).status, 403);
    assert.equal((await s.call('GET', '/api/lead-doc/9111111111/ld1/d1')).status, 401);
    // another employee cannot write into this lead either: their own records have no such lead
    assert.equal((await put(e2, 'ld1', 'd9', { key: 'pan', fileName: 'p.pdf', dataBase64: PDF.toString('base64') })).status, 404);

    // admin console can download it; the Excel counts it
    const dl = await fetch(s.base + '/api/admin/lead-doc/9111111111/ld1/d2', { headers: { Authorization: 'Bearer ' + admin } });
    assert.equal(dl.status, 200);
    assert.equal(dl.headers.get('content-type'), 'image/jpeg');

    // remove: only the owner; the file leaves the disk and the list
    assert.equal((await s.call('DELETE', '/api/lead-doc/ld1/d1', { token: e2 })).data.removed, false);
    assert.equal((await s.call('DELETE', '/api/lead-doc/ld1/d1', { token: e1 })).data.removed, true);
    assert.deepEqual((await fs.readdir(path.join(s.config.dataDir, 'docs', '9111111111', 'ld1'))).sort(), ['d2.jpg']);
    assert.equal((await s.call('GET', '/api/lead-doc/9111111111/ld1/d1', { token: e1 })).status, 404);

    // the same id again replaces the file (a phone that retries does not make a copy)
    await put(e1, 'ld1', 'd2', { key: 'site_photos', fileName: 'roof2.jpg', dataBase64: JPEG.toString('base64') });
    const again = await s.call('POST', '/api/sync', { token: e1, body: { since: 0, push: {} } });
    assert.equal(again.data.pull.leads[0].docs.length, 1);
    assert.equal(again.data.pull.leads[0].docs[0].name, 'roof2.jpg');
  } finally {
    await s.close();
  }
});

test('lead documents: too big, wrong type and traversal are refused', async () => {
  const s = await startTestServer({ config: { maxBodyBytes: 1024 * 1024 } });
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    const e1 = makeToken({ phone: '+919111111111' });
    await s.call('POST', '/api/sync', { token: e1, body: { push: { leads: [{ id: 'ld1', name: 'Ravi', mobile: '9000000000' }] } } });
    const big = Buffer.concat([Buffer.from('%PDF-1.4\n'), Buffer.alloc(770000, 3)]);
    const r = await s.call('PUT', '/api/lead-doc/ld1/dbig', { token: e1, body: { key: 'pan', fileName: 'big.pdf', dataBase64: big.toString('base64') } });
    assert.equal(r.status, 413);
    // a zip is only accepted when it is named like a Word or Excel file
    const zip = Buffer.concat([Buffer.from([0x50, 0x4b, 0x03, 0x04]), Buffer.alloc(40, 9)]);
    assert.equal((await s.call('PUT', '/api/lead-doc/ld1/dz', { token: e1, body: { key: 'pan', fileName: 'x.zip', dataBase64: zip.toString('base64') } })).status, 400);
    assert.equal((await s.call('PUT', '/api/lead-doc/ld1/dz', { token: e1, body: { key: 'pan', fileName: 'x.docx', dataBase64: zip.toString('base64') } })).status, 200);
    assert.equal((await s.call('PUT', '/api/lead-doc/..%2F..%2Fx/d1', { token: e1, body: { key: 'pan', fileName: 'x.pdf', dataBase64: PDF.toString('base64') } })).status, 404);
    // a customer cannot use it
    assert.equal((await s.call('PUT', '/api/lead-doc/ld1/dc', { token: makeToken({ phone: CUSTOMER }), body: { key: 'pan', fileName: 'x.pdf', dataBase64: PDF.toString('base64') } })).status, 403);
  } finally {
    await s.close();
  }
});

test('lead documents: the list depends on the state and the office can change it', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111');
    const e1 = makeToken({ phone: '+919111111111' });
    const first = await s.call('GET', '/api/doc-lists', { token: e1 });
    assert.equal(first.status, 200);
    assert.equal(first.data.rev, 0);
    assert.match(first.data.lists.Telangana.find((x) => x.key === 'discom_app').label, /TGSPDCL/);
    assert.match(first.data.lists['Andhra Pradesh'].find((x) => x.key === 'discom_app').label, /APSPDCL/);
    assert.match(first.data.lists.Goa.find((x) => x.key === 'discom_app').label, /DISCOM/);
    assert.equal(first.data.lists.Telangana[0].phase, 'Customer papers');

    assert.equal((await s.call('GET', '/api/doc-lists', { token: makeToken({ phone: CUSTOMER }) })).status, 403);
    assert.equal((await s.call('PUT', '/api/admin/doc-lists', { body: { state: 'Goa', items: [{ label: 'X' }] } })).status, 401);
    assert.equal((await s.call('PUT', '/api/admin/doc-lists', { admin, body: { state: 'Nowhere', items: [{ label: 'X' }] } })).status, 400);
    assert.equal((await s.call('PUT', '/api/admin/doc-lists', { admin, body: { state: 'Goa', items: [] } })).status, 400);

    const saved = await s.call('PUT', '/api/admin/doc-lists', { admin, body: { state: 'Goa', items: [{ label: 'Goa form', phase: 'Approvals', required: true }, { label: 'Aadhaar', phase: 'Customer papers', required: false, multi: true }, { label: 'Goa form' }] } });
    assert.equal(saved.status, 200, JSON.stringify(saved.data));
    assert.deepEqual(saved.data.items.map((x) => x.label), ['Aadhaar', 'Goa form', 'Goa form'], 'kept in the order of the job');
    assert.equal(new Set(saved.data.items.map((x) => x.key)).size, 3, 'keys are unique');

    const sess = await s.call('GET', '/api/session', { token: e1 });
    assert.equal(sess.data.docRev, 1);
    const after = await s.call('GET', '/api/doc-lists', { token: e1 });
    assert.equal(after.data.lists.Goa.length, 3);
    assert.equal(after.data.lists.Telangana.length, first.data.lists.Telangana.length, 'other states are not touched');
    const ad = await s.call('GET', '/api/admin/doc-lists', { admin });
    assert.deepEqual(ad.data.custom, ['Goa']);

    // a default for every other state
    await s.call('PUT', '/api/admin/doc-lists', { admin, body: { state: '*', items: [{ label: 'Only paper' }] } });
    const star = await s.call('GET', '/api/doc-lists', { token: e1 });
    assert.equal(star.data.lists.Bihar.length, 1);
    assert.equal(star.data.lists.Goa.length, 3, 'a state with its own list keeps it');

    const back = await s.call('DELETE', '/api/admin/doc-lists?state=Goa', { admin });
    assert.equal(back.status, 200);
    assert.equal((await s.call('GET', '/api/doc-lists', { token: e1 })).data.lists.Goa.length, 1);
  } finally {
    await s.close();
  }
});

test('shared inverter plants: managers add once, every manager gets it, others never see it', async () => {
  const s = await startTestServer();
  try {
    const admin = await adminLogin(s);
    await addEmployee(s, admin, '9111111111', { isManager: true });
    await addEmployee(s, admin, '9222222222');
    const mgr = makeToken({ phone: MANAGER });
    const mgr2 = makeToken({ phone: '+919111111111' });
    const emp = makeToken({ phone: '+919222222222' });
    const cust = makeToken({ phone: CUSTOMER });
    const plant = { label: 'Ravi house', cfg: { authMode: 'website', brand: 'soliscloud', username: 'ravi@x.in', stationId: '123' }, password: 'pw-secret', apiSecret: '' };

    // sessions tell managers (only) about the revision
    assert.equal((await s.call('GET', '/api/session', { token: mgr })).data.plantsRev, 0);
    assert.equal('plantsRev' in (await s.call('GET', '/api/session', { token: emp })).data, false);

    assert.equal((await s.call('GET', '/api/plants', { token: emp })).status, 403);
    assert.equal((await s.call('GET', '/api/plants', { token: cust })).status, 403);
    assert.equal((await s.call('POST', '/api/plants', { token: emp, body: plant })).status, 403);
    assert.equal((await s.call('GET', '/api/plants')).status, 401);

    assert.equal((await s.call('POST', '/api/plants', { token: mgr, body: { cfg: { brand: '' } } })).status, 400);
    const added = await s.call('POST', '/api/plants', { token: mgr, body: plant });
    assert.equal(added.status, 200, JSON.stringify(added.data));
    const id = added.data.plant.id;
    assert.equal(added.data.rev, 1);

    // the other manager gets it, with the login the phone needs
    const list = await s.call('GET', '/api/plants', { token: mgr2 });
    assert.equal(list.data.plants.length, 1);
    assert.equal(list.data.plants[0].password, 'pw-secret');
    assert.equal(list.data.plants[0].addedBy, '9533334645');
    assert.equal((await s.call('GET', '/api/session', { token: mgr2 })).data.plantsRev, 1);
    const sync = await s.call('POST', '/api/sync', { token: mgr2, body: { since: 0, push: {} } });
    assert.equal(sync.data.plantsRev, 1);

    // the same login added again on another phone is the same plant
    const again = await s.call('POST', '/api/plants', { token: mgr2, body: { ...plant, label: 'Ravi house (roof)' } });
    assert.equal(again.data.plant.id, id);
    assert.equal((await s.call('GET', '/api/plants', { token: mgr })).data.plants.length, 1);
    assert.equal((await s.call('GET', '/api/plants', { token: mgr })).data.plants[0].label, 'Ravi house (roof)');

    // editing keeps the saved password when the phone sends none
    const edit = await s.call('PUT', `/api/plants/${id}`, { token: mgr, body: { ...plant, password: '', label: 'Renamed' } });
    assert.equal(edit.data.plant.password, 'pw-secret');
    assert.equal(edit.data.plant.label, 'Renamed');
    assert.equal((await s.call('PUT', '/api/plants/pnope', { token: mgr, body: plant })).status, 404);

    // admin console lists it without any password
    const ad = await s.call('GET', '/api/admin/plants', { admin });
    assert.equal(ad.data.plants.length, 1);
    assert.equal(JSON.stringify(ad.data).includes('pw-secret'), false);
    assert.equal(ad.data.plants[0].hasPassword, true);
    assert.equal((await s.call('GET', '/api/admin/plants')).status, 401);

    // it is kept in the data folder and survives a restart of the server's own cache
    const saved = JSON.parse(await fs.readFile(path.join(s.config.dataDir, 'directory.json'), 'utf8'));
    assert.equal(saved.plants.length, 1);

    // remove: a manager, then the admin
    assert.equal((await s.call('DELETE', `/api/plants/${id}`, { token: emp })).status, 403);
    const rev = (await s.call('GET', '/api/plants', { token: mgr })).data.rev;
    assert.equal((await s.call('DELETE', `/api/plants/${id}`, { token: mgr2 })).data.removed, true);
    assert.equal((await s.call('GET', '/api/plants', { token: mgr })).data.plants.length, 0);
    assert.ok((await s.call('GET', '/api/plants', { token: mgr })).data.rev > rev);
    const again2 = await s.call('POST', '/api/plants', { token: mgr, body: plant });
    assert.equal((await s.call('DELETE', `/api/admin/plants/${again2.data.plant.id}`, { admin })).data.removed, true);
    assert.equal((await s.call('GET', '/api/plants', { token: mgr })).data.plants.length, 0);
  } finally {
    await s.close();
  }
});
