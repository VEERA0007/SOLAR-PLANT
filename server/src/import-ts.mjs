// Brings people over from the old TypeScript app's laptop file ("local-solar-directory.json").
// Login PINs and ticket hashes are NOT copied: sign-in now goes through Firebase.
import { normalizeMobile, sanitizeUser, str } from './validate.mjs';

function asList(v) {
  if (Array.isArray(v)) return v;
  if (v && typeof v === 'object') return Object.values(v);
  return [];
}

export function convertCustomer(c) {
  const place = [str(c.address, 200), str(c.city, 60), str(c.state, 60)].filter(Boolean).join(', ');
  const p = c.assignedPlant && typeof c.assignedPlant === 'object' ? c.assignedPlant : null;
  return {
    mobile: c.mobileNumber,
    role: 'customer',
    name: c.displayName || c.customerName || '',
    email: c.email || '',
    address: place,
    usc: c.consumerNumber || '',
    active: c.active !== false,
    notes: c.notes || '',
    plant: p
      ? {
          brand: p.brand,
          plantName: p.plantName,
          stationId: p.stationId,
          loggerSerial: p.loggerSerial,
          inverterSerial: p.inverterSerial,
          capacityKwp: p.installedCapacityKwp,
        }
      : null,
  };
}

export function convertEmployee(e) {
  const designation = str(e.designation, 80);
  return {
    mobile: e.mobileNumber,
    role: 'employee',
    name: e.fullName || e.displayName || '',
    email: e.email || '',
    designation,
    department: e.department || '',
    branch: e.branch || '',
    territory: e.territory || '',
    employeeId: e.employeeId || '',
    reportingTo: e.reportingManager || '',
    joined: e.joiningDate || '',
    shift: e.shiftTiming || '',
    isManager: /manager|director|head|ceo|president/i.test(designation),
    active: e.active !== false,
    notes: e.notes || '',
  };
}

/** Returns {added, skipped, errors} and writes into `dir.users`. */
export function importTsDirectory(dir, data, { overwrite = false } = {}) {
  const result = { added: 0, updated: 0, skipped: 0, errors: [] };
  const rows = [
    ...asList(data?.customers).map(convertCustomer),
    ...asList(data?.employees).map(convertEmployee),
  ];
  for (const row of rows) {
    const mobile = normalizeMobile(row.mobile);
    if (!mobile) {
      result.errors.push('Skipped a row with no valid mobile number.');
      continue;
    }
    const existing = dir.users[mobile];
    if (existing && !overwrite) {
      result.skipped += 1;
      continue;
    }
    try {
      dir.users[mobile] = sanitizeUser({ ...row, mobile }, existing || null);
      if (existing) result.updated += 1;
      else result.added += 1;
    } catch (e) {
      result.errors.push(`${mobile}: ${e.message}`);
    }
  }
  return result;
}
