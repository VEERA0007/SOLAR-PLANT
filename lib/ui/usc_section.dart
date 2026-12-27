import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/calc.dart';
import '../core/usc.dart';
import 'theme.dart';

/// A request to show a saved or fetched USC record in the lookup.
/// [refetch] true fills the form and asks for a fresh captcha; false shows the saved result.
class UscLoad {
  final UscRecord record;
  final bool refetch;
  const UscLoad(this.record, {this.refetch = false});
}

/// Shared between the USC lookup (inside the Monthly card) and the USC History card at the
/// bottom of the New Install page.
class UscLink {
  final ValueNotifier<UscLoad?> load = ValueNotifier<UscLoad?>(null);
  final ValueNotifier<List<UscRecord>> saved = ValueNotifier<List<UscRecord>>(const []);

  void dispose() {
    load.dispose();
    saved.dispose();
  }
}

/// USC lookup body: state and DISCOM interlink, USC field, fetch, official bill,
/// 12-month averages, chart and DISCOM ledger. Placed inside the Monthly card.
class UscSection extends StatefulWidget {
  final UscSource? source;
  final void Function(UscRecord record) onApply;
  final UscLink link;
  const UscSection({super.key, required this.link, required this.onApply, this.source});

  @override
  State<UscSection> createState() => _UscSectionState();
}

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Short state chip label as in the screens: TG, AP, OD, CHD.
String stateChipLabel(UscRegion r) => switch (r) {
      UscRegion.telangana => 'TG',
      UscRegion.andhra => 'AP',
      UscRegion.odisha => 'OD',
      UscRegion.chhattisgarh => 'CHD',
    };

String _monthLabel(DateTime d) => '${_monthShort[d.month - 1]} ${d.year}';

Widget uscPill(String text, Color c, {bool solid = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: solid ? c : c.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: .4)),
      ),
      child: Text(text, style: TextStyle(color: solid ? Colors.white : c, fontWeight: FontWeight.w800, fontSize: 11.5)),
    );

class _UscSectionState extends State<UscSection> {
  UscSource get _source => widget.source ?? const UnconfiguredUscSource();

  final usc = TextEditingController();
  final captcha = TextEditingController();
  /// Set when the portal asks for a security code: the id to send back and the image to show.
  String? captchaId;
  String? captchaImage;
  final pasteCtl = TextEditingController();
  final mobile = TextEditingController();
  UscRegion region = UscRegion.telangana;
  UscDiscom? discom = kDiscoms.first;
  bool busy = false;
  bool showLedger = true;
  bool showPaste = false;
  bool needMobile = false;

  /// LT or HT. The portals keep separate bill pages for each.
  UscConnection connection = UscConnection.lt;

  /// The months picked in the Past Year Bill History, as positions in the 12-month year (0 is the oldest).
  /// Null means the whole year.
  int? selFrom;
  int? selTo;
  String? pasteError;
  String? error;
  String? notice;
  UscRecord? result;

