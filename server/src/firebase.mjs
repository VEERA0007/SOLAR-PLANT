// Checks a Firebase sign-in token (an "ID token") without any package: the token is signed by
// Google, so the signature, the issuer, the audience (our project) and the expiry are verified here.
import crypto from 'node:crypto';

const CERT_URL = 'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';

export class AuthError extends Error {
  constructor(code, message) {
    super(message || code);
    this.code = code;
  }
}

export function b64urlToBuffer(s) {
  return Buffer.from(String(s).replace(/-/g, '+').replace(/_/g, '/'), 'base64');
}

export function parseJwt(token) {
  if (typeof token !== 'string' || token.length > 8192) throw new AuthError('bad_token', 'Token missing or too long.');
  const parts = token.split('.');
  if (parts.length !== 3) throw new AuthError('bad_token', 'Token is not a JWT.');
  try {
    return {
      header: JSON.parse(b64urlToBuffer(parts[0]).toString('utf8')),
      payload: JSON.parse(b64urlToBuffer(parts[1]).toString('utf8')),
      signingInput: parts[0] + '.' + parts[1],
      signature: b64urlToBuffer(parts[2]),
    };
  } catch {
    throw new AuthError('bad_token', 'Token could not be read.');
  }
}

/** Downloads Google's current public certificates. Returns {certs: {kid: pem}, maxAgeSec}. */
export async function fetchGoogleCerts() {
  const res = await fetch(CERT_URL, { signal: AbortSignal.timeout(10000) });
  if (!res.ok) throw new Error('Could not download Google certificates (HTTP ' + res.status + ').');
  const cc = res.headers.get('cache-control') || '';
  const m = /max-age=(\d+)/.exec(cc);
  return { certs: await res.json(), maxAgeSec: m ? Number(m[1]) : 3600 };
}

export class FirebaseVerifier {
  /**
   * @param {{projectId: string, fetchCerts?: () => Promise<{certs: Record<string,string>, maxAgeSec: number}>, now?: () => number}} opts
   */
  constructor({ projectId, fetchCerts = fetchGoogleCerts, now = () => Date.now() }) {
    this.projectId = projectId;
    this.fetchCerts = fetchCerts;
    this.now = now;
    this._certs = {};
    this._expiresMs = 0;
    this._lastFetchMs = 0;
  }

  async _certFor(kid) {
    const t = this.now();
    const stale = t >= this._expiresMs;
    const unknown = !this._certs[kid];
    if ((stale || unknown) && t - this._lastFetchMs > 60000) {
      this._lastFetchMs = t;
      try {
        const { certs, maxAgeSec } = await this.fetchCerts();
        this._certs = certs || {};
        this._expiresMs = t + Math.max(60, maxAgeSec || 3600) * 1000;
      } catch (e) {
        if (!this._certs[kid]) throw new AuthError('certs_unavailable', 'Could not load Google certificates: ' + ((e && e.message) || e));
      }
    }
    const pem = this._certs[kid];
    if (!pem) throw new AuthError('bad_token', 'Token was signed with an unknown key.');
    return pem;
  }

  /** Returns {uid, phone, claims} for a valid token, otherwise throws AuthError. */
  async verify(idToken) {
    if (!this.projectId) throw new AuthError('not_configured', 'FIREBASE_PROJECT_ID is not set on the server.');
    const { header, payload, signingInput, signature } = parseJwt(idToken);
    if (header.alg !== 'RS256' || typeof header.kid !== 'string') throw new AuthError('bad_token', 'Unsupported token type.');
    const pem = await this._certFor(header.kid);
    let ok = false;
    try {
      const verifier = crypto.createVerify('RSA-SHA256');
      verifier.update(signingInput);
      ok = verifier.verify(crypto.createPublicKey(pem), signature);
    } catch {
      ok = false;
    }
    if (!ok) throw new AuthError('bad_signature', 'Token signature is not valid.');

    const nowSec = Math.floor(this.now() / 1000);
    const skew = 300;
    if (typeof payload.exp !== 'number' || payload.exp <= nowSec - 0) throw new AuthError('expired', 'Token has expired. Sign in again.');
    if (typeof payload.iat !== 'number' || payload.iat > nowSec + skew) throw new AuthError('bad_token', 'Token was issued in the future.');
    if (payload.aud !== this.projectId) throw new AuthError('wrong_project', 'Token is for a different Firebase project.');
    if (payload.iss !== 'https://securetoken.google.com/' + this.projectId) throw new AuthError('wrong_project', 'Token issuer is not this project.');
    if (typeof payload.sub !== 'string' || !payload.sub || payload.sub.length > 128) throw new AuthError('bad_token', 'Token has no user.');
    const phone = typeof payload.phone_number === 'string' ? payload.phone_number : '';
    if (!phone) throw new AuthError('no_phone', 'This sign-in has no phone number.');
    return { uid: payload.sub, phone, claims: payload };
  }
}
