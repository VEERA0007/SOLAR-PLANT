import 'dart:convert';
import 'dart:io' show Directory, File;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../core/emp_data.dart';
import '../core/lead_docs.dart';
import '../core/photo_io.dart';
import '../core/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Biggest file that is accepted (the laptop server refuses bigger ones).
const int kMaxDocBytes = 5 * 1024 * 1024;

/// A file chosen by the employee.
class PickedDoc {
  final String name;
  final Uint8List bytes;
  const PickedDoc(this.name, this.bytes);
}

typedef DocPicker = Future<PickedDoc?> Function(BuildContext context, DocItem item);
typedef DocKeeper = Future<String> Function(String leadId, String docId, String name, Uint8List bytes);

/// Keeps a copy of the file on this phone (a data: URL on the web) so it can be sent when the network is there.
Future<String> keepDocOnPhone(String leadId, String docId, String name, Uint8List bytes) async {
  if (kIsWeb) return 'data:${mimeFromName(name)};base64,${base64Encode(bytes)}';
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/lead_docs/$leadId');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final f = File('${dir.path}/${docId}_${safeFileName(name)}');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}

/// Camera, gallery or any PDF / Word / Excel / picture file.
Future<PickedDoc?> pickDocFile(BuildContext context, DocItem item) async {
  final how = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: C.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 6), child: Text(item.label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
        if (!kIsWeb) ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, 'camera')),
        if (!kIsWeb) ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(ctx, 'gallery')),
        ListTile(leading: const Icon(Icons.attach_file), title: const Text('Choose a file (PDF, Word, Excel, picture)'), onTap: () => Navigator.pop(ctx, 'file')),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (how == null) return null;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  if (how == 'camera' || how == 'gallery') {
    final x = await ImagePicker().pickImage(source: how == 'camera' ? ImageSource.camera : ImageSource.gallery, maxWidth: 1800, imageQuality: 80);
    if (x == null) return null;
    return PickedDoc('${item.key}-$stamp.jpg', await x.readAsBytes());
  }
  final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'doc', 'docx', 'xls', 'xlsx'], withData: kIsWeb);
  if (r == null || r.files.isEmpty) return null;
  final f = r.files.first;
  Uint8List? bytes = f.bytes;
  if (bytes == null && f.path != null) bytes = await File(f.path!).readAsBytes();
  if (bytes == null) return null;
  return PickedDoc(f.name, bytes);
}

String sizeText(int bytes) => bytes >= 1048576 ? '${(bytes / 1048576).toStringAsFixed(1)} MB' : '${math.max(1, (bytes / 1024).round())} KB';

/// The papers of one lead: the checklist for the customer's state, with an upload for each line.
/// Files are kept on the phone first and go to the laptop server, into this lead, when the phone is online.
class LeadDocumentsPage extends StatefulWidget {
  final AppState state;
  final String leadId;
  final DocPicker pick;
  final DocKeeper keep;
  const LeadDocumentsPage({super.key, required this.state, required this.leadId, this.pick = pickDocFile, this.keep = keepDocOnPhone});
  @override
  State<LeadDocumentsPage> createState() => _LeadDocumentsPageState();
}

class _LeadDocumentsPageState extends State<LeadDocumentsPage> {
  AppState get s => widget.state;
  bool busy = false;

  Lead? get lead => s.emp.leadById(widget.leadId);

