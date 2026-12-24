// Admin console for the laptop server. Everything is drawn with textContent / DOM nodes (never innerHTML),
// so names and notes typed by employees can never run as code.
'use strict';

const $app = document.getElementById('app');
const $toast = document.getElementById('toast');
const $logout = document.getElementById('logout');
const $ver = document.getElementById('ver');
const $clock = document.getElementById('clock');

let token = '';
try {
  token = sessionStorage.getItem('solarAdminToken') || '';
} catch {
  /* storage can be blocked; the console then asks for the password each visit */
}
let state = { tab: 'overview', overview: null, attendanceDay: today(), tourStatus: 'Approved', salaryMonth: today().slice(0, 7) };

function today() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

// ---------- tiny helpers ----------
function h(tag, attrs, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === false || v == null) continue;
    if (k === 'class') el.className = v;
    else if (k === 'text') el.textContent = v;
    else if (k.startsWith('on') && typeof v === 'function') el.addEventListener(k.slice(2), v);
    else if (v === true) el.setAttribute(k, '');
    else el.setAttribute(k, String(v));
  }
  for (const kid of kids.flat()) {
    if (kid == null || kid === false) continue;
    el.append(kid.nodeType ? kid : document.createTextNode(String(kid)));
  }
  return el;
}

/** Replaces everything inside a box. Empty slots (null or false) are skipped, because the browser would print them as the word "null". */
function fill(box, ...kids) {
  box.replaceChildren(...kids.flat().filter((k) => k != null && k !== false));
}

let toastTimer = 0;
function toast(msg, bad = false) {
  $toast.textContent = msg;
  $toast.className = bad ? 'bad' : '';
  $toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => ($toast.hidden = true), bad ? 6000 : 2800);
}