  @override
  void initState() {
    super.initState();
    widget.link.load.addListener(_onLoad);
    final pending = widget.link.load.value;
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onLoad();
      });
    }
  }

  @override
  void dispose() {
    widget.link.load.removeListener(_onLoad);
    usc.dispose();
    captcha.dispose();
    pasteCtl.dispose();
    mobile.dispose();
    super.dispose();
  }

  bool get _validUsc => validateUsc(usc.text, discom: discom, connection: connection) == null;

  void _resetPick() {
    selFrom = null;
    selTo = null;
  }

  /// The picked range as (from, to) positions inside a year of [n] months.
  (int, int) _picked(int n) {
    if (n == 0) return (0, 0);
    final a = selFrom ?? 0;
    final b = selTo ?? n - 1;
    final lo = a < 0 ? 0 : (a > n - 1 ? n - 1 : a);
    final hi = b < lo ? lo : (b > n - 1 ? n - 1 : b);
    return (lo, hi);
  }

  /// The saved lookup for this number, if there is one.
  UscRecord? _savedFor(String number, UscDiscom d) {
    for (final x in widget.link.saved.value) {
      if (x.usc == number && x.discom.code == d.code) return x;
    }
    return null;
  }

  UscRegion get _region => region;

  UscDiscom get _d => discom ?? kDiscoms.first;

  /// Shows a record sent from History or from the Units tab. Consumes the request.
  void _onLoad() {
    final req = widget.link.load.value;
    if (req == null || !mounted) return;
    widget.link.load.value = null;
    final r = req.record;
    setState(() {
      region = r.discom.region;
      discom = r.discom;
      connection = r.connection;
      usc.text = r.usc;
      error = null;
      pasteError = null;
      _resetPick();
      if (req.refetch) {
        result = null;
        captcha.clear();
        notice = 'Type the ${r.discom.code} captcha and tap Fetch to refresh.';
      } else {
        result = r;
        notice = null;
      }
    });
  }

  /// Matches the typed number to a DISCOM by its confirmed length rule.
  void _onNumberChanged() {
    if (connection == UscConnection.ht) {
      // An HT service number has no fixed length, so it is not matched to a DISCOM by its length.
      setState(() {
        error = null;
        notice = null;
      });
      return;
    }
    final candidates = detectDiscoms(usc.text);
    setState(() {
      error = null;
      // A number that already fits the chosen DISCOM stays with it. Only a misfit is moved by its length.
      final chosen = discom;
      final fits = chosen != null && validateUsc(usc.text, discom: chosen) == null;
      if (fits) {
        notice = null;
      } else if (candidates.length == 1 && candidates.first != discom) {
        final d = candidates.first;
        region = d.region;
        discom = d;
        result = null;
        captcha.clear();
        captchaId = null;
        captchaImage = null;
        notice = 'Matched ${d.region.label} (${d.code}) by USC length.';
      } else if (candidates.length > 1 && (discom == null || !candidates.contains(discom))) {
        notice = 'This length fits ${candidates.map((d) => d.code).join(' or ')}. Choose one.';
      } else {
        notice = null;
      }
    });
  }

  Future<void> _fetch() async {
    final d = discom;
    if (d == null) {
      setState(() => error = 'Choose a state and DISCOM first');
      return;
    }
    final problem = validateUsc(usc.text, discom: d, connection: connection);
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    final needsCaptcha = _source.needsCaptcha(d);
    // First fetch sends no code: the backend answers with the image to type.
    if (needsCaptcha && captchaId != null && captcha.text.trim().isEmpty) {
      setState(() => error = 'Type the security code shown below');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final r = await _source.fetch(
        usc: cleanServiceNumber(usc.text, connection),
        discom: d,
        captcha: needsCaptcha && captchaId != null ? captcha.text.trim() : null,
        captchaId: needsCaptcha ? captchaId : null,
        mobile: _source.offersMobile(d) && mobile.text.trim().isNotEmpty ? mobile.text.trim() : null,
        connection: connection,
      );
      if (!mounted) return;
      // Months saved earlier for the same number are kept, so a new lookup only ever adds to the history.
      final earlier = _savedFor(r.usc, d);
      final rec = earlier == null ? r : r.withEarlierMonthsFrom(earlier);
      final kept = rec.months.length - r.months.length;
      setState(() {
        busy = false;
        result = rec;
        connection = rec.connection;
        _resetPick();
        captchaId = null;
        captchaImage = null;
        if (kept > 0) notice = 'Kept $kept earlier month${kept == 1 ? '' : 's'} you saved for this USC.';
        // Only the latest bill came back: open the paste box so the rest can be added.
        if (rec.billedCount < 12 && (d.coverage != UscCoverage.twelveMonths || rec.connection == UscConnection.ht)) showPaste = true;
      });
      await _saveToHistory(rec);
    } on UscCaptchaRequired catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.message;
        captchaId = e.captchaId;
        captchaImage = e.image;
        captcha.clear();
      });
    } on UscMobileRequired catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.message;
        needMobile = true;
      });
    } on UscException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = e.message;
        captcha.clear();
        // An HT number is not on the public lookup. Open the paste box so the HT page rows can go in.
        if (connection == UscConnection.ht) showPaste = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error = 'Could not reach ${d.code}. Check the connection and try again.';
      });
    }
  }

  Future<void> _saveToHistory(UscRecord r) async {
    final next = [r, ...widget.link.saved.value.where((s) => !(s.usc == r.usc && s.discom.code == r.discom.code))];
    widget.link.saved.value = next;
    await UscStore.save(next);
  }

  Future<void> _openPortal(UscDiscom d, {UscConnection? connection}) async {
    final url = portalUrlFor(d, connection: connection ?? this.connection);
    if (url == null) {
      toast(context, 'Portal link for ${d.code} is not set yet');
      return;
    }
    await _openUrl(url);
  }

  Future<void> _openUrl(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) toast(context, 'Could not open $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _interlink(),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
            child: Text(connection == UscConnection.ht ? 'HT Service Number' : 'Unique Service Number (USC No.)',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        if (usc.text.isNotEmpty)
          uscPill(_validUsc ? (connection == UscConnection.ht ? 'HT Number Ready' : 'USC Format Ready') : 'Check USC format', _validUsc ? C.sky : C.red),
      ]),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) {
        final narrow = c.maxWidth < 300;
        final field = TextField(
          controller: usc,
          keyboardType: connection == UscConnection.ht ? TextInputType.text : TextInputType.number,
          onChanged: (_) => _onNumberChanged(),
          decoration: InputDecoration(
            hintText: connection == UscConnection.ht ? 'Enter HT service number' : 'Enter USC number',
            isDense: true,
            prefixIcon: Icon(Icons.search, color: C.mute),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _validUsc ? C.green : C.line, width: 1.4)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: C.green, width: 1.6)),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
        final button = FilledButton.icon(
          onPressed: busy ? null : _fetch,
          style: FilledButton.styleFrom(backgroundColor: C.orange, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14)),
          icon: busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.sync, size: 18),
          label: Text(busy ? 'Fetching…' : 'Fetch Govt Bill', style: const TextStyle(fontWeight: FontWeight.w800)),
        );
        if (narrow) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [field, const SizedBox(height: 10), button]);
        }
        return Row(children: [Expanded(child: field), const SizedBox(width: 10), button]);
      }),
      if (_source.needsCaptcha(_d)) ...[
        const SizedBox(height: 8),
        if (captchaImage != null && decodeCaptchaImage(captchaImage!) != null) ...[
          Container(
            height: 56,
            alignment: Alignment.centerLeft,
            child: Image.memory(decodeCaptchaImage(captchaImage!)!, fit: BoxFit.contain, gaplessPlayback: true),
          ),
          const SizedBox(height: 8),
        ],
        Row(children: [
          SizedBox(
            width: 150,
            child: TextField(
              controller: captcha,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Captcha',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text('Enter the captcha shown on ${_d.code}', style: TextStyle(color: C.mute, fontSize: 12))),
        ]),
      ],
      if (_source.offersMobile(_d) || needMobile) ...[
        const SizedBox(height: 8),
        SizedBox(
          width: 220,
          child: TextField(
            controller: mobile,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Mobile linked to USC',
              counterText: '',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(needMobile ? '${_d.code} asked for it. Type it and tap Fetch again.' : 'Only needed if ${_d.code} asks for it.',
            style: TextStyle(color: C.mute, fontSize: 12)),
      ],
      if (_validUsc && discom != null) ...[
        const SizedBox(height: 10),
        Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: C.mute, height: 1.4), children: [
          WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(Icons.check, size: 15, color: C.green)),
          if (connection == UscConnection.ht) ...[
            TextSpan(text: ' Valid HT service number', style: TextStyle(color: C.green, fontWeight: FontWeight.w800)),
            TextSpan(text: ' · ${_d.region.label} (${_d.code}) · HT connection'),
          ] else ...[
            TextSpan(text: ' Valid USC format', style: TextStyle(color: C.green, fontWeight: FontWeight.w800)),
            TextSpan(text: ' · ${cleanUscNumber(usc.text).length}-digit USC No matched ${_d.region.label} (${_d.code}) · USC Number (Unique Service No.)'),
          ],
        ])),
      ],
      if (error != null) ...[
        const SizedBox(height: 10),
        Text(error!, style: TextStyle(color: C.red, fontWeight: FontWeight.w700, fontSize: 13)),
      ],
      if (notice != null) ...[
        const SizedBox(height: 10),
        Text(notice!, style: TextStyle(color: C.amber, fontWeight: FontWeight.w700, fontSize: 13)),
      ],
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => showPaste = !showPaste),
          icon: const Icon(Icons.content_paste, size: 16),
          label: Text(showPaste ? 'Hide paste' : 'Paste bills from portal instead'),
        ),
      ),
      if (showPaste) _pasteBox(),
      const SizedBox(height: 10),
      _infoBox(
        Icons.receipt_long_outlined,
        connection == UscConnection.ht || _d.coverage != UscCoverage.twelveMonths ? C.amber : C.green,
        connection == UscConnection.ht
            ? 'HT bills are on the ${_d.code} HT bill page. Tap Fetch to try the public lookup first. If the number is not found, open the HT page with the link above and paste the rows here.'
            : _d.coverage == UscCoverage.twelveMonths
                ? 'Monthly units & bills are synced automatically from the official ${_d.code} portal.'
                : '${_d.code} gives the latest bill when you tap Fetch. For the earlier months, paste the history from the official portal.',
      ),
      if (r != null) ..._resultBlocks(r),
    ]);
  }

  /// "4-State DISCOM Portal Interlink": the past-year picker, state chips, DISCOM buttons and LT / HT.
  Widget _interlink() {
    final d = _d;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.public, color: C.orange, size: 20),
          const SizedBox(width: 8),
          const Expanded(child: Text('4-State DISCOM Portal Interlink', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          uscPill('Auto-Detected: ${d.code}', C.green),
        ]),
        const SizedBox(height: 12),
        _pastYearBox(),
        const SizedBox(height: 12),
        Row(children: [
          for (final reg in UscRegion.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _stateButton(reg),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Text('${_region.label}: ${d.code}', style: TextStyle(color: C.text, fontSize: 14)),
          ),
          InkWell(
            onTap: () => _openPortal(d),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Bill History Portal', style: TextStyle(color: C.blue, fontWeight: FontWeight.w800, fontSize: 13)),
              const SizedBox(width: 4),
              Icon(Icons.open_in_new, size: 14, color: C.blue),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: _coveragePill(d)),
        const Divider(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final x in discomsFor(_region)) _discomButton(x)]),
        const SizedBox(height: 12),
        _connectionToggle(),
      ]),
    );
  }

  /// LT (houses, shops) or HT (factories, big loads). The portals keep separate bill pages for each.
  Widget _connectionToggle() {
    Widget chip(UscConnection c) {
      final on = connection == c;
      return GestureDetector(
        key: ValueKey('conn-${c.code}'),
        onTap: () => setState(() {
          if (connection == c) return;
          connection = c;
          result = null;
          error = null;
          notice = null;
          captcha.clear();
          captchaId = null;
          captchaImage = null;
          _resetPick();
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: on ? C.chipBlue : C.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? C.blue : C.line, width: on ? 1.6 : 1),
          ),
          child: Text('${c.code} (${c.label})', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: on ? C.blue : C.text)),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text('Connection:', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 13)),
      for (final c in UscConnection.values) chip(c),
    ]);
  }

  /// The 12 months ending this month, with no figures. Shown before a bill is fetched.
  List<UscMonth> _emptyYear() {
    final now = DateTime.now();
    final end = now.year * 12 + (now.month - 1);
    return [for (var k = end - 11; k <= end; k++) UscMonth(month: uscKeyLabel(k), units: 0, bill: 0, onPortal: false)];
  }

  /// "Past Year Bill History": the 12 months the lookup covers, locked to one year. After a lookup the months can be
  /// picked. One month shows that month's bill. A second month shows everything from the first to the second.
  Widget _pastYearBox() {
    final r = result;
    final enabled = r != null;
    final slots = r == null ? _emptyYear() : r.pastYear;
    final (a, b) = _picked(slots.length);
    final String summary;
    if (!enabled || slots.isEmpty) {
      summary = 'Fetch a bill to pick months. The year is locked to the last 12 months.';
    } else if (a == 0 && b == slots.length - 1) {
      summary = 'Whole year: ${slots.first.month} to ${slots.last.month}';
    } else if (a == b) {
      summary = 'Showing ${slots[a].month}';
    } else {
      summary = 'Showing ${slots[a].month} to ${slots[b].month} · ${b - a + 1} months';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.amber.withValues(alpha: .08), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.amber.withValues(alpha: .35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.event_note_outlined, color: C.amber, size: 18),
          const SizedBox(width: 8),
          const Expanded(child: Text('Past Year Bill History', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF9A4A00)))),
          uscPill('1 Year · Locked', C.orange, solid: true),
        ]),
        const SizedBox(height: 6),
        Text(
          slots.isEmpty
              ? 'No months found yet'
              : '${slots.first.month} to ${slots.last.month}${enabled ? ' · tap a month, or tap a second month for a range' : ''}',
          style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.35),
        ),
        const SizedBox(height: 10),
        PastYearPicker(
          slots: slots,
          from: a,
          to: b,
          enabled: enabled && slots.isNotEmpty,
          onChange: (f, t) => setState(() {
            selFrom = f;
            selTo = t;
          }),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text(summary, key: const ValueKey('year-summary'), style: TextStyle(color: C.orange, fontWeight: FontWeight.w800, fontSize: 12.5))),
          if (enabled && slots.length == 12) ...[
            TextButton(
              key: const ValueKey('year-whole'),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32)),
              onPressed: () => setState(_resetPick),
              child: const Text('Whole year'),
            ),
            TextButton(
              key: const ValueKey('year-last3'),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32)),
              onPressed: () => setState(() {
                selFrom = 9;
                selTo = 11;
              }),
              child: const Text('Last 3 months'),
            ),
          ],
        ]),
      ]),
    );
  }

  Widget _stateButton(UscRegion reg) {
    final on = region == reg;
    return GestureDetector(
      onTap: () => setState(() {
        region = reg;
        discom = discomsFor(reg).first;
        result = null;
        error = null;
        notice = null;
        captcha.clear();
        _resetPick();
      }),
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? C.orange : C.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? C.orange : C.line),
        ),
        child: Text(stateChipLabel(reg), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: on ? Colors.white : C.text)),
      ),
    );
  }

  Widget _discomButton(UscDiscom x) {
    final on = discom == x;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() {
        discom = x;
        result = null;
        error = null;
        notice = null;
        captcha.clear();
        _resetPick();
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: on ? C.chipBlue : C.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? C.blue : C.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(x.code, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: C.text)),
          const SizedBox(width: 6),
          Icon(Icons.open_in_new, size: 13, color: C.mute),
        ]),
      ),
    );
  }

  List<Widget> _resultBlocks(UscRecord r) {
    final year = r.pastYear;
    final (a, b) = _picked(year.length);
    final picked = year.isEmpty ? <UscMonth>[] : year.sublist(a, b + 1);
    // The averages follow the picked months: one month, a range, or the whole year.
    final pr = year.isEmpty ? r : r.onlyRange(a, b);
    final whole = year.isEmpty || (a == 0 && b == year.length - 1);
    final n = pr.billedCount;
    final total = picked.length;
    final String unitsTitle;
    final String billTitle;
    if (whole) {
      unitsTitle = '$n-Mo Verified Avg Units';
      billTitle = '$n-Mo Verified Avg Bill';
    } else if (total == 1) {
      unitsTitle = '${picked.first.month} Units';
      billTitle = '${picked.first.month} Bill';
    } else {
      unitsTitle = '$n-Mo Avg Units';
      billTitle = '$n-Mo Avg Bill';
    }
    return [
      const SizedBox(height: 14),
      // USC card, with who and where the connection is
      Panel(
        border: C.green.withValues(alpha: .5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.check_circle_outline, color: C.green),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('USC #${r.usc}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  uscPill('${r.verifiedMonths}/${r.months.length} Portal Verified', C.green),
                  if (r.pastedMonths > 0) uscPill('${r.pastedMonths} Pasted', C.sky),
                  uscPill(r.connection.code, C.blue),
                ]),
                const SizedBox(height: 6),
                Text(
                    r.fetchedMonths > 0
                        ? '${r.discom.region.label} (${r.discom.code}) · Verified live from the official DISCOM portal${r.sourceLabel.isEmpty ? '' : ' · ${r.sourceLabel}'}'
                        : '${r.discom.region.label} (${r.discom.code}) · Rows pasted from the official DISCOM portal',
                    style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.35)),
                Text('Live Sync: ${_stamp(r.fetchedAt)} IST', style: TextStyle(color: C.green, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ]),
            ),
            Column(children: [
              IconButton(
                tooltip: 'Fetch again',
                onPressed: () => setState(() {
                  result = null;
                  captcha.clear();
                  _resetPick();
                  notice = 'Type the ${r.discom.code} captcha and tap Fetch to refresh.';
                }),
                icon: Icon(Icons.refresh, color: C.mute),
              ),
              OutlinedButton(
                onPressed: () => _openPortal(r.discom, connection: r.connection),
                child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('Portal'), const SizedBox(width: 4), Icon(Icons.open_in_new, size: 14, color: C.blue)]),
              ),
            ]),
          ]),
          const Divider(height: 22),
          _details(r),
        ]),
      ),
      if (r.bill != null) ...[const SizedBox(height: 12), _officialBill(r)],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _avgCard(unitsTitle, '${pr.avgUnits.round()} kWh', 'Total (${_range(pr)}): ${groupIndian(pr.totalUnits12.round())} kWh', C.amber)),
        const SizedBox(width: 10),
        Expanded(child: _avgCard(billTitle, '₹${groupIndian(pr.avgBill.round())}', 'Period ${_money2(pr.totalBill12)} · Peak ${_peak(pr)}', C.green)),
      ]),
      if (n == 0) ...[
        const SizedBox(height: 8),
        _infoBox(Icons.info_outline, C.amber, 'No bill was found for the months picked. Pick other months, or paste the missing rows.'),
      ],
      const SizedBox(height: 12),
      Row(children: [
        Icon(Icons.trending_up, size: 18, color: C.green),
        const SizedBox(width: 6),
        Expanded(child: Text('${_range(pr)} (${n}M ${r.pastedMonths > 0 ? 'Verified + Pasted' : 'Live'})', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        Text('Blended ₹${pr.blendedRate.toStringAsFixed(2)}/kWh', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: C.green)),
      ]),
      const SizedBox(height: 8),
      if (year.isNotEmpty)
        Panel(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
          child: Column(children: [
            BarChart(
              height: 130,
              series: [BarSeries('Units', [for (final m in year) m.units], C.green)],
              labels: [for (final m in year) m.month.split(' ').first],
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text('#1 Verified: ${r.billed.isEmpty ? year.first.month : r.billed.first.month}', style: TextStyle(color: C.mute, fontSize: 12))),
              Text('Latest: ${r.billed.isEmpty ? year.last.month : r.billed.last.month}', style: TextStyle(color: C.green, fontWeight: FontWeight.w700, fontSize: 12)),
            ]),
          ]),
        ),
      ..._historyNote(r),
      const SizedBox(height: 12),
      Row(children: [
        uscPill('Govt DISCOM Bills', C.green),
        const Spacer(),
        InkWell(
          onTap: () => setState(() => showLedger = !showLedger),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(showLedger ? 'Hide $total-Mo DISCOM Bills' : 'Show $total-Mo DISCOM Bills', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            Icon(showLedger ? Icons.expand_less : Icons.expand_more, size: 18),
          ]),
        ),
      ]),
      if (showLedger) _ledger(picked),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: n == 0 ? null : () => widget.onApply(pr),
          child: Text(
            n == 0 ? 'No bills in the picked months' : 'Synced (${_range(pr)}): ${pr.avgUnits.round()} kWh/mo · ₹${groupIndian(pr.avgBill.round())}/mo',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ),
    ];
  }

  /// Who and where: the DISCOM, LT or HT, the name on the connection, its contracted load and its address.
  /// A detail the portal did not give is shown as such, not left out.
  Widget _details(UscRecord r) {
    final d = r.discom;
    final name = r.consumerName.trim();
    final address = r.address.trim();
    final load = r.loadKw;
    final phase = switch (r.phase) {
      'three_phase' => ' · 3-phase',
      'single_phase' => ' · 1-phase',
      _ => '',
    };
    final loadText = (load != null && load > 0)
        ? '${load == load.roundToDouble() ? load.round() : load.toStringAsFixed(2)} kW$phase'
        : null;
    final category = r.category.trim();
    final rows = <(String, String?)>[
      ('DISCOM', '${d.code} · ${d.name}'),
      ('Connection', '${r.connection.code} (${r.connection.label})${category.isEmpty ? '' : ' · $category'}'),
      ('Name', name.isEmpty ? null : name),
      ('Contract load', loadText),
      ('Address', address.isEmpty ? null : address),
    ];
    return Column(key: const ValueKey('usc-details'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 104, child: Text(row.$1, style: TextStyle(color: C.mute, fontSize: 12.5, fontWeight: FontWeight.w700))),
            Expanded(
              child: row.$2 == null
                  ? Text('Not shown by ${d.code}', style: TextStyle(color: C.mute, fontSize: 12.5, fontStyle: FontStyle.italic))
                  : Text(row.$2!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, height: 1.3)),
            ),
          ]),
        ),
    ]);
  }

  Widget _officialBill(UscRecord r) {
    final b = r.bill!;
    return Panel(
      border: C.blue.withValues(alpha: .5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          uscPill('OFFICIAL DISCOM BILL', C.blue, solid: true),
          const Spacer(),
          OutlinedButton(
            onPressed: () => _openPortal(r.discom),
            child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('Official e-Bill'), const SizedBox(width: 4), Icon(Icons.open_in_new, size: 14, color: C.blue)]),
          ),
        ]),
        const SizedBox(height: 10),
        Text('Bill #${b.billNo}', style: TextStyle(color: C.blue, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('${b.billUnits.round()} kWh · ₹${groupIndian(b.billAmount.round())}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 28)),
        ),
        Text('${r.consumerName} · USC ${r.usc}', style: TextStyle(color: C.blue, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('ERO: ${b.ero} · Sec: ${b.section} · Meter: ${b.meterNo}', style: TextStyle(color: C.mute, fontSize: 12.5)),
        if (r.address.isNotEmpty) Text(r.address, style: TextStyle(color: C.mute, fontSize: 12.5)),
        const Divider(height: 22),
        _kv2('Category', b.category, 'Load/Phase', b.loadPhase),
        _kv2('Meter', b.meterReading, 'Bill Date', b.billDate),
        _kv2('Due Date', b.dueDate, 'Last Paid', b.lastPaid),
        _kv2('Disconn. Date', b.disconnDate, 'Total Payable', '₹${groupIndian(b.totalPayable.round())}'),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GOVT BILL CHARGE BREAKUP (${r.discom.code} OFFICIAL API)', style: TextStyle(color: C.blue, fontWeight: FontWeight.w800, fontSize: 12)),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 8, children: [
              for (final c in b.charges)
                SizedBox(
                  width: 140,
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Flexible(child: Text(c.label, style: TextStyle(color: C.mute, fontSize: 12.5))),
                    Text(c.amount.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  ]),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  /// Ledger: header row, then every month with its bill, paid and balance lines.
  Widget _ledger(List<UscMonth> ledger) {
    final rows = ledger.reversed.toList();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(children: [
            Expanded(flex: 5, child: Text('Month (Govt Ledger)', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 11.5))),
            Expanded(flex: 3, child: Text('Units (kWh)', textAlign: TextAlign.right, style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 11.5))),
            Expanded(flex: 3, child: Text('DISCOM Bill (₹)', textAlign: TextAlign.right, style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 11.5))),
          ]),
        ),
        const Divider(height: 1),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: rows.length,
            itemBuilder: (context, i) => _ledgerRow(rows, i),
          ),
        ),
      ]),
    );
  }

  Widget _ledgerRow(List<UscMonth> rows, int i) {
    final m = rows[i];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: m.onPortal ? C.green.withValues(alpha: .06) : Colors.transparent,
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            flex: 5,
            child: Row(children: [
              Text('${i + 1}.', style: TextStyle(color: C.mute, fontSize: 12.5)),
              const SizedBox(width: 6),
              Flexible(child: Text(m.month, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5), overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 6),
              if (!m.onPortal) uscPill('No bill', C.amber) else if (m.present) uscPill('Present', C.sky) else if (m.pasted) uscPill('Pasted', C.sky) else uscPill('Govt', C.green),
            ]),
          ),
          Expanded(flex: 3, child: Text(m.onPortal ? '${m.units.round()} kWh' : '—', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, color: m.onPortal ? null : C.mute))),
          Expanded(
            flex: 3,
            child: Text(m.onPortal ? '₹${groupIndian(m.bill.round())}' : '—', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w800, color: m.onPortal ? C.green : C.mute)),
          ),
        ]),
        if (m.onPortal) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Wrap(spacing: 12, children: [
              Text('Bill: ₹${groupIndian(m.bill.round())}', style: TextStyle(color: C.mute, fontSize: 12)),
              if (m.paid > 0 || m.balance > 0) ...[
                Text('Paid: ₹${groupIndian(m.paid.round())}', style: TextStyle(color: C.green, fontSize: 12, fontWeight: FontWeight.w700)),
                Text('Bal: ₹${groupIndian(m.balance.round())}', style: TextStyle(color: C.mute, fontSize: 12)),
              ],
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _pasteBox() {
    final d = discom;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          'Copy the history rows from the ${d?.code ?? 'DISCOM'} portal and paste them here, one month per line: the month, then the units, then the bill. Example: Nov 2025 360 2580. Other month styles such as NOV-2025, 11/2025 or 01-Nov-2025 also work.',
          style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.35),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: pasteCtl,
          minLines: 4,
          maxLines: 8,
          decoration: InputDecoration(hintText: 'Nov 2025 360 2580', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ),
        if (pasteError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(pasteError!, style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: _importPaste, child: const Text('Use pasted bills')),
        ),
      ]),
    );
  }

  void _importPaste() {
    final d = discom;
    final problem = validateUsc(usc.text, discom: d, connection: connection);
    if (d == null || problem != null) {
      setState(() => pasteError = problem ?? 'Choose a state and DISCOM first');
      return;
    }
    final parsed = parsePastedBills(pasteCtl.text);
    if (parsed.months.isEmpty) {
      setState(() => pasteError = 'No rows found. Each line needs a month, units and bill, e.g. Nov 2025 360 2580');
      return;
    }
    final number = cleanServiceNumber(usc.text, connection);
    final current = result;
    // Rows pasted after a fetch are added to that fetch, so the latest bill and the history sit together.
    // With no fetch on screen they are added to what was saved for this number, so its name and months stay.
    final base = (current != null && current.usc == number && current.discom.code == d.code) ? current : _savedFor(number, d);
    final merged = base != null
        ? base.withPastedMonths(parsed.months)
        : UscRecord(usc: number, discom: d, consumerName: '', months: parsed.months, fetchedAt: DateTime.now(), connection: connection);
    setState(() {
      pasteError = null;
      error = null;
      showPaste = false;
      pasteCtl.clear();
      _resetPick();
      notice = parsed.skipped > 0
          ? '${parsed.skipped} line(s) could not be read and were skipped. ${parsed.months.length} months imported.'
          : 'Imported ${parsed.months.length} months from the pasted portal rows.';
      result = merged;
    });
    _saveToHistory(merged);
  }

  /// Shows how complete the history is and, when it is short, how to get the rest.
  List<Widget> _historyNote(UscRecord r) {
    final found = r.billedCount;
    final widgets = <Widget>[];
    if (r.unitsEstimated) {
      widgets.add(const SizedBox(height: 8));
      widgets.add(_infoBox(Icons.info_outline, C.amber,
          'This lookup gives the bill amount only. The units are worked out from the amount, so they are close but not exact. The portal history page has the exact units.'));
    }
    if (found < 12) {
      final d = r.discom;
      final missing = [
        for (final m in r.pastYear)
          if (!(m.onPortal && (m.units > 0 || m.bill > 0))) m.month,
      ];
      final String why;
      if (r.connection == UscConnection.ht) {
        why = '${d.code} keeps HT bills on its HT bill page. Only $found of 12 months were found, and the averages use just those.';
      } else {
        switch (d.coverage) {
          case UscCoverage.twelveMonths:
            why = 'Only $found of 12 months came back from ${d.code}. Tap Fetch again, or add the missing months by paste.';
          case UscCoverage.latestOnly:
            why = '${d.code} shows only the latest bill on its public website. Only $found of 12 months were found, and the averages use just those.';
          case UscCoverage.loginOnly:
            why = '${d.code} keeps the bill history behind the consumer login. Only $found of 12 months were found, and the averages use just those.';
        }
      }
      final steps = d.stepsFor(r.connection);
      widgets.add(const SizedBox(height: 8));
      widgets.add(Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.amber.withValues(alpha: .08), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.amber.withValues(alpha: .4))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(why, style: TextStyle(color: C.text, fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.4)),
          if (missing.isNotEmpty && missing.length < 12) ...[
            const SizedBox(height: 6),
            Text('No bill yet for: ${missing.join(', ')}.', key: const ValueKey('missing-months'), style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.4)),
          ],
          if (steps.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('To fill the 12 months: $steps', style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.4)),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (portalUrlFor(d, connection: r.connection) != null)
              OutlinedButton.icon(
                onPressed: () => _openPortal(d, connection: r.connection),
                icon: const Icon(Icons.open_in_new, size: 15),
                label: Text(r.connection == UscConnection.ht ? 'Open ${d.code} HT bill page' : 'Open ${d.code} history page'),
              ),
            if (r.connection == UscConnection.lt && d.altPortalUrl.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _openUrl(d.altPortalUrl),
                icon: const Icon(Icons.open_in_new, size: 15),
                label: Text('Open ${d.altPortalLabel} page'),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: C.orange, foregroundColor: Colors.white),
              onPressed: () => setState(() => showPaste = true),
              icon: const Icon(Icons.content_paste, size: 15),
              label: const Text('Paste history'),
            ),
          ]),
        ]),
      ));
    }
    return widgets;
  }

  /// One line under the DISCOM names saying what this DISCOM's public site can give.
  Widget _coveragePill(UscDiscom d) {
    if (connection == UscConnection.ht) return uscPill('HT bills: open the HT page · paste the rows', C.amber);
    return switch (d.coverage) {
      UscCoverage.twelveMonths => uscPill('Fetch gives 12 months automatically', C.green),
      UscCoverage.latestOnly => uscPill('Fetch gives the latest bill · paste the rest', C.amber),
      UscCoverage.loginOnly => uscPill('Needs portal login · paste the history', C.amber),
    };
  }

  // ---- small helpers ----

  Widget _infoBox(IconData ic, Color c, String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.withValues(alpha: .08), borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: .3))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ic, size: 18, color: c),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: C.text))),
        ]),
      );

  Widget _avgCard(String label, String value, String sub, Color c) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.withValues(alpha: .1), borderRadius: BorderRadius.circular(16), border: Border.all(color: c.withValues(alpha: .4))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 24))),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(color: C.mute, fontSize: 11.5, height: 1.3)),
        ]),
      );

  Widget _kv2(String a, String av, String b, String bv) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text.rich(TextSpan(style: TextStyle(color: C.text, fontSize: 13), children: [
            TextSpan(text: '$a: ', style: TextStyle(color: C.mute)),
            TextSpan(text: av, style: const TextStyle(fontWeight: FontWeight.w800)),
          ]))),
          Expanded(child: Text.rich(TextSpan(style: TextStyle(color: C.text, fontSize: 13), children: [
            TextSpan(text: '$b: ', style: TextStyle(color: C.mute)),
            TextSpan(text: bv, style: const TextStyle(fontWeight: FontWeight.w800)),
          ]))),
        ]),
      );

  /// "Dec 2025 to Nov 2026", or one month, over the months that have a bill.
  String _range(UscRecord r) {
    final l = r.billed;
    if (l.isEmpty) return 'no bills';
    return l.first.month == l.last.month ? l.first.month : '${l.first.month} to ${l.last.month}';
  }

  String _peak(UscRecord r) {
    final l = r.billed;
    if (l.isEmpty) return '-';
    var best = l.first;
    for (final m in l) {
      if (m.bill > best.bill) best = m;
    }
    return best.month;
  }

  String _money2(double v) {
    final paise = (v * 100).round();
    return '₹${groupIndian(paise ~/ 100)}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  String _stamp(DateTime t) {
    final l = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)} ${_monthShort[l.month - 1]} ${l.year}, ${two(l.hour)}:${two(l.minute)}';
  }
}

