// Files on the laptop's storage. Every write is atomic (temp file, then rename) and is copied to
// the backup drive when one is set. Nothing here needs an npm package.
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';

export class Store {
  /**
   * @param {{dataDir: string, backupDir?: string, snapshotKeep?: number}} opts
   */
  constructor({ dataDir, backupDir = '', snapshotKeep = 14 }) {
    this.dataDir = path.resolve(dataDir);
    this.backupDir = backupDir ? path.resolve(backupDir) : '';
    this.snapshotKeep = snapshotKeep;
    this.lastMirrorError = '';
    this.lastMirrorOkIso = '';
    this._locks = new Map();
  }

  async init() {
    await fs.mkdir(this.dataDir, { recursive: true });
    if (this.backupDir) await fs.mkdir(this.backupDir, { recursive: true });
  }

  /** Absolute path inside the data folder. Throws when the path would leave it. */
  abs(rel, root = this.dataDir) {
    const full = path.resolve(root, rel);
    if (full !== root && !full.startsWith(root + path.sep)) throw new Error('Path is outside the data folder.');
    return full;
  }

  /** Runs fn after every earlier job on the same key has finished. */
  async lock(key, fn) {
    const prev = this._locks.get(key) || Promise.resolve();
    let release;
    const next = new Promise((r) => (release = r));
    const chain = prev.then(() => next);
    this._locks.set(key, chain);
    await prev;
    try {
      return await fn();
    } finally {
      release();
      if (this._locks.get(key) === chain) this._locks.delete(key);
    }
  }

  async readBytes(rel) {
    try {
      return await fs.readFile(this.abs(rel));
    } catch (e) {
      if (e && e.code === 'ENOENT') return null;
      throw e;
    }
  }

  /** Size and last-change time of a file in the data folder, or null. */
  async stat(rel) {
    try {
      const st = await fs.stat(this.abs(rel));
      return { size: st.size, mtimeIso: st.mtime.toISOString() };
    } catch {
      return null;
    }
  }

  async readJson(rel, fallback = null) {
    const buf = await this.readBytes(rel);
    if (!buf) return fallback;
    try {
      return JSON.parse(buf.toString('utf8'));
    } catch {
      // A damaged file is kept aside so nothing is lost, and the caller starts again from the fallback.
      const aside = this.abs(rel) + '.damaged-' + Date.now();
      try {
        await fs.rename(this.abs(rel), aside);
      } catch {
        /* ignore */
      }
      return fallback;
    }
  }

  async _atomicWrite(full, buf) {
    await fs.mkdir(path.dirname(full), { recursive: true });
    const tmp = `${full}.tmp-${crypto.randomBytes(4).toString('hex')}`;
    await fs.writeFile(tmp, buf);
    await fs.rename(tmp, full);
  }

  async writeBytes(rel, buf) {
    return this.lock('file:' + rel, async () => {
      await this._atomicWrite(this.abs(rel), buf);
      await this._mirror(rel, buf);
    });
  }

  async writeJson(rel, value) {
    return this.writeBytes(rel, Buffer.from(JSON.stringify(value, null, 2), 'utf8'));
  }

  async _mirror(rel, buf) {
    if (!this.backupDir) return;
    try {
      await this._atomicWrite(this.abs(rel, this.backupDir), buf);
      this.lastMirrorError = '';
      this.lastMirrorOkIso = new Date().toISOString();
    } catch (e) {
      this.lastMirrorError = String((e && e.message) || e);
    }
  }

  async remove(rel) {
    return this.lock('file:' + rel, async () => {
      for (const root of [this.dataDir, this.backupDir]) {
        if (!root) continue;
        try {
          await fs.unlink(this.abs(rel, root));
        } catch (e) {
          if (!e || e.code !== 'ENOENT') throw e;
        }
      }
    });
  }

  // ---------- snapshots ----------
  snapshotRoot() {
    return this.backupDir ? path.join(this.backupDir, 'snapshots') : path.join(this.dataDir, '_snapshots');
  }

  async _copyDir(src, dest, skip) {
    await fs.mkdir(dest, { recursive: true });
    for (const ent of await fs.readdir(src, { withFileTypes: true })) {
      if (skip(path.join(src, ent.name))) continue;
      const from = path.join(src, ent.name);
      const to = path.join(dest, ent.name);
      if (ent.isDirectory()) await this._copyDir(from, to, skip);
      else if (ent.isFile() && !ent.name.includes('.tmp-')) await fs.copyFile(from, to);
    }
  }

  /** Copies the whole data folder into a dated snapshot folder and drops the oldest ones. */
  async snapshot(now = new Date()) {
    const root = this.snapshotRoot();
    const stamp = now.toISOString().replace(/[-:]/g, '').replace('T', '-').slice(0, 15);
    const dest = path.join(root, 'snapshot-' + stamp);
    const skip = (p) => p === root || p.startsWith(root + path.sep);
    await this._copyDir(this.dataDir, dest, skip);
    const names = (await this.listSnapshots()).map((s) => s.name);
    for (const old of names.slice(this.snapshotKeep)) {
      await fs.rm(path.join(root, old), { recursive: true, force: true });
    }
    return { name: 'snapshot-' + stamp, createdAtIso: now.toISOString() };
  }

  /** Newest first. */
  async listSnapshots() {
    try {
      const ents = await fs.readdir(this.snapshotRoot(), { withFileTypes: true });
      return ents
        .filter((e) => e.isDirectory() && e.name.startsWith('snapshot-'))
        .map((e) => ({ name: e.name }))
        .sort((a, b) => b.name.localeCompare(a.name));
    } catch {
      return [];
    }
  }

  async storageInfo() {
    const info = { dataDir: this.dataDir, backupDir: this.backupDir, mirrorError: this.lastMirrorError, lastMirrorOkIso: this.lastMirrorOkIso };
    try {
      const s = await fs.statfs(this.dataDir);
      info.freeGb = Math.round(((s.bavail * s.bsize) / 1073741824) * 10) / 10;
      info.totalGb = Math.round(((s.blocks * s.bsize) / 1073741824) * 10) / 10;
    } catch {
      /* statfs is not available everywhere */
    }
    return info;
  }
}
