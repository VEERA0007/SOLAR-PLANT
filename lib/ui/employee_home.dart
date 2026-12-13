import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerPhase;
import '../core/calc.dart';
import '../core/emp_data.dart';
import '../core/fleet.dart';
import '../core/live_location.dart';
import '../core/store.dart';
import 'emp_approvals.dart';
import 'emp_attendance.dart';
import 'emp_leads.dart';
import 'emp_quick_estimate.dart';
import 'brand.dart';
import 'emp_quotation.dart';
import 'live_location_page.dart';
import 'om_alerts.dart';
import 'photo.dart';
import 'profile_dialog.dart';
import 'settings_dialog.dart';
import 'theme.dart';

/// Home for signed-in employees: a work dashboard with the four everyday tools and the inverter fleet.
class EmployeeHomePage extends StatefulWidget {
  final AppState state;

  /// The phone's live position and address for the welcome card. Tests pass a fake one.
  final LiveLocation? location;
  const EmployeeHomePage({super.key, required this.state, this.location});
  @override
  State<EmployeeHomePage> createState() => _EmployeeHomePageState();
}

class _EmployeeHomePageState extends State<EmployeeHomePage> {
  Timer? _tick, _locTick;
  DateTime _now = DateTime.now();
  late final LiveLocation _loc = widget.location ?? LiveLocation();

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _loc.addListener(_onLoc);
    _loc.refreshOnce();
    // keeps the address on the card up to date while the app stays open
    _locTick = Timer.periodic(const Duration(minutes: 5), (_) => _loc.refreshOnce());
  }

  void _onLoc() {
    if (!mounted) return;
    // a screen opened on top may start the GPS while the framework is still building: redraw right after
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _locTick?.cancel();
    _loc.removeListener(_onLoc);
    if (widget.location == null) _loc.dispose();
    super.dispose();
  }

  void _openMap() => _go(LiveLocationPage(state: s, location: _loc));

  String get _greeting {
    final h = _now.hour;
    return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  void _go(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Widget _roundBtn(IconData icon, VoidCallback onTap, Color ink) => Material(
        color: ink.withValues(alpha: .12),
        shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 40, height: 40, child: Icon(icon, color: ink, size: 21))),
      );

  @override
  Widget build(BuildContext context) {
    final emp = s.emp;
    final acc = s.account;
    final who = (acc?.name.isNotEmpty ?? false) ? acc!.name : (acc?.designation ?? 'Employee');
    final img = photoImage(emp.photo);
    final open = emp.open;
    final today = dayKey(_now);
    final openLeads = emp.leads.where((l) => l.stage != 'Won' && l.stage != 'Lost').length;
    final quotesThisMonth = emp.quotes.where((q) {
      final d = DateTime.fromMillisecondsSinceEpoch(q.createdMs);
      return d.year == _now.year && d.month == _now.month;
    }).length;
    final dark = C.dark;
    // white on the deep logo-green card (the sun glow in the corner is the logo's yellow)
    const ink = Colors.white;

    // fleet snapshot
    final plants = s.fleet;
    var online = 0;
    var live = 0.0, todayKwh = 0.0;
    for (final p in plants) {
      final sn = p.snap;
      if (sn == null) continue;
      if (sn.plantStatus.toLowerCase() == 'online') online++;
      live += sn.currentKw;
      todayKwh += sn.todayKwh;
    }
    final alerts = s.prefs.omAlerts ? s.omAlerts : const <OmAlert>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // ---------- header ----------
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark ? const [Color(0xFF004B3C), Color(0xFF002B22)] : const [kLogoGreen, kLogoGreenDeep],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(children: [
            // the logo's sun, a soft glow behind the top-right corner
            Positioned(
              right: -46,
              top: -58,
              child: IgnorePointer(
                child: Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [kLogoSun.withValues(alpha: dark ? .38 : .55), kLogoSun.withValues(alpha: 0)]),
                  ),
                ),
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              GestureDetector(
                onTap: () => showProfileDialog(context, s),
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: ink.withValues(alpha: .18),
                  backgroundImage: img,
                  child: img == null ? Icon(Icons.person, color: ink, size: 30) : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_greeting, style: TextStyle(color: ink.withValues(alpha: .85), fontSize: 13)),
                  Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 21, fontWeight: FontWeight.w800)),
                  if (acc != null && acc.name.isNotEmpty) Text(acc.designation, style: TextStyle(color: ink.withValues(alpha: .85), fontSize: 12.5)),
                ]),
              ),
              _roundBtn(dark ? Icons.wb_sunny_outlined : Icons.nightlight_outlined, () => s.setDark(!dark), ink),
              const SizedBox(width: 6),
              _roundBtn(Icons.settings_outlined, () => showSettingsDialog(context, s), ink),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.calendar_today_outlined, size: 15, color: ink.withValues(alpha: .85)),
              const SizedBox(width: 6),
              Expanded(child: LiveClock(style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 13.5))),
            ]),
          ]),
            ),
            // the logo's second colour: a yellow band with a slanted edge, like the cover, carries the live location
            ClipPath(
              clipper: const _SlantClipper(),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: dark ? const [Color(0xFFD9BE00), Color(0xFFC9A800)] : const [kLogoSun, Color(0xFFFFC21A)]),
                ),
                padding: const EdgeInsets.fromLTRB(12, 22, 10, 12),
                child: _LocationRow(loc: _loc, fallbackCity: s.site.city, ink: kLogoGreenDeep, fill: Colors.white.withValues(alpha: .6), onTap: _openMap),
              ),
            ),
            ]),
          ]),
        ),
        const SizedBox(height: 12),

        // ---------- attendance strip ----------
        Panel(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          onTap: () => _go(AttendancePage(state: s)),
          child: Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: (open != null ? C.green : C.amber).withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
              child: Icon(open != null ? Icons.how_to_reg : Icons.fingerprint, color: open != null ? C.green : C.amber),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(open != null ? 'Checked in · ${clockText(open.inMs)}' : 'Not checked in', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text(open != null ? '${open.inOffice ? 'Office' : 'Field'} · worked today ${durText(emp.workedOn(today))}' : 'Tap to check in', style: TextStyle(color: C.mute, fontSize: 12.5)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: open != null ? C.red.withValues(alpha: .14) : C.green.withValues(alpha: .16), borderRadius: BorderRadius.circular(12)),
              child: Text(open != null ? 'Check out' : 'Check in', style: TextStyle(color: open != null ? C.red : C.green, fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
          ]),
        ),
        const SizedBox(height: 12),

        // ---------- manager: approvals ----------
        if (s.live && acc?.isManager == true) ...[
          Panel(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            onTap: () => _go(ApprovalsPage(state: s)),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: C.purple.withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.fact_check_outlined, color: C.purple),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Approvals', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text('Leaves · Tour bills · Team attendance', style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              Icon(Icons.chevron_right, color: C.mute),
            ]),
          ),
          const SizedBox(height: 12),
        ],

        // ---------- the four tools ----------
        Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text('Work tools', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5))),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.18,
          children: [
            _Tool(
              icon: Icons.fingerprint,
              color: C.green,
              title: 'Attendance',
              sub: 'Leaves · Tour bills',
              stat: open != null ? 'In ${clockText(open.inMs)}' : '${emp.leaves.where((l) => l.status == 'Pending').length} leave pending',
              onTap: () => _go(AttendancePage(state: s)),
            ),
            _Tool(
              icon: Icons.groups_outlined,
              color: C.purple,
              title: 'Leads',
              sub: 'Follow up and convert',
              stat: '$openLeads open',
              onTap: () => _go(LeadsPage(state: s)),
            ),
            _Tool(
              icon: Icons.speed_outlined,
              color: C.sky,
              title: 'Quick Estimator',
              sub: 'Bill to system size',
              stat: 'Instant estimate',
              onTap: () => _go(QuickEstimatePage(state: s)),
            ),
            _Tool(
              icon: Icons.request_quote_outlined,
              color: C.orange,
              title: 'Give a Quotation',
              sub: 'PDF and Word',
              stat: '$quotesThisMonth this month',
              onTap: () => _go(QuotationPage(state: s)),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // ---------- inverter fleet ----------
        Panel(
          radius: 22,
          padding: const EdgeInsets.all(14),
          onTap: () => s.setTab(3),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: plants.isEmpty ? C.chipSun : C.chipGreen, borderRadius: BorderRadius.circular(13)),
                child: Icon(Icons.electric_bolt, color: plants.isEmpty ? C.orange : C.green, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Inverter fleet', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(plants.isEmpty ? 'No plant connected yet. Open the Inverter tab.' : '$online of ${plants.length} plants online', style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              OmBadgeButton(state: s),
            ]),
            if (plants.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _mini('Live output', '${live.toStringAsFixed(2)} kW', C.orange)),
                const SizedBox(width: 8),
                Expanded(child: _mini('Today', '${fmt1(todayKwh)} kWh', C.green)),
                const SizedBox(width: 8),
                Expanded(child: _mini('Open alerts', '${alerts.length}', alerts.isEmpty ? C.green : C.amber)),
              ]),
            ],
          ]),
        ),

        // ---------- recent quotations ----------
        if (emp.quotes.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 8), child: Text('Recent quotations', style: TextStyle(color: C.mute, fontWeight: FontWeight.w800, fontSize: 12.5))),
          for (final q in emp.quotes.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                radius: 16,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                onTap: () => _go(QuotationPage(state: s)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(q.customer.isEmpty ? q.number : q.customer, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('${q.number} · ${fmt1(q.kwp)} kW', style: TextStyle(color: C.mute, fontSize: 12)),
                    ]),
                  ),
                  Text(inr(q.net), style: TextStyle(color: C.orange, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
        ],
      ],
    );
  }

  Widget _mini(String label, String value, Color c) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: C.mute, fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 15))),
        ]),
      );
}

