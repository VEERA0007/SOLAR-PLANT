// The "database": a directory file (people, office, hierarchy) and one records file per person.
import { emptyRecords, normalizeMobile } from './validate.mjs';

// Top of the company first. BDE reports to the Sales Manager, who reports to the Vice President,
// who reports to the CEO / MD.
export const DEFAULT_HIERARCHY = ['CEO / MD', 'Vice President', 'Sales Manager', 'BDE'].map((designation) => ({ designation, name: '' }));

// The lists earlier versions of this server shipped with. A directory that still holds one of
// them (nobody edited it) moves to the current list.
const OLD_DEFAULT_HIERARCHIES = [
  ['Managing Director & CEO', 'Vice President - Solar EPC', 'Regional Head - South Zone', 'Solar Manager', 'Senior Solar Sales Executives', 'Site Engineers & Installation Technicians'],
];

function seedUsers() {
  const now = new Date().toISOString();
  return {
    // Test accounts from the owner. Change or delete them in the admin console.
    9052840543: {
      mobile: '9052840543', role: 'customer', name: '', email: '', designation: '', department: '', branch: '',
      territory: '', employeeId: '', reportingTo: '', joined: '', emergencyContact: '', shift: '', isManager: false,
      active: true, usc: '', address: '', plant: null, notes: '', createdAtIso: now, updatedAtIso: now,
    },
    9533334645: {
      mobile: '9533334645', role: 'employee', name: 'Veera Prasad', email: 'testing@gmail.com',
      designation: 'Sales Manager', department: 'Sales', branch: 'Hyderabad Regional Hub',
      territory: 'Telangana & Andhra Pradesh', employeeId: 'EMP-SOL-0104', reportingTo: 'Vice President',
      joined: '2023-06-15', emergencyContact: '+91 98480 22190', shift: '09:30 AM - 06:30 PM IST', isManager: true,
      active: true, usc: '', address: '', plant: null, notes: '', createdAtIso: now, updatedAtIso: now,
    },
  };
}

export class Db {
  constructor(store, config) {
    this.store = store;
    this.config = config;
    this.dir = null;
    this._records = new Map();
  }

  async init() {
    await this.store.init();
    let dir = await this.store.readJson('directory.json', null);
    let fresh = false;
    if (!dir || typeof dir !== 'object') {
      fresh = true;
      dir = { version: 1, adminAuth: null, office: null, users: seedUsers(), hierarchy: DEFAULT_HIERARCHY, seq: { quotes: {} } };
    }
    dir.users = dir.users && typeof dir.users === 'object' ? dir.users : {};
    dir.hierarchy = Array.isArray(dir.hierarchy) ? dir.hierarchy : DEFAULT_HIERARCHY;
    const names = dir.hierarchy.map((r) => r && r.designation);
    const untouched = OLD_DEFAULT_HIERARCHIES.some((old) => old.length === names.length && old.every((d, i) => d === names[i]) && dir.hierarchy.every((r) => !r.name));
    if (untouched) {
      dir.hierarchy = DEFAULT_HIERARCHY;
      fresh = true; // save the change
    }
    dir.seq = dir.seq && typeof dir.seq === 'object' ? dir.seq : { quotes: {} };
    dir.seq.quotes = dir.seq.quotes || {};
    this.dir = dir;
    if (fresh) await this.saveDirectory();
    return this;
  }

  async saveDirectory() {
    this.dir.updatedAtIso = new Date().toISOString();
    await this.store.writeJson('directory.json', this.dir);
  }

  /** Runs fn(dir) alone, then saves the directory. */
  async mutateDirectory(fn) {
    return this.store.lock('directory', async () => {
      const result = await fn(this.dir);
      await this.saveDirectory();
      return result;
    });
  }

  user(mobile) {
    const m = normalizeMobile(mobile);
    return m ? this.dir.users[m] || null : null;
  }

  users() {
    return Object.values(this.dir.users);
  }

  /** The one office that counts for everybody: set in the admin console, else the server default. */
  office() {
    return this.dir.office || { ...this.config.defaultOffice, isDefault: true };
  }

  async nextQuoteNumber(date = new Date()) {
    const key = `${date.getFullYear()}${String(date.getMonth() + 1).padStart(2, '0')}`;
    return this.mutateDirectory((dir) => {
      const n = (dir.seq.quotes[key] || 0) + 1;
      dir.seq.quotes[key] = n;
      return `GS-${key}-${String(n).padStart(3, '0')}`;
    });
  }

  // ---------- per-person records ----------
  async records(mobile) {
    const m = normalizeMobile(mobile);
    if (!m) throw new Error('Bad mobile number.');
    if (!this._records.has(m)) {
      const loaded = await this.store.readJson(`records/${m}.json`, null);
      this._records.set(m, { ...emptyRecords(), ...(loaded && typeof loaded === 'object' ? loaded : {}) });
    }
    return this._records.get(m);
  }

  /** Runs fn(records) alone for that person, then saves their file. */
  async mutateRecords(mobile, fn) {
    const m = normalizeMobile(mobile);
    return this.store.lock('records:' + m, async () => {
      const rec = await this.records(m);
      const result = await fn(rec);
      await this.store.writeJson(`records/${m}.json`, rec);
      return result;
    });
  }
}
