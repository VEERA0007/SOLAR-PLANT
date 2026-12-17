import 'dart:math' as math;
import 'dart:typed_data';
import '../core/calc.dart';
import '../core/quotation.dart';

/// What goes on each page of a quotation, written once. The PDF, the Word file and the on-screen preview all draw
/// these blocks, so the three carry the same words in the same order and every fact is written in one place only.
///
/// The full quotation is 7 pages: the cover (see [coverOf]) and the 6 pages from [quotationPages], laid out like the
/// reference quotation (page 5 holds the energy generation charts and the payment terms). The short quotation of the
/// Quick Estimator is 5 pages: the cover, the proposal page, the price schedule, the scope and the closing page.

/// The one green used behind every heading, table head and highlight row (the green of the cover page).
const kQuoteGreen = 0x0E745C;

/// Space left and right of the text on the letterhead pages (pt). The energy page (page 5) uses [kEnergySideGap].
const double kQuoteSideGap = 42.5;
const double kEnergySideGap = 18;

sealed class QBlock {
  const QBlock();
}

/// The green banner on top of the first content page. [tagline] is the small yellow line above the title (may be empty).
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
  final bool bold;
  const QSub(this.text, {this.bold = true});
}

/// A paragraph. With [indent] it sits that far inside the text on both sides and is justified, like the reference;
/// with [firstLine] only its first line starts further right.
class QPara extends QBlock {
  final String text;
  final bool bold;
  final double indent, firstLine; // pt
  const QPara(this.text, {this.bold = false, this.indent = 0, this.firstLine = 0});
}

/// How a list item is marked: a green dot, a green dash, a green diamond or a black round bullet.
enum QBullet { dot, dash, diamond, disc }

/// Where the marker and the text of a list start, in points from the left edge of the text.
({double marker, double text}) bulletAt(QBullet style, int level) => switch (style) {
      QBullet.dot => level == 0 ? (marker: 18.0, text: 36.0) : (marker: 22.0, text: 40.0),
      QBullet.dash => (marker: 4.0, text: 12.5),
      QBullet.diamond => (marker: 22.0, text: 37.0),
      QBullet.disc => (marker: 5.5, text: 16.0),
    };

class QBullets extends QBlock {
  final List<String> items;
  final QBullet style;
  final int level;
  final double gap; // space between two items (pt)
  final double top; // extra space above the list (pt)
  const QBullets(this.items, {this.style = QBullet.dot, this.level = 0, this.gap = 1.7, this.top = 0});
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

/// A picture of the quotation (see [kQuoteImageAspect]), as wide as the text.
class QImage extends QBlock {
  final String name; // 'steps' or 'payment'
  const QImage(this.name);
}

/// The two pictures that are part of the reference quotation: the 5 steps to go solar, and the payment chevrons.
const Map<String, double> kQuoteImageAspect = {'steps': 1614 / 374, 'payment': 1567 / 226};
const Map<String, String> kQuoteImageAsset = {'steps': 'assets/images/quote-steps.jpg', 'payment': 'assets/images/quote-payment-steps.jpg'};

/// Text in the serif face of the energy page (Times). [left] moves the line to the right, in points.
class QSerif extends QBlock {
  final String text;
  final bool bold, green, bullet, center;
  final double size, left;
  const QSerif(this.text, {this.bold = false, this.green = false, this.bullet = false, this.center = false, this.size = 9.5, this.left = 0});
}

/// A block that sits [left] / [right] points inside the text (the price table, the charts).
class QInset extends QBlock {
  final double left, right;
  final QBlock child;
  const QInset(this.child, {this.left = 0, this.right = 0});
}

class QGap extends QBlock {
  final double pt;
  const QGap(this.pt);
}

/// One letterhead page: its blocks, and the space left and right of its text.
class QuotePage {
  final List<QBlock> blocks;
  final double sideGap;
  const QuotePage(this.blocks, {this.sideGap = kQuoteSideGap});
}

/// Every picture and font a quotation needs, as bytes (the PDF and Word writers do not touch the asset bundle).
class QuoteAssets {
  final Uint8List header, footer, cover, coverProposal, steps, payment, fontRegular, fontBold, serifRegular, serifBold;
  const QuoteAssets({
    required this.header,
    required this.footer,
    required this.cover,
    required this.coverProposal,
    required this.steps,
    required this.payment,
    required this.fontRegular,
    required this.fontBold,
    required this.serifRegular,
    required this.serifBold,
  });