  Future<void> _add(Lead l, DocItem item, {bool replace = false}) async {
    final picked = await widget.pick(context, item);
    if (picked == null || !mounted) return;
    if (picked.bytes.length > kMaxDocBytes) {
      toast(context, 'That file is too big (${sizeText(picked.bytes.length)}). Use one under 5 MB, for example a smaller photo.');
      return;
    }
    if (mimeFromName(picked.name).isEmpty) {
      toast(context, 'Use a PDF, a picture, or a Word or Excel file.');
      return;
    }
    setState(() => busy = true);
    try {
      final id = 'd${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(0xffff).toRadixString(36)}';
      final ref = await widget.keep(l.id, id, picked.name, picked.bytes);
      if (replace) {
        for (final old in l.docs.where((d) => d.key == item.key).toList()) {
          s.emp.removeLeadDoc(l.id, old.id);
        }
      }
      s.emp.addLeadDoc(
        l.id,
        LeadDoc(id: id, key: item.key, name: picked.name, mime: mimeFromName(picked.name), size: picked.bytes.length, ms: DateTime.now().millisecondsSinceEpoch, ref: ref),
      );
      if (mounted) toast(context, s.live ? 'Saved in the lead. It goes to the server when you are online.' : 'Saved in the lead.');
    } catch (e) {
      if (mounted) toast(context, 'Could not save the file: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove(Lead l, LeadDoc d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this document?'),
        content: Text(d.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Remove', style: TextStyle(color: C.red))),
        ],
      ),
    );
    if (ok == true) s.emp.removeLeadDoc(l.id, d.id);
  }

  Future<void> _open(Lead l, LeadDoc d) async {
    setState(() => busy = true);
    try {
      var bytes = await readPhotoBytes(d.ref);
      if (bytes == null) {
        final srv = s.server;
        if (srv == null || s.emp.owner.isEmpty) {
          if (mounted) toast(context, 'This file is not on this phone and the server is not connected.');
          return;
        }
        bytes = await srv.getLeadDoc(s.emp.owner, l.id, d.id);
        if (bytes == null) {
          if (mounted) toast(context, 'The server does not have this file yet.');
          return;
        }
      }
      if (!mounted) return;
      if (d.isImage) {
        final data = bytes;
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog(
            backgroundColor: C.card,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.all(12), child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
              Flexible(child: InteractiveViewer(child: Image.memory(data, fit: BoxFit.contain))),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ]),
          ),
        );
      } else if (kIsWeb) {
        toast(context, 'Open this file in the phone app.');
      } else {
        final tmp = await getTemporaryDirectory();
        final f = File('${tmp.path}/${safeFileName(d.name)}');
        await f.writeAsBytes(bytes, flush: true);
        final r = await OpenFilex.open(f.path);
        if (mounted && r.type != ResultType.done) toast(context, 'No app on this phone can open this file (${d.name}).');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not open the file: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _setState(Lead l, String v) {
    l.state = v;
    s.emp.upsertLead(l);
  }

  Widget _fileRow(Lead l, LeadDoc d) {
    final waiting = !d.sent && s.live;
    return InkWell(
      onTap: () => _open(l, d),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(d.isImage ? Icons.image_outlined : Icons.description_outlined, size: 18, color: C.sky),
          const SizedBox(width: 8),
          Expanded(child: Text('${d.name}  ·  ${sizeText(d.size)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
          Tooltip(message: waiting ? 'Waiting to upload' : 'Saved', child: Icon(waiting ? Icons.cloud_upload_outlined : Icons.check, size: 16, color: waiting ? C.amber : C.green)),
          IconButton(visualDensity: VisualDensity.compact, onPressed: () => _remove(l, d), icon: Icon(Icons.close, size: 18, color: C.mute), tooltip: 'Remove'),
        ]),
      ),
    );
  }

  Widget _itemCard(Lead l, DocItem item) {
    final files = l.docs.where((d) => d.key == item.key).toList();
    final has = files.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
      decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: has ? C.green.withValues(alpha: .5) : C.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(has ? Icons.check_circle : (item.required ? Icons.radio_button_unchecked : Icons.circle_outlined), color: has ? C.green : C.mute, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(item.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
          if (!has) Tag(item.required ? 'Needed' : 'Optional', item.required ? C.amber : C.mute),
          const SizedBox(width: 4),
          TextButton.icon(
            onPressed: busy ? null : () => _add(l, item, replace: has && !item.multi),
            icon: Icon(has && !item.multi ? Icons.swap_horiz : Icons.upload_file, size: 18),
            label: Text(has ? (item.multi ? 'Add' : 'Replace') : 'Upload'),
          ),
        ]),
        for (final d in files) _fileRow(l, d),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Documents', style: TextStyle(fontWeight: FontWeight.w800))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListenableBuilder(
              listenable: s.emp,
              builder: (context, _) {
                final l = lead;
                if (l == null) return const Center(child: Text('This lead is no longer here.'));
                final items = s.emp.docItemsFor(l.state);
                final prog = docProgress(items, l.docs);
                final known = {for (final i in items) i.key};
                final other = l.docs.where((d) => !known.contains(d.key)).toList();
                final waiting = s.live ? l.docs.where((d) => !d.sent).length : 0;
                final phases = [for (final p in kDocPhases) if (items.any((i) => i.phase == p)) p];
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                  children: [
                    Text(l.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    Text('${l.mobile}${l.address.isEmpty ? '' : ' · ${l.address}'}', style: TextStyle(color: C.mute, fontSize: 12.5)),
                    const SizedBox(height: 10),
                    const FieldLabel('Customer state (decides the list of documents)', icon: Icons.map_outlined),
                    DropdownButtonFormField<String>(
                      key: ValueKey('state-${l.state}'),
                      initialValue: kIndianStates.contains(l.state) ? l.state : null,
                      isExpanded: true,
                      hint: const Text('Choose the state'),
                      decoration: plainField(),
                      items: [for (final x in kIndianStates) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) {
                        if (v != null && v != l.state) _setState(l, v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Panel(
                      radius: 18,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(prog.total == 0 ? 'No documents are needed' : '${prog.done} of ${prog.total} needed documents are in', style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: prog.fraction, minHeight: 8, color: prog.complete ? C.green : C.orange, backgroundColor: C.chip)),
                        if (waiting > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('$waiting file${waiting == 1 ? '' : 's'} waiting to upload to the server', style: TextStyle(color: C.amber, fontSize: 12))),
                        if (l.state.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Choose the state above to get the right list.', style: TextStyle(color: C.amber, fontSize: 12))),
                      ]),
                    ),
                    for (final ph in phases) ...[
                      Padding(padding: const EdgeInsets.fromLTRB(2, 14, 0, 8), child: Text(ph, style: TextStyle(color: C.sky, fontWeight: FontWeight.w800, fontSize: 13))),
                      for (final item in items.where((i) => i.phase == ph)) _itemCard(l, item),
                    ],
                    Padding(padding: const EdgeInsets.fromLTRB(2, 14, 0, 8), child: Text('Other papers', style: TextStyle(color: C.sky, fontWeight: FontWeight.w800, fontSize: 13))),
                    _itemCard(l, const DocItem('other', 'Any other paper of this customer', 'Other', required: false, multi: true)),
                    for (final d in other.where((d) => d.key != 'other')) _fileRow(l, d),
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
