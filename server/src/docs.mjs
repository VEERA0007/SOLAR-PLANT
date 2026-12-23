// Lead documents: the checklist of papers every solar job needs (it depends on the customer's state),
// and the checks on a file that a phone uploads into a lead.
import { cleanId, str } from './validate.mjs';

export const STATES = [
  'Andaman and Nicobar Islands', 'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chandigarh', 'Chhattisgarh',
  'Dadra and Nagar Haveli and Daman and Diu', 'Delhi', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jammu and Kashmir',
  'Jharkhand', 'Karnataka', 'Kerala', 'Ladakh', 'Lakshadweep', 'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram',
  'Nagaland', 'Odisha', 'Puducherry', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura', 'Uttar Pradesh',
  'Uttarakhand', 'West Bengal',
];

/** Steps of a job, from the first papers to the handover. */
export const PHASES = ['Customer papers', 'Quotation and order', 'Approvals', 'Installation', 'Commissioning and handover'];

const DISCOM = {
  Telangana: 'TGSPDCL / TGNPDCL',
  'Andhra Pradesh': 'APSPDCL / APEPDCL / APCPDCL',
  Karnataka: 'BESCOM / MESCOM / HESCOM / GESCOM / CESC',
  'Tamil Nadu': 'TNPDCL (TANGEDCO)',
  Kerala: 'KSEB',
  Maharashtra: 'MSEDCL',
  Gujarat: 'UGVCL / MGVCL / DGVCL / PGVCL',
  Rajasthan: 'JVVNL / AVVNL / JdVVNL',
  Odisha: 'TPCODL / TPNODL / TPSODL / TPWODL',
  'Madhya Pradesh': 'MP DISCOM',
  Delhi: 'BSES / TPDDL',
  Punjab: 'PSPCL',
  Haryana: 'UHBVN / DHBVN',
  'West Bengal': 'WBSEDCL',
  'Uttar Pradesh': 'UPPCL DISCOM',
};

export function discomName(state) {
  return DISCOM[state] || 'DISCOM';
}

const item = (key, label, phase, required = true, multi = false) => ({ key, label, phase, required, multi });

/** The built-in list for a state. The office can change it for any state in the admin console. */
export function defaultDocs(state = '') {
  const d = discomName(state);
  return [
    item('aadhaar', 'Aadhaar card (front and back)', PHASES[0]),
    item('pan', 'PAN card', PHASES[0]),
    item('photo', 'Customer passport-size photo', PHASES[0], false),
    item('elec_bill', 'Latest electricity bill', PHASES[0]),
    item('ownership', 'Property ownership proof (sale deed / house tax receipt)', PHASES[0]),
    item('bank', 'Bank passbook or cancelled cheque (for subsidy)', PHASES[0]),
    item('site_photos', 'Roof and site photos', PHASES[0], true, true),
    item('quotation', 'Quotation given to the customer (PDF)', PHASES[1], true, true),
    item('signed_order', 'Signed quotation / work order', PHASES[1]),
    item('advance', 'Advance payment receipt', PHASES[1]),
    item('survey', 'Site survey report', PHASES[1], false),
    item('layout', 'Roof layout / single-line diagram', PHASES[1], false),
    item('discom_app', `${d} application and acknowledgement`, PHASES[2]),
    item('discom_feasibility', `${d} technical feasibility approval`, PHASES[2]),
    item('subsidy_app', 'PM Surya Ghar portal application', PHASES[2]),
    item('net_meter_agreement', 'Net-metering agreement', PHASES[2]),
    item('noc', 'NOC from owner / society (if needed)', PHASES[2], false),
    item('install_photos', 'Installation photos (panels, inverter, earthing)', PHASES[3], true, true),
    item('serials', 'Panel and inverter serial numbers / warranty cards', PHASES[3]),
    item('invoice', 'Tax invoice', PHASES[3]),
    item('inspection', 'Inspection / test report', PHASES[4], false),
    item('net_meter_report', 'Net meter installation and commissioning report', PHASES[4]),
    item('commission_cert', 'Commissioning certificate', PHASES[4]),
    item('subsidy_claim', 'Subsidy claim / receipt', PHASES[4]),
    item('final_receipt', 'Final payment receipt', PHASES[4]),
    item('handover', 'Handover, O&M and warranty papers', PHASES[4], false),
  ];
}

