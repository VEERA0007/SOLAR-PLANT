import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/accounts.dart';
import '../core/calc.dart';
import '../core/emp_data.dart';
import '../core/lead_docs.dart';
import '../core/project.dart';
import '../core/reminders.dart';
import '../core/store.dart';
import 'emp_project_sheet.dart';
import 'emp_quotation.dart';
import 'lead_documents_page.dart';
import 'theme.dart';
import 'widgets.dart';

const _sources = ['Walk-in', 'Referral', 'Website', 'Social media', 'Phone call', 'Existing customer', 'Other'];

Color stageColor(String s) {
  switch (s) {
    case 'Won':
      return C.green;
    case 'Lost':
      return C.red;
    case 'New':
      return C.sky;
    case 'Negotiation':
      return C.purple;
    default:
      return C.amber;
  }
}

/// Customer leads: add, follow up, call / WhatsApp, move through stages, and turn into a quotation.
class LeadsPage extends StatefulWidget {
  final AppState state;
  const LeadsPage({super.key, required this.state});
  @override
  State<LeadsPage> createState() => _LeadsPageState();
}

class _LeadsPageState extends State<LeadsPage> {
  String stage = 'All';
  final search = TextEditingController();

  AppState get s => widget.state;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _open(Uri u) async {
    try {
      await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) toast(context, 'Could not open the app');
    }
  }

  Future<void> _edit([Lead? lead]) async {
    final saved = await showModalBottomSheet<Lead>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _LeadForm(lead: lead),
    );
    if (saved != null) {
      s.emp.upsertLead(saved);
      // a lead that becomes Won starts the customer's project status at "Order confirmed"
      if (saved.stage == 'Won' && !saved.hasProject) {
        saved.setProject(1, '', DateTime.now().millisecondsSinceEpoch);
        s.emp.upsertLead(saved);
      }
      if (mounted) toast(context, lead == null ? 'Lead added' : 'Lead updated');
    }
  }

  /// Clears the reminder once the customer has been followed up.
  void _followUpDone(Lead l) {
    l.followUpMs = 0;
    l.followUpNote = '';
    s.emp.upsertLead(l);
    toast(context, 'Follow-up done');
  }

  /// Moves the reminder to tomorrow 10 AM.
  void _followUpLater(Lead l) {
    final n = DateTime.now().add(const Duration(days: 1));
    l.followUpMs = DateTime(n.year, n.month, n.day, 10).millisecondsSinceEpoch;
    s.emp.upsertLead(l);
    toast(context, 'Reminder moved to tomorrow 10:00 AM');
  }

  /// The reminder of a lead: when, what for, and the two quick actions.
  Widget _followUpRow(Lead l) {
    final now = DateTime.now();
    final st = followUpState(l, now);
    if (st == FollowUpState.none) return const SizedBox.shrink();
    final color = st == FollowUpState.overdue ? C.red : (st == FollowUpState.today ? C.amber : C.sky);
    return Container(
      key: ValueKey('followup-${l.id}'),
      margin: const EdgeInsets.only(right: 6, top: 4, bottom: 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .5))),
      child: Row(children: [
        Icon(Icons.alarm, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(followUpText(l.followUpMs, now), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13)),
            if (l.followUpNote.isNotEmpty) Text(l.followUpNote, style: const TextStyle(fontSize: 12.5)),
          ]),
        ),
        TextButton(key: ValueKey('followup-later-${l.id}'), onPressed: () => _followUpLater(l), child: const Text('Tomorrow')),
        TextButton(key: ValueKey('followup-done-${l.id}'), onPressed: () => _followUpDone(l), child: Text('Done', style: TextStyle(color: C.green, fontWeight: FontWeight.w800))),
      ]),
    );
  }

  /// The papers of the lead, with how many of the needed ones are in.
  Widget _docsRow(Lead l) {
    final p = docProgress(s.emp.docItemsFor(l.state), l.docs);
    return Padding(
      padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadDocumentsPage(state: s, leadId: l.id))),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line), color: C.chip),
          child: Row(children: [
            Icon(Icons.folder_open_outlined, size: 18, color: C.sky),
            const SizedBox(width: 8),
            const Text('Documents', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(width: 10),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p.fraction, minHeight: 6, color: p.complete ? C.green : C.orange, backgroundColor: C.line))),
            const SizedBox(width: 10),
            Text(p.total == 0 ? '-' : '${p.done}/${p.total}', style: TextStyle(color: C.mute, fontWeight: FontWeight.w700, fontSize: 12.5)),
            Icon(Icons.chevron_right, size: 18, color: C.mute),
          ]),
        ),
      ),
    );
  }

  Future<void> _delete(Lead l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this lead?'),
        content: Text(l.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Delete', style: TextStyle(color: C.red))),
        ],
      ),
    );
    if (ok == true) s.emp.removeLead(l.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Leads', style: TextStyle(fontWeight: FontWeight.w800))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        backgroundColor: C.orange,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('New lead', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListenableBuilder(
              listenable: s.emp,
              builder: (context, _) {
                final all = s.emp.leads;
                final q = search.text.trim().toLowerCase();
                final due = dueFollowUps(all, DateTime.now());
                final shown = [
                  for (final l in (stage == 'Due' ? due : all))
                    if ((stage == 'All' || stage == 'Due' || l.stage == stage) && (q.isEmpty || l.name.toLowerCase().contains(q) || l.mobile.contains(q) || l.address.toLowerCase().contains(q))) l
                ];
                final won = all.where((l) => l.stage == 'Won').length;
                final open = all.where((l) => l.stage != 'Won' && l.stage != 'Lost').length;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                  children: [
                    StatGrid([
                      StatTile('Total leads', '${all.length}'),
                      StatTile('Open', '$open', hi: open > 0),
                      StatTile('Won', '$won'),
                      StatTile('Conversion', all.isEmpty ? '-' : '${(won * 100 / all.length).round()}%'),
                    ]),
                    TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      decoration: plainField().copyWith(hintText: 'Search name, mobile or place', prefixIcon: const Icon(Icons.search)),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 40,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        if (due.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              key: const ValueKey('filter-due'),
                              avatar: Icon(Icons.alarm, size: 16, color: stage == 'Due' ? null : C.red),
                              label: Text('Follow-ups due (${due.length})'),
                              selected: stage == 'Due',
                              onSelected: (_) => setState(() => stage = stage == 'Due' ? 'All' : 'Due'),
                            ),
                          ),
                        for (final st in ['All', ...kLeadStages])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(st == 'All' ? 'All (${all.length})' : '$st (${all.where((l) => l.stage == st).length})'),
                              selected: stage == st,
                              onSelected: (_) => setState(() => stage = st),
                            ),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    if (shown.isEmpty)
                      Panel(child: Text(all.isEmpty ? 'No leads yet. Tap New lead to add the first one.' : 'No leads match.', style: TextStyle(color: C.mute))),
                    for (final l in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Panel(
                          radius: 20,
                          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5))),
                              Tag(l.stage, stageColor(l.stage)),
                              PopupMenuButton<String>(
                                onSelected: (v) {
                                  if (v == 'edit') _edit(l);
                                  if (v == 'delete') _delete(l);
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                                ],
                              ),
                            ]),
                            Text('${l.mobile}${l.address.isEmpty ? '' : ' · ${l.address}'}${l.state.isEmpty ? '' : ' · ${l.state}'}', style: TextStyle(color: C.mute, fontSize: 12.5)),
                            Text('${l.source}${l.kwp > 0 ? ' · ${fmt1(l.kwp)} kW interest' : ''} · updated ${dateText(DateTime.fromMillisecondsSinceEpoch(l.updatedMs))}', style: TextStyle(color: C.mute, fontSize: 11.5)),
                            if (l.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l.notes, style: const TextStyle(fontSize: 12.5))),
                            const SizedBox(height: 4),
                            _followUpRow(l),
                            Row(children: [
                              _Act(Icons.call_outlined, 'Call', () => _open(Uri(scheme: 'tel', path: l.mobile))),
                              _Act(Icons.chat_outlined, 'WhatsApp', () => _open(Uri.parse('https://wa.me/91${normalizeMobile(l.mobile)}'))),
                              _Act(Icons.request_quote_outlined, 'Quotation', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuotationPage(state: s, lead: l)))),
                              if (l.stage == 'Won' || l.hasProject) _Act(Icons.timeline, 'Project', () => showProjectSheet(context, s, l), key: ValueKey('project-${l.id}')),
                            ]),
                            if (l.hasProject)
                              Padding(
                                padding: const EdgeInsets.only(right: 6, top: 2),
                                child: Text('Project: ${l.projectDone}/${kProjectSteps.length} steps done${l.projectDone < kProjectSteps.length ? ' · next: ${kProjectSteps[l.projectDone].title}' : ''}', style: TextStyle(color: C.mute, fontSize: 11.5)),
                              ),
                            _docsRow(l),
                          ]),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Act extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Act(this.icon, this.label, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => Expanded(
        child: TextButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: FittedBox(fit: BoxFit.scaleDown, child: Text(label))),
      );
}

