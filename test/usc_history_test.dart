import 'package:flutter_test/flutter_test.dart';
import 'package:solar_plant/core/backend_service.dart';
import 'package:solar_plant/core/usc.dart';
import 'package:solar_plant/core/usc_direct.dart';
import 'package:solar_plant/ui/usc_section.dart' show PastYearPicker, portalUrlFor;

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

  group('past year', () {
    // Dec 2025 to Nov 2026, as TGSPDCL returns them (units 200, 210, ... 310).
    List<UscMonth> twelve() => [
          for (var i = 0; i < 12; i++)
            UscMonth(
              month: '${const ['Dec', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov'][i]} ${i == 0 ? 2025 : 2026}',
              units: 200.0 + i * 10,
              bill: 1200.0 + i * 50,
            ),
        ];

    test('is the 12 months that end with the latest month, and a gap stays a gap', () {
      final r = _record(months: [
        const UscMonth(month: 'Nov 2026', units: 300, bill: 2000),
        const UscMonth(month: 'Jul 2026', units: 200, bill: 1500),
        const UscMonth(month: 'Mar 2026', units: 100, bill: 900),
      ]);
      final year = r.pastYear;
      expect(year.length, 12);
      expect(year.first.month, 'Dec 2025');
      expect(year.last.month, 'Nov 2026');
      expect(year.where((m) => m.onPortal).map((m) => m.month).toList(), ['Mar 2026', 'Jul 2026', 'Nov 2026']);
      expect(year.where((m) => !m.onPortal).length, 9);
      expect(r.billedCount, 3);
      expect(r.monthsShort, 9);
    });

    test('a month older than the year is not counted in the averages', () {
      final r = _record(months: [
        const UscMonth(month: 'Oct 2025', units: 9999, bill: 99999),
        ...twelve(),
      ]);
      expect(r.pastYear.first.month, 'Dec 2025');
      expect(r.billedCount, 12);
      expect(r.avgUnits, closeTo(255, 1e-9));
    });

    test('one picked month gives that month, a range gives the average of the months in it', () {
      final r = _record(months: twelve());
      final oct = r.onlyRange(10, 10);
      expect(oct.billedCount, 1);
      expect(oct.avgUnits, 300);
      expect(oct.avgBill, 1700);
      expect(oct.billed.single.month, 'Oct 2026');

      final range = r.onlyRange(9, 11); // Sep, Oct, Nov 2026
      expect(range.billedCount, 3);
      expect(range.avgUnits, 300);
      expect(range.totalUnits12, 900);
      expect(range.billed.first.month, 'Sep 2026');
      expect(range.billed.last.month, 'Nov 2026');

      final whole = r.onlyRange(0, 11);
      expect(whole.billedCount, 12);
      expect(whole.avgUnits, closeTo(255, 1e-9));
    });

    test('a range over months with no bill is empty, not a crash', () {
      final r = _record(months: [const UscMonth(month: 'Nov 2026', units: 300, bill: 2000)]);
      final none = r.onlyRange(0, 5);
      expect(none.billedCount, 0);
      expect(none.avgUnits, 0);
      expect(none.avgBill, 0);
      expect(r.onlyRange(-5, 99).billedCount, 1, reason: 'out-of-range ends are pulled inside the year');
    });

    test('month rows whose names cannot be read are used as they are', () {
      final r = _record(months: [
        const UscMonth(month: 'Latest', units: 150, bill: 900),
        const UscMonth(month: 'Previous', units: 130, bill: 800),
      ]);
      expect(r.pastYear.length, 2);
      expect(r.billedCount, 2);
      expect(r.avgUnits, 140);
    });

    test('tapping chips: one month, then a second month makes a range, then a tap starts again', () {
      // Whole year picked (0 to 11): a tap picks that month only.
      expect(PastYearPicker.pick(4, 0, 11), (4, 4));
      // One month picked: a later month makes a range, an earlier month too.
      expect(PastYearPicker.pick(7, 4, 4), (4, 7));
      expect(PastYearPicker.pick(2, 4, 4), (2, 4));
      // The same month again keeps that one month.
      expect(PastYearPicker.pick(4, 4, 4), (4, 4));
      // A range picked: the tap starts a new pick.
      expect(PastYearPicker.pick(9, 4, 7), (9, 9));
    });
  });

  group('saved months are kept when the same USC is looked up again', () {
    test('earlier and pasted months stay, the new figures win for a month both have', () {
      final saved = _record(months: [
        ...parsePastedBills('Dec 2025 200 1300\nJan 2026 210 1350\nOct 2026 300 1800\nNov 2026 111 1111').months,
      ]);
      final fresh = _record(months: [const UscMonth(month: 'Nov 2026', units: 273, bill: 1810, present: true)]);
      final merged = fresh.withEarlierMonthsFrom(saved);
      expect(merged.months.map((m) => m.month).toList(), ['Dec 2025', 'Jan 2026', 'Oct 2026', 'Nov 2026']);
      expect(merged.months.last.units, 273);
      expect(merged.months.last.pasted, isFalse);
      expect(merged.months.first.pasted, isTrue);
      expect(merged.fetchedMonths, 1);
      expect(merged.pastedMonths, 3);
    });

    test('a month the new lookup has no figures for keeps the saved figures', () {
      final saved = _record(months: [const UscMonth(month: 'Nov 2026', units: 250, bill: 1700, pasted: true)]);
      final fresh = _record(months: [const UscMonth(month: 'Nov 2026', units: 0, bill: 0, onPortal: false)]);
      final merged = fresh.withEarlierMonthsFrom(saved);
      expect(merged.months.single.units, 250);
    });

    test('only the newest 24 months are kept', () {
      final saved = _record(months: [
        for (var y = 0; y < 3; y++)
          for (var m = 1; m <= 12; m++)
            UscMonth(month: '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1]} ${2024 + y}', units: 100, bill: 800),
      ]);
      final merged = _record(months: [const UscMonth(month: 'Dec 2026', units: 120, bill: 900)]).withEarlierMonthsFrom(saved);
      expect(merged.months.length, 24);
      expect(merged.months.last.month, 'Dec 2026');
      expect(merged.months.first.month, 'Jan 2025');
    });
  });

  group('LT and HT', () {
    test('the portal words decide LT or HT', () {
      expect(connectionTypeFrom('LT-I Domestic'), UscConnection.lt);
      expect(connectionTypeFrom('Domestic LT'), UscConnection.lt);
      expect(connectionTypeFrom('HT-I Industry'), UscConnection.ht);
      expect(connectionTypeFrom('HT Category II'), UscConnection.ht);
      expect(connectionTypeFrom('EHT supply'), UscConnection.ht);
      expect(connectionTypeFrom('High Tension'), UscConnection.ht);
      expect(connectionTypeFrom('Domestic'), isNull);
      expect(connectionTypeFrom(''), isNull);
      expect(connectionTypeFrom('Light'), isNull, reason: 'a word that only contains the letters is not LT');
    });

    test('an HT service number may carry an area code, a space and letters', () {
      final tg = kDiscoms.first;
      expect(validateUsc('1234 56789', discom: tg, connection: UscConnection.ht), isNull);
      expect(validateUsc('HYD-1234', discom: tg, connection: UscConnection.ht), isNull);
      expect(validateUsc('12', discom: tg, connection: UscConnection.ht), isNotNull);
      expect(validateUsc('12#34', discom: tg, connection: UscConnection.ht), isNotNull);
      expect(validateUsc('', discom: tg, connection: UscConnection.ht), isNotNull);
      // The same text is not an LT number.
      expect(validateUsc('HYD-1234', discom: tg), isNotNull);
    });

    test('an LT number loses its spaces, an HT number keeps one space', () {
      expect(cleanServiceNumber(' 1104 20138 ', UscConnection.lt), '110420138');
      expect(cleanServiceNumber('  1234    56789 ', UscConnection.ht), '1234 56789');
    });

    test('TGSPDCL and TGNPDCL have their own HT pages, the rest fall back to the main page', () {
      final tg = kDiscoms.firstWhere((d) => d.code == 'TGSPDCL');
      final tn = kDiscoms.firstWhere((d) => d.code == 'TGNPDCL');
      expect(tg.portalFor(UscConnection.ht), contains('HTBILL'));
      expect(tn.portalFor(UscConnection.ht), contains('KnowYourBillHT'));
      expect(tn.portalFor(UscConnection.lt), contains('KnowYourBillLT'));
      expect(tn.stepsFor(UscConnection.ht), contains('HT'));
      expect(tn.altPortalUrl, startsWith('https://'));
      final ap = kDiscoms.firstWhere((d) => d.code == 'APSPDCL');
      expect(ap.portalFor(UscConnection.ht), ap.portalUrl);
      expect(ap.stepsFor(UscConnection.ht), ap.historySteps);
      for (final d in kDiscoms) {
        expect(portalUrlFor(d, connection: UscConnection.ht), isNotNull, reason: d.code);
      }
    });

    test('name, load, phase and connection survive saving and come from the portal result', () {
      const res = UscBillResult(
        ok: true,
        usc: '110420138',
        consumerName: 'RAVI KUMAR',
        address: '1-2-3, Main Road, Hyderabad',
        category: 'HT-I Industry',
        contractedLoadKw: 7.5,
        phaseType: 'three_phase',
        sourceLabel: 'TGSPDCL Direct API',
        history: [UscMonthEntry(month: 'Nov 2026', units: 273, amount: 1810)],
      );
      final r = DirectUscSource.recordFromResult(res, usc: '110420138', discom: kDiscoms.first, fetchedAt: DateTime(2026, 12, 26));
      expect(r.connection, UscConnection.ht, reason: 'the category on the bill says HT even though LT was asked for');
      expect(r.loadKw, 7.5);
      expect(r.phase, 'three_phase');
      expect(r.consumerName, 'RAVI KUMAR');
      final again = UscRecord.fromJson(r.toJson())!;
      expect(again.connection, UscConnection.ht);
      expect(again.loadKw, 7.5);
      expect(again.phase, 'three_phase');
      expect(again.address, '1-2-3, Main Road, Hyderabad');
    });

    test('a record saved before LT/HT existed reads as LT with no load', () {
      final j = _record(months: [const UscMonth(month: 'Nov 2026', units: 273, bill: 1810)]).toJson()
        ..remove('connection')
        ..remove('loadKw')
        ..remove('phase');
      final r = UscRecord.fromJson(j)!;
      expect(r.connection, UscConnection.lt);
      expect(r.loadKw, isNull);
      expect(r.phase, '');
    });

    test('the connection that was asked for is kept when the portal does not say', () {
      const res = UscBillResult(ok: true, usc: '1234 56789', avgMonthlyUnits: 900, avgMonthlyBill: 8000, sourceLabel: 'TGNPDCL Pay Gateway');
      final r = DirectUscSource.recordFromResult(res, usc: '1234 56789', discom: kDiscoms[1], fetchedAt: DateTime(2026, 12, 26), unitsEstimated: true, connection: UscConnection.ht);
      expect(r.connection, UscConnection.ht);
      expect(r.unitsEstimated, isTrue);
    });
  });
}
