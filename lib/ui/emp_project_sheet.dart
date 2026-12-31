import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/accounts.dart';
import '../core/emp_data.dart';
import '../core/project.dart';
import '../core/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Staff update the customer's project status here. The customer sees the same steps on the Project tab of their app
/// (the server matches the lead's mobile number to the customer's), and staff can also send the update on WhatsApp.
Future<void> showProjectSheet(BuildContext context, AppState s, Lead lead) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (_) => _ProjectSheet(state: s, lead: lead),
  );
}

class _ProjectSheet extends StatefulWidget {
  final AppState state;
  final Lead lead;
  const _ProjectSheet({required this.state, required this.lead});
  @override
  State<_ProjectSheet> createState() => _ProjectSheetState();
}

class _ProjectSheetState extends State<_ProjectSheet> {
  late int done = widget.lead.projectDone;
  late final note = TextEditingController(text: widget.lead.projectNote);

  AppState get s => widget.state;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  /// Tapping a step marks everything up to it as done; tapping the last done step takes it back.
  void _tap(int i) => setState(() => done = (done == i + 1) ? i : i + 1);

  bool get _changed => done != widget.lead.projectDone || note.text.trim() != widget.lead.projectNote || !widget.lead.hasProject;

  void _save() {
    final l = widget.lead;
    if (_changed) {
      l.setProject(done, note.text, DateTime.now().millisecondsSinceEpoch);
      s.emp.upsertLead(l);
    }
  }

  Future<void> _saveAndClose() async {
    _save();
    if (mounted) Navigator.pop(context);
    if (mounted) toast(context, 'Project status saved. The customer sees it in the app.');
  }

  Future<void> _saveAndWhatsApp() async {
    _save();
    final l = widget.lead;
    final a = s.account;
    final text = projectUpdateText(customer: l.name, done: done, note: note.text, sender: a == null ? '' : (a.name.isNotEmpty ? a.name : a.designation));
    final u = Uri.parse('https://wa.me/91${normalizeMobile(l.mobile)}?text=${Uri.encodeComponent(text)}');
    try {
      await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) toast(context, 'Could not open WhatsApp');
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lead;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Project status', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                Text(l.name, style: TextStyle(color: C.mute, fontSize: 12.5)),
              ]),
            ),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          const SizedBox(height: 4),
          Text('Tap a step to mark it done. Everything above it is marked done too.', style: TextStyle(color: C.mute, fontSize: 12.5)),
          const SizedBox(height: 8),
          for (var i = 0; i < kProjectSteps.length; i++)
            InkWell(
              key: ValueKey('project-step-$i'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => _tap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(children: [
                  Icon(i < done ? Icons.check_circle : (i == done ? Icons.timelapse : Icons.radio_button_unchecked), color: i < done ? C.green : (i == done ? C.orange : C.mute), size: 24),
                  const SizedBox(width: 12),
                  Expanded(child: Text(kProjectSteps[i].title, style: TextStyle(fontWeight: i <= done ? FontWeight.w800 : FontWeight.w600, fontSize: 14.5, color: i <= done ? null : C.mute))),
                  if (i == done && done < kProjectSteps.length) Tag('In progress', C.orange),
                ]),
              ),
            ),
          const FieldLabel('Message for the customer (optional)', icon: Icons.campaign_outlined),
          TextField(
            key: const ValueKey('project-note-field'),
            controller: note,
            maxLines: 2,
            maxLength: 400,
            decoration: plainField().copyWith(hintText: 'For example: Our engineer visits on Friday morning'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 4),
          if (!s.live) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('The customer sees this once the laptop server is connected.', style: TextStyle(color: C.amber, fontSize: 12))),
          FilledButton.icon(
            key: const ValueKey('project-save'),
            onPressed: _saveAndClose,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save status', style: TextStyle(fontWeight: FontWeight.w800)),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: C.orange, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('project-save-whatsapp'),
            onPressed: normalizeMobile(l.mobile).length == 10 ? _saveAndWhatsApp : null,
            icon: const Icon(Icons.chat_outlined),
            label: const Text('Save and send on WhatsApp', style: TextStyle(fontWeight: FontWeight.w800)),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), foregroundColor: C.text, side: BorderSide(color: C.line), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          ),
        ],
      ),
    );
  }
}