async function api(method, path, body, { raw = false } = {}) {
  const headers = {};
  if (token) headers.Authorization = 'Bearer ' + token;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  let res;
  try {
    res = await fetch(path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  } catch {
    throw new Error('Cannot reach the server. Is it still running on this laptop?');
  }
  if (raw && res.ok) return res;
  let data = null;
  try {
    data = await res.json();
  } catch {
    /* not json */
  }
  if (res.status === 401 && data?.error === 'admin_sign_in_required') {
    token = '';
    try {
      sessionStorage.removeItem('solarAdminToken');
    } catch {
      /* ignore */
    }
    start();
    throw new Error('Please sign in again.');
  }
  if (!res.ok) throw new Error(data?.message || 'Request failed (' + res.status + ').');
  return data;
}

async function run(btn, fn) {
  if (btn) btn.disabled = true;
  try {
    await fn();
  } catch (e) {
    toast(e.message, true);
  } finally {
    if (btn) btn.disabled = false;
  }
}

function fmtTime(ms) {
  if (!ms) return '-';
  return new Date(ms).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
}
function fmtDate(iso) {
  if (!iso) return '-';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? String(iso) : d.toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
}
function fmtMoney(n) {
  return 'Rs. ' + Number(n || 0).toLocaleString('en-IN', { maximumFractionDigits: 2 });
}
function pill(text, kind = '') {
  return h('span', { class: 'pill ' + kind, text });
}
function statusPill(s) {
  const k = { Approved: 'good', Reimbursed: 'good', Rejected: 'bad', Cancelled: 'bad', Pending: 'warn', Submitted: 'warn' }[s] || '';
  return pill(s || '-', k);
}
function field(label, input) {
  return h('div', {}, h('label', { text: label }), input);
}

// ---------- sign in / first-run password ----------
async function start() {
  $logout.hidden = !token;
  if (!token) return showLogin();
  try {
    await loadOverview();
    render();
  } catch (e) {
    if (!token) return;
    $app.replaceChildren(h('div', { class: 'card err', text: e.message }));
  }
}

async function showLogin() {
  let status;
  try {
    status = await api('GET', '/api/admin/status');
  } catch (e) {
    $app.replaceChildren(h('div', { class: 'card narrow' }, h('h2', { text: 'Admin console' }), h('p', { class: 'err', text: e.message })));
    return;
  }
  const first = !status.adminConfigured;
  const needEmail = first || status.emailRequired;
  const email = h('input', { type: 'email', autocomplete: 'username', placeholder: 'Admin e-mail, for example name@company.com' });
  const pw = h('input', { type: 'password', autocomplete: first ? 'new-password' : 'current-password', placeholder: first ? 'Choose a password (8+ characters)' : 'Admin password' });
  const pw2 = h('input', { type: 'password', autocomplete: 'new-password', placeholder: 'Type it again' });
  const msg = h('p', { class: 'err small' });
  const go = h('button', { class: 'primary', text: first ? 'Save and open' : 'Sign in' });
  const submit = () =>
    run(go, async () => {
      msg.textContent = '';
      if (first && pw.value !== pw2.value) {
        msg.textContent = 'The two passwords are not the same.';
        return;
      }
      try {
        const data = await api('POST', first ? '/api/admin/setup' : '/api/admin/login', { email: email.value, password: pw.value });
        token = data.token;
        try {
          sessionStorage.setItem('solarAdminToken', token);
        } catch {
          /* ignore */
        }
        start();
      } catch (e) {
        msg.textContent = e.message;
      }
    });
  go.addEventListener('click', submit);
  for (const i of [email, pw, pw2]) i.addEventListener('keydown', (e) => e.key === 'Enter' && submit());
  $app.replaceChildren(
    h(
      'div',
      { class: 'card narrow' },
      h('h2', { text: first ? 'First time: set the admin e-mail and password' : 'Admin sign in' }),
      h('p', { class: 'muted small', text: first ? 'They protect the admin console and the admin login in the app. Keep them safe: they decide who can add employees, see salaries and change the office location.' : 'Sign in with the admin e-mail and password. Only the admin needs this; employees and customers just use their mobile number in the app.' }),
      needEmail ? field('Admin e-mail', email) : h('p', { class: 'muted small', text: 'This server has no admin e-mail yet. Sign in with the password, then add the e-mail under Backup and import > Admin account.' }),
      field('Password', pw),
      first ? field('Repeat password', pw2) : null,
      msg,
      h('div', { class: 'row end' }, go),
    ),
  );
  (needEmail ? email : pw).focus();
}

$logout.addEventListener('click', async () => {
  try {
    await api('POST', '/api/admin/logout', {});
  } catch {
    /* ignore */
  }
  token = '';
  try {
    sessionStorage.removeItem('solarAdminToken');
  } catch {
    /* ignore */
  }
  start();
});

async function loadOverview() {
  state.overview = await api('GET', '/api/admin/overview');
  $ver.textContent = 'v' + state.overview.serverVersion;
  $logout.hidden = false;
}

// ---------- layout ----------
const TABS = [
  ['overview', 'Overview'],
  ['people', 'People'],
  ['office', 'Office location'],
  ['approvals', 'Approvals'],
  ['attendance', 'Attendance'],
  ['salary', 'Salary'],
  ['documents', 'Lead documents'],
  ['plants', 'Inverter plants'],
  ['hierarchy', 'Hierarchy'],
  ['backup', 'Backup and import'],
];

function render() {
  const bar = h(
    'div',
    { class: 'tabs', role: 'tablist' },
    TABS.map(([id, label]) =>
      h('button', {
        role: 'tab',
        'aria-selected': state.tab === id ? 'true' : 'false',
        text: label + (id === 'approvals' ? pendingCount() : ''),
        onclick: () => {
          state.tab = id;
          render();
        },
      }),
    ),
  );
  const body = h('div', {});
  $app.replaceChildren(bar, body);
  const views = { overview: viewOverview, people: viewPeople, office: viewOffice, approvals: viewApprovals, attendance: viewAttendance, salary: viewSalary, documents: viewDocuments, plants: viewPlants, hierarchy: viewHierarchy, backup: viewBackup };
  views[state.tab](body);
}

function pendingCount() {
  const o = state.overview;
  const n = (o?.pendingLeaves?.length || 0) + (o?.pendingTours?.length || 0);
  return n ? ` (${n})` : '';
}

async function refresh() {
  await loadOverview();
  render();
}

// ---------- overview ----------
function viewOverview(root) {
  const o = state.overview;
  const emps = o.users.filter((u) => u.role === 'employee');
  const custs = o.users.filter((u) => u.role === 'customer');
  const st = o.storage || {};
  root.append(
    h('h2', { text: 'Overview' }),
    h(
      'div',
      { class: 'stats' },
      stat(emps.length, 'Employees'),
      stat(emps.filter((u) => u.isManager).length, 'Managers (can approve)'),
      stat(custs.length, 'Customers'),
      stat((o.pendingLeaves?.length || 0) + (o.pendingTours?.length || 0), 'Waiting for approval'),
    ),
    h(
      'div',
      { class: 'card' },
      h('h3', { text: 'Office location used for attendance' }),
      h('p', {}, `${o.office.label}: ${o.office.lat}, ${o.office.lng} - within ${o.office.radiusM} m`, ' ', o.office.isDefault ? pill('default - please confirm', 'warn') : pill('set by you', 'good')),
      h('p', { class: 'muted small', text: 'Employees cannot change this. Every phone gets it from this server.' }),
    ),
    h(
      'div',
      { class: 'card' },
      h('h3', { text: 'Storage' }),
      h('p', {}, 'Data folder: ', h('code', { text: st.dataDir || '-' })),
      h('p', {}, 'Backup folder: ', st.backupDir ? h('code', { text: st.backupDir }) : pill('not set - add SOLAR_BACKUP_DIR in .env', 'warn')),
      st.mirrorError ? h('p', { class: 'err', text: 'The last backup copy failed: ' + st.mirrorError }) : st.backupDir ? h('p', { class: 'ok', text: 'Every save is also copied to the backup folder.' }) : null,
      st.freeGb != null ? h('p', { class: 'muted small', text: `Free space on this drive: ${st.freeGb} GB of ${st.totalGb} GB` }) : null,
      h('p', { class: 'muted small', text: `Firebase project: ${o.firebaseProjectId || 'NOT SET - phones cannot sign in until FIREBASE_PROJECT_ID is set in .env'}` }),
    ),
  );
}
function stat(n, label) {
  return h('div', { class: 'stat' }, h('b', { text: String(n) }), h('span', { class: 'muted', text: label }));
}

// ---------- people ----------
function viewPeople(root) {
  const o = state.overview;
  const q = h('input', { type: 'search', placeholder: 'Search name, mobile, designation...' });
  const role = h('select', {}, h('option', { value: '', text: 'Everyone' }), h('option', { value: 'employee', text: 'Employees' }), h('option', { value: 'customer', text: 'Customers' }));
  const list = h('div', { class: 'scroll' });
  const draw = () => {
    const needle = q.value.trim().toLowerCase();
    const rows = o.users.filter((u) => (!role.value || u.role === role.value) && (!needle || [u.name, u.mobile, u.designation, u.employeeId, u.usc].join(' ').toLowerCase().includes(needle)));
    list.replaceChildren(
      h(
        'table',
        {},
        h('thead', {}, h('tr', {}, ['Name', 'Mobile', 'Role', 'Designation / Plant', 'Status', ''].map((t) => h('th', { text: t })))),
        h(
          'tbody',
          {},
          rows.map((u) =>
            h(
              'tr',
              {},
              h('td', { text: u.name || '(no name)' }),
              h('td', { text: u.mobile }),
              h('td', {}, pill(u.role === 'employee' ? (u.isManager ? 'Manager' : 'Employee') : 'Customer', u.isManager ? 'good' : '')),
              h('td', { text: u.role === 'employee' ? [u.designation, u.employeeId].filter(Boolean).join(' - ') : [u.plant?.plantName, u.plant?.capacityKwp ? u.plant.capacityKwp + ' kWp' : ''].filter(Boolean).join(' - ') }),
              h('td', {}, u.active ? pill('Active', 'good') : pill('Blocked', 'bad')),
              h('td', {}, h('button', { class: 'tiny', text: 'Edit', onclick: () => editUser(u) })),
            ),
          ),
          rows.length ? null : h('tr', {}, h('td', { colspan: 6, class: 'muted', text: 'Nobody matches.' })),
        ),
      ),
    );
  };
  q.addEventListener('input', draw);
  role.addEventListener('change', draw);
  root.append(
    h('h2', { text: 'People who can sign in' }),
    h('p', { class: 'muted small', text: 'Only mobile numbers listed here can use the app. Firebase proves the number belongs to the person (SMS code); this list decides what they may do.' }),
    h('div', { class: 'row' }, h('div', { class: 'grow' }, q), role, h('button', { class: 'primary', text: 'Add person', onclick: () => editUser(null) })),
    list,
  );
  draw();
}

function editUser(existing) {
  const o = state.overview;
  const u = existing || { role: 'employee', active: true, isManager: false, plant: null };
  const dlg = h('dialog', {});
  const f = {};
  const inp = (key, label, opts = {}) => {
    f[key] = h('input', { type: opts.type || 'text', value: key === 'salary' && !u[key] ? '' : (u[key] ?? ''), maxlength: opts.max || 120, min: opts.type === 'number' ? '0' : undefined, list: opts.list, placeholder: opts.placeholder || '', disabled: opts.disabled });
    return field(label, f[key]);
  };
  const plant = u.plant || {};
  const p = {};
  const pin = (key, label) => {
    p[key] = h('input', { type: 'text', value: plant[key] ?? '' });
    return field(label, p[key]);
  };
  f.role = h('select', { disabled: Boolean(existing) }, h('option', { value: 'employee', text: 'Employee' }), h('option', { value: 'customer', text: 'Customer' }));
  f.role.value = u.role;
  f.isManager = h('input', { type: 'checkbox' });
  f.isManager.checked = Boolean(u.isManager);
  f.active = h('input', { type: 'checkbox' });
  f.active.checked = u.active !== false;
  f.notes = h('textarea', { maxlength: 500 });
  f.notes.value = u.notes || '';
  f.address = h('textarea', { maxlength: 300 });
  f.address.value = u.address || '';
  const datalist = h('datalist', { id: 'designations' }, o.hierarchy.map((r) => h('option', { value: r.designation })));

  const empBox = h(
    'div',
    { class: 'grid' },
    inp('designation', 'Designation', { list: 'designations' }),
    inp('employeeId', 'Employee ID'),
    inp('department', 'Department'),
    inp('branch', 'Branch'),
    inp('territory', 'Territory'),
    inp('reportingTo', 'Reporting to'),
    inp('joined', 'Date of joining', { type: 'date' }),
    inp('shift', 'Shift'),
    inp('emergencyContact', 'Emergency contact'),
    inp('salary', 'Monthly salary (Rs.) - only you see this', { type: 'number', placeholder: 'e.g. 30000' }),
    h('div', {}, h('label', {}, f.isManager, ' Manager - can approve leaves and tour bills and see the team')),
  );
  const custBox = h(
    'div',
    {},
    h('div', { class: 'grid' }, inp('usc', 'USC / consumer number'), pin('brand', 'Inverter brand'), pin('plantName', 'Plant name'), pin('stationId', 'Station / plant ID'), pin('loggerSerial', 'Logger serial'), pin('inverterSerial', 'Inverter serial'), pin('capacityKwp', 'Capacity (kWp)')),
    field('Address', f.address),
  );
  const toggle = () => {
    empBox.hidden = f.role.value !== 'employee';
    custBox.hidden = f.role.value !== 'customer';
  };
  f.role.addEventListener('change', toggle);

  const save = h('button', { class: 'primary', text: 'Save' });
  save.addEventListener('click', () =>
    run(save, async () => {
      const body = { role: f.role.value, mobile: f.mobile.value, name: f.name.value, email: f.email.value, active: f.active.checked, notes: f.notes.value };
      if (body.role === 'employee') {
        for (const k of ['designation', 'employeeId', 'department', 'branch', 'territory', 'reportingTo', 'joined', 'shift', 'emergencyContact']) body[k] = f[k].value;
        body.isManager = f.isManager.checked;
        body.salary = Number(f.salary.value) || 0;
      } else {
        body.usc = f.usc.value;
        body.address = f.address.value;
        body.plant = Object.fromEntries(Object.entries(p).map(([k, el]) => [k, el.value]));
      }
      await api('PUT', '/api/admin/users', body);
      dlg.close();
      toast('Saved');
      await refresh();
    }),
  );
  const del = existing
    ? h('button', {
        class: 'danger',
        text: 'Remove',
        onclick: () =>
          run(null, async () => {
            if (!confirm(`Remove ${u.name || u.mobile}? Their saved attendance and requests stay on the laptop, but they can no longer sign in. (Use "Blocked" instead to keep the record.)`)) return;
            await api('DELETE', '/api/admin/users/' + u.mobile);
            dlg.close();
            await refresh();
          }),
      })
    : null;

  f.mobile = h('input', { type: 'tel', inputmode: 'numeric', value: u.mobile || '', maxlength: 16, placeholder: '10-digit mobile', disabled: Boolean(existing) });
  f.name = h('input', { type: 'text', value: u.name || '', maxlength: 120 });
  f.email = h('input', { type: 'email', value: u.email || '', maxlength: 120 });
  dlg.append(
    h('h2', { text: existing ? 'Edit person' : 'Add person' }),
    h('div', { class: 'grid' }, field('Mobile number', f.mobile), field('Role', f.role), field('Full name', f.name), field('Email', f.email)),
    h('p', {}, h('label', {}, f.active, ' Active - can sign in (untick to block)')),
    empBox,
    custBox,
    field('Private notes (never shown on phones)', f.notes),
    datalist,
    h('div', { class: 'row end' }, del, h('button', { text: 'Cancel', onclick: () => dlg.close() }), save),
  );
  toggle();
  dlg.addEventListener('close', () => dlg.remove());
  document.body.append(dlg);
  dlg.showModal();
}

// ---------- office ----------
function viewOffice(root) {
  const off = state.overview.office;
  const label = h('input', { type: 'text', value: off.label, maxlength: 80 });
  const lat = h('input', { type: 'text', inputmode: 'decimal', value: String(off.lat) });
  const lng = h('input', { type: 'text', inputmode: 'decimal', value: String(off.lng) });
  const rad = h('input', { type: 'number', min: 10, max: 1000, value: String(off.radiusM) });
  const paste = h('input', { type: 'text', placeholder: 'Paste "17.4126, 78.4398" copied from Google Maps' });
  paste.addEventListener('input', () => {
    const m = /(-?\d{1,3}(?:\.\d+)?)\s*[,; ]\s*(-?\d{1,3}(?:\.\d+)?)/.exec(paste.value);
    if (m) {
      lat.value = m[1];
      lng.value = m[2];
      updateLink();
    }
  });
  const link = h('a', { target: '_blank', rel: 'noopener noreferrer', text: 'Check the spot on the map' });
  const updateLink = () => {
    const la = Number(lat.value);
    const ln = Number(lng.value);
    link.href = Number.isFinite(la) && Number.isFinite(ln) ? `https://www.openstreetmap.org/?mlat=${la}&mlon=${ln}#map=19/${la}/${ln}` : '#';
  };
  lat.addEventListener('input', updateLink);
  lng.addEventListener('input', updateLink);
  updateLink();
  const here = h('button', {
    text: "Use this laptop's location",
    onclick: () => {
      if (!navigator.geolocation) return toast('This browser cannot give a location.', true);
      navigator.geolocation.getCurrentPosition(
        (pos) => {
          lat.value = pos.coords.latitude.toFixed(6);
          lng.value = pos.coords.longitude.toFixed(6);
          updateLink();
          toast('Location filled in (laptops are often off by 20-100 m, so prefer Google Maps).');
        },
        () => toast('The laptop did not allow or find a location.', true),
        { enableHighAccuracy: true, timeout: 15000 },
      );
    },
  });
  const save = h('button', { class: 'primary', text: 'Save office location' });
  save.addEventListener('click', () =>
    run(save, async () => {
      await api('PUT', '/api/admin/office', { label: label.value, lat: lat.value, lng: lng.value, radiusM: rad.value });
      toast('Saved. Phones use it from their next sign-in or sync.');
      await refresh();
    }),
  );
  const reset = h('button', {
    class: 'danger',
    text: 'Go back to the built-in default',
    onclick: () =>
      run(null, async () => {
        if (!confirm('Use the built-in default location again?')) return;
        await api('DELETE', '/api/admin/office');
        await refresh();
      }),
  });
  root.append(
    h('h2', { text: 'Office location' }),
    h(
      'div',
      { class: 'card' },
      h('p', { class: 'muted', text: 'This is the one office position for everyone. Employees cannot move it. A check-in counts as "in office" only when the phone is within the radius, and the server re-checks the distance itself.' }),
      h('div', { class: 'grid' }, field('Name', label), field('Latitude', lat), field('Longitude', lng), field('Radius (metres, 10 - 1000)', rad)),
      h('div', {}, field('Easiest way: open Google Maps, right-click the office door, click the numbers to copy them, and paste here', paste)),
      h('div', { class: 'row' }, here, link),
      h('div', { class: 'row end' }, reset, save),
      off.isDefault ? h('p', { class: 'err', text: 'This is still the built-in default position. Please confirm or change it.' }) : h('p', { class: 'muted small', text: 'Last changed: ' + fmtDate(off.updatedAtIso) }),
    ),
  );
}

// ---------- approvals ----------
function viewApprovals(root) {
  const o = state.overview;
  root.append(h('h2', { text: 'Approvals' }));

  const decideBtn = (kind, item, status, text, cls) =>
    h('button', {
      class: 'tiny ' + (cls || ''),
      text,
      onclick: (e) =>
        run(e.currentTarget, async () => {
          const note = status === 'Rejected' ? prompt('Reason (shown to the employee, optional):') : '';
          if (note === null) return;
          await api('POST', '/api/admin/decide', { kind, owner: item.ownerMobile, id: item.id, status, note });
          toast(status);
          await refresh();
        }),
    });

  root.append(
    h('h3', { text: 'Leave requests waiting' }),
    table(
      ['Employee', 'Type', 'From', 'To', 'Reason', ''],
      o.pendingLeaves.map((l) => [l.ownerName, l.type, l.from, l.to, l.reason || '-', h('div', { class: 'row' }, decideBtn('leaves', l, 'Approved', 'Approve', 'primary'), decideBtn('leaves', l, 'Rejected', 'Reject', 'danger'))]),
      'No leave requests are waiting.',
    ),
    h('h3', { text: 'Tour bills waiting' }),
    table(
      ['Employee', 'Date', 'Site', 'Category', 'Km', 'Amount', ''],
      o.pendingTours.map((t) => [t.ownerName, t.date, t.site, t.category, String(t.km || 0), fmtMoney(t.amount), h('div', { class: 'row' }, decideBtn('tours', t, 'Approved', 'Approve', 'primary'), decideBtn('tours', t, 'Rejected', 'Reject', 'danger'))]),
      'No tour bills are waiting.',
    ),
  );

  const paid = h('div', {});
  root.append(h('h3', { text: 'Approved bills to reimburse' }), paid);
  api('GET', '/api/admin/team/tours?status=Approved').then((r) => {
    paid.replaceChildren(
      table(
        ['Employee', 'Date', 'Site', 'Amount', ''],
        r.items.map((t) => [t.ownerName, t.date, t.site, fmtMoney(t.amount), decideBtn('tours', t, 'Reimbursed', 'Mark reimbursed', 'primary')]),
        'Nothing to reimburse.',
      ),
    );
  }).catch((e) => paid.replaceChildren(h('p', { class: 'err', text: e.message })));
}

function table(heads, rows, empty) {
  return h(
    'div',
    { class: 'scroll' },
    h(
      'table',
      {},
      h('thead', {}, h('tr', {}, heads.map((t) => h('th', { text: t })))),
      h(
        'tbody',
        {},
        rows.map((r) => h('tr', {}, r.map((c) => h('td', {}, c == null || c === '' ? '-' : c)))),
        rows.length ? null : h('tr', {}, h('td', { colspan: heads.length, class: 'muted', text: empty })),
      ),
    ),
  );
}

// ---------- attendance ----------
function viewAttendance(root) {
  const day = h('input', { type: 'date', value: state.attendanceDay });
  const out = h('div', {});
  const load = () =>
    run(null, async () => {
      state.attendanceDay = day.value;
      const r = await api('GET', '/api/admin/team/attendance?day=' + encodeURIComponent(day.value));
      const present = new Set(r.items.map((a) => a.ownerMobile));
      const absent = state.overview.users.filter((u) => u.role === 'employee' && u.active && !present.has(u.mobile));
      fill(
        out,
        table(
          ['Employee', 'Check-in', 'Check-out', 'Where', 'Distance', 'Photo'],
          r.items.map((a) => [
            a.ownerName,
            fmtTime(a.inMs),
            fmtTime(a.outMs),
            a.inOffice ? pill('In office', 'good') : pill('Outside', 'warn'),
            Math.round(a.distanceM || 0) + ' m',
            a.hasPhoto ? h('button', { class: 'tiny', text: 'View', onclick: (e) => showPhoto(e.currentTarget, a) }) : '-',
          ]),
          'Nobody has checked in on this day.',
        ),
        absent.length ? h('p', { class: 'muted small', text: 'No check-in: ' + absent.map((u) => u.name || u.mobile).join(', ') }) : null,
      );
    });
  day.addEventListener('change', load);
  root.append(h('h2', { text: 'Attendance' }), h('div', { class: 'row' }, field('Day', day)), out);
  load();
}

async function showPhoto(btn, a) {
  await run(btn, async () => {
    const res = await api('GET', `/api/admin/photo/${a.ownerMobile}/att-${a.id}`, undefined, { raw: true });
    const url = URL.createObjectURL(await res.blob());
    const dlg = h('dialog', {}, h('h3', { text: `${a.ownerName} - ${fmtTime(a.inMs)}` }), h('img', { class: 'thumb', src: url, alt: 'Check-in photo' }), h('div', { class: 'row end' }, h('button', { text: 'Close', onclick: () => dlg.close() })));
    dlg.addEventListener('close', () => {
      URL.revokeObjectURL(url);
      dlg.remove();
    });
    document.body.append(dlg);
    dlg.showModal();
  });
}

// ---------- hierarchy ----------
function viewHierarchy(root) {
  const rows = state.overview.hierarchy.map((r) => ({ ...r }));
  const box = h('div', {});
  const draw = () => {
    box.replaceChildren(
      ...rows.map((r, i) => {
        const d = h('input', { type: 'text', value: r.designation, placeholder: 'Designation', maxlength: 80 });
        const n = h('input', { type: 'text', value: r.name, placeholder: 'Person name', maxlength: 120 });
        d.addEventListener('input', () => (r.designation = d.value));
        n.addEventListener('input', () => (r.name = n.value));
        return h(
          'div',
          { class: 'row' },
          h('span', { class: 'muted', text: i + 1 + '.' }),
          h('div', { class: 'grow' }, d),
          h('div', { class: 'grow' }, n),
          h('button', { class: 'tiny', text: 'Up', disabled: i === 0, onclick: () => (rows.splice(i - 1, 0, rows.splice(i, 1)[0]), draw()) }),
          h('button', { class: 'tiny danger', text: 'Remove', onclick: () => (rows.splice(i, 1), draw()) }),
        );
      }),
    );
  };
  const save = h('button', { class: 'primary', text: 'Save hierarchy' });
  save.addEventListener('click', () =>
    run(save, async () => {
      await api('PUT', '/api/admin/hierarchy', { hierarchy: rows });
      toast('Saved');
      await refresh();
    }),
  );
  root.append(
    h('h2', { text: 'Reporting hierarchy' }),
    h('p', { class: 'muted small', text: 'Top of the company first. Employees see this in their profile. Put the real names against each designation.' }),
    h('div', { class: 'card' }, box, h('div', { class: 'row' }, h('button', { text: 'Add a level', onclick: () => (rows.push({ designation: '', name: '' }), draw()) }), save)),
  );
  draw();
}

// ---------- backup and import ----------
function viewBackup(root) {
  const o = state.overview;
  const snap = h('button', {
    class: 'primary',
    text: 'Take a snapshot now',
    onclick: (e) =>
      run(e.currentTarget, async () => {
        const r = await api('POST', '/api/admin/snapshot', {});
        toast('Snapshot saved: ' + r.snapshot.name);
        await refresh();
      }),
  });
  const file = h('input', { type: 'file', accept: '.json,application/json' });
  const overwrite = h('input', { type: 'checkbox' });
  const result = h('p', {});
  const imp = h('button', { text: 'Import', onclick: (e) =>
    run(e.currentTarget, async () => {
      const f = file.files[0];
      if (!f) return toast('Choose the local-solar-directory.json file first.', true);
      let data;
      try {
        data = JSON.parse(await f.text());
      } catch {
        return toast('That file is not valid JSON.', true);
      }
      const r = await api('POST', '/api/admin/import-ts', { data, overwrite: overwrite.checked });
      result.className = 'ok';
      result.textContent = `Added ${r.added}, updated ${r.updated}, skipped ${r.skipped}.` + (r.errors?.length ? ' Problems: ' + r.errors.slice(0, 5).join('; ') : '');
      await loadOverview();
    }) });
  const excelNote = h('p', { class: 'muted small' });
  const excelInfo = o.excel
    ? 'Last written ' + fmtDate(o.excel.mtimeIso) + '.'
    : 'Not written yet - it is made when the server starts and every 6 hours.';
  excelNote.textContent =
    'All data (people, attendance, leaves, tour bills, leads, quotations) and this month\'s salary sheet are kept as Excel files in the folder "excel" inside the data folder' +
    (o.storage?.backupDir ? ' and in the backup folder' : '') +
    '. They are made when the server starts and every 6 hours. ' + excelInfo;
  const excelCard = h(
    'div',
    { class: 'card' },
    h('h3', { text: 'Excel files' }),
    excelNote,
    h('p', { class: 'small', text: 'Folder: ' + (o.storage?.dataDir || '') + '\\excel' }),
    h(
      'div',
      { class: 'row' },
      h('button', { class: 'primary', text: 'Make the Excel files now', onclick: (e) => run(e.currentTarget, async () => { const r = await api('POST', '/api/admin/export', {}); toast('Saved: ' + r.files.join(', ')); await refresh(); }) }),
      h('button', { text: 'Download all data (Excel)', onclick: (e) => run(e.currentTarget, () => downloadFile('/api/admin/export/data.xlsx', 'Solar Plant data.xlsx')) }),
    ),
  );

  const newEmail = h('input', { type: 'email', placeholder: 'name@company.com', value: o.adminEmail || '' });
  const curPw = h('input', { type: 'password', autocomplete: 'current-password', placeholder: 'Current password' });
  const newPw = h('input', { type: 'password', autocomplete: 'new-password', placeholder: 'New password (8+ characters)' });
  const newPw2 = h('input', { type: 'password', autocomplete: 'new-password', placeholder: 'New password again' });
  const accountCard = h(
    'div',
    { class: 'card' },
    h('h3', { text: 'Admin account' }),
    h('p', { class: 'muted small', text: o.adminEmail ? 'The admin signs in with this e-mail and the password, here and in the app (tap the logo 5 times on the login screen).' : 'No admin e-mail is set yet. Add it now: the admin login will then need the e-mail and the password.' }),
    h('div', { class: 'row' }, field('Admin e-mail', newEmail), h('button', { class: 'primary', text: 'Save e-mail', onclick: (e) => run(e.currentTarget, async () => { await api('PUT', '/api/admin/account', { email: newEmail.value }); toast('E-mail saved'); await refresh(); }) })),
    h('h3', { text: 'Change password' }),
    h('div', { class: 'grid' }, field('Current password', curPw), field('New password', newPw), field('Repeat new password', newPw2)),
    h('div', { class: 'row end' }, h('button', { text: 'Change password', onclick: (e) => run(e.currentTarget, async () => {
      if (newPw.value !== newPw2.value) return toast('The two new passwords are not the same.', true);
      await api('PUT', '/api/admin/account', { currentPassword: curPw.value, newPassword: newPw.value });
      curPw.value = newPw.value = newPw2.value = '';
      toast('Password changed');
    }) })),
  );

  root.append(
    h('h2', { text: 'Backup and import' }),
    excelCard,
    accountCard,
    h(
      'div',
      { class: 'card' },
      h('h3', { text: 'Snapshots' }),
      h('p', { class: 'muted small', text: 'The server also takes one automatically every day. Copy the backup folder to a pen drive or cloud drive now and then.' }),
      h('div', { class: 'row' }, snap),
      table(['Snapshot', 'Taken'], o.snapshots.map((s) => [s.name, fmtDate(s.createdAtIso)]), o.storage?.backupDir ? 'No snapshots yet.' : 'Set SOLAR_BACKUP_DIR in .env to keep snapshots on a second drive.'),
    ),
    h(
      'div',
      { class: 'card' },
      h('h3', { text: 'Import from the old TypeScript app' }),
      h('p', { class: 'muted small', text: 'Choose the old app\'s local-solar-directory.json. Customers and employees are added by mobile number. Old PIN codes and ticket codes are never copied - everyone now signs in with a Firebase SMS code.' }),
      h('div', { class: 'row' }, file, h('label', {}, overwrite, ' Replace people who already exist'), imp),
      result,
    ),
  );
}

// ---------- downloads ----------
async function downloadFile(path, fallbackName) {
  const res = await api('GET', path, undefined, { raw: true });
  const cd = res.headers.get('content-disposition') || '';
  const m = /filename="([^"]+)"/.exec(cd);
  const blob = await res.blob();
  const a = h('a', { href: URL.createObjectURL(blob), download: m ? m[1] : fallbackName });
  document.body.append(a);
  a.click();
  setTimeout(() => {
    URL.revokeObjectURL(a.href);
    a.remove();
  }, 1000);
}

