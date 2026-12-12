import 'dart:math' as math;
import '../core/calc.dart';
import '../core/quotation.dart';

/// What goes on each page of a quotation, written once. The PDF and the Word file both draw these blocks, so
/// the two files carry the same words in the same order, and every fact is written in one place only.
///
/// A quotation is 6 pages: the cover (see [coverOf]) and the 5 pages from [quotationPages].

/// The one green used behind every heading, table head and highlight row (the green of the cover page).
const kQuoteGreen = 0x0E745C;

sealed class QBlock {
  const QBlock();
}

/// The dark banner on top of the first content page.
class QBanner extends QBlock {
  final String tagline, title;
  const QBanner(this.tagline, this.title);
}

/// A section heading: white text on a green bar.
class QHeading extends QBlock {
  final String text;
  const QHeading(this.text);
}

/// A green sub heading inside a section.
class QSub extends QBlock {
  final String text;
  const QSub(this.text);
}

class QPara extends QBlock {
  final String text;
  final bool bold;
  const QPara(this.text, {this.bold = false});
}

class QBullets extends QBlock {
  final List<String> items;
  const QBullets(this.items);
}

/// Label / value rows. [minRow] is the least row height in points (room to sign).
class QKv extends QBlock {
  final List<(String, String)> rows;
  final double minRow;
  const QKv(this.rows, {this.minRow = 0});
}

class QTable extends QBlock {
  final List<String> headers;
  final List<List<String>> rows;
  final List<double> shares;
  final Set<int> boldRows;
  final int? barRow; // a full green row (the net amount)
  final Set<int> rightCols;
  const QTable(this.headers, this.rows, this.shares, {this.boldRows = const {}, this.barRow, this.rightCols = const {}});
}

enum QBarScheme { usageSolar, solarUsage }

/// Two bars per label: [a] first, [b] second.
class QBars extends QBlock {
  final String title, aName, bName;
  final List<String> labels;
  final List<double> a, b;
  final QBarScheme scheme;
  const QBars(this.title, this.aName, this.bName, this.labels, this.a, this.b, this.scheme);
}

/// The steps to go solar as a designed strip: a numbered circle, a title and one line of detail for each step.
class QSteps extends QBlock {
  final List<(String, String)> steps;
  const QSteps(this.steps);
}

class QGap extends QBlock {
  final double pt;
  const QGap(this.pt);
}

// ---------------------------------------------------------------- cover page

/// The cover is a picture (assets/images/gensolar-cover.jpg, A4 shaped) with the project details written on it.
/// Positions are in pixels of that picture, which is 1238 pixels wide.
const double kCoverPx = 1238;
const double kCoverLabelX = 57, kCoverValueX = 275, kCoverValueW = 600;
const List<double> kCoverRowY = [1180, 1234, 1287, 1340];
const double kCoverAddressY = 1381;
const double kCoverDateX = 600, kCoverDateY = 1646, kCoverDateW = 590;

/// Courier is 0.6 em wide, so a value is shrunk to fit the box and cut with "..." only as a last resort.
({String text, double size}) coverFit(String s, {double width = 288, double maxSize = 12, double minSize = 8}) {
  var size = maxSize;
  if (s.length * 0.6 * size > width) size = width / (s.length * 0.6);
  if (size >= minSize) return (text: s, size: size);
  size = minSize;
  final keep = (width / (0.6 * size)).floor() - 3;
  return (text: '${s.substring(0, math.max(1, keep))}...', size: size);
}

class QuoteCover {
  final List<(String, String)> rows; // PROJECT NAME, PROJECT SIZE, CUSTOMER NAME, MOBILE NUMBER
  final String address, date;
  const QuoteCover(this.rows, this.address, this.date);
}

QuoteCover coverOf(Quotation q) {
  final p = q.i;
  String clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  String or(String s, String def) => clean(s).isEmpty ? def : clean(s);
  final address = or(p.sitePlace, '-');
  return QuoteCover(
    [
      ('PROJECT NAME', clean(q.title).toUpperCase()),
      ('PROJECT SIZE', '${trimNum(q.capacityKwp)} KW ${p.moduleStandard} ${p.systemType} ROOFTOP SOLAR'.toUpperCase()),
      ('CUSTOMER NAME', or(p.customerName, '-').toUpperCase()),
      ('MOBILE NUMBER', or(p.customerMobile, '-')),
    ],
    address.length > 130 ? '${address.substring(0, 127)}...' : address,
    'DATE: ${dashDate(q.issueDate)}',
  );
}

/// "9876543210" or "+919876543210" as "+91 98765 43210"; anything else as typed.
String phoneText(String raw) {
  final d = raw.replaceAll(RegExp(r'\D'), '');
  final ten = d.length == 12 && d.startsWith('91') ? d.substring(2) : (d.length == 10 ? d : '');
  return ten.isEmpty ? raw.trim() : '+91 ${ten.substring(0, 5)} ${ten.substring(5)}';
}

