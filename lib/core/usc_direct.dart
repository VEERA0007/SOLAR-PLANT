import 'backend_service.dart';
import 'usc.dart';

/// Live USC lookup straight from the DISCOM portals, with no backend server.
/// Uses the direct fetchers in [BackendService]. Never invents data.
class DirectUscSource implements UscSource {
  const DirectUscSource();

  /// Only TGSPDCL shows a security code. The other DISCOMs don't.
  @override
  bool needsCaptcha(UscDiscom discom) => discom.code == 'TGSPDCL';

  /// APSPDCL can ask for the mobile number linked to the service number.
  @override
  bool offersMobile(UscDiscom discom) => discom.code == 'APSPDCL';

  @override
  Future<UscRecord> fetch({
    required String usc,
    required UscDiscom discom,
    String? captcha,
    String? captchaId,
    String? mobile,
    UscConnection connection = UscConnection.lt,
  }) async {
    final res = await BackendService.fetchUscBill(
      rawBaseUrl: '',
      usc: usc,
      stateId: discom.region.label.toLowerCase(),
      discomId: discom.code,
      category: 'residential',
      captchaId: captchaId,
      captchaAnswer: captcha,
      mobileNumber: mobile,
    );

    final challenge = res.captchaChallenge;
    if (res.needsCaptcha && challenge != null) {
      throw UscCaptchaRequired(
        res.message ?? challenge.hint,
        captchaId: challenge.captchaId,
        image: challenge.imageDataUri,
      );
    }
    if (res.needsMobile) {
      throw UscMobileRequired(res.message ?? '${discom.code} needs the mobile number linked to this USC. Type it below and tap Fetch again.');
    }
    if (!res.ok && res.history.isEmpty && res.avgMonthlyUnits <= 0 && res.avgMonthlyBill <= 0) {
      final why = res.error ?? res.message ?? 'Could not fetch bill for USC $usc.';
      // The public lookups are built for LT numbers. An HT number that is not found there is on the HT bill page.
      if (connection == UscConnection.ht) {
        throw UscException('$why HT bills are on the ${discom.code} HT bill page. Open it with the link below and paste the rows here.');
      }
      throw UscException(why);
    }

    return recordFromResult(
      res,
      usc: usc,
      discom: discom,
      fetchedAt: DateTime.now(),
      // The pay-gateway lookups return a rupee amount only. The units are worked out from it.
      unitsEstimated: res.unitsEstimated,
      connection: connection,
    );
  }

  /// Turns what a portal returned into a record: months named like "Nov 2025", oldest first,
  /// one row per month. Kept separate from [fetch] so it can be tested without the network.
  static UscRecord recordFromResult(
    UscBillResult res, {
    required String usc,
    required UscDiscom discom,
    required DateTime fetchedAt,
    bool unitsEstimated = false,
    UscConnection connection = UscConnection.lt,
  }) {
    final withKey = <int, UscMonth>{};
    final unnamed = <UscMonth>[];
    for (final h in res.history) {
      final label = uscMonthLabel(h.month);
      final key = uscMonthKey(h.month);
      if (label == null || key == null) {
        unnamed.add(UscMonth(month: h.month, units: h.units, bill: h.amount));
      } else {
        // If a month shows up twice, the first row (the portal's history table) is kept.
        withKey.putIfAbsent(key, () => UscMonth(month: label, units: h.units, bill: h.amount));
      }
    }
    final keys = withKey.keys.toList()..sort();
    final months = <UscMonth>[for (final k in keys) withKey[k]!, ...unnamed];

    if (months.isEmpty) {
      final label = uscMonthLabel(res.billDate);
      months.add(UscMonth(
        month: label ?? (res.billDate.isNotEmpty ? res.billDate : 'Latest'),
        units: res.avgMonthlyUnits,
        bill: res.avgMonthlyBill,
        present: true,
      ));
    }

    return UscRecord(
      usc: res.usc.isNotEmpty ? res.usc : usc,
      discom: discom,
      consumerName: res.consumerName,
      address: res.address,
      fetchedAt: fetchedAt,
      months: months,
      sourceLabel: res.sourceLabel ?? '',
      unitsEstimated: unitsEstimated,
      category: res.category,
      // What the portal says about itself wins over what was picked on the screen.
      connection: connectionTypeFrom(res.category) ?? connection,
      loadKw: res.contractedLoadKw,
      phase: res.phaseType,
    );
  }
}
