// The monthly salary sheet: what each employee is paid for a month. Admin console only.
//
// Rules (shown in the admin console too):
//  * Every calendar day of the month is paid. Per-day pay = monthly salary / days in the month.
//  * Unpaid days = approved "Loss of pay" days + half of every approved "Half day".
//  * Casual, Sick and Earned leave (approved) are paid.
//  * Approved tour bills are paid back on top; bills already marked Reimbursed are listed apart.
//  * The admin can add or take off an amount for the month (bonus, advance, fix) with a note.
//  * Not included: PF, ESI, tax or any other statutory deduction.
// Days with no attendance and no approved leave (Mon-Sat, up to today) are only counted for the
// admin to look at; nothing is taken off for them.

export const PAID_LEAVE_TYPES = ['Casual leave', 'Sick leave', 'Earned leave'];

export function isMonth(s) {
  return typeof s === 'string' && /^\d{4}-(0[1-9]|1[0-2])$/.test(s);
}

export function daysInMonth(month) {
  const [y, m] = month.split('-').map(Number);
  return new Date(Date.UTC(y, m, 0)).getUTCDate();
}

function pad(n) {
  return String(n).padStart(2, '0');
}

/** All days of the month as 'YYYY-MM-DD'. */
export function monthDays(month) {
  const n = daysInMonth(month);
  const out = [];
  for (let d = 1; d <= n; d++) out.push(`${month}-${pad(d)}`);
  return out;
}

function dayOfWeek(ymd) {
  const [y, m, d] = ymd.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d)).getUTCDay(); // 0 = Sunday
}

/** The days of [from, to] (inclusive, both 'YYYY-MM-DD') that fall in the month. */
function leaveDays(from, to, month) {
  const out = [];
  const set = new Set(monthDays(month));
  const start = Date.UTC(...from.split('-').map((v, i) => (i === 1 ? Number(v) - 1 : Number(v))));
  const end = Date.UTC(...to.split('-').map((v, i) => (i === 1 ? Number(v) - 1 : Number(v))));
  if (!Number.isFinite(start) || !Number.isFinite(end) || end < start) return out;
  for (let t = start, guard = 0; t <= end && guard < 400; t += 86400000, guard++) {
    const d = new Date(t);
    const ymd = `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`;
    if (set.has(ymd)) out.push(ymd);
  }
  return out;
}

function round(n) {
  return Math.round(n);
}

/**
 * @param {{month: string, users: object[], recordsByMobile: Record<string, any>,
 *          adjustments?: Record<string, {adjustment: number, note?: string}>, todayYmd?: string}} p
 */
export function buildSalarySheet({ month, users, recordsByMobile, adjustments = {}, todayYmd = '' }) {
  if (!isMonth(month)) throw new Error('Month must look like 2026-12.');
  const total = daysInMonth(month);
  const days = monthDays(month);
  const rows = [];

  const staff = users.filter((u) => u.role === 'employee' && u.active !== false);
  staff.sort((a, b) => (a.name || a.mobile).localeCompare(b.name || b.mobile));

  for (const u of staff) {
    const rec = recordsByMobile[u.mobile] || { attendance: {}, leaves: {}, tours: {} };
    const salary = Math.max(0, Number(u.salary) || 0);
    const perDay = total > 0 ? salary / total : 0;

    const present = new Set();
    for (const a of Object.values(rec.attendance || {})) {
      if (!a || a._deleted || !a.day) continue;
      if (a.day.startsWith(month + '-')) present.add(a.day);
    }

    let paidLeave = 0;
    let lopDays = 0;
    let halfDays = 0;
    const onLeave = new Set();
    for (const l of Object.values(rec.leaves || {})) {
      if (!l || l._deleted || l.status !== 'Approved') continue;
      const inMonth = leaveDays(l.from, l.to, month);
      for (const d of inMonth) onLeave.add(d);
      if (l.type === 'Loss of pay') lopDays += inMonth.length;
      else if (l.type === 'Half day') halfDays += inMonth.length * 0.5;
      else if (PAID_LEAVE_TYPES.includes(l.type)) paidLeave += inMonth.length;
      else paidLeave += inMonth.length; // an unknown type is never taken off the pay by guesswork
    }

    let noRecord = 0;
    for (const d of days) {
      if (todayYmd && d > todayYmd) continue;
      if (u.joined && /^\d{4}-\d{2}-\d{2}$/.test(u.joined) && d < u.joined) continue;
      if (dayOfWeek(d) === 0) continue;
      if (present.has(d) || onLeave.has(d)) continue;
      noRecord += 1;
    }

    const unpaid = lopDays + halfDays;
    const deduction = round(perDay * unpaid);

    let toReimburse = 0;
    let reimbursed = 0;
    for (const t of Object.values(rec.tours || {})) {
      if (!t || t._deleted || !t.date || !t.date.startsWith(month + '-')) continue;
      if (t.status === 'Approved') toReimburse += Number(t.amount) || 0;
      else if (t.status === 'Reimbursed') reimbursed += Number(t.amount) || 0;
    }
    toReimburse = round(toReimburse);
    reimbursed = round(reimbursed);

    const adj = adjustments[u.mobile] || {};
    const adjustment = round(Number(adj.adjustment) || 0);
    const netSalary = Math.max(0, round(salary - deduction + adjustment));

    rows.push({
      mobile: u.mobile,
      name: u.name || '',
      employeeId: u.employeeId || '',
      designation: u.designation || '',
      monthlySalary: salary,
      salaryMissing: salary <= 0,
      daysInMonth: total,
      presentDays: present.size,
      paidLeaveDays: paidLeave,
      lopDays,
      halfDays,
      unpaidDays: unpaid,
      noRecordDays: noRecord,
      perDay: round(perDay),
      deduction,
      adjustment,
      adjustmentNote: String(adj.note || ''),
      netSalary,
      tourToReimburse: toReimburse,
      tourReimbursed: reimbursed,
      totalToPay: netSalary + toReimburse,
    });
  }

  const sum = (k) => rows.reduce((a, r) => a + (Number(r[k]) || 0), 0);
  return {
    month,
    daysInMonth: total,
    rows,
    totals: {
      monthlySalary: sum('monthlySalary'),
      deduction: sum('deduction'),
      adjustment: sum('adjustment'),
      netSalary: sum('netSalary'),
      tourToReimburse: sum('tourToReimburse'),
      tourReimbursed: sum('tourReimbursed'),
      totalToPay: sum('totalToPay'),
    },
  };
}
