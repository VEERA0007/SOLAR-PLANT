import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/core/attendance_logic.dart';
import 'package:solar_plant/core/calc.dart';
import 'package:solar_plant/core/quotation.dart';
import 'package:solar_plant/export/quotation_content.dart';
import 'package:solar_plant/export/quotation_share.dart';

Quotation _quote({String name = 'Ravi Kumar', String mobile = '9876543210', String place = 'Kukatpally, Hyderabad', String title = '', bool gstOn = true}) {
  final e = EstimateInput(mode: 'bill', monthlyBill: 4000, tariff: 7.5, yieldPerKwDay: 4.3, dcr: true, subsidy: true);
  final first = calculate(e);
  e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid');
  final r = calculate(e);
  final input = quotationFromEstimate(
    e: e,
    r: r,
    quoteNumber: 'GS-TEST-001',
    customerName: name,
    customerMobile: mobile,
    sitePlace: place,
    plantTitle: title,
    gstOn: gstOn,
    preparedBy: 'Solar Manager',
    preparedByMobile: '9533334645',
  );
  return Quotation.build(input);
}

void _words(QBlock x, StringBuffer b) {
  if (x is QBanner) {
    b.writeln('${x.tagline} ${x.title}');
  } else if (x is QHeading) {
    b.writeln(x.text);
  } else if (x is QSub) {
    b.writeln(x.text);
  } else if (x is QPara) {
    b.writeln(x.text);
  } else if (x is QSerif) {
    b.writeln(x.text);
  } else if (x is QBullets) {
    b.writeln(x.items.join('\n'));
  } else if (x is QKv) {
    for (final r in x.rows) {
      b.writeln('${r.$1} ${r.$2}');
    }
  } else if (x is QTable) {
    b.writeln(x.headers.join(' '));
    for (final r in x.rows) {
      b.writeln(r.join(' '));
    }
  } else if (x is QBars) {
    b.writeln('${x.title} ${x.aName} ${x.bName}');
  } else if (x is QInset) {
    _words(x.child, b);
  }
}

/// All the words on the pages after the cover.
String _pagesText(Quotation q, {bool short = false}) {
  final b = StringBuffer();
  for (final page in quotationPages(q, short: short)) {
    for (final x in page.blocks) {
      _words(x, b);
    }
  }
  return b.toString();
}

/// The headings of the pages after the cover, page by page.
List<List<String>> _headings(Quotation q, {bool short = false}) => [
      for (final page in quotationPages(q, short: short))
        [
          for (final x in page.blocks)
            if (x is QHeading) x.text else if (x is QInset && x.child is QHeading) (x.child as QHeading).text,
        ],
    ];

int _pdfPages(Uint8List pdf) => RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(String.fromCharCodes(pdf)).length;

String _docXml(List<int> docx) => utf8.decode(ZipDecoder().decodeBytes(docx).files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>);