  /// The cover of the full quotation says "DPR (Detailed Project Report)"; the short one says "PROPOSAL".
  Uint8List coverFor(bool short) => short ? coverProposal : cover;
  Uint8List imageNamed(String name) => name == 'steps' ? steps : payment;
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

// ---------------------------------------------------------------- the six pages

/// The pages after the cover, in the order of the reference quotation. With [short] (the Quick Estimator) only the
/// proposal page, the price schedule, the scope page and the closing page are returned: 4 pages, 5 with the cover.
/// The text is the reference text word for word; only the values (names, sizes, prices, dates, charts) change.
List<QuotePage> quotationPages(Quotation q, {bool short = false}) {
  final p = q.i;
  final yieldDay = p.yieldPerKwDay;
  final subsidy = q.subsidy > 0;
  final gstOn = p.gstOn;

  // ---- page 2: proposal details and about Gen Solar
  final page2 = QuotePage([
    // the short quotation is a PROPOSAL: no "25 years" line and no "Detailed Project Report"
    short ? const QBanner('', 'PROPOSAL') : const QBanner('25 YEARS OF GENESIS POWERONICS EXCELLENCE | SOLAR PV PROPOSAL', 'DETAILED PROJECT REPORT'),
    const QGap(14.5),
    const QHeading('PROPOSAL DETAILS'),
    QKv([
      ('Consumer category and phase', '${p.consumerCategory}, ${p.phaseType}'),
      if (p.usc.isNotEmpty) ('Service connection (USC) no.', p.usc),
      ('Estimated roof footprint', '~${groupIndian(q.roofSqFt)} sq. Ft'),
      ('Offer valid until', '${dayMonthYear(q.validUntil)} ($kQuoteValidityDays days from the date of issue)'),
    ]),
    const QGap(7),
    const QHeading('ABOUT GEN SOLAR - GO SOLAR. GO SMART. GO GEN SOLAR.'),
    const QSub('Go Solar. Go Smart. Go Gen Solar'),
    const QPara('At Gen Solar, we believe clean energy should be simple, affordable, and within everyone’s reach. Our mission is to make solar power not just a choice, but the smart choice for homes and businesses everywhere. Gen Solar is powered by the strong legacy of Genesis Poweronics, a trusted name in energy solutions for over 25 years.', indent: 15),
    const QSub('A Legacy of Power, A Vision for Change'),
    const QPara('For more than two decades, Genesis Poweronics has delivered reliable power solutions across India. Over time, the company expanded into IT, real estate, and wellness, always guided by innovation, quality, and trust. That deep expertise in energy naturally inspired the next big step: a cleaner, brighter future. This vision gave birth to Gen Solar, a Genesis Poweronics venture dedicated to making solar energy the way forward.', indent: 15),
    const QSub('Our Solar Solutions'),
    const QPara('We provide end-to-end solar energy systems, tailored to your needs:'),
    const QBullets(['Expert consultation and system design', 'Quality procurement and hassle-free installation', 'Reliable after-sales service and long-term support'], top: 1.8),
    const QSub('Every Project Is:'),
    const QBullets([
      'Built with Tier 1 global components for maximum efficiency and durability',
      'Managed by our in-house specialists to ensure accountability and excellence',
      'Backed by 24×7 customer support, giving you peace of mind for years to come',
    ], level: 1, top: 1.8),
    const QSub('Gen Solar The Value We Deliver'),
    const QPara('Choosing Gen Solar is not just about going green. It is also about creating a long-term financial asset. With our systems, you can:'),
    const QBullets(['Earn over 30% ROI annually', 'Break even in just 3 to 4 years', 'Keep saving for decades ahead'], level: 1, top: 1.8),
    const QPara('And with our flexible financing and zero-cost EMI options, solar becomes affordable from day one.'),
    const QSub('Gen Solar Smart Technology, Better Service'),
    const QPara('Our solar systems come with intelligent monitoring tools so you can track your energy generation, usage, and savings in real time. With the upcoming Gen Solar mobile app, you will have full control of your system anytime, anywhere. We are also backed by a pan-India service network, with issues typically resolved within 24 to 48 hours, because your peace of mind matters to us.', indent: 15),
    const QSub('Our Mission'),
    const QPara("To accelerate India's clean energy transition by delivering reliable, transparent, high-efficiency solar power systems backed by engineering integrity and lifetime support.", firstLine: 36),
    const QSub('Our Vision'),
    const QPara('To empower every Indian home, business and institution with energy independence through world-class solar technology, honest pricing and trusted 25-year performance.', firstLine: 36),
  ]);

  // ---- the price schedule (page 3 of the full quotation; the whole of page 3 of the short one)
  final priceHeading = const QHeading('COMMERCIAL PRICE SCHEDULE (INR)');
  final priceTable = QInset(
    QTable(
      const ['Description', 'Amount (INR)'],
      [
        ['System Size', '${trimNum(q.capacityKwp)} KW'],
        ['Basic system price (supply, installation and commissioning)', inr(q.basicCost)],
        if (gstOn) ['Composite GST (${trimNum(p.gstPercent)}%)', '+ ${inr(q.gstAmount)}'],
        [gstOn ? 'Total contract value (inclusive of GST)' : 'Total contract value (excluding GST)', inr(q.grossCost)],
        ['Less: PM Surya Ghar central subsidy (direct DBT to customer)', subsidy ? '- ${inr(q.subsidy)}' : 'Not Applicable'],
        ['EFFECTIVE NET CUSTOMER INVESTMENT', inr(q.netPayable)],
      ],
      const [5, 2],
      boldRows: {gstOn ? 3 : 2},
      barRow: gstOn ? 5 : 4,
      rightCols: const {1},
    ),
    left: 75,
    right: 75,
  );

  final taxText = !gstOn
      ? 'Taxes: GST is not included in this price. It is charged extra at the rate in force on the invoicing date (5% on 70% of the project value and 18% on 30% of the project value, about 8.9% in all). Any statutory revisions or new taxes/duties at the time of dispatch will be extra.'
      : ((p.gstPercent - 8.9).abs() < 0.001
          ? 'Taxes: GST will be charged as per applicable norms – 5% on 70% of the project value (inverter & panels) and 18% on 30% of the project value (other components/services), resulting in an effective rate of ~8.9%. Any statutory revisions or new taxes/duties at the time of dispatch will be extra.'
          : 'Taxes: GST will be charged as per applicable norms, at ${trimNum(p.gstPercent)}% of the project value. Any statutory revisions or new taxes/duties at the time of dispatch will be extra.');

  final page3 = QuotePage([
    const QGap(17),
    const QSub('STEPS TO GO SOLAR'),
    const QGap(10),
    const QImage('steps'),
    const QGap(27),
    priceHeading,
    priceTable,
    const QGap(3),
    const QSub('Important Pricing and PM Surya Ghar Subsidy Notes'),
    const QBullets([
      'PM Surya Ghar subsidy (residential DCR): Rs. 30,000 (1 kW), Rs. 60,000 (2 kW), Rs. 78,000 fixed (3 kW and above);\nRWA society: Rs. 18,000 per kW.',
      'The subsidy is credited directly to the customer bank account by DBT after the DISCOM commissioning inspection.',
    ], style: QBullet.dash, gap: 3.4),
    const QHeading('TERMS & CONDITIONS'),
    QBullets([
      taxText,
      "In the event of order cancellation 10% of order value shall be forfeited. No CASH transaction is allowed. If paid in CASH, the company shall not hold the responsibility for the non-credit of the amount in the company's account.",
      'Note: Purchase Order to be released on our Works Address: M/s. Genesis Poweronics India Pvt. Ltd., Plot No.21 & 22, Phase -IV, IDA, Jeedimetla, Hyderabad.',
    ], style: QBullet.diamond, gap: 0.8),
    const QPara('Bank Details: A/C Name: GENESIS POWERONICS INDIA PRIVATE LIMITED, Bank: SBI BANK A/c No: 35164436676, IFSC Code: SBIN0013270. Branch: CITY CENTER, BANJARAHILLS, HYDERABAD. GSTIN: 36AACCG6182G1ZK', indent: 5),
    const QGap(14),
    const QHeading('ANNEXURE A - SOLAR PV MODULES'),
    const QGap(4),
    QKv([
      ('Manufacturer / make', 'WAAREE'),
      ('Rated WP', '${p.panelWp} Wp ${p.moduleStandard} bifacial'),
      ('Quantity', '${p.panelCount}'),
      ('Product warranty', '12 years manufacturer warranty'),
      ('Performance warranty', '30 years linear output (<=2% in year 1, <0.45% per year thereafter)'),
    ]),
  ]);
  // the short quotation keeps only the price schedule of this page
  final page3Short = QuotePage([priceHeading, priceTable]);

  // ---- page 4: inverter, structure, bill of materials
  final page4 = QuotePage([
    const QHeading('ANNEXURE B - SOLAR INVERTER DETAILS'),
    QKv([
      ('Manufacturer / make', 'Polycab'),
      ('Quantity', '1 unit'),
      ('AC capacity rating', '${q.inverterKw} kW (${p.systemType})'),
      ('Phase', p.phaseType),
      ('Monitoring', 'Wi-Fi cloud monitoring app'),
      ('Warranty', '8 years standard manufacturer warranty'),
    ]),
    const QGap(34),
    const QHeading('ANNEXURE C - MODULE MOUNTING STRUCTURE (MMS)'),
    const QKv([
      ('Structure type', 'Flat roof - regular (6x8 south-north elevated)'),
      ('Orientation and tilt angle', 'True south facing, 15 degrees (site-adapted)'),
      ('Wind speed resistance', 'Up to 150 kmph'),
      ('Lower end clearance', '100 mm standard / 6 ft south - 8 ft north (elevated)'),
      ('Material', 'Hot-dip galvanized iron (HDGI) structure'),
      ('Structural warranty', '5 years warranty'),
    ]),
    const QGap(40),
    const QHeading('BILL OF MATERIALS (BOM) - BALANCE OF SYSTEM'),
    const QPara('The modules, the inverter and the mounting structure are described in Annexures A, B and C.'),
    QTable(
      const ['S.No', 'Component', 'Specification', 'Make', 'Qty'],
      [
        for (final b in q.bom) ['${b.slNo}', b.component, b.specification, b.make, b.qty],
      ],
      const [1, 3, 7, 2, 3.3],
    ),
  ]);

  // ---- page 5: energy generation, the two charts, payment terms (wider than the other pages, as in the reference)
  const chartIn = 10.0;
  final page5 = QuotePage([
    const QSerif('Estimated Energy Generation', green: true, size: 10),
    const QGap(5),
    const QSerif('Key Energy Generation Estimates', bold: true, left: 11),
    const QGap(5),
    const QSerif('The provided text gives the following estimates based on a generation factor:', left: 16),
    const QGap(3),
    QSerif('Average Daily Generation per KW: ≈${trimNum(yieldDay)} units (kWh)', bullet: true, left: 62),
    const QGap(3),
    QSerif('Average Monthly Generation per KW: ≈${trimNum(yieldDay * 30)} units (kWh)', bullet: true, left: 62),
    const QGap(4),
    QInset(
      QBars(
        'Month-wise electricity usage vs. estimated solar generation (kWh)',
        'Grid usage (kWh)',
        'Solar generation (kWh)',
        [for (final m in q.monthly) m.label],
        [for (final m in q.monthly) m.usageKwh],
        [for (final m in q.monthly) m.solarKwh],
        QBarScheme.usageSolar,
      ),
      left: chartIn,
      right: chartIn - 1,
    ),
    const QGap(12),
    QInset(
      QBars(
        'Year-wise solar generation vs. annual grid usage (years 1-25)',
        'Solar generation (kWh)',
        'Annual grid usage (kWh)',
        [for (final y in q.yearly) 'Y${y.year}'],
        [for (final y in q.yearly) y.solarKwh],
        [for (final y in q.yearly) y.usageKwh],
        QBarScheme.solarUsage,
      ),
      left: chartIn,
      right: chartIn - 1,
    ),
    const QGap(14),
    const QInset(QHeading('PAYMENT TERMS AND PROJECT EXECUTION TIMELINE'), left: chartIn, right: chartIn - 1),
    const QGap(5),
    const QInset(QImage('payment'), left: chartIn, right: chartIn - 1),
    const QGap(22),
    const QSerif('Note: Payments are to be made as per project milestones. Any additional civil or electrical work (if required) will be charged separately.', center: true, size: 8),
  ], sideGap: kEnergySideGap);

  // ---- page 6: scope of work, warranty
  final page6 = QuotePage([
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
    ], style: QBullet.dash, gap: 3.4),
    const QSub('B. Handled by Client'),
    const QBullets([
      'Providing clear, obstruction-free rooftop access, ladder / stairway entry and safe material storage during execution.',
      'Providing construction water and single / three-phase power supply on site during installation and testing.',
      'Ensuring rooftop structural soundness and completing any pre-existing civil waterproofing before MMS installation.',
      'Furnishing timely KYC, latest electricity bill (USC / service no.), ownership proof and bank details for the DISCOM and the PM Surya Ghar portal.',
      'Paying statutory DISCOM application, net-meter cost or load enhancement charges (where billed directly by the DISCOM to the consumer).',
      'Providing active home Wi-Fi / internet connectivity near the inverter location for continuous cloud monitoring.',
    ], style: QBullet.dash, gap: 3.4),
    const QGap(4),
    const QSub('TERMS & CONDITIONS'),
    const QSub('Warranty Details', bold: false),
    const QPara('Solar PV Modules:'),
    const QBullets([
      '5 years for material.',
      '10 years limited warranty of 90% power output.',
      '25 years limited linear performance warranty of 80% power output.',
    ], level: 1),
    const QBullets([
      "Inverter: 8 years manufacturer's warranty.",
      'BOM Materials: 1 year warranty.',
      'Workmanship: 2 years installation warranty by Gen Solar.',
      'Warranty begins from the date of commissioning.',
      'Damage due to misuse, poor maintenance, abnormal service, or unauthorized tampering.',
      'Electrical faults arising from local grid issues.',
      'Exposure to abnormal environmental conditions (acid rain, unprecedented heavy winds, floods, etc.).',
      'Provide site access and ensure readiness before project commencement.',
      'Carry out civil works if required (trenching, foundations, fencing, drainage, etc.).',
      'Provide internet connectivity at the inverter location for monitoring.',
      'Ensure regular cleaning of solar panels for optimum performance.',
      'Support with permits, approvals, and statutory clearances.',
    ], style: QBullet.disc, gap: 3.4),
  ]);