class _Tool extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, sub, stat;
  final VoidCallback onTap;
  const _Tool({required this.icon, required this.color, required this.title, required this.sub, required this.stat, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: C.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: color, size: 24),
            ),
            const Spacer(),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.mute, fontSize: 12)),
            const SizedBox(height: 4),
            Text(stat, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

/// The date and the time with seconds. It ticks on its own, so only this text redraws each second.
class LiveClock extends StatefulWidget {
  final TextStyle style;
  const LiveClock({super.key, required this.style});
  @override
  State<LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<LiveClock> {
  Timer? _t;
  late DateTime _n = DateTime.now();

  @override
  void initState() {
    super.initState();
    // checks four times a second and redraws only when the second changes, so it never lags or skips
    _t = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final n = DateTime.now();
      if (mounted && n.second != _n.second) setState(() => _n = n);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text('${dateText(_n)} · ${clockSecText(_n.millisecondsSinceEpoch)}', key: const ValueKey('clock'), maxLines: 1, overflow: TextOverflow.ellipsis, style: widget.style);
}

/// The street address on the welcome card. Tapping it opens the live map.
class _LocationRow extends StatelessWidget {
  final LiveLocation loc;
  final String fallbackCity;
  final Color ink;
  final Color? fill;
  final VoidCallback onTap;
  const _LocationRow({required this.loc, required this.fallbackCity, required this.ink, this.fill, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final f = loc.fix;
    final a = loc.address;
    String text;
    var busy = false;
    if (f != null && a != null) {
      text = a.line;
    } else if (f != null) {
      text = 'Finding your street address…';
      busy = true;
    } else {
      switch (loc.state) {
        case LocState.starting:
        case LocState.tracking:
          text = 'Finding your location…';
          busy = true;
        case LocState.serviceOff:
          text = 'Location is off. Tap to open the map';
        case LocState.denied:
        case LocState.deniedForever:
          text = 'Location permission needed. Tap to open the map';
        default:
          text = fallbackCity.isEmpty ? 'Tap to open the live map' : '$fallbackCity · tap to open the live map';
      }
    }
    return Material(
      color: fill ?? ink.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('location-row'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
          child: Row(children: [
            Icon(busy ? Icons.location_searching : Icons.location_on, size: 18, color: ink),
            const SizedBox(width: 8),
            Expanded(child: Text(text, key: const ValueKey('header-address'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 13, height: 1.25))),
            if (f != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: ink.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                child: Text(accuracyText(f.accuracy), key: const ValueKey('header-accuracy'), style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 11.5)),
              ),
            ],
            Icon(Icons.chevron_right, size: 20, color: ink.withValues(alpha: .8)),
          ]),
        ),
      ),
    );
  }
}

/// The slanted top edge of the yellow band (higher on the right, like the angled shapes on the cover).
class _SlantClipper extends CustomClipper<Path> {
  const _SlantClipper();
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 12)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
