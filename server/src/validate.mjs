// Cleaning of everything that arrives from phones or from the admin console.
// Unknown fields are dropped, text is cut to a safe length, numbers are limited.

export function str(v, max = 200) {
  if (typeof v !== 'string') return '';
  return v.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, max);
}

export function num(v, min, max, fallback = 0) {
  const n = typeof v === 'string' ? Number(v) : v;
  if (typeof n !== 'number' || !Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, n));
}

export function bool(v, fallback = false) {
  return typeof v === 'boolean' ? v : fallback;
}

/** 10-digit Indian mobile number from "+91 95333 34645", "09533334645", "9533334645". '' when invalid. */
export function normalizeMobile(raw) {
  if (typeof raw !== 'string' && typeof raw !== 'number') return '';
  let d = String(raw).replace(/\D/g, '');
  if (d.length === 12 && d.startsWith('91')) d = d.slice(2);
  else if (d.length === 11 && d.startsWith('0')) d = d.slice(1);
  return /^\d{10}$/.test(d) ? d : '';
}

export function cleanId(v) {
  return typeof v === 'string' && /^[A-Za-z0-9_-]{1,64}$/.test(v) ? v : '';
}

export function dayString(v) {
  return typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : '';
}

const MS_MIN = 946684800000; // year 2000
const MS_MAX = 4102444800000; // year 2100
export function ms(v, fallback = 0) {
  return num(v, MS_MIN, MS_MAX, fallback);
}

/** How many steps a customer's project has (the app shows the same list). */
export const PROJECT_STEPS = 8;

function cleanProjectLog(v) {
  if (!Array.isArray(v)) return [];
  return v
    .slice(-40)
    .map((e) => ({ done: Math.round(num(e?.done, 0, PROJECT_STEPS, 0)), ms: ms(e?.ms, 0), note: str(e?.note, 400) }))
    .filter((e) => e.ms > 0);
}

export const KINDS = ['attendance', 'leaves', 'tours', 'leads', 'quotes'];

export function emptyRecords() {
  return { attendance: {}, leaves: {}, tours: {}, leads: {}, quotes: {} };
}

// ---------- directory users ----------
export function sanitizeUser(input, existing = null) {
  const o = input && typeof input === 'object' ? input : {};
  const mobile = normalizeMobile(o.mobile ?? existing?.mobile);
  if (!mobile) throw new Error('Enter a valid 10-digit mobile number.');
  const role = o.role === 'customer' ? 'customer' : o.role === 'employee' ? 'employee' : existing?.role || '';
  if (!role) throw new Error('Choose Customer or Employee.');
  const plantIn = o.plant && typeof o.plant === 'object' ? o.plant : null;
  const now = new Date().toISOString();
  return {
    mobile,
    role,
    name: str(o.name, 120),
    email: str(o.email, 120),
    designation: str(o.designation, 80),
    department: str(o.department, 80),
    branch: str(o.branch, 80),
    territory: str(o.territory, 80),
    employeeId: str(o.employeeId, 40),
    reportingTo: str(o.reportingTo, 120),
    joined: str(o.joined, 20),
    emergencyContact: str(o.emergencyContact, 40),
    shift: str(o.shift, 60),
    isManager: role === 'employee' ? bool(o.isManager, false) : false,
    active: bool(o.active, true),
    usc: str(o.usc, 40),
    address: str(o.address, 300),
    // monthly salary in rupees: only the admin sets it and only the admin console ever sees it
    salary: o.salary === undefined ? num(existing?.salary, 0, 100000000, 0) : num(o.salary, 0, 100000000, 0),
    plant: plantIn
      ? {
          brand: str(plantIn.brand, 40),
          plantName: str(plantIn.plantName, 120),
          stationId: str(plantIn.stationId, 80),
          loggerSerial: str(plantIn.loggerSerial, 80),
          inverterSerial: str(plantIn.inverterSerial, 80),
          capacityKwp: num(plantIn.capacityKwp, 0, 100000, 0),
        }
      : null,
    notes: str(o.notes, 500),
    createdAtIso: existing?.createdAtIso || now,
    updatedAtIso: now,
  };
}

/** What a phone is allowed to see of its own directory record. */
export function publicUser(u) {
  const { notes, salary, ...rest } = u;
  void notes;
  void salary;
  return rest;
}

/** A lower-case e-mail address, or '' when it does not look like one. */
export function normalizeEmail(v) {
  const e = String(v ?? '').trim().toLowerCase();
  return e.length <= 120 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(e) ? e : '';
}

