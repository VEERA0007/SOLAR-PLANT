// The customer's own project status. Staff keep it on the lead (the app's "Project status" button); the customer sees
// only the leads that carry their own mobile number, and only the fields below.
import { normalizeMobile } from './validate.mjs';

/** The projects of the customer with this mobile number, newest change first. */
export async function projectsForCustomer(db, mobile) {
  const me = normalizeMobile(mobile);
  if (!me) return [];
  const rows = [];
  for (const u of db.users().filter((x) => x.role === 'employee')) {
    const rec = await db.records(u.mobile);
    for (const lead of Object.values(rec.leads || {})) {
      if (lead._deleted) continue;
      if (normalizeMobile(lead.mobile) !== me) continue;
      if (!lead.projectUpdatedMs) continue; // staff have not started a status for this customer yet
      rows.push({
        id: lead.id,
        name: lead.name || '',
        address: lead.address || '',
        kwp: lead.kwp || 0,
        done: lead.projectDone || 0,
        note: lead.projectNote || '',
        updatedMs: lead.projectUpdatedMs || 0,
        log: Array.isArray(lead.projectLog) ? lead.projectLog : [],
        ownerName: u.name || '',
        ownerMobile: u.mobile,
        ownerDesignation: u.designation || '',
      });
    }
  }
  rows.sort((a, b) => b.updatedMs - a.updatedMs);
  return rows.slice(0, 10);
}