int _count(String text, Pattern p) => p.allMatches(text).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('one quotation engine', () {
    final e = EstimateInput(mode: 'bill', monthlyBill: 4000, tariff: 7.5, yieldPerKwDay: 4.3, dcr: true, subsidy: true);
    final first = calculate(e);
    e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid');
    final r = calculate(e);
    final q = _quote();

    test('capacity, panels and generation equal the Estimator numbers', () {
      expect(q.capacityKwp, closeTo(r.kw, 0.01));
      expect(q.est.panels, r.panels);
      expect(q.annualGen, closeTo(r.gen1, 1));
    });
    test('gross cost is the Estimator cost, net payable is gross minus subsidy', () {
      expect(q.grossCost, closeTo(r.cost, r.cost * 0.005));
      expect(q.netPayable, closeTo((q.grossCost - q.subsidy).clamp(0, double.infinity), 1));
    });
    test('12 months, 25 years, payment milestones 10 / 85 / 5 add up to 100 %', () {
      expect(q.monthly.length, 12);
      expect(q.yearly.length, 25);
      expect(q.stages.map((s) => s.pct).toList(), [10, 85, 5]);
      expect(q.stages.fold<int>(0, (a, s) => a + s.pct), 100);
      // the customer pays the gross amount in stages; the central subsidy is credited to the customer later
      expect(q.stages.fold<double>(0, (a, s) => a + s.amount), closeTo(q.grossCost, 5));
    });
    test('bill of materials is the 14 balance-of-system items, filled and numbered', () {
      expect(q.bom.length, 14);
      expect(q.bom.first.component, 'ACDB');
      expect(q.bom.last.component, 'Hardware');
      for (var i = 0; i < q.bom.length; i++) {
        expect(q.bom[i].slNo, i + 1);
        expect(q.bom[i].component, isNotEmpty);
      }
    });
    test('the project name follows the customer unless one is typed', () {
      expect(q.title, 'Ravi Kumar Solar Power Plant');
      expect(_quote(name: 'Pothulapati Ramalingeshwara Sharma').title, 'Sharma Solar Power Plant');
      expect(_quote(title: 'Ravi Residence 5 kW').title, 'Ravi Residence 5 kW');
      expect(_quote(name: '').title, contains('Rooftop Solar Plant')); // no customer yet: the size based name
    });
    test('the cover carries the project, size, customer, mobile, address and date', () {
      final c = coverOf(q);
      expect(c.rows.map((r) => r.$1).toList(), ['PROJECT NAME', 'PROJECT SIZE', 'CUSTOMER NAME', 'MOBILE NUMBER']);
      expect(c.rows[0].$2, 'RAVI KUMAR SOLAR POWER PLANT');
      expect(c.rows[1].$2, contains('KW DCR ON-GRID ROOFTOP SOLAR'));
      expect(c.rows[2].$2, 'RAVI KUMAR');
      expect(c.rows[3].$2, '9876543210');
      expect(c.address, 'Kukatpally, Hyderabad');
      expect(c.date, matches(RegExp(r'^DATE: \d{2}-\d{2}-\d{4}$')));
    });
    test('long cover text is shrunk to fit the box, then cut', () {
      final short = coverFit(': SHORT');
      expect(short.size, 12);
      final mid = coverFit(': ${'A' * 40}');
      expect(mid.size, lessThan(12));
      expect(mid.size, greaterThanOrEqualTo(8));
      final huge = coverFit(': ${'B' * 200}');
      expect(huge.size, 8);
      expect(huge.text.endsWith('...'), true);
      expect(huge.text.length * 0.6 * huge.size, lessThanOrEqualTo(288.001));
    });
    test('every fact is written once: nothing from the cover or the price is repeated on the other pages', () {
      final text = _pagesText(q);
      // the cover owns the customer, place, mobile and project name
      expect(text, isNot(contains('Ravi Kumar')));
      expect(text, isNot(contains('Kukatpally')));
      expect(text, isNot(contains('9876543210')));
      // validity, cancellation, GST split, warranties, the 150 kmph rating and the works address: once each
      expect(_count(text, RegExp(r'21 days')), 1);
      expect(_count(text, 'order cancellation'), 1);
      expect(_count(text, 'forfeited'), 1);
      expect(_count(text, '5% on 70%'), 1);
      expect(_count(text, '12 years manufacturer warranty'), 1);
      expect(_count(text, '8 years standard manufacturer warranty'), 1);
      expect(_count(text, '150 kmph'), 1);
      expect(_count(text, 'Jeedimetla'), 2); // the purchase order address and the contact block, as in the reference
      expect(_count(text, 'Madhura Nagar'), 0); // the letterhead footer already prints the office address
      // the net amount is in the price schedule only
      expect(_count(text, inr(q.netPayable)), 1);
      expect(_count(text, 'PM Surya Ghar subsidy'), lessThanOrEqualTo(2));
    });
    test('a commercial connection gets no subsidy', () {
      final e = EstimateInput(mode: 'bill', monthlyBill: 40000, tariff: 9, yieldPerKwDay: 4.3, dcr: true, subsidy: true, category: 'commercial');
      final first = calculate(e);
      e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid');
      final c = Quotation.build(quotationFromEstimate(e: e, r: calculate(e), customerName: 'Jagan', consumerCategory: 'Industrial'));
      expect(c.i.consumerCategory, 'Industrial');
      expect(c.subsidy, 0);
      expect(c.netPayable, closeTo(c.grossCost, 1));
      final text = _pagesText(c);
      expect(text, contains('Not Applicable'));
      expect(text, contains('Industrial'));
    });
    test('the contact is the employee who made the quotation', () {
      final text = _pagesText(q);
      expect(text, contains('Solar Manager'));
      expect(text, contains('+91 95333 34645'));
      expect(text, isNot(contains('contact@gensolar.in'))); // the letterhead already has the company e-mail
    });
    test('the date, the validity date and the roof area follow the quotation', () {
      final i = q.i.copy()..dateLabel = '07 Dec 2026';
      final d = Quotation.build(i);
      expect(dashDate(d.issueDate), '07-12-2026');
      expect(dayMonthYear(d.validUntil), '28 Dec 2026');
      expect(d.roofSqFt % 5, 0);
      expect(d.roofSqFt, closeTo(d.capacityKwp * kRoofSqFtPerKwp, 3));
    });
    test('file name uses quote number, customer and size', () {
      expect(q.fileBase, startsWith('GS-TEST-001_Ravi_Kumar_'));
      expect(q.fileBase, endsWith('kW'));
    });
  });

  group('files', () {
    test('the PDF is exactly 7 pages, and the Word file is a valid docx with the same words', () async {
      final q = _quote();
      final pdf = await quotationPdfBytes(q);
      expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
      expect(pdf.length, greaterThan(100000)); // the cover picture is in it
      expect(_pdfPages(pdf), 7, reason: 'cover + 6 pages');
      final docx = await quotationDocxBytes(q);
      final zip = ZipDecoder().decodeBytes(docx);
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['[Content_Types].xml', 'word/document.xml', 'word/media/cover.jpg', 'word/media/letterhead-header.png', 'word/media/quote-steps.jpg', 'word/media/quote-payment-steps.jpg']));
      final doc = utf8.decode(zip.files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>);
      // the cover details are written on the picture
      expect(doc, contains('RAVI KUMAR SOLAR POWER PLANT'));
      expect(doc, contains('Kukatpally, Hyderabad'));
      expect(doc, contains('PROJECT NAME'));
      // the cover is a section of its own; only one page break per page after it
      expect(_count(doc, '<w:sectPr>'), 2);
      expect(_count(doc, '<w:br w:type="page"/>'), 5);
      // the same numbers as the quotation object
      expect(doc, contains(inr(q.netPayable)));
      // year-wise chart sits below the month-wise chart
      expect(doc.indexOf('Year-wise'), greaterThan(doc.indexOf('Month-wise')));
      expect(doc, contains('Y25'));
      expect(doc, isNot(contains('contact@gensolar.in')));

      // keep samples so the CI job can render them and attach the pictures
      final dir = Directory('quote_samples')..createSync(recursive: true);
      File('${dir.path}/quotation.pdf').writeAsBytesSync(pdf);
      File('${dir.path}/quotation.docx').writeAsBytesSync(Uint8List.fromList(docx));
      File('${dir.path}/proposal.pdf').writeAsBytesSync(await quotationPdfBytes(q, short: true));
      File('${dir.path}/proposal.docx').writeAsBytesSync(await quotationDocxBytes(q, short: true));
    });

    test('a long name, title and address still make 7 pages', () async {
      final q = _quote(
        name: 'Pothulapati Ramalingeshwara Venkata Sharma and Sons Traders',
        place: 'Flat No. 402, Sri Sai Residency, Road No. 12, Banjara Hills, Near City Center Mall, Hyderabad, Telangana 500034',
        title: 'Sri Sai Residency Common Area Rooftop Solar Power Plant Phase Two',
      );
      expect(_pdfPages(await quotationPdfBytes(q)), 7);
      expect(_pdfPages(await quotationPdfBytes(q, short: true)), 5);
    });

    test('a quotation without customer details still builds', () async {
      final q = _quote(name: '', mobile: '', place: '');
      expect((await quotationPdfBytes(q)).length, greaterThan(10000));
      expect((await quotationDocxBytes(q)).length, greaterThan(5000));
    });
  });

  group('GST switch, green headings and the pictures', () {
    test('GST on: the price schedule has the GST row and the total is inclusive of GST', () {
      final q = _quote();
      expect(q.i.gstOn, true);
      expect(q.gstAmount, greaterThan(0));
      final text = _pagesText(q);
      expect(text, contains('Composite GST (8.9%'));
      expect(text, contains('inclusive of GST'));
      expect(text, isNot(contains('GST is not included')));
    });

    test('GST on: the GST is inside the rate per kW (size x rate is the total), never added on top', () {
      final on = _quote();
      expect(on.grossCost, (on.capacityKwp * on.i.ratePerKw).roundToDouble());
      expect(on.basicCost + on.gstAmount, on.grossCost);
      expect(on.basicCost, (on.grossCost / 1.089).roundToDouble());
      expect(on.basicCost, lessThan(on.grossCost));
    });

    test('the rate per kW does not move with the switch: only the GST line goes', () {
      final on = _quote();
      final off = _quote(gstOn: false);
      expect(off.i.ratePerKw, on.i.ratePerKw);
      expect(off.grossCost, on.grossCost, reason: 'the per-kW price is fixed, so the total is the same');
      expect(off.netPayable, on.netPayable);
    });

    test('a quotation saved before the change keeps its total when it is opened again', () {
      // the old record held the rate without GST (55,000 + 8.9% = 59,895 per kW)
      final old = QuotationInput.fromJson({'ratePerKw': 55000.0, 'gstPercent': 8.9, 'gstOn': true, 'panelWp': 540, 'panelCount': 10});
      expect(old.ratePerKw, closeTo(59895, 0.01));
      final again = QuotationInput.fromJson(old.toJson());
      expect(again.ratePerKw, closeTo(59895, 0.01), reason: 'saving marks the rate as GST-inclusive, so it is not raised twice');
      // with GST off the old rate was already the price
      final off = QuotationInput.fromJson({'ratePerKw': 55000.0, 'gstOn': false});
      expect(off.ratePerKw, 55000);
    });

    test('GST off: no GST row, the total is excluding GST and equals the basic price', () {
      final on = _quote();
      final off = _quote(gstOn: false);
      expect(off.gstAmount, 0);
      expect(off.grossCost, off.basicCost);
      expect(off.grossCost, on.grossCost);
      final text = _pagesText(off);
      expect(text, isNot(contains('Composite GST')));
      expect(text, contains('excluding GST'));
      expect(text, isNot(contains('inclusive of GST')));
      expect(text, contains('GST is not included in this price'));
      expect(_count(text, inr(off.netPayable)), 1, reason: 'the net amount is still written once');
    });

    test('the switch is saved with the quotation; older saved quotations stay GST on', () {
      final off = _quote(gstOn: false);
      final back = QuotationInput.fromJson(off.i.toJson());
      expect(back.gstOn, false);
      final j = off.i.toJson()..remove('gstOn');
      expect(QuotationInput.fromJson(j).gstOn, true);
    });

    test('the steps picture and the payment chevrons are on the pages, in the reference places', () {
      final q = _quote();
      final pages = quotationPages(q);
      bool has(QuotePage p, String name) => p.blocks.any((x) => (x is QImage && x.name == name) || (x is QInset && x.child is QImage && (x.child as QImage).name == name));
      expect(has(pages[1], 'steps'), true, reason: 'page 3');
      expect(has(pages[3], 'payment'), true, reason: 'page 5');
      expect(kQuoteImageAspect.keys.toSet(), {'steps', 'payment'});
    });

    test('the Word file uses one green behind every heading, table head and the banner; no navy or blue fills', () async {
      final doc = _docXml(await quotationDocxBytes(_quote()));
      expect(doc, contains('w:fill="0E745C"'));
      expect(doc, isNot(contains('w:fill="0F2942"')), reason: 'no navy banner or heading');
      expect(doc, isNot(contains('w:fill="0369A1"')), reason: 'no blue heading');
      expect(doc, isNot(contains('w:fill="047857"')), reason: 'the old green is gone');
      expect(doc, contains('r:embed="rIdI1"'));
      expect(doc, contains('r:embed="rIdI2"'));
    });

    test('GST off still gives exactly 7 PDF pages and a valid Word file', () async {
      final q = _quote(gstOn: false);
      expect(_pdfPages(await quotationPdfBytes(q)), 7);
      expect(_docXml(await quotationDocxBytes(q)), contains('excluding GST'));
    });
  });

  group('the 7-page quotation of the reference', () {
    test('the six pages after the cover carry the reference headings in order', () {
      final h = _headings(_quote());
      expect(h.length, 6);
      expect(h[0], ['PROPOSAL DETAILS', 'ABOUT GEN SOLAR - GO SOLAR. GO SMART. GO GEN SOLAR.']);
      expect(h[1], ['COMMERCIAL PRICE SCHEDULE (INR)', 'TERMS & CONDITIONS', 'ANNEXURE A - SOLAR PV MODULES']);
      expect(h[2], ['ANNEXURE B - SOLAR INVERTER DETAILS', 'ANNEXURE C - MODULE MOUNTING STRUCTURE (MMS)', 'BILL OF MATERIALS (BOM) - BALANCE OF SYSTEM']);
      expect(h[3], ['PAYMENT TERMS AND PROJECT EXECUTION TIMELINE']);
      expect(h[4], ['SCOPE OF WORK']);
      expect(h[5], ['CONTACT AND NEXT STEPS']);
    });

    test('the full quotation keeps the DPR wording, the 25 years line and the energy page', () {
      final q = _quote();
      final text = _pagesText(q);
      expect(text, contains('25 YEARS OF GENESIS POWERONICS EXCELLENCE | SOLAR PV PROPOSAL'));
      expect(text, contains('DETAILED PROJECT REPORT'));
      expect(text, contains('Estimated Energy Generation'));
      expect(text, contains('Key Energy Generation Estimates'));
      expect(text, contains('Average Daily Generation per KW: ≈4.3 units (kWh)'));
      expect(text, contains('Average Monthly Generation per KW: ≈129 units (kWh)'));
      expect(text, contains('Month-wise electricity usage vs. estimated solar generation (kWh)'));
      expect(text, contains('Year-wise solar generation vs. annual grid usage (years 1-25)'));
      expect(text, contains('Note: Payments are to be made as per project milestones.'));
      expect(text, contains('SCOPE OF WORK'));
      expect(text, contains('ADD SITE IMAGE BEFORE & AFTER'));
      expect(text, contains('Authorized signatory - signature and stamp'));
      // the two typing mistakes of the reference are spelt correctly
      expect(text, isNot(contains('COMDITIONS')));
      expect(text, isNot(contains('IMAHE')));
    });

    test('the price schedule starts with the system size and ends with the net amount', () {
      final q = _quote();
      final price = quotationPages(q)[1].blocks.whereType<QInset>().map((x) => x.child).whereType<QTable>().first;
      expect(price.rows.first, ['System Size', '${trimNum(q.capacityKwp)} KW']);
      expect(price.rows.last, ['EFFECTIVE NET CUSTOMER INVESTMENT', inr(q.netPayable)]);
      expect(price.rows.length, 6);
    });

    test('the short proposal: cover, proposal page, price schedule only, scope page, closing page', () {
      final q = _quote();
      final pages = quotationPages(q, short: true);
      expect(pages.length, 4, reason: 'with the cover, 5 pages');
      final h = _headings(q, short: true);
      expect(h[0], ['PROPOSAL DETAILS', 'ABOUT GEN SOLAR - GO SOLAR. GO SMART. GO GEN SOLAR.']);
      expect(h[1], ['COMMERCIAL PRICE SCHEDULE (INR)'], reason: 'page 3 is the price schedule only');
      expect(h[2], ['SCOPE OF WORK']);
      expect(h[3], ['CONTACT AND NEXT STEPS']);
      // page 3 holds only the heading and the table: no picture, notes, terms or annexure
      expect(pages[1].blocks.length, 2);
      final banner = pages[0].blocks.first as QBanner;
      expect(banner.title, 'PROPOSAL');
      expect(banner.tagline, isEmpty, reason: 'the 25 years line is removed');
      final text = _pagesText(q, short: true);
      expect(text, isNot(contains('DETAILED PROJECT REPORT')));
      expect(text, isNot(contains('25 YEARS OF GENESIS POWERONICS EXCELLENCE')));
      expect(text, isNot(contains('ANNEXURE')));
      expect(text, isNot(contains('Estimated Energy Generation')));
      expect(text, isNot(contains('BILL OF MATERIALS')));
      expect(text, contains(inr(q.netPayable)));
    });

    test('the short proposal is 5 PDF pages and 5 Word pages with the PROPOSAL cover', () async {
      final q = _quote();
      final pdf = await quotationPdfBytes(q, short: true);
      expect(_pdfPages(pdf), 5);
      final docx = await quotationDocxBytes(q, short: true);
      final zip = ZipDecoder().decodeBytes(docx);
      final cover = zip.files.firstWhere((f) => f.name == 'word/media/cover.jpg').content as List<int>;
      final full = ZipDecoder().decodeBytes(await quotationDocxBytes(q)).files.firstWhere((f) => f.name == 'word/media/cover.jpg').content as List<int>;
      expect(cover.length, isNot(full.length), reason: 'the short one uses the PROPOSAL cover');
      final doc = _docXml(docx);
      expect(doc, contains('PROPOSAL'));
      expect(doc, isNot(contains('DETAILED PROJECT REPORT')));
      expect(_count(doc, '<w:br w:type="page"/>'), 3);
    });
  });

  group('attendance location rules', () {
    const lat = 17.4375, lng = 78.4483;
    test('inside 50 m of the office is an office check-in', () {
      final c = classifyCheckIn(lat: lat + 0.0002, lng: lng, officeLat: lat, officeLng: lng); // about 22 m
      expect(c.kind, CheckKind.office);
      expect(c.distanceM, lessThan(50));
    });
    test('beyond 50 m needs the camera (field check-in)', () {
      final c = classifyCheckIn(lat: lat + 0.0006, lng: lng, officeLat: lat, officeLng: lng); // about 67 m
      expect(c.kind, CheckKind.field);
      expect(c.distanceM, greaterThan(50));
    });
    test('no office position set: never counted as in office', () {
      expect(classifyCheckIn(lat: lat, lng: lng).kind, CheckKind.field);
    });
    test('haversine matches a known distance', () {
      // one degree of latitude is about 111.2 km
      expect(haversineM(17, 78, 18, 78), closeTo(111195, 300));
    });
  });
}
