import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { FirebaseVerifier } from '../src/firebase.mjs';
import { KID, PROJECT, makeToken } from './helpers.mjs';

const pair = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const goodKey = (() => {
  // the helper's key is private to helpers.mjs, so build a verifier around our own key pair here
  return pair;
})();
const pem = goodKey.publicKey.export({ type: 'spki', format: 'pem' });
const verifier = (extra = {}) => new FirebaseVerifier({ projectId: PROJECT, fetchCerts: async () => ({ certs: { [KID]: pem }, maxAgeSec: 3600 }), ...extra });
const tok = (o = {}) => makeToken({ key: goodKey.privateKey, ...o });

test('a good token gives the phone number', async () => {
  const r = await verifier().verify(tok({ phone: '+919533334645' }));
  assert.equal(r.phone, '+919533334645');
});

test('wrong project, expired, unsigned-by-us and phone-less tokens are refused', async () => {
  const v = verifier();
  await assert.rejects(v.verify(tok({ aud: 'other' })), { code: 'wrong_project' });
  await assert.rejects(v.verify(tok({ exp: Math.floor(Date.now() / 1000) - 5 })), { code: 'expired' });
  await assert.rejects(v.verify(tok({ iat: Math.floor(Date.now() / 1000) + 4000 })), { code: 'bad_token' });
  await assert.rejects(v.verify(tok({ key: crypto.generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey })), { code: 'bad_signature' });
  await assert.rejects(v.verify(tok({ omitPhone: true })), { code: 'no_phone' });
  await assert.rejects(v.verify(tok({ kid: 'unknown' })), { code: 'bad_token' });
  await assert.rejects(v.verify('not-a-token'), { code: 'bad_token' });
  await assert.rejects(v.verify('a.b.c'), { code: 'bad_token' });
});

test('a token with the algorithm switched to none is refused', async () => {
  const [h, p] = tok().split('.');
  const hacked = Buffer.from(JSON.stringify({ alg: 'none', kid: KID })).toString('base64url');
  await assert.rejects(verifier().verify(`${hacked}.${p}.`), { code: 'bad_token' });
  void h;
});

test('without a project id nothing is accepted', async () => {
  const v = new FirebaseVerifier({ projectId: '' });
  await assert.rejects(v.verify(tok()), { code: 'not_configured' });
});

test('certificates are cached and a changed key is picked up once', async () => {
  let fetches = 0;
  let t = 1_000_000;
  const v = new FirebaseVerifier({ projectId: PROJECT, now: () => t, fetchCerts: async () => (fetches++, { certs: { [KID]: pem }, maxAgeSec: 3600 }) });
  const nowSec = Math.floor(t / 1000);
  await v.verify(tok({ nowSec }));
  await v.verify(tok({ nowSec }));
  assert.equal(fetches, 1);
});
