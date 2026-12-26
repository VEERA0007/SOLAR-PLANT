import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/usc.dart';
import 'package:solar_plant/core/usc_direct.dart';
import 'package:solar_plant/ui/usc_section.dart' show portalUrlFor;

UscRecord _record({required List<UscMonth> months, UscDiscom? discom}) => UscRecord(
      usc: '110420138',
      discom: discom ?? kDiscoms.first,
      consumerName: 'Test Consumer',
      months: months,
      fetchedAt: DateTime(2026, 12, 26, 10, 30),
      sourceLabel: 'TGSPDCL Direct API',
      category: 'Domestic',
    );

List<UscMonth> _year(int year, {int from = 1, int to = 12, double units = 200, double bill = 1200}) => [
      for (var m = from; m <= to; m++)
        UscMonth(
          month: '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1]} $year',
          units: units + m * 10,
          bill: bill + m * 50,
        ),
    ];

void main() {
  group('month names', () {
    test('every style the portals use becomes "Mon YYYY"', () {
      const cases = {
        'Nov 2026': 'Nov 2026',
        'NOV-2026': 'Nov 2026',
        "Nov'26": 'Nov 2026',
        'November, 2026': 'Nov 2026',
        '01-Nov-2026': 'Nov 2026',
        '11/2026': 'Nov 2026',
        '2026-11': 'Nov 2026',
        '2026-11-09T00:00:00.000+05:30': 'Nov 2026',
        '09-11-2026': 'Nov 2026',
        '202611': 'Nov 2026',
      };
      cases.forEach((raw, want) => expect(uscMonthLabel(raw), want, reason: raw));
    });

    test('text that is not a month gives null', () {
      for (final raw in ['', 'Latest', 'App Only', 'Month', '13/2026', '2026-13']) {
        expect(uscMonthLabel(raw), isNull, reason: raw);
        expect(uscMonthKey(raw), isNull, reason: raw);
      }
    });

    test('keys grow month by month and across years', () {
      expect(uscMonthKey('Dec 2025')! + 1, uscMonthKey('Jan 2026'));
      expect(uscMonthKey('Nov 2026')! > uscMonthKey('Oct 2026')!, isTrue);
    });
  });

  group('parsePastedBills', () {
    test('reads a portal table with different month styles and extra columns', () {
      const text = '''
Month  Units  Amount  Paid
1. NOV-2025 | 360 | 2,580.00 | 2,580
Dec-25	410	₹2,890
01-Jan-2026 380 Rs. 2700
2026-02-09T00:00:00 300 2100.50
03/2026 250 1,900
202604 240 1800
''';
      final r = parsePastedBills(text);
      expect(r.skipped, 0);
      expect(r.months.map((m) => m.month).toList(), ['Nov 2025', 'Dec 2025', 'Jan 2026', 'Feb 2026', 'Mar 2026', 'Apr 2026']);
      expect(r.months.map((m) => m.units).toList(), [360, 410, 380, 300, 250, 240]);
      expect(r.months[0].bill, 2580);
      expect(r.months[3].bill, 2100.5);
      expect(r.months.every((m) => m.pasted && m.onPortal), isTrue);
    });

    test('counts unreadable lines, ignores headings, keeps the last of a repeated month', () {
      const text = 'Bill history\nNov 2025 360 2580\nNov 2025 365 2600\nOct 2025 340\nsome words 12 34\n';
      final r = parsePastedBills(text);
      expect(r.months.length, 1);
      expect(r.months.first.units, 365);
      expect(r.skipped, 2); // "Oct 2025 340" has no bill; "some words 12 34" has no month
    });

    test('a line with nothing readable gives no months', () {
      expect(parsePastedBills('').months, isEmpty);
      expect(parsePastedBills('hello\nworld').months, isEmpty);
    });
  });

  group('UscRecord', () {
    test('averages use the months found and say how many are short', () {
      final full = _record(months: _year(2026));
      expect(full.billedCount, 12);
      expect(full.monthsShort, 0);
      expect(full.avgUnits, closeTo(200 + 10 * 6.5, 1e-9));

      final one = _record(months: [const UscMonth(month: 'Nov 2026', units: 273, bill: 1810)]);
      expect(one.billedCount, 1);
      expect(one.monthsShort, 11);
      expect(one.avgUnits, 273);
    });

    test('pasting adds the missing months and keeps the fetched month as it was', () {
      final fetched = _record(months: [const UscMonth(month: 'Nov 2026', units: 273, bill: 1810)]);
      final pasted = parsePastedBills(
        'Dec 2025 200 1300\nJan 2026 210 1350\nFeb 2026 220 1400\nMar 2026 230 1450\nApr 2026 240 1500\nMay 2026 250 1550\n'
        'Jun 2026 260 1600\nJul 2026 270 1650\nAug 2026 280 1700\nSep 2026 290 1750\nOct 2026 300 1800\nNov 2026 999 9999\n',
      );
      final merged = fetched.withPastedMonths(pasted.months);
      expect(merged.months.length, 12);
      expect(merged.billedCount, 12);
      expect(merged.months.first.month, 'Dec 2025');
      expect(merged.months.last.month, 'Nov 2026');
      expect(merged.months.last.units, 273, reason: 'the fetched month wins');
      expect(merged.months.last.pasted, isFalse);
      expect(merged.fetchedMonths, 1);
      expect(merged.pastedMonths, 11);
      expect(merged.verifiedMonths, 1);
      expect(merged.sourceLabel, 'TGSPDCL Direct API');
      expect(merged.category, 'Domestic');
    });

    test('saved records come back as they were saved', () {
      final merged = _record(months: [const UscMonth(month: 'Nov 2026', units: 273, bill: 1810)])
          .withPastedMonths(parsePastedBills('Oct 2026 248 1573').months);
      final again = UscRecord.fromJson(merged.toJson())!;
      expect(again.months.map((m) => m.month).toList(), ['Oct 2026', 'Nov 2026']);
      expect(again.months.first.pasted, isTrue);
      expect(again.months.last.pasted, isFalse);
      expect(again.sourceLabel, 'TGSPDCL Direct API');
      expect(again.category, 'Domestic');
      expect(again.unitsEstimated, isFalse);
    });
  });

  group('DirectUscSource.recordFromResult', () {
    final tg = kDiscoms.first;

    test('puts months in order, names them the same way and drops repeats', () {
      const res = UscBillResult(
        ok: true,
        usc: '110420138',
        category: 'Domestic',
        sourceLabel: 'TGSPDCL Direct API',
        history: [
          UscMonthEntry(month: 'NOV-2026', units: 273, amount: 1810),
          UscMonthEntry(month: 'OCT-2026', units: 248, amount: 1573),
          UscMonthEntry(month: '2026-09-09T00:00:00.000+05:30', units: 286, amount: 1800),
          UscMonthEntry(month: 'Nov 2026', units: 1, amount: 1),
        ],
      );
      final r = DirectUscSource.recordFromResult(res, usc: '110420138', discom: tg, fetchedAt: DateTime(2026, 12, 26));
      expect(r.months.map((m) => m.month).toList(), ['Sep 2026', 'Oct 2026', 'Nov 2026']);
      expect(r.months.last.units, 273, reason: 'the first row of a repeated month is kept');
      expect(r.category, 'Domestic');
      expect(r.sourceLabel, 'TGSPDCL Direct API');
      expect(r.months.every((m) => m.onPortal && !m.pasted), isTrue);
    });

    test('with no history the latest bill is one month and is named from its date', () {
      const res = UscBillResult(
        ok: true,
        usc: '1234567890123',
        avgMonthlyUnits: 310,
        avgMonthlyBill: 2100,
        billDate: '09-11-2026',
        sourceLabel: 'APEPDCL Live',
      );
      final r = DirectUscSource.recordFromResult(res, usc: '1234567890123', discom: kDiscoms.firstWhere((d) => d.code == 'APEPDCL'), fetchedAt: DateTime(2026, 12, 26));
      expect(r.months.length, 1);
      expect(r.months.single.month, 'Nov 2026');
      expect(r.months.single.units, 310);
      expect(r.months.single.present, isTrue);
      expect(r.billedCount, 1);
      expect(r.monthsShort, 11);
    });

    test('a pay-gateway amount is flagged as estimated units', () {
      const res = UscBillResult(ok: true, usc: '12345678', avgMonthlyUnits: 150, avgMonthlyBill: 900, sourceLabel: 'TGNPDCL Pay Gateway');
      final r = DirectUscSource.recordFromResult(res, usc: '12345678', discom: kDiscoms[1], fetchedAt: DateTime(2026, 12, 26), unitsEstimated: true);
      expect(r.unitsEstimated, isTrue);
    });
  });

  group('DISCOM table', () {
    test('codes are unique and every state has at least one DISCOM', () {
      expect(kDiscoms.map((d) => d.code).toSet().length, kDiscoms.length);
      for (final r in UscRegion.values) {
        expect(discomsFor(r), isNotEmpty, reason: r.label);
      }
    });

    test('every DISCOM has an official history page and steps to copy the history', () {
      for (final d in kDiscoms) {
        expect(portalUrlFor(d), isNotNull, reason: d.code);
        expect(Uri.parse(d.portalUrl).scheme, 'https', reason: d.code);
        expect(d.historySteps, isNotEmpty, reason: d.code);
        if (d.coverage != UscCoverage.twelveMonths) {
          expect(d.historySteps, contains('paste'), reason: d.code);
        }
      }
    });

    test('only TGSPDCL is marked as giving 12 months by itself', () {
      expect(kDiscoms.where((d) => d.coverage == UscCoverage.twelveMonths).map((d) => d.code), ['TGSPDCL']);
    });

    test('numbers longer than 12 digits are accepted for DISCOMs without a confirmed length', () {
      final apspdcl = kDiscoms.firstWhere((d) => d.code == 'APSPDCL');
      expect(validateUsc('1234567890123', discom: apspdcl), isNull);
      expect(validateUsc('1234567', discom: apspdcl), isNotNull);
      expect(validateUsc('110420138', discom: kDiscoms.first), isNull);
    });
  });
}