// ---------------------------------------------------------------- the five pages

String _perKwh(double v) => groupIndian(v.round());

/// The 5 pages after the cover, in the order of the reference quotation. Each fact appears once: the project
/// name, size, customer and date are on the cover; the price and the net amount in the price schedule;
/// savings in the summary; warranties in the annexures; terms in one list; the company address in the letterhead.
List<List<QBlock>> quotationPages(Quotation q) {
  final p = q.i;
  final yieldDay = p.yieldPerKwDay;
  final gstSplit = (p.gstPercent - 8.9).abs() < 0.001 ? ' - 5% on 70% + 18% on 30%' : '';
  final subsidy = q.subsidy > 0;
  final gstOn = p.gstOn;

  // ---- page 2: proposal details, savings, about
  final page2 = <QBlock>[
    const QBanner('25 YEARS OF GENESIS POWERONICS EXCELLENCE  |  SOLAR PV PROPOSAL', 'TECHNO-COMMERCIAL PROPOSAL'),
    const QGap(8),
    const QHeading('PROPOSAL DETAILS'),
    QKv([
      ('Consumer category and phase', '${p.consumerCategory}, ${p.phaseType}'),
      if (p.usc.isNotEmpty) ('Service connection (USC) no.', p.usc),
      ('Estimated roof footprint', '~${groupIndian(q.roofSqFt)} sq.ft'),
      ('Offer valid until', '${dayMonthYear(q.validUntil)} ($kQuoteValidityDays days from the date of issue)'),
    ]),
    const QGap(8),
    const QHeading('EXECUTIVE SAVINGS SUMMARY'),
    QKv([
      ('Estimated monthly savings', '${inr(q.monthlySavings)} per month'),
      ('Estimated payback', q.payback == null ? '-' : '${fmt1(q.payback!)} years'),
      ('25-year savings', inr(q.est.lifetimeSaving)),
    ]),
    const QGap(8),
    const QHeading('ABOUT GEN SOLAR - GO SOLAR. GO SMART. GO GEN SOLAR.'),
    const QSub('A Legacy of Power, A Vision for Change'),
    const QPara('Gen Solar is the flagship renewable energy division of Genesis Poweronics India Private Limited - an engineering powerhouse with over 25 years of leadership in reliable power electronics and 15,000+ successful installations across India.'),
    const QSub('Our Solar Solutions'),
    const QBullets([
      'Residential Rooftop Solar (On-Grid, Hybrid and Off-Grid) tailored for PM Surya Ghar Muft Bijli Yojana.',
      'Commercial and Industrial Solar Plants engineered for high IRR and rapid 3-4 year payback.',
      'Group Housing Societies and Institutional Solar with MNRE RWA subsidy guidance.',
    ]),
    const QSub('Every Gen Solar Project Is'),
    const QBullets([
      'Engineered to MNRE, IEC and DISCOM standards.',
      'Executed turnkey from design and net-metering to subsidy claim filing and ongoing O&M.',
    ]),
    const QSub('The Value We Deliver'),
    const QBullets([
      'Transparent 25-year ROI projections and an itemized Bill of Materials with zero hidden costs.',
      'Dedicated bank loan and JanSamarth / PM Surya Ghar documentation support.',
      'In-house manufacturing works and local O&M service engineers in Hyderabad.',
    ]),
  ];

  // ---- page 3: mission, price, terms, modules
  final page3 = <QBlock>[
    const QHeading('MISSION, VISION AND STEPS TO GO SOLAR'),
    const QPara("Our Mission: To accelerate India's clean energy transition by delivering reliable, transparent, high-efficiency solar power systems backed by engineering integrity and lifetime support."),
    const QPara("Our Vision: To empower every Indian home, business and institution with energy independence through world-class solar technology, honest pricing and trusted 25-year performance."),
    const QSub('5 Steps to Go Solar'),
    const QSteps([
      ('Instant Estimate', 'Site survey, then size, cost and savings worked out for you'),
      ('Confirm Order', 'Accept the proposal and place the order'),
      ('Approve Proposal and DISCOM', 'Design sign-off, DISCOM feasibility and net-metering application'),
      ('Track Installation', 'Material dispatch, installation and commissioning, step by step'),
      ('Monitor Live Performance', 'Live generation and O&M alerts in the Gen Solar app'),
    ]),
    const QGap(6),
    const QHeading('COMMERCIAL PRICE SCHEDULE (INR)'),
    QTable(
      const ['Description', 'Amount (INR)'],
      [
        ['Basic system price (supply, installation and commissioning)', inr(q.basicCost)],
        if (gstOn) ['Composite GST (${trimNum(p.gstPercent)}%$gstSplit)', '+ ${inr(q.gstAmount)}'],
        [gstOn ? 'Total contract value (inclusive of GST)' : 'Total contract value (excluding GST)', inr(q.grossCost)],
        ['Less: PM Surya Ghar central subsidy (direct DBT to customer)', subsidy ? '- ${inr(q.subsidy)}' : 'Not Applicable'],
        ['EFFECTIVE NET CUSTOMER INVESTMENT', inr(q.netPayable)],
      ],
      const [5, 2],
      boldRows: {gstOn ? 2 : 1},
      barRow: gstOn ? 4 : 3,
      rightCols: const {1},
    ),
    const QGap(4),
    const QSub('Important Pricing and PM Surya Ghar Subsidy Notes'),
    QBullets([
      if (!gstOn) 'GST is not included in this price. It is charged extra at the rate in force on the invoicing date.',
      'PM Surya Ghar subsidy (residential DCR): Rs. 30,000 (1 kW), Rs. 60,000 (2 kW), Rs. 78,000 fixed (3 kW and above); RWA society: Rs. 18,000 per kW.',
      'The subsidy is credited directly to the customer bank account by DBT after the DISCOM commissioning inspection.',
    ]),
    const QGap(4),
    const QHeading('COMMERCIAL TERMS, BANK DETAILS AND CONDITIONS'),
    const QBullets([
      'Strictly no cash payments: remit by NEFT / RTGS / IMPS / cheque favouring GENESIS POWERONICS INDIA PRIVATE LIMITED.',
      'Order cancellation: 10% of the order value is forfeited if the order is cancelled after engineering sign-off or dispatch initiation.',
      'Statutory tax revisions by the Government of India apply as prevailing on the invoicing date.',
      'Installation workmanship: 1-year comprehensive installation and commissioning workmanship guarantee by Genesis Poweronics India Pvt. Ltd. Warranties of the modules, inverter and structure are in Annexures A, B and C.',
      'Force majeure and jurisdiction: delivery timelines exclude force majeure or DISCOM policy delays. All disputes are subject to Hyderabad, Telangana jurisdiction.',
    ]),
    const QGap(4),
    const QHeading('ANNEXURE A - SOLAR PV MODULES'),
    QKv([
      ('Manufacturer / make', 'PREMIER / WAAREE (Tier-1 MNRE ALMM approved)'),
      ('Quantity and rating', '${p.panelCount} panels x ${p.panelWp} Wp ${p.moduleStandard} bifacial'),
      ('Product warranty', '12 years manufacturer warranty'),
      ('Performance warranty', '30 years linear output (<=2% in year 1, <0.45% per year thereafter)'),
    ]),
  ];

  // ---- page 4: inverter, structure, bill of materials
  final page4 = <QBlock>[
    const QHeading('ANNEXURE B - SOLAR INVERTER DETAILS'),
    QKv([
      ('Manufacturer / make', 'Polycab'),
      ('Quantity', '1 unit'),
      ('AC capacity rating', '${q.inverterKw} kW (${p.systemType})'),
      ('Phase', p.phaseType),
      ('Monitoring', 'Wi-Fi / 4G live cloud monitoring app'),
      ('Warranty', '8 years standard manufacturer warranty'),
    ]),
    const QGap(8),
    const QHeading('ANNEXURE C - MODULE MOUNTING STRUCTURE (MMS)'),
    const QKv([
      ('Structure type', 'Flat roof - regular (6x8 south-north elevated)'),
      ('Orientation and tilt angle', 'True south facing, 15 degrees (site-adapted)'),
      ('Wind speed resistance', 'Up to 150 kmph'),
      ('Lower end clearance', '100 mm standard / 6 ft south - 8 ft north (elevated)'),
      ('Material', 'Hot-dip galvanized iron (HDGI) structure'),
      ('Structural warranty', '5 years warranty'),
    ]),
    const QGap(8),
    const QHeading('BILL OF MATERIALS (BOM) - BALANCE OF SYSTEM'),
    const QPara('The modules, the inverter and the mounting structure are described in Annexures A, B and C.'),
    QTable(
      const ['S.No', 'Component', 'Specification', 'Make', 'Qty'],
      [
        for (final b in q.bom) ['${b.slNo}', b.component, b.specification, b.make, b.qty],
      ],
      const [1, 3, 7, 2, 3.3],
    ),
  ];

  // ---- page 5: energy, charts, payment
  final page5 = <QBlock>[
    const QHeading('ESTIMATED ENERGY GENERATION AND CHARTS'),
    QKv([
      ('Benchmark generation', '~${trimNum(yieldDay)} units / kW / day (~${trimNum(yieldDay * 30)} units / kW / month)'),
      ('Site yield (daily / monthly)', '${trimNum(double.parse(q.dailyGen.toStringAsFixed(1)))} kWh / day  |  ${_perKwh(q.monthlyGen)} kWh / month'),
      ('Estimated annual output', '${_perKwh(q.annualGen)} kWh / year'),
    ]),
    const QGap(8),
    QBars(
      'Month-wise electricity usage vs. estimated solar generation (kWh)',
      'Grid usage (kWh)',
      'Solar generation (kWh)',
      [for (final m in q.monthly) m.label],
      [for (final m in q.monthly) m.usageKwh],
      [for (final m in q.monthly) m.solarKwh],
      QBarScheme.usageSolar,
    ),
    const QGap(10),
    QBars(
      'Year-wise solar generation vs. annual grid usage (years 1-25)',
      'Solar generation (kWh)',
      'Annual grid usage (kWh)',
      [for (final y in q.yearly) 'Y${y.year}'],
      [for (final y in q.yearly) y.solarKwh],
      [for (final y in q.yearly) y.usageKwh],
      QBarScheme.solarUsage,
    ),
    const QGap(10),
    const QHeading('PAYMENT TERMS AND PROJECT EXECUTION TIMELINE'),
    QKv([
      for (final s in q.stages) ('${s.stage} - ${s.pct}%', '${inr(s.amount)} - ${s.description.toLowerCase()}'),
      ('Execution timeline', '15 to 21 working days from order confirmation, subject to DISCOM approvals'),
    ]),
  ];

  // ---- page 6: scope, contact, signatures
  final who = p.preparedBy.trim().isEmpty ? 'Gen Solar sales team' : '${p.preparedBy.trim()}${p.preparedByRole.trim().isEmpty ? '' : ' (${p.preparedByRole.trim()})'}';
  final page6 = <QBlock>[
    const QHeading('SCOPE OF WORK'),
    const QSub('A. Handled by Gen Solar (Turnkey EPC)'),
    const QBullets([
      'Detailed site survey, rooftop shadow assessment and south-facing solar PV engineering design.',
      'Supply of the modules, inverter, mounting structure and balance of system listed in Annexures A to C and the BOM, with serial warranty certificates.',
      'Design, fabrication and installation of the hot-dip galvanized (HDGI) module mounting structure.',
      'Complete DC and AC electrical balance-of-system installation and wiring.',
      'Dedicated earthing pits (AC, DC and lightning) and ESE / multi-spike lightning arrestor installation.',
      'End-to-end DISCOM feasibility approval, CEIG (if applicable) and bi-directional net metering liaison.',
      'Testing, commissioning, synchronization with the utility grid and mobile monitoring app handover.',
      'PM Surya Ghar Muft Bijli Yojana National Portal registration, inspection upload and subsidy claim filing (for eligible DCR systems).',
      'Post-commissioning user orientation, as-built documentation and scheduled O&M support.',
    ]),
    const QSub('B. Handled by Client'),
    const QBullets([
      'Providing clear, obstruction-free rooftop access, ladder / stairway entry and safe material storage during execution.',
      'Providing construction water and single / three-phase power supply on site during installation and testing.',
      'Ensuring rooftop structural soundness and completing any pre-existing civil waterproofing before MMS installation.',
      'Furnishing timely KYC, latest electricity bill (USC / service no.), ownership proof and bank details for the DISCOM and the PM Surya Ghar portal.',
      'Paying statutory DISCOM application, net-meter cost or load enhancement charges (where billed directly by the DISCOM to the consumer).',
      'Providing active home Wi-Fi / internet connectivity near the inverter location for continuous cloud monitoring.',
    ]),
    const QGap(4),
    const QHeading('CONTACT AND NEXT STEPS'),
    QKv([
      ('Project representative', who),
      if (p.preparedByMobile.trim().isNotEmpty) ('Mobile number', phoneText(p.preparedByMobile)),
      ('Manufacturing works', 'Plot No. 21 & 22, Phase - IV, IDA, Jeedimetla, Hyderabad - 500055'),
    ]),
    const QGap(10),
    const QKv([
      ('For GENESIS POWERONICS INDIA PVT. LTD.', 'Authorized signatory - signature and stamp'),
      ('Client acceptance and approval', 'Signature and date: ______________________'),
    ], minRow: 40),
  ];

  return [page2, page3, page4, page5, page6];
}

/// Axis for a bar chart: four equal steps with round numbers, the top at least [max].
({double top, double step}) chartAxis(double max) {
  if (max <= 0) return (top: 4, step: 1);
  final raw = max / 4;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final n = raw / mag;
  const nice = [1.0, 1.2, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0];
  final pick = nice.firstWhere((x) => x >= n - 1e-9, orElse: () => 10);
  final step = pick * mag;
  return (top: step * 4, step: step);
}