/// The 12 months of the past year as chips. Tap one month to pick it. Tap a second month to pick every month
/// between the two. A dot under a month means the portal had a bill for it.
class PastYearPicker extends StatelessWidget {
  /// The 12 months, oldest first.
  final List<UscMonth> slots;

  /// The picked range, as positions in [slots]. Both ends are included.
  final int from;
  final int to;
  final bool enabled;
  final void Function(int from, int to) onChange;

  const PastYearPicker({
    super.key,
    required this.slots,
    required this.from,
    required this.to,
    required this.enabled,
    required this.onChange,
  });

  /// What a tap on month [i] picks while [from] to [to] is picked. One month picked: the tap makes a range.
  /// A range picked: the tap starts again with that one month.
  static (int, int) pick(int i, int from, int to) {
    if (from != to) return (i, i);
    return i < from ? (i, from) : (from, i);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      const gap = 6.0;
      final w = (c.maxWidth - gap * 5) / 6;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (var i = 0; i < slots.length; i++) _chip(i, w),
      ]);
    });
  }

  Widget _chip(int i, double w) {
    final m = slots[i];
    final on = enabled && i >= from && i <= to;
    final has = m.onPortal && (m.units > 0 || m.bill > 0);
    final parts = m.month.split(' ');
    final yr = parts.length > 1 && parts.last.length >= 2 ? "'${parts.last.substring(parts.last.length - 2)}" : '';
    return GestureDetector(
      key: ValueKey('year-chip-$i'),
      onTap: enabled
          ? () {
              final p = pick(i, from, to);
              onChange(p.$1, p.$2);
            }
          : null,
      child: Container(
        width: w,
        height: 48,
        decoration: BoxDecoration(
          color: on ? C.orange : C.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? C.orange : C.line),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(parts.first, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: on ? Colors.white : (enabled ? C.text : C.mute))),
          Text(yr, style: TextStyle(fontSize: 10, color: on ? Colors.white70 : C.mute)),
          const SizedBox(height: 2),
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(shape: BoxShape.circle, color: has ? (on ? Colors.white : C.green) : Colors.transparent),
          ),
        ]),
      ),
    );
  }
}