// ---------- salary ----------
function viewSalary(root) {
  const month = h('input', { type: 'month', value: state.salaryMonth });
  const out = h('div', {});
  const num0 = (n) => Number(n || 0).toLocaleString('en-IN');
  const rs = (n) => 'Rs. ' + num0(n);

  const adjustDialog = (r, m) => {
    const dlg = h('dialog', {});
    const amount = h('input', { type: 'number', value: r.adjustment || '', placeholder: 'e.g. 1000 or -500' });
    const note = h('input', { type: 'text', maxlength: 120, value: r.adjustmentNote || '', placeholder: 'e.g. Diwali bonus, advance taken' });
    const save = h('button', { class: 'primary', text: 'Save' });
    save.addEventListener('click', () =>
      run(save, async () => {
        await api('PUT', '/api/admin/salary/adjust', { month: m, mobile: r.mobile, adjustment: Number(amount.value) || 0, note: note.value });
        dlg.close();
        await load();
      }),
    );
    dlg.append(
      h('h2', { text: 'Adjust ' + (r.name || r.mobile) + ' - ' + m }),
      h('p', { class: 'muted small', text: 'Add (plus) or take off (minus) an amount for this month only, for example a bonus, an advance or a correction. It is added to the net salary.' }),
      field('Amount (Rs.)', amount),
      field('Note', note),
      h('div', { class: 'row end' }, h('button', { text: 'Cancel', onclick: () => dlg.close() }), save),
    );
    dlg.addEventListener('close', () => dlg.remove());
    document.body.append(dlg);
    dlg.showModal();
  };

  async function load() {
    const m = month.value || state.salaryMonth;
    state.salaryMonth = m;
    out.replaceChildren(h('p', { class: 'muted', text: 'Loading...' }));
    const d = await api('GET', '/api/admin/salary?month=' + encodeURIComponent(m));
    const t = d.totals;
    const missing = d.rows.filter((r) => r.salaryMissing).length;
    const rows = d.rows.map((r) => [
      h('div', {}, r.name || r.mobile, h('div', { class: 'muted small', text: [r.employeeId, r.designation].filter(Boolean).join(' - ') })),
      r.salaryMissing ? pill('Not set', 'warn') : rs(r.monthlySalary),
      r.presentDays,
      r.paidLeaveDays,
      r.lopDays,
      r.halfDays,
      r.noRecordDays,
      r.deduction ? '- ' + rs(r.deduction) : '-',
      h('div', {}, r.adjustment ? (r.adjustment > 0 ? '+ ' : '- ') + rs(Math.abs(r.adjustment)) : '-', r.adjustmentNote ? h('div', { class: 'muted small', text: r.adjustmentNote }) : null),
      h('b', { text: rs(r.netSalary) }),
      r.tourToReimburse ? rs(r.tourToReimburse) : '-',
      h('b', { text: rs(r.totalToPay) }),
      h('button', { class: 'tiny', text: 'Adjust', onclick: () => adjustDialog(r, m) }),
    ]);
    rows.push([
      h('b', { text: 'Total' }), h('b', { text: rs(t.monthlySalary) }), '', '', '', '', '',
      h('b', { text: t.deduction ? '- ' + rs(t.deduction) : '-' }), h('b', { text: t.adjustment ? rs(t.adjustment) : '-' }),
      h('b', { text: rs(t.netSalary) }), h('b', { text: rs(t.tourToReimburse) }), h('b', { text: rs(t.totalToPay) }), '',
    ]);
    fill(
      out,
      missing ? h('p', { class: 'err small', text: missing + ' employee(s) have no monthly salary yet. Set it under People > Edit.' }) : null,
      table(
        ['Employee', 'Monthly salary', 'Present', 'Paid leave', 'Loss of pay', 'Half days', 'No record', 'Deduction', 'Adjustment', 'Net salary', 'Tour bills to pay', 'Total to pay', ''],
        rows,
        'No active employees.',
      ),
    );
  }

  month.addEventListener('change', () => run(null, load));
  root.append(
    h('h2', { text: 'Salary' }),
    h('p', { class: 'muted small', text: 'Only the admin sees salaries: they are never sent to the phones. Every calendar day is paid; each approved Loss of pay day (and half of each approved Half day) is taken off at monthly salary / days in the month. Casual, Sick and Earned leave are paid. Approved tour bills are added to the total. "No record" = Mon-Sat days up to today with no attendance and no approved leave: nothing is taken off for them, so check them yourself. Not included: PF, ESI, tax or other statutory deductions.' }),
    h(
      'div',
      { class: 'row' },
      field('Month', month),
      h('button', { class: 'primary', text: 'Download this month (Excel)', onclick: (e) => run(e.currentTarget, () => downloadFile('/api/admin/export/salary.xlsx?month=' + encodeURIComponent(month.value || state.salaryMonth), 'Salary.xlsx')) }),
    ),
    out,
  );
  run(null, load);
}