class _LeadForm extends StatefulWidget {
  final Lead? lead;
  const _LeadForm({this.lead});
  @override
  State<_LeadForm> createState() => _LeadFormState();
}

class _LeadFormState extends State<_LeadForm> {
  late final name = TextEditingController(text: widget.lead?.name ?? '');
  late final mobile = TextEditingController(text: widget.lead?.mobile ?? '');
  late final address = TextEditingController(text: widget.lead?.address ?? '');
  late final notes = TextEditingController(text: widget.lead?.notes ?? '');
  late final kwp = TextEditingController(text: (widget.lead?.kwp ?? 0) > 0 ? trimKw(widget.lead!.kwp) : '');
  late String leadState = kIndianStates.contains(widget.lead?.state) ? widget.lead!.state : (widget.lead == null ? kDefaultLeadState : '');
  late String source = _sources.contains(widget.lead?.source) ? widget.lead!.source : _sources.first;
  late String stage = kLeadStages.contains(widget.lead?.stage) ? widget.lead!.stage : kLeadStages.first;
  late final followNote = TextEditingController(text: widget.lead?.followUpNote ?? '');
  late DateTime? followUp = (widget.lead?.followUpMs ?? 0) > 0 ? DateTime.fromMillisecondsSinceEpoch(widget.lead!.followUpMs) : null;
  String error = '';

