import 'package:flutter/material.dart';
import '../core/emp_data.dart';
import '../core/server_client.dart';
import '../core/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// For managers: approve or reject the team's leave requests and tour bills, and see who has
/// checked in today. The list comes from the laptop server.
class ApprovalsPage extends StatefulWidget {
  final AppState state;
  const ApprovalsPage({super.key, required this.state});
  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> with SingleTickerProviderStateMixin {
  late final TabController tc = TabController(length: 3, vsync: this);

  AppState get s => widget.state;

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _leaves() => s.server!.team('leaves', status: 'Pending');

  Future<List<Map<String, dynamic>>> _tours() async {
    final waiting = await s.server!.team('tours', status: 'Submitted');
    final toPay = await s.server!.team('tours', status: 'Approved');
    return [...waiting, ...toPay];
  }

  Future<List<Map<String, dynamic>>> _today() => s.server!.team('attendance', day: dayKey(DateTime.now()));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Approvals', style: TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: s.server == null
                ? Padding(padding: const EdgeInsets.all(24), child: Text('Approvals need the company server. This build is not connected to it.', style: TextStyle(color: C.mute)))
                : Column(children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: PillTabs(controller: tc, labels: const ['Leaves', 'Tour bills', 'Team today'])),
                    Expanded(
                      child: TabBarView(controller: tc, children: [
                        _Feed(
                          load: _leaves,
                          empty: 'No leave requests are waiting.',
                          item: (ctx, m, reload) => _LeaveCard(state: s, m: m, reload: reload),
                        ),
                        _Feed(
                          load: _tours,
                          empty: 'No tour bills are waiting.',
                          item: (ctx, m, reload) => _TourCard(state: s, m: m, reload: reload),
                        ),
                        _Feed(
                          load: _today,
                          empty: 'Nobody has checked in today yet.',
                          item: (ctx, m, reload) => _AttendanceCard(state: s, m: m),
                        ),
                      ]),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }
}

typedef _Reload = Future<void> Function();

/// A list that loads from the server, with pull-to-refresh and an error message.
class _Feed extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() load;
  final String empty;
  final Widget Function(BuildContext, Map<String, dynamic>, _Reload) item;
  const _Feed({required this.load, required this.empty, required this.item});
  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? items;
  String error = '';
  bool loading = true;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    if (mounted) setState(() => loading = true);
    try {
      final r = await widget.load();
      if (!mounted) return;
      setState(() {
        items = r;
        error = '';
        loading = false;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.message;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = 'Could not load: $e';
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final list = items;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (loading && list == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (error.isNotEmpty) Panel(child: Text(error, style: TextStyle(color: C.red, fontWeight: FontWeight.w600))),
          if (!loading && error.isEmpty && (list?.isEmpty ?? true)) Panel(child: Text(widget.empty, style: TextStyle(color: C.mute))),
          if (list != null)
            for (final m in list)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: widget.item(context, m, _reload)),
        ],
      ),
    );
  }
}

Future<String?> _askNote(BuildContext context) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Reject - add a reason'),
      content: TextField(controller: c, autofocus: true, maxLength: 200, decoration: plainField().copyWith(hintText: 'Reason (shown to the employee)')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reject')),
      ],
    ),
  );
  final note = c.text.trim();
  c.dispose();
  return ok == true ? note : null;
}

Future<void> _decide(BuildContext context, AppState s, String kind, Map<String, dynamic> m, String status, _Reload reload) async {
  var note = '';
  if (status == 'Rejected') {
    final n = await _askNote(context);
    if (n == null) return;
    note = n;
  }
  try {
    await s.server!.decide(kind: kind, owner: (m['ownerMobile'] as String?) ?? '', id: (m['id'] as String?) ?? '', status: status, note: note);
    if (context.mounted) toast(context, status);
  } on ServerException catch (e) {
    if (context.mounted) toast(context, e.message);
  }
  await reload();
}

class _Who extends StatelessWidget {
  final Map<String, dynamic> m;
  const _Who(this.m);
  @override
  Widget build(BuildContext context) {
    final name = (m['ownerName'] as String?) ?? '';
    final des = (m['ownerDesignation'] as String?) ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(name.isEmpty ? ((m['ownerMobile'] as String?) ?? '') : name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      if (des.isNotEmpty) Text(des, style: TextStyle(color: C.mute, fontSize: 12)),
    ]);
  }
}

class _LeaveCard extends StatelessWidget {
  final AppState state;
  final Map<String, dynamic> m;
  final _Reload reload;
  const _LeaveCard({required this.state, required this.m, required this.reload});
  @override
  Widget build(BuildContext context) {
    final from = (m['from'] as String?) ?? '';
    final to = (m['to'] as String?) ?? '';
    final l = LeaveReq.fromJson(m);
    return Panel(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _Who(m)),
          Tag(l.type, C.sky),
        ]),
        const SizedBox(height: 6),
        Text('${from == to ? from : '$from to $to'} · ${l.days} day${l.days == 1 ? '' : 's'}', style: TextStyle(color: C.sky, fontWeight: FontWeight.w700, fontSize: 12.5)),
        if (l.reason.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l.reason, style: TextStyle(color: C.mute, fontSize: 12.5))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => _decide(context, state, 'leaves', m, 'Rejected', reload), child: Text('Reject', style: TextStyle(color: C.red, fontWeight: FontWeight.w800)))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: () => _decide(context, state, 'leaves', m, 'Approved', reload), style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: Colors.white), child: const Text('Approve', style: TextStyle(fontWeight: FontWeight.w800)))),
        ]),
      ]),
    );
  }
}