// ---------- lead documents ----------
/** Shows what a lead's documents are and lets the office download them. */
function showLeadDocs(lead) {
  const docs = Array.isArray(lead.docs) ? lead.docs : [];
  const list = h('div', {});
  if (!docs.length) list.append(h('p', { class: 'muted', text: 'No documents have been uploaded for this lead yet.' }));
  for (const d of docs) {
    list.append(
      h(
        'div',
        { class: 'row' },
        h('span', { class: 'grow', text: `${d.key} - ${d.name} (${Math.max(1, Math.round((d.size || 0) / 1024))} KB)` }),
        h('button', {
          class: 'tiny',
          text: 'Download',
          onclick: (e) => run(e.currentTarget, () => downloadFile(`/api/admin/lead-doc/${lead.ownerMobile}/${lead.id}/${d.id}`, d.name)),
        }),
      ),
    );
  }
  const dlg = h('dialog', {}, h('h3', { text: `${lead.name || 'Lead'} - ${lead.state || 'state not set'}` }), h('p', { class: 'muted small', text: `Employee: ${lead.ownerName}. Stored in the data folder under docs/${lead.ownerMobile}/${lead.id}.` }), list, h('div', { class: 'row end' }, h('button', { text: 'Close', onclick: () => dlg.close() })));
  dlg.addEventListener('close', () => dlg.remove());
  document.body.append(dlg);
  dlg.showModal();
}

