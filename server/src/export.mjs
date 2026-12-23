// The Excel files the server keeps on the laptop: everything in the directory and in every
// employee's records, plus the monthly salary sheet. Admin only.
import { buildXlsx } from './xlsx.mjs';
import { buildSalarySheet, isMonth } from './salary.mjs';

const IST_MS = (5 * 60 + 30) * 60000;

function pad(n) {
  return String(n).padStart(2, '0');
}

/** 'YYYY-MM-DD HH:mm' in Indian time, or ''. */
export function fmtIst(ms) {
  if (!Number.isFinite(ms) || ms <= 0) return '';
  const d = new Date(ms + IST_MS);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())} ${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

export function istToday(nowMs) {
  return fmtIst(nowMs).slice(0, 10);
}

export function istMonth(nowMs) {
  return fmtIst(nowMs).slice(0, 7);
}

function leaveUnits(l) {
  if (l.type === 'Half day') return 0.5;
  const a = Date.parse(l.from + 'T00:00:00Z');
  const b = Date.parse(l.to + 'T00:00:00Z');
  return Number.isFinite(a) && Number.isFinite(b) && b >= a ? Math.round((b - a) / 86400000) + 1 : '';
}

function col(header, width, type) {
  return { header, width, type };
}

export async function loadAll(db) {
  const users = db.users();
  const recordsByMobile = {};
  for (const u of users) {
    if (u.role !== 'employee') continue;
    recordsByMobile[u.mobile] = await db.records(u.mobile);
  }
  return { users, recordsByMobile };
}

export function salarySheetFor(db, { users, recordsByMobile }, month, nowMs) {
  const adjustments = (db.dir.salaryAdj && db.dir.salaryAdj[month]) || {};
  return buildSalarySheet({ month, users, recordsByMobile, adjustments, todayYmd: istToday(nowMs) });
}

export function salarySheetTable(sheet) {
  const columns = [
    col('Employee', 24),
    col('Mobile', 14),
    col('Employee ID', 14),
    col('Designation', 20),
    col('Monthly salary', 15, 'money'),
    col('Days in month', 13),
    col('Present days', 13),
    col('Paid leave days', 15),
    col('Loss of pay days', 16),
    col('Half days', 11),
    col('Days with no record (check)', 26),
    col('Deduction', 13, 'money'),
    col('Adjustment (+/-)', 16, 'money'),
    col('Adjustment note', 28),
    col('Net salary', 14, 'money'),
    col('Tour bills to reimburse', 22, 'money'),
    col('Tour bills already reimbursed', 27, 'money'),
    col('Total to pay', 14, 'money'),
  ];
  const rows = sheet.rows.map((r) => [
    r.name || r.mobile,
    r.mobile,
    r.employeeId,
    r.designation,
    r.monthlySalary,
    r.daysInMonth,
    r.presentDays,
    r.paidLeaveDays,
    r.lopDays,
    r.halfDays,
    r.noRecordDays,
    r.deduction,
    r.adjustment,
    r.adjustmentNote,
    r.netSalary,
    r.tourToReimburse,
    r.tourReimbursed,
    r.totalToPay,
  ]);
  const t = sheet.totals;
  rows.push(['TOTAL', '', '', '', t.monthlySalary, '', '', '', '', '', '', t.deduction, t.adjustment, '', t.netSalary, t.tourToReimburse, t.tourReimbursed, t.totalToPay]);
  return { name: `Salary ${sheet.month}`, columns, rows };
}

/** Every sheet of the data workbook. */
export function dataSheets(db, loaded, month, nowMs) {
  const { users, recordsByMobile } = loaded;
  const byMobile = new Map(users.map((u) => [u.mobile, u]));
  const nameOf = (m) => (byMobile.get(m)?.name || m);
  const staff = users.filter((u) => u.role === 'employee');

  const people = {
    name: 'People',
    columns: [
      col('Mobile', 14), col('Name', 24), col('Role', 11), col('Designation', 20), col('Department', 16), col('Branch', 22),
      col('Territory', 22), col('Employee ID', 14), col('Reporting to', 20), col('Joined', 12), col('Manager', 10), col('Active', 9),
      col('Email', 28), col('Emergency contact', 18), col('Monthly salary', 15, 'money'), col('Address', 32),
    ],
    rows: users
      .slice()
      .sort((a, b) => (a.role + a.name).localeCompare(b.role + b.name))
      .map((u) => [u.mobile, u.name, u.role === 'employee' ? 'Employee' : 'Customer', u.designation, u.department, u.branch, u.territory, u.employeeId, u.reportingTo, u.joined, u.role === 'employee' ? !!u.isManager : '', u.active !== false, u.email, u.emergencyContact, u.role === 'employee' ? Number(u.salary) || 0 : '', u.address]),
  };

  const attendance = { name: 'Attendance', columns: [col('Date', 12), col('Employee', 24), col('Mobile', 14), col('Check-in', 17), col('Check-out', 17), col('Hours', 8), col('In office', 10), col('Distance from office (m)', 22), col('Latitude', 12), col('Longitude', 12)], rows: [] };
  const leaves = { name: 'Leaves', columns: [col('Employee', 24), col('Mobile', 14), col('Type', 14), col('From', 12), col('To', 12), col('Days', 7), col('Status', 11), col('Decided by', 20), col('Decision note', 28), col('Reason', 36), col('Requested', 17)], rows: [] };
  const tours = { name: 'Tour bills', columns: [col('Date', 12), col('Employee', 24), col('Mobile', 14), col('Site', 28), col('Category', 16), col('Km', 8), col('Amount', 12, 'money'), col('Status', 12), col('Decided by', 20), col('Notes', 32)], rows: [] };
  const leads = { name: 'Leads', columns: [col('Employee', 24), col('Mobile', 14), col('Lead name', 24), col('Lead mobile', 14), col('Address', 30), col('State', 16), col('Source', 12), col('Stage', 12), col('kWp', 8), col('Notes', 36), col('Created', 17), col('Updated', 17), col('Documents uploaded', 18)], rows: [] };
  const quotes = { name: 'Quotations', columns: [col('Number', 16), col('Employee', 24), col('Title', 30), col('Customer', 24), col('Customer mobile', 15), col('Place', 22), col('kWp', 8), col('Net amount', 14, 'money'), col('Created', 17)], rows: [] };

  for (const u of staff) {
    const rec = recordsByMobile[u.mobile];
    if (!rec) continue;
    for (const a of Object.values(rec.attendance || {})) {
      if (!a || a._deleted) continue;
      const hours = a.outMs && a.inMs ? Math.round(((a.outMs - a.inMs) / 3600000) * 100) / 100 : '';
      attendance.rows.push([a.day, nameOf(u.mobile), u.mobile, fmtIst(a.inMs), fmtIst(a.outMs), hours, !!a.inOffice, a.distanceM >= 0 ? a.distanceM : '', a.lat || '', a.lng || '']);
    }
    for (const l of Object.values(rec.leaves || {})) {
      if (!l || l._deleted) continue;
      leaves.rows.push([nameOf(u.mobile), u.mobile, l.type, l.from, l.to, leaveUnits(l), l.status, l.decidedBy || '', l.decisionNote || '', l.reason, fmtIst(l.createdMs)]);
    }
    for (const t of Object.values(rec.tours || {})) {
      if (!t || t._deleted) continue;
      tours.rows.push([t.date, nameOf(u.mobile), u.mobile, t.site, t.category, t.km || '', t.amount, t.status, t.decidedBy || '', t.notes]);
    }
    for (const l of Object.values(rec.leads || {})) {
      if (!l || l._deleted) continue;
      leads.rows.push([nameOf(u.mobile), u.mobile, l.name, l.mobile, l.address, l.state || '', l.source, l.stage, l.kwp || '', l.notes, fmtIst(l.createdMs), fmtIst(l.updatedMs), Array.isArray(l.docs) ? l.docs.length : 0]);
    }
    for (const q of Object.values(rec.quotes || {})) {
      if (!q || q._deleted) continue;
      quotes.rows.push([q.number, nameOf(u.mobile), q.title, q.customer, q.mobile, q.place, q.kwp || '', q.net, fmtIst(q.createdMs)]);
    }
  }
  attendance.rows.sort((a, b) => String(b[0]).localeCompare(String(a[0])) || String(a[1]).localeCompare(String(b[1])));
  leaves.rows.sort((a, b) => String(b[3]).localeCompare(String(a[3])));
  tours.rows.sort((a, b) => String(b[0]).localeCompare(String(a[0])));
  leads.rows.sort((a, b) => String(b[11]).localeCompare(String(a[11])));
  quotes.rows.sort((a, b) => String(b[8]).localeCompare(String(a[8])));

  const salary = salarySheetTable(salarySheetFor(db, loaded, month, nowMs));
  return [people, attendance, leaves, tours, leads, quotes, salary];
}

export async function buildDataWorkbook(db, { month = '', nowMs = Date.now() } = {}) {
  const m = isMonth(month) ? month : istMonth(nowMs);
  const loaded = await loadAll(db);
  return { month: m, buffer: buildXlsx(dataSheets(db, loaded, m, nowMs), new Date(nowMs)) };
}

export async function buildSalaryWorkbook(db, { month = '', nowMs = Date.now() } = {}) {
  const m = isMonth(month) ? month : istMonth(nowMs);
  const loaded = await loadAll(db);
  const sheet = salarySheetFor(db, loaded, m, nowMs);
  return { month: m, sheet, buffer: buildXlsx([salarySheetTable(sheet)], new Date(nowMs)) };
}

/** Writes the Excel files into <data folder>/excel (the backup folder gets a copy). */
export async function writeExcelFiles(db, store, { month = '', nowMs = Date.now() } = {}) {
  const data = await buildDataWorkbook(db, { month, nowMs });
  const sal = await buildSalaryWorkbook(db, { month: data.month, nowMs });
  const files = [
    { rel: 'excel/Solar Plant data.xlsx', buffer: data.buffer },
    { rel: `excel/Salary ${data.month}.xlsx`, buffer: sal.buffer },
  ];
  for (const f of files) await store.writeBytes(f.rel, f.buffer);
  return { month: data.month, files: files.map((f) => f.rel), writtenAtIso: new Date(nowMs).toISOString() };
}