class _TourCard extends StatelessWidget {
  final AppState state;
  final Map<String, dynamic> m;
  final _Reload reload;
  const _TourCard({required this.state, required this.m, required this.reload});
  @override
  Widget build(BuildContext context) {
    final t = TourBill.fromJson(m);
    final toPay = t.status == 'Approved';
    return Panel(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _Who(m)),
          Text('Rs. ${t.amount.toStringAsFixed(t.amount == t.amount.roundToDouble() ? 0 : 2)}', style: TextStyle(color: C.orange, fontWeight: FontWeight.w800, fontSize: 16)),
        ]),
        const SizedBox(height: 6),
        Text(t.site, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text('${t.date}${t.km > 0 ? ' · ${t.km.toStringAsFixed(t.km == t.km.roundToDouble() ? 0 : 1)} km x Rs. ${t.rate.toStringAsFixed(t.rate == t.rate.roundToDouble() ? 0 : 2)}' : ''}', style: TextStyle(color: C.mute, fontSize: 12)),
        if (t.notes.isNotEmpty) Text(t.notes, style: TextStyle(color: C.mute, fontSize: 12)),
        const SizedBox(height: 8),
        _Proofs(state: state, m: m, bill: t),
        const SizedBox(height: 10),
        if (toPay)
          Row(children: [
            const Tag('Approved', Colors.green),
            const Spacer(),
            FilledButton(onPressed: () => _decide(context, state, 'tours', m, 'Reimbursed', reload), child: const Text('Mark reimbursed', style: TextStyle(fontWeight: FontWeight.w800))),
          ])
        else
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _decide(context, state, 'tours', m, 'Rejected', reload), child: Text('Reject', style: TextStyle(color: C.red, fontWeight: FontWeight.w800)))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: () => _decide(context, state, 'tours', m, 'Approved', reload), style: FilledButton.styleFrom(backgroundColor: C.green, foregroundColor: Colors.white), child: const Text('Approve', style: TextStyle(fontWeight: FontWeight.w800)))),
          ]),
      ]),
    );
  }
}

/// The proof pictures of a tour bill, loaded from the laptop server when tapped.
class _Proofs extends StatelessWidget {
  final AppState state;
  final Map<String, dynamic> m;
  final TourBill bill;
  const _Proofs({required this.state, required this.m, required this.bill});

  Future<void> _show(BuildContext context, int i) async {
    try {
      final bytes = await state.server!.getPhoto((m['ownerMobile'] as String?) ?? '', 'tour-${bill.id}-$i');
      if (!context.mounted) return;
      if (bytes == null) {
        toast(context, 'This proof has not reached the office yet.');
        return;
      }
      await showDialog<void>(context: context, builder: (_) => Dialog(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(bytes, fit: BoxFit.contain))));
    } on ServerException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = bill.proofTotal;
    if (n == 0) {
      return Row(children: [
        Icon(Icons.warning_amber_rounded, size: 16, color: C.amber),
        const SizedBox(width: 6),
        Expanded(child: Text('No proof pictures with this bill.', style: TextStyle(color: C.amber, fontSize: 12, fontWeight: FontWeight.w700))),
      ]);
    }
    return Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Icon(Icons.photo_library_outlined, size: 16, color: C.mute),
      for (var i = 0; i < n; i++)
        ActionChip(
          visualDensity: VisualDensity.compact,
          label: Text('Proof ${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          onPressed: () => _show(context, i),
        ),
    ]);
  }
}

class _AttendanceCard extends StatelessWidget {
  final AppState state;
  final Map<String, dynamic> m;
  const _AttendanceCard({required this.state, required this.m});

  Future<void> _showPhoto(BuildContext context, Attendance a) async {
    try {
      final bytes = await state.server!.getPhoto((m['ownerMobile'] as String?) ?? '', 'att-${a.id}');
      if (!context.mounted) return;
      if (bytes == null) {
        toast(context, 'No photo was saved.');
        return;
      }
      await showDialog<void>(context: context, builder: (_) => Dialog(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(bytes, fit: BoxFit.contain))));
    } on ServerException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = Attendance.fromJson(m);
    return Panel(
      radius: 18,
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: a.hasPhoto ? () => _showPhoto(context, a) : null,
          child: CircleAvatar(radius: 22, backgroundColor: C.card2, child: Icon(a.hasPhoto ? Icons.photo_camera_outlined : (a.inOffice ? Icons.business : Icons.person_pin_circle_outlined), color: C.mute)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Who(m),
            const SizedBox(height: 4),
            Row(children: [
              Text('${clockText(a.inMs)} - ${a.outMs == null ? 'now' : clockText(a.outMs!)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(width: 8),
              Tag(a.inOffice ? 'Office' : 'Field', a.inOffice ? C.green : C.amber),
            ]),
            Text('${a.distanceM >= 0 ? '${a.distanceM.round()} m from office · ' : ''}${a.lat.toStringAsFixed(5)}, ${a.lng.toStringAsFixed(5)}', style: TextStyle(color: C.mute, fontSize: 11.5)),
          ]),
        ),
      ]),
    );
  }
}
