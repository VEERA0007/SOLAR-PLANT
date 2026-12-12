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
  const r = await s.call('POST', '/api/admin/setup', { body: { password: 'a-long-password' } });
  assert.equal(r.status, 200);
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
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { password: 'short' } })).status, 400);
    const token = await adminLogin(s);
    assert.equal((await s.call('POST', '/api/admin/setup', { body: { password: 'another-long-one' } })).status, 409);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { password: 'wrong-password' } })).status, 401);
    assert.equal((await s.call('POST', '/api/admin/login', { body: { password: 'a-long-password' } })).status, 200);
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
    for (let i = 0; i < 17; i++) last = (await s.call('POST', '/api/admin/login', { body: { password: 'nope-nope-nope' } })).status;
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