  // ---- page 7: the rest of the terms, site pictures, contact and signatures
  final who = p.preparedBy.trim().isEmpty ? 'Gen Solar sales team' : '${p.preparedBy.trim()}${p.preparedByRole.trim().isEmpty ? '' : ' (${p.preparedByRole.trim()})'}';
  final page7 = QuotePage([
    const QGap(46),
    const QInset(right: 35, QBullets([
      'Project commissioning dates may vary as per state-wise net-metering policy.',
      'Client shall provide Road Permit directly to the material vendor, if applicable.',
      'Gen Solar shall not be held responsible for delays caused by natural calamities, wars, strikes, embargoes, or any other unforeseeable events beyond its control.',
      'All information shared by Gen Solar during tendering or project execution is strictly confidential and may not be disclosed, reproduced, or circulated without written permission',
    ], style: QBullet.disc, gap: 3.4)),
    const QGap(14),
    const QSub('ADD SITE IMAGE BEFORE & AFTER', bold: false),
    const QGap(293),
    const QHeading('CONTACT AND NEXT STEPS'),
    QKv([
      ('Project representative', who),
      if (p.preparedByMobile.trim().isNotEmpty) ('Mobile number', phoneText(p.preparedByMobile)),
      ('Manufacturing works', 'Plot No. 21 & 22, Phase - IV, IDA, Jeedimetla, Hyderabad - 500055'),
    ]),
    const QGap(24),
    const QKv([
      ('For GENESIS POWERONICS INDIA PVT. LTD.', 'Authorized signatory - signature and stamp'),
      ('Client acceptance and approval', 'Signature and date: ______________________'),
    ], minRow: 44),
  ]);

  return short ? [page2, page3Short, page6, page7] : [page2, page3, page4, page5, page6, page7];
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