  Future<void> _pickFollowUp() async {
    final base = followUp ?? DateTime.now().add(const Duration(days: 1));
    final d = await showDatePicker(context: context, initialDate: base.isBefore(DateTime.now()) ? DateTime.now() : base, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 730)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: base.hour, minute: base.minute));
    if (t == null || !mounted) return;
    setState(() => followUp = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  void _quickFollowUp(DateTime at) => setState(() => followUp = at);

  Widget _followUpBlock() {
    final n = DateTime.now();
    Widget chip(String label, DateTime at, String key) => ActionChip(key: ValueKey(key), label: Text(label), onPressed: () => _quickFollowUp(at));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const FieldLabel('Follow-up reminder', icon: Icons.alarm),
      Wrap(spacing: 8, runSpacing: 4, children: [
        chip('In 1 hour', n.add(const Duration(hours: 1)), 'fu-1h'),
        chip('Tomorrow 10 AM', DateTime(n.year, n.month, n.day + 1, 10), 'fu-tomorrow'),
        chip('In 3 days', DateTime(n.year, n.month, n.day + 3, 10), 'fu-3d'),
        ActionChip(key: const ValueKey('fu-pick'), avatar: const Icon(Icons.event, size: 16), label: const Text('Pick date and time'), onPressed: _pickFollowUp),
      ]),
      if (followUp != null) ...[
        const SizedBox(height: 8),
        Container(
          key: const ValueKey('fu-chosen'),
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          decoration: BoxDecoration(color: C.chip, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
          child: Row(children: [
            Icon(Icons.alarm_on, size: 18, color: C.orange),
            const SizedBox(width: 8),
            Expanded(child: Text(followUpText(followUp!.millisecondsSinceEpoch, DateTime.now()), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5))),
            IconButton(key: const ValueKey('fu-clear'), tooltip: 'Remove reminder', onPressed: () => setState(() => followUp = null), icon: const Icon(Icons.close, size: 18)),
          ]),
        ),
        const SizedBox(height: 8),
        TextField(key: const ValueKey('fu-note'), controller: followNote, maxLength: 120, decoration: plainField().copyWith(hintText: 'What to follow up on (optional)')),
      ],
    ]);
  }

  static String trimKw(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    for (final c in [name, mobile, address, notes, kwp, followNote]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter the customer name.');
      return;
    }
    final m = normalizeMobile(mobile.text);
    if (m.length != 10) {
      setState(() => error = 'Enter a 10-digit mobile number.');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    Navigator.pop(
      context,
      Lead(
        id: widget.lead?.id ?? now.toString(),
        name: name.text.trim(),
        mobile: m,
        address: address.text.trim(),
        state: leadState,
        source: source,
        stage: stage,
        notes: notes.text.trim(),
        kwp: double.tryParse(kwp.text.trim()) ?? 0,
        createdMs: widget.lead?.createdMs ?? now,
        docs: widget.lead?.docs,
        followUpMs: followUp?.millisecondsSinceEpoch ?? 0,
        followUpNote: followUp == null ? '' : followNote.text.trim(),
        projectDone: widget.lead?.projectDone ?? 0,
        projectNote: widget.lead?.projectNote ?? '',
        projectUpdatedMs: widget.lead?.projectUpdatedMs ?? 0,
        projectLog: widget.lead?.projectLog,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        children: [
          Row(children: [
            Expanded(child: Text(widget.lead == null ? 'New lead' : 'Edit lead', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const FieldLabel('Customer name', icon: Icons.person_outline),
          TextField(key: const ValueKey('lead-name'), controller: name, textCapitalization: TextCapitalization.words, decoration: plainField()),
          const FieldLabel('Mobile number', icon: Icons.phone_outlined),
          TextField(
            key: const ValueKey('lead-mobile'),
            controller: mobile,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(14)],
            decoration: plainField(),
          ),
          const FieldLabel('Place / address', icon: Icons.location_on_outlined),
          TextField(controller: address, textCapitalization: TextCapitalization.words, decoration: plainField()),
          const FieldLabel('State (decides which documents are needed)', icon: Icons.map_outlined),
          DropdownButtonFormField<String>(
            initialValue: leadState.isEmpty ? null : leadState,
            isExpanded: true,
            hint: const Text('Choose the state'),
            decoration: plainField(),
            items: [for (final x in kIndianStates) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => leadState = v ?? leadState),
          ),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const FieldLabel('Source'),
                DropdownButtonFormField<String>(
                  initialValue: source,
                  isExpanded: true,
                  decoration: plainField(),
                  items: [for (final x in _sources) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => source = v ?? source),
                ),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const FieldLabel('Stage'),
                DropdownButtonFormField<String>(
                  initialValue: stage,
                  isExpanded: true,
                  decoration: plainField(),
                  items: [for (final x in kLeadStages) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => stage = v ?? stage),
                ),
              ]),
            ),
          ]),
          const FieldLabel('System size of interest (kW, optional)'),
          TextField(controller: kwp, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))], decoration: plainField()),
          _followUpBlock(),
          const FieldLabel('Notes'),
          TextField(controller: notes, maxLines: 3, decoration: plainField()),
          if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error, style: TextStyle(color: C.red, fontWeight: FontWeight.w600))),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save lead', style: TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: C.orange, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          ),
        ],
      ),
    );
  }
}
