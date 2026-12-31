import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/accounts.dart';
import '../core/calc.dart';
import '../core/i18n.dart';
import '../core/project.dart';
import '../core/store.dart';
import 'theme.dart';

/// The customer's Project tab: the steps of their own solar project, which are done, which one is on now, and who to call.
/// Staff move the project forward from the lead; the server hands the customer only the leads with their own mobile number.
class CustomerProjectPage extends StatefulWidget {
  final AppState state;
  const CustomerProjectPage({super.key, required this.state});
  @override
  State<CustomerProjectPage> createState() => _CustomerProjectPageState();
}

class _CustomerProjectPageState extends State<CustomerProjectPage> {
  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    // opening the tab asks the server once; the saved copy is shown meanwhile
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) s.refreshProjects();
    });
  }

  Future<void> _open(Uri u) async {
    try {
      await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) toast(context, 'Could not open the app');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final list = s.myProjects;
        final t = s.t;
        return RefreshIndicator(
          onRefresh: s.refreshProjects,
          child: ListView(
            key: const ValueKey('project-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
            children: [
              Row(children: [
                Expanded(child: Text(t('project_title'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                if (s.projectsLoading)
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                else
                  IconButton(tooltip: 'Refresh', onPressed: s.live ? s.refreshProjects : null, icon: const Icon(Icons.refresh)),
              ]),
              if (s.projectsError.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(s.projectsError, style: TextStyle(color: C.amber, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              if (list.isEmpty)
                Panel(
                  radius: 22,
                  padding: const EdgeInsets.all(18),
                  child: Column(children: [
                    Icon(Icons.solar_power_outlined, size: 44, color: C.orange),
                    const SizedBox(height: 10),
                    Text(t('project_empty'), key: const ValueKey('project-empty'), textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 14)),
                  ]),
                ),
              for (final p in list) _ProjectCard(p: p, state: s, onOpen: _open),
            ],
          ),
        );
      },
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final ProjectInfo p;
  final AppState state;
  final Future<void> Function(Uri) onOpen;
  const _ProjectCard({required this.p, required this.state, required this.onOpen});

  String _date(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Panel(
        radius: 24,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: C.chipSun, shape: BoxShape.circle),
              child: Icon(Icons.solar_power_outlined, color: C.orange),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.kwp > 0 ? '${fmt1(p.kwp)} kW rooftop solar' : 'Rooftop solar', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (p.address.isNotEmpty) Text(p.address, style: TextStyle(color: C.mute, fontSize: 12.5)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(key: const ValueKey('project-progress'), value: p.fraction, minHeight: 9, color: p.complete ? C.green : C.orange, backgroundColor: C.line),
              ),
            ),
            const SizedBox(width: 12),
            Text('${p.done}/${p.total} ${t('project_steps_done')}', key: const ValueKey('project-count'), style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5)),
          ]),
          const SizedBox(height: 14),
          for (var i = 0; i < kProjectSteps.length; i++) _StepRow(index: i, p: p, last: i == kProjectSteps.length - 1, state: state, date: _date(p.finishedMs(i))),
          if (p.note.isNotEmpty)
            Container(
              key: const ValueKey('project-note'),
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.orange.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.orange.withValues(alpha: .4))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.campaign_outlined, size: 19, color: C.orange),
                const SizedBox(width: 8),
                Expanded(child: Text(p.note, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
              ]),
            ),
          if (p.updatedMs > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Updated ${_date(p.updatedMs)}', style: TextStyle(color: C.mute, fontSize: 11.5))),
          if (p.ownerMobile.isNotEmpty) ...[
            const Divider(height: 26),
            Text(t('project_contact'), style: TextStyle(color: C.mute, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.ownerName.isEmpty ? p.ownerMobile : p.ownerName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                  if (p.ownerDesignation.isNotEmpty) Text(p.ownerDesignation, style: TextStyle(color: C.mute, fontSize: 12.5)),
                ]),
              ),
              IconButton.filledTonal(key: const ValueKey('project-call'), tooltip: 'Call', onPressed: () => onOpen(Uri(scheme: 'tel', path: p.ownerMobile)), icon: const Icon(Icons.call_outlined)),
              const SizedBox(width: 4),
              IconButton.filledTonal(key: const ValueKey('project-whatsapp'), tooltip: 'WhatsApp', onPressed: () => onOpen(Uri.parse('https://wa.me/91${normalizeMobile(p.ownerMobile)}')), icon: const Icon(Icons.chat_outlined)),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// One step of the timeline: a green tick when done, an orange dot with "Now" when it is the current step, grey after that.
class _StepRow extends StatelessWidget {
  final int index;
  final ProjectInfo p;
  final bool last;
  final AppState state;
  final String date;
  const _StepRow({required this.index, required this.p, required this.last, required this.state, required this.date});

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final step = kProjectSteps[index];
    final done = index < p.done;
    final now = index == p.done && !p.complete;
    final color = done ? C.green : (now ? C.orange : C.line);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 30,
          child: Column(children: [
            Container(
              key: ValueKey(done ? 'step-done-$index' : (now ? 'step-now-$index' : 'step-todo-$index')),
              width: 24,
              height: 24,
              decoration: BoxDecoration(shape: BoxShape.circle, color: done ? color : Colors.transparent, border: Border.all(color: color, width: 2.2)),
              child: done
                  ? const Icon(Icons.check, size: 15, color: Colors.white)
                  : (now ? Center(child: Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: color))) : null),
            ),
            if (!last) Expanded(child: Container(width: 2.2, color: done ? C.green : C.line)),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(step.title, style: TextStyle(fontWeight: done || now ? FontWeight.w800 : FontWeight.w600, fontSize: 14.5, color: done || now ? null : C.mute))),
                if (now)
                  Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: C.orange.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
                    child: Text(t('project_now'), style: TextStyle(color: C.orange, fontWeight: FontWeight.w800, fontSize: 11)),
                  ),
              ]),
              if (done && date.isNotEmpty) Text('${t('project_done')} · $date', style: TextStyle(color: C.green, fontSize: 12, fontWeight: FontWeight.w600)),
              if (now) Text(step.hint, style: TextStyle(color: C.mute, fontSize: 12.5)),
            ]),
          ),
        ),
      ]),
    );
  }
}
