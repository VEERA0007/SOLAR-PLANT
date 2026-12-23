import test from 'node:test';
import assert from 'node:assert/strict';
import { buildSalarySheet, daysInMonth, isMonth } from '../src/salary.mjs';

const emp = (mobile, extra = {}) => ({ mobile, role: 'employee', name: 'E' + mobile.slice(-2), active: true, salary: 30000, ...extra });
const att = (day) => ({ id: 'a' + day, day, inMs: 1 });
const leave = (id, type, from, to, status = 'Approved') => ({ id, type, from, to, status });
const tour = (id, date, amount, status) => ({ id, date, amount, status });
const map = (list) => Object.fromEntries(list.map((x) => [x.id, x]));

test('month helpers', () => {
  assert.equal(isMonth('2026-11'), true);
  assert.equal(isMonth('2026-13'), false);
  assert.equal(isMonth('2026-1'), false);
  assert.equal(daysInMonth('2026-02'), 28);
  assert.equal(daysInMonth('2028-02'), 29);
  assert.equal(daysInMonth('2026-11'), 30);
});

test('salary sheet: loss of pay, half days, paid leave, tour bills, adjustment', () => {
  const rec = {
    attendance: map(['2026-11-02', '2026-11-03', '2026-11-04', '2026-11-09', '2026-11-10', '2026-12-01'].map(att)),
    leaves: map([
      leave('l1', 'Loss of pay', '2026-11-05', '2026-11-06'),
      leave('l2', 'Half day', '2026-11-10', '2026-11-10'),
      leave('l3', 'Casual leave', '2026-11-12', '2026-11-12'),
      leave('l4', 'Loss of pay', '2026-11-20', '2026-11-20', 'Pending'),
      leave('l5', 'Loss of pay', '2026-11-28', '2026-12-02'), // 3 days in November
      leave('l6', 'Loss of pay', '2026-11-21', '2026-11-21', 'Rejected'),
    ]),
    tours: map([
      tour('t1', '2026-11-03', 1200, 'Approved'),
      tour('t2', '2026-11-04', 500, 'Reimbursed'),
      tour('t3', '2026-12-01', 900, 'Approved'),
      tour('t4', '2026-11-05', 700, 'Submitted'),
      tour('t5', '2026-11-06', 300, 'Rejected'),
    ]),
  };
  const sheet = buildSalarySheet({
    month: '2026-11',
    users: [emp('9000000001'), emp('9000000002', { active: false }), { mobile: '9000000003', role: 'customer', active: true }],
    recordsByMobile: { 9000000001: rec },
    adjustments: { 9000000001: { adjustment: 1000, note: 'Diwali bonus' } },
    todayYmd: '2026-11-30',
  });
  assert.equal(sheet.rows.length, 1, 'only active employees');
  const r = sheet.rows[0];
  assert.equal(r.daysInMonth, 30);
  assert.equal(r.perDay, 1000);
  assert.equal(r.presentDays, 5, 'December attendance is not counted');
  assert.equal(r.lopDays, 5);
  assert.equal(r.halfDays, 0.5);
  assert.equal(r.unpaidDays, 5.5);
  assert.equal(r.paidLeaveDays, 1);
  assert.equal(r.deduction, 5500);
  assert.equal(r.adjustment, 1000);
  assert.equal(r.netSalary, 25500);
  assert.equal(r.tourToReimburse, 1200);
  assert.equal(r.tourReimbursed, 500);
  assert.equal(r.totalToPay, 26700);
  assert.equal(r.noRecordDays, 15, 'Mon-Sat days with no attendance and no approved leave');
  assert.equal(sheet.totals.totalToPay, 26700);
});

test('salary sheet: no salary set is flagged, nothing is taken off for days still to come', () => {
  const rec = { attendance: map(['2026-11-02', '2026-11-03', '2026-11-04', '2026-11-09', '2026-11-10'].map(att)), leaves: {}, tours: {} };
  const sheet = buildSalarySheet({ month: '2026-11', users: [emp('9000000001', { salary: 0 })], recordsByMobile: { 9000000001: rec }, todayYmd: '2026-11-10' });
  const r = sheet.rows[0];
  assert.equal(r.salaryMissing, true);
  assert.equal(r.netSalary, 0);
  assert.equal(r.noRecordDays, 3, 'Nov 5, 6 and 7 (Sundays 1 and 8 are off, days after today are not counted)');
});

test('salary sheet: joined later in the month, and a rounded per-day amount', () => {
  const sheet = buildSalarySheet({
    month: '2026-11',
    users: [emp('9000000001', { salary: 10000, joined: '2026-11-20' })],
    recordsByMobile: { 9000000001: { attendance: {}, leaves: map([leave('l1', 'Loss of pay', '2026-11-25', '2026-11-26')]), tours: {} } },
    todayYmd: '2026-11-30',
  });
  const r = sheet.rows[0];
  assert.equal(r.perDay, 333);
  assert.equal(r.deduction, 667); // 2 x 333.33 rounded once
  assert.equal(r.netSalary, 9333);
  assert.equal(r.noRecordDays, 7, 'Nov 20-30 is 11 days, minus Sundays 22 and 29 and the two leave days');
});

test('salary sheet refuses a bad month', () => {
  assert.throws(() => buildSalarySheet({ month: 'Nov', users: [], recordsByMobile: {} }));
});