function viewDocuments(root) {
  const editor = h('div', { class: 'card' });
  const leadsBox = h('div', {});
  let cfg = null;
  let rows = [];
  let current = '*';

  const stateLabel = (s) => (s === '*' ? 'All other states (default list)' : s) + (cfg.custom.includes(s) ? '  (changed)' : '');

  function drawRows(box) {
    box.replaceChildren(
      ...rows.map((r, i) =>
        h(
          'div',
          { class: 'row mb8' },
          h('div', { class: 'grow' }, h('input', { type: 'text', maxlength: 120, value: r.label, placeholder: 'Document name', oninput: (e) => (r.label = e.target.value) })),
          h(
            'div',
            {},
            h(
              'select',
              { onchange: (e) => (r.phase = e.target.value) },
              cfg.phases.map((ph) => h('option', { value: ph, text: ph, selected: ph === r.phase })),
            ),
          ),
          h('label', {}, h('input', { type: 'checkbox', checked: r.required, onchange: (e) => (r.required = e.target.checked) }), 'Needed'),
          h('label', {}, h('input', { type: 'checkbox', checked: r.multi, onchange: (e) => (r.multi = e.target.checked) }), 'Many files'),
          h('button', { class: 'tiny danger', text: 'Remove', onclick: () => { rows.splice(i, 1); drawRows(box); } }),
        ),
      ),
    );
  }

  function drawEditor() {
    const sel = h(
      'select',
      {
        onchange: (e) => {
          current = e.target.value;
          rows = cfg.lists[current].map((x) => ({ ...x }));
          drawEditor();
        },
      },
      ['*', ...cfg.states].map((s) => h('option', { value: s, text: stateLabel(s), selected: s === current })),
    );
    const box = h('div', {});
    drawRows(box);
    editor.replaceChildren(
      h('h3', { text: 'Documents needed for each state' }),
      h('p', { class: 'muted small', text: 'Employees see this list inside every lead of that state, in this order. "Needed" ones are counted in the progress bar. The built-in list already carries the electricity company (DISCOM) name of the main states.' }),
      field('State', sel),
      h('div', { class: 'mt10' }, box),
      h(
        'div',
        { class: 'row' },
        h('button', { text: 'Add a document', onclick: () => { rows.push({ key: '', label: '', phase: cfg.phases[0], required: true, multi: false }); drawRows(box); } }),
        h('button', {
          class: 'primary',
          text: 'Save list',
          onclick: (e) =>
            run(e.currentTarget, async () => {
              await api('PUT', '/api/admin/doc-lists', { state: current, items: rows });
              toast('Saved. Phones pick it up at their next sync.');
              await load();
            }),
        }),
        cfg.custom.includes(current)
          ? h('button', {
              class: 'danger',
              text: 'Go back to the built-in list',
              onclick: (e) =>
                run(e.currentTarget, async () => {
                  await api('DELETE', '/api/admin/doc-lists?state=' + encodeURIComponent(current));
                  toast('Built-in list restored.');
                  await load();
                }),
            })
          : null,
      ),
    );
  }

  async function load() {
    cfg = await api('GET', '/api/admin/doc-lists');
    rows = cfg.lists[current].map((x) => ({ ...x }));
    drawEditor();
  }

  async function loadLeads() {
    const r = await api('GET', '/api/admin/team/leads?limit=500');
    leadsBox.replaceChildren(
      table(
        ['Employee', 'Customer', 'State', 'Stage', 'Documents', ''],
        r.items.map((l) => [
          l.ownerName,
          l.name,
          l.state || '-',
          l.stage,
          String(Array.isArray(l.docs) ? l.docs.length : 0),
          h('button', { class: 'tiny', text: 'Open', onclick: () => showLeadDocs(l) }),
        ]),
        'No leads yet.',
      ),
    );
  }

  root.append(h('h2', { text: 'Lead documents' }), editor, h('h3', { text: 'Leads and their uploaded documents' }), leadsBox);
  run(null, load);
  run(null, loadLeads);
}