export function sanitizeOffice(input) {
  const o = input && typeof input === 'object' ? input : {};
  const lat = Number(o.lat);
  const lng = Number(o.lng);
  if (!Number.isFinite(lat) || lat < -90 || lat > 90) throw new Error('Latitude must be between -90 and 90.');
  if (!Number.isFinite(lng) || lng < -180 || lng > 180) throw new Error('Longitude must be between -180 and 180.');
  return {
    label: str(o.label, 80) || 'Office',
    lat,
    lng,
    radiusM: Math.round(num(o.radiusM, 10, 1000, 50)),
    updatedAtIso: new Date().toISOString(),
  };
}

export function sanitizeHierarchy(input) {
  if (!Array.isArray(input)) throw new Error('Hierarchy must be a list.');
  return input
    .slice(0, 20)
    .map((r) => ({ designation: str(r?.designation, 80), name: str(r?.name, 120) }))
    .filter((r) => r.designation);
}

// ---------- records sent by phones ----------
/** Returns the cleaned record, or null when it is unusable. `deleted` marks a removal. */
export function sanitizeRecord(kind, input) {
  const o = input && typeof input === 'object' ? input : null;
  if (!o) return null;
  const id = cleanId(o.id);
  if (!id) return null;
  if (o._deleted === true) return { id, _deleted: true };
  switch (kind) {
    case 'attendance': {
      const day = dayString(o.day);
      const inMs = ms(o.inMs, 0);
      if (!day || !inMs) return null;
      const outMs = o.outMs == null ? null : ms(o.outMs, 0) || null;
      return {
        id,
        day,
        inMs,
        outMs: outMs && outMs >= inMs ? outMs : null,
        inOffice: bool(o.inOffice, false),
        distanceM: num(o.distanceM, -1, 20000000, -1),
        lat: num(o.lat, -90, 90, 0),
        lng: num(o.lng, -180, 180, 0),
        outLat: o.outLat == null ? null : num(o.outLat, -90, 90, 0),
        outLng: o.outLng == null ? null : num(o.outLng, -180, 180, 0),
      };
    }
    case 'leaves': {
      const from = dayString(o.from);
      const to = dayString(o.to);
      if (!from || !to) return null;
      return {
        id,
        type: str(o.type, 40) || 'Casual leave',
        from,
        to,
        reason: str(o.reason, 400),
        status: str(o.status, 20) || 'Pending',
        createdMs: ms(o.createdMs, Date.now()),
      };
    }
    case 'tours': {
      return {
        id,
        date: dayString(o.date) || '',
        site: str(o.site, 160),
        category: str(o.category, 40) || 'Travel / fuel',
        km: num(o.km, 0, 100000, 0),
        amount: num(o.amount, 0, 100000000, 0),
        rate: num(o.rate, 0, 1000, 3),
        proofs: Math.round(num(o.proofs, 0, 6, 0)),
        notes: str(o.notes, 400),
        status: str(o.status, 20) || 'Submitted',
      };
    }
    case 'leads': {
      return {
        id,
        name: str(o.name, 120),
        mobile: str(o.mobile, 20),
        address: str(o.address, 300),
        state: str(o.state, 60),
        source: str(o.source, 40) || 'Walk-in',
        stage: str(o.stage, 40) || 'New',
        notes: str(o.notes, 1000),
        kwp: num(o.kwp, 0, 100000, 0),
        createdMs: ms(o.createdMs, Date.now()),
        updatedMs: ms(o.updatedMs, Date.now()),
        // follow-up reminder (0 = none)
        followUpMs: o.followUpMs ? ms(o.followUpMs, 0) : 0,
        followUpNote: str(o.followUpNote, 300),
        // project status shown to the customer
        projectDone: Math.round(num(o.projectDone, 0, PROJECT_STEPS, 0)),
        projectNote: str(o.projectNote, 400),
        projectUpdatedMs: o.projectUpdatedMs ? ms(o.projectUpdatedMs, 0) : 0,
        projectLog: cleanProjectLog(o.projectLog),
      };
    }
    case 'quotes': {
      let data = {};
      try {
        const text = JSON.stringify(o.data && typeof o.data === 'object' ? o.data : {});
        if (text.length <= 300000) data = JSON.parse(text);
      } catch {
        data = {};
      }
      return {
        id,
        number: str(o.number, 40),
        title: str(o.title, 200),
        customer: str(o.customer, 120),
        mobile: str(o.mobile, 20),
        place: str(o.place, 160),
        kwp: num(o.kwp, 0, 100000, 0),
        net: num(o.net, 0, 100000000000, 0),
        createdMs: ms(o.createdMs, Date.now()),
        data,
      };
    }
    default:
      return null;
  }
}
