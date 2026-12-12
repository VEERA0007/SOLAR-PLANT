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
  e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid') * 1.089;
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

/// All the words on the 5 pages after the cover.
String _pagesText(Quotation q) {
  final b = StringBuffer();
  for (final page in quotationPages(q)) {
    for (final x in page) {
      if (x is QBanner) {
        b.writeln('${x.tagline} ${x.title}');
      } else if (x is QHeading) {
        b.writeln(x.text);
      } else if (x is QSub) {
        b.writeln(x.text);
      } else if (x is QPara) {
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
      } else if (x is QSteps) {
        for (final st in x.steps) {
          b.writeln('${st.$1} ${st.$2}');
        }
      }
    }
  }
  return b.toString();
}

int _count(String text, Pattern p) => p.allMatches(text).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('one quotation engine', () {
    final e = EstimateInput(mode: 'bill', monthlyBill: 4000, tariff: 7.5, yieldPerKwDay: 4.3, dcr: true, subsidy: true);
    final first = calculate(e);
    e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid') * 1.089;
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
      expect(_count(text, 'Order cancellation'), 1);
      expect(_count(text, 'forfeited'), 1);
      expect(_count(text, '5% on 70%'), 1);
      expect(_count(text, '12 years manufacturer warranty'), 1);
      expect(_count(text, '8 years standard manufacturer warranty'), 1);
      expect(_count(text, '150 kmph'), 1);
      expect(_count(text, 'Jeedimetla'), 1);
      expect(_count(text, 'Madhura Nagar'), 0); // the letterhead footer already prints the office address
      // the net amount is in the price schedule only
      expect(_count(text, inr(q.netPayable)), 1);
      expect(_count(text, 'PM Surya Ghar subsidy'), lessThanOrEqualTo(2));
    });
    test('a commercial connection gets no subsidy', () {
      final e = EstimateInput(mode: 'bill', monthlyBill: 40000, tariff: 9, yieldPerKwDay: 4.3, dcr: true, subsidy: true, category: 'commercial');
      final first = calculate(e);
      e.costPerKw = defaultRatePerKw(first.kw, 'DCR', 'On-Grid') * 1.089;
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
    test('the PDF is exactly 6 pages, and the Word file is a valid docx with the same words', () async {
      final q = _quote();
      final pdf = await quotationPdfBytes(q);
      expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
      expect(pdf.length, greaterThan(100000)); // the cover picture is in it
      final pages = RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(String.fromCharCodes(pdf)).length;
      expect(pages, 6, reason: 'cover + 5 pages');
      final docx = await quotationDocxBytes(q);
      final zip = ZipDecoder().decodeBytes(docx);
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['[Content_Types].xml', 'word/document.xml', 'word/media/cover.jpg', 'word/media/letterhead-header.png']));
      final doc = utf8.decode(zip.files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>);
      // the cover details are written on the picture
      expect(doc, contains('RAVI KUMAR SOLAR POWER PLANT'));
      expect(doc, contains('Kukatpally, Hyderabad'));
      expect(doc, contains('PROJECT NAME'));
      // the cover is a section of its own; only one page break per page after it
      expect(_count(doc, '<w:sectPr>'), 2);
      expect(_count(doc, '<w:br w:type="page"/>'), 4);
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
    });

    test('a long name, title and address still make 6 pages', () async {
      final q = _quote(
        name: 'Pothulapati Ramalingeshwara Venkata Sharma and Sons Traders',
        place: 'Flat No. 402, Sri Sai Residency, Road No. 12, Banjara Hills, Near City Center Mall, Hyderabad, Telangana 500034',
        title: 'Sri Sai Residency Common Area Rooftop Solar Power Plant Phase Two',
      );
      final pdf = await quotationPdfBytes(q);
      expect(RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(String.fromCharCodes(pdf)).length, 6);
    });

    test('a quotation without customer details still builds', () async {
      final q = _quote(name: '', mobile: '', place: '');
      expect((await quotationPdfBytes(q)).length, greaterThan(10000));
      expect((await quotationDocxBytes(q)).length, greaterThan(5000));
    });
  });

  group('GST switch, green headings and the 5 steps', () {
    test('GST on: the price schedule has the GST row and the total is inclusive of GST', () {
      final q = _quote();
      expect(q.i.gstOn, true);
      expect(q.gstAmount, greaterThan(0));
      final text = _pagesText(q);
      expect(text, contains('Composite GST (8.9%'));
      expect(text, contains('inclusive of GST'));
      expect(text, isNot(contains('GST is not included')));
    });

    test('GST off: no GST row, the total is excluding GST and is the basic cost', () {
      final on = _quote();
      final off = _quote(gstOn: false);
      expect(off.gstAmount, 0);
      expect(off.grossCost, off.basicCost);
      expect(off.basicCost, on.basicCost, reason: 'the rate before GST does not change with the switch');
      expect(off.grossCost, lessThan(on.grossCost));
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

    test('the page of the 5 steps carries a designed strip of 5 steps, in order', () {
      final q = _quote();
      final blocks = [for (final page in quotationPages(q)) ...page];
      final steps = blocks.whereType<QSteps>().toList();
      expect(steps.length, 1);
      expect(steps.first.steps.map((e) => e.$1).toList(), [
        'Instant Estimate',
        'Confirm Order',
        'Approve Proposal and DISCOM',
        'Track Installation',
        'Monitor Live Performance',
      ]);
      for (final st in steps.first.steps) {
        expect(st.$2.length, greaterThan(10), reason: 'every step has a line of detail');
      }
      // the plain arrow line is gone
      expect(_pagesText(q), isNot(contains('->')));
    });

    test('the Word file uses one green behind every heading, table head and the banner; no navy or blue fills', () async {
      final docx = await quotationDocxBytes(_quote());
      final zip = ZipDecoder().decodeBytes(docx);
      final doc = utf8.decode(zip.files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>);
      expect(doc, contains('w:fill="0E745C"'));
      expect(doc, isNot(contains('w:fill="0F2942"')), reason: 'no navy banner or heading');
      expect(doc, isNot(contains('w:fill="0369A1"')), reason: 'no blue heading');
      expect(doc, isNot(contains('w:fill="047857"')), reason: 'the old green is gone');
      for (var i = 1; i <= 5; i++) {
        expect(doc, contains('STEP $i'));
      }
      expect(doc, contains('Instant Estimate'));
      expect(doc, contains('Monitor Live Performance'));
    });

    test('GST off still gives exactly 6 PDF pages and a valid Word file', () async {
      final q = _quote(gstOn: false);
      final pdf = await quotationPdfBytes(q);
      expect(RegExp(r'/Type\s*/Page(?![A-Za-z])').allMatches(String.fromCharCodes(pdf)).length, 6);
      final doc = utf8.decode(ZipDecoder().decodeBytes(await quotationDocxBytes(q)).files.firstWhere((f) => f.name == 'word/document.xml').content as List<int>);
      expect(doc, contains('excluding GST'));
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