/** Cleans a list typed in the admin console. Throws a plain message when it cannot be used. */
export function sanitizeDocItems(input) {
  if (!Array.isArray(input)) throw new Error('The document list must be a list.');
  const seen = new Set();
  const out = [];
  for (const raw of input.slice(0, 60)) {
    const label = str(raw?.label, 120);
    if (!label) continue;
    let key = cleanId(str(raw?.key, 40)) || label.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 40) || 'doc';
    let n = 2;
    const base = key;
    while (seen.has(key)) key = `${base}_${n++}`;
    seen.add(key);
    const phase = PHASES.includes(raw?.phase) ? raw.phase : PHASES[0];
    out.push({ key, label, phase, required: raw?.required !== false, multi: raw?.multi === true });
  }
  if (!out.length) throw new Error('Add at least one document.');
  // keep the steps of the job in order
  return out.map((it, i) => ({ it, i })).sort((a, b) => PHASES.indexOf(a.it.phase) - PHASES.indexOf(b.it.phase) || a.i - b.i).map((x) => x.it);
}

/** The list for every state (and '*' for a state that is not named). */
export function effectiveLists(dir) {
  const over = dir && dir.docLists && typeof dir.docLists === 'object' ? dir.docLists : {};
  const out = { '*': over['*'] || defaultDocs('') };
  for (const s of STATES) out[s] = over[s] || over['*'] || defaultDocs(s);
  return out;
}

export function cleanState(v) {
  const s = str(v, 60);
  return STATES.find((x) => x.toLowerCase() === s.toLowerCase()) || '';
}

const MAX_DOCS_PER_LEAD = 80;
const MAX_FILES_PER_ITEM = 12;
export { MAX_DOCS_PER_LEAD, MAX_FILES_PER_ITEM };

/** What a file really is, judged by its first bytes (the name only decides between Word and Excel). */
export function detectDocument(buf, fileName = '') {
  if (!buf || buf.length < 12) return null;
  const name = String(fileName).toLowerCase();
  if (buf.toString('latin1', 0, 5) === '%PDF-') return { mime: 'application/pdf', ext: 'pdf' };
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return { mime: 'image/jpeg', ext: 'jpg' };
  if (buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) return { mime: 'image/png', ext: 'png' };
  if (buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP') return { mime: 'image/webp', ext: 'webp' };
  if (buf[0] === 0x50 && buf[1] === 0x4b && buf[2] === 0x03 && buf[3] === 0x04) {
    if (name.endsWith('.docx')) return { mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', ext: 'docx' };
    if (name.endsWith('.xlsx')) return { mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', ext: 'xlsx' };
    return null;
  }
  if (buf[0] === 0xd0 && buf[1] === 0xcf && buf[2] === 0x11 && buf[3] === 0xe0) {
    if (name.endsWith('.doc')) return { mime: 'application/msword', ext: 'doc' };
    if (name.endsWith('.xls')) return { mime: 'application/vnd.ms-excel', ext: 'xls' };
  }
  return null;
}

/** A file name that is safe to show and to put in a download header. */
export function cleanFileName(v, ext) {
  let n = str(v, 120).replace(/[\\/:*?"<>|]+/g, '_').replace(/\.{2,}/g, '.');
  if (!n) n = 'document';
  if (!n.toLowerCase().endsWith('.' + ext)) n = n.replace(/\.[A-Za-z0-9]{1,5}$/, '') + '.' + ext;
  return n;
}

export const DOC_MIME = {
  pdf: 'application/pdf',
  jpg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  doc: 'application/msword',
  xls: 'application/vnd.ms-excel',
};