// ---------- shared inverter plants ----------
function viewPlants(root) {
  const box = h('div', {});
  async function load() {
    const r = await api('GET', '/api/admin/plants');
    box.replaceChildren(
      table(
        ['Plant', 'Make', 'Portal login', 'Added by', 'Updated', ''],
        r.plants.map((p) => [
          p.label || p.stationId || '-',
          p.brand,
          p.account + (p.hasPassword ? '' : ' (no password saved)'),
          p.addedByName ? `${p.addedByName} (${p.addedBy})` : p.addedBy,
          fmtDate(p.updatedMs),
          h('button', {
            class: 'tiny danger',
            text: 'Remove',
            onclick: (e) =>
              run(e.currentTarget, async () => {
                if (!confirm('Remove this plant for all managers? Their phones drop it at the next sync.')) return;
                await api('DELETE', '/api/admin/plants/' + encodeURIComponent(p.id));
                toast('Removed.');
                await load();
              }),
          }),
        ]),
        'No plants have been added yet. A manager adds a plant once in the app (Inverter tab) and every manager gets it.',
      ),
    );
  }
  root.append(
    h('h2', { text: 'Inverter plants' }),
    h('p', { class: 'muted small', text: 'Plants added by managers in the app. Managers and above get them on every sign-in and the app reads their live values in the background. Passwords are kept in the data folder and are never shown here.' }),
    box,
  );
  run(null, load);
}

// ---------- boot ----------
function tickClock() {
  $clock.textContent = new Date().toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
}
tickClock();
setInterval(tickClock, 30000);
start();
