import test from 'node:test';
import assert from 'node:assert/strict';
import { CUSTOMER, MANAGER, makeToken, startTestServer } from './helpers.mjs';

const now = Date.now();
const lead = (id, mobile, extra = {}) => ({ id, name: 'Customer ' + id, mobile, address: 'Kukatpally', state: 'Telangana', source: 'Walk-in', stage: 'Won', notes: 'private note', kwp: 5, createdMs: now - 86400000, updatedMs: now, ...extra });

test('a customer sees only their own project status, with only the safe fields', async () => {
  const s = await startTestServer();
  try {
    const mgr = makeToken({ phone: MANAGER });
    const push = await s.call('POST', '/api/sync', {
      token: mgr,
      body: {
        since: 0,
        push: {
          leads: [
            lead('l1', '9052840543', { projectDone: 3, projectNote: 'Design is approved', projectUpdatedMs: now, projectLog: [{ done: 1, ms: now - 5 * 86400000, note: '' }, { done: 3, ms: now, note: 'Design is approved' }] }),
            lead('l2', '9000000009', { projectDone: 5, projectNote: 'someone else', projectUpdatedMs: now }),
            lead('l3', '9052840543', { stage: 'New' }), // same customer, no project status started
          ],
        },
      },
    });
    assert.equal(push.status, 200, JSON.stringify(push.data));
    assert.equal(push.data.accepted, 3);

    const r = await s.call('GET', '/api/my-project', { token: makeToken({ phone: CUSTOMER }) });
    assert.equal(r.status, 200, JSON.stringify(r.data));
    assert.equal(r.data.projects.length, 1);
    const p = r.data.projects[0];
    assert.equal(p.id, 'l1');
    assert.equal(p.done, 3);
    assert.equal(p.note, 'Design is approved');
    assert.equal(p.log.length, 2);
    assert.equal(p.ownerMobile, '9533334645');
    assert.ok(p.ownerName.length > 0);
    // nothing private about the lead leaks out
    assert.equal(p.notes, undefined);
    assert.equal(p.source, undefined);
    assert.equal(p.stage, undefined);
    assert.equal(p.mobile, undefined);
    assert.ok(!JSON.stringify(r.data).includes('private note'));
    assert.ok(!JSON.stringify(r.data).includes('someone else'));
  } finally {
    await s.close();
  }
});

test('project status: employees and signed-out callers are refused, a customer with no project gets an empty list', async () => {
  const s = await startTestServer();
  try {
    assert.equal((await s.call('GET', '/api/my-project')).status, 401);
    const emp = await s.call('GET', '/api/my-project', { token: makeToken({ phone: MANAGER }) });
    assert.equal(emp.status, 403);
    assert.equal(emp.data.error, 'customers_only');
    const none = await s.call('GET', '/api/my-project', { token: makeToken({ phone: CUSTOMER }) });
    assert.equal(none.status, 200);
    assert.deepEqual(none.data.projects, []);
  } finally {
    await s.close();
  }
});

test('follow-up reminders and project fields are cleaned and survive a sync round trip', async () => {
  const s = await startTestServer();
  try {
    const mgr = makeToken({ phone: MANAGER });
    const at = now + 3 * 3600000;
    await s.call('POST', '/api/sync', { token: mgr, body: { since: 0, push: { leads: [lead('l9', '9111111111', { stage: 'New', followUpMs: at, followUpNote: 'Call about the quote', projectDone: 99, projectNote: 'x'.repeat(900) })] } } });
    const back = await s.call('POST', '/api/sync', { token: mgr, body: { since: 0, push: {} } });
    const l = back.data.pull.leads.find((x) => x.id === 'l9');
    assert.equal(l.followUpMs, at);
    assert.equal(l.followUpNote, 'Call about the quote');
    assert.equal(l.projectDone, 8); // cannot pass the last step
    assert.equal(l.projectNote.length, 400);
  } finally {
    await s.close();
  }
});