/// "USC History": every saved lookup, as a drop-down. Closed it takes one line. Open it lists the saved numbers,
/// and one tap on a number shows that lookup again, as it was.
class UscHistory extends StatefulWidget {
  final UscLink link;
  final void Function(UscLoad request) onOpen;
  const UscHistory({super.key, required this.link, required this.onOpen});

  @override
  State<UscHistory> createState() => _UscHistoryState();
}

class _UscHistoryState extends State<UscHistory> {
  bool open = false;

  /// The saved lookup shown last, as "CODE|number".
  String? picked;
  final filter = TextEditingController();

  @override
  void dispose() {
    filter.dispose();
    super.dispose();
  }

  static String _id(UscRecord r) => '${r.discom.code}|${r.usc}';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<UscRecord>>(
      valueListenable: widget.link.saved,
      builder: (context, saved, _) {
        if (saved.isEmpty) return const SizedBox.shrink();
        final q = filter.text.trim().toLowerCase();
        final shown = q.isEmpty
            ? saved
            : [
                for (final x in saved)
                  if (x.usc.toLowerCase().contains(q) || x.consumerName.toLowerCase().contains(q) || x.discom.code.toLowerCase().contains(q)) x,
              ];
        final current = [
          for (final x in saved)
            if (_id(x) == picked) x,
        ];
        final String sub;
        if (open) {
          sub = 'Tap a number to show it again';
        } else if (current.isNotEmpty) {
          sub = 'Showing #${current.first.usc} · ${current.first.discom.code}';
        } else {
          sub = 'Tap to choose from your saved USC numbers';
        }
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            InkWell(
              key: const ValueKey('usc-history-toggle'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => open = !open),
              child: Row(children: [
                CircleAvatar(radius: 18, backgroundColor: C.chipBlue, child: Icon(Icons.history, color: C.blue, size: 19)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('USC History', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(sub, style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.35)),
                  ]),
                ),
                uscPill('${saved.length} Saved', C.mute),
                const SizedBox(width: 4),
                Icon(open ? Icons.expand_less : Icons.expand_more, color: C.mute),
              ]),
            ),
            if (open) ...[
              const SizedBox(height: 10),
              if (saved.length > 5) ...[
                TextField(
                  key: const ValueKey('usc-history-filter'),
                  controller: filter,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search a number or name',
                    isDense: true,
                    prefixIcon: Icon(Icons.search, color: C.mute),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (shown.isEmpty)
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('No saved number matches.', style: TextStyle(color: C.mute)))
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (context, i) => _row(shown[i], saved),
                  ),
                ),
            ],
          ]),
        );
      },
    );
  }

  Widget _row(UscRecord x, List<UscRecord> saved) {
    final on = _id(x) == picked;
    return InkWell(
      key: ValueKey('usc-history-${x.usc}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        setState(() {
          picked = _id(x);
          open = false;
        });
        widget.onOpen(UscLoad(x));
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
        decoration: BoxDecoration(
          color: on ? C.chipBlue : C.card2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? C.blue : C.line),
        ),
        child: Row(children: [
          Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: on ? C.blue : C.mute),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('#${x.usc}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                uscPill(x.discom.code, C.amber),
                if (x.connection == UscConnection.ht) uscPill('HT', C.sky),
              ]),
              const SizedBox(height: 2),
              Text(
                '${x.consumerName.isEmpty ? 'Consumer' : x.consumerName} · ${x.billedCount}/12 months · Avg ${x.avgUnits.round()} kWh/mo · ₹${groupIndian(x.avgBill.round())}/mo',
                style: TextStyle(color: C.mute, fontSize: 12, height: 1.3),
              ),
            ]),
          ),
          PopupMenuButton<String>(
            key: ValueKey('usc-history-more-${x.usc}'),
            tooltip: 'More',
            icon: Icon(Icons.more_vert, color: C.mute, size: 20),
            onSelected: (v) async {
              if (v == 'rerun') {
                setState(() => open = false);
                widget.onOpen(UscLoad(x, refetch: true));
              } else {
                final next = saved.where((y) => _id(y) != _id(x)).toList();
                if (picked == _id(x)) picked = null;
                widget.link.saved.value = next;
                await UscStore.save(next);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rerun', child: Text('Re-run fetch')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ]),
      ),
    );
  }
}

/// Official page where the bill history is opened. Null when none is set, so no link is shown.
String? portalUrlFor(UscDiscom d, {UscConnection connection = UscConnection.lt}) {
  final u = d.portalFor(connection);
  return u.isEmpty ? null : u;
}
