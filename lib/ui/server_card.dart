import 'package:flutter/material.dart';
import '../core/emp_data.dart';
import '../core/server_client.dart';
import '../core/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Settings card for the company laptop server: address, sync status and a "Sync now" button.
/// In the demo build (no server) it only says that data stays on this phone.
class ServerCard extends StatefulWidget {
  final AppState state;
  const ServerCard({super.key, required this.state});
  @override
  State<ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends State<ServerCard> {
  late final TextEditingController url = TextEditingController(text: s.serverUrl);
  String msg = '';
  bool msgErr = false;
  bool testing = false;

  AppState get s => widget.state;

  @override
  void dispose() {
    url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await s.setServerUrl(url.text);
    url.text = s.serverUrl;
    if (!mounted) return;
    setState(() {
      msg = 'Server address saved.';
      msgErr = false;
    });
  }

  Future<void> _test() async {
    await _save();
    setState(() {
      testing = true;
      msg = 'Contacting the server...';
      msgErr = false;
    });
    try {
      await s.server!.session();
      if (!mounted) return;
      setState(() {
        msg = 'Connected. The server knows this phone.';
        msgErr = false;
      });
      if (s.role == UserRole.employee) s.scheduleSync(seconds: 1);
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        msg = e.message;
        msgErr = true;
      });
    } finally {
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!s.live) {
      return SectionCard(
        icon: Icons.dns_outlined,
        title: 'Company server',
        child: Text('Demo mode: this build is not connected to the company server, so records stay on this phone only.', style: TextStyle(color: C.mute, fontSize: 12.5)),
      );
    }
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final svc = s.syncSvc;
        final pending = s.emp.pendingCount;
        final isEmp = s.role == UserRole.employee;
        final last = svc?.lastOk;
        return SectionCard(
          icon: Icons.dns_outlined,
          title: 'Company server',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: url, keyboardType: TextInputType.url, decoration: plainField().copyWith(hintText: 'https://solar.example.com')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: testing ? null : _save, child: const Text('Save address'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: testing ? null : _test, child: const Text('Test connection'))),
            ]),
            if (msg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(msg, style: TextStyle(color: msgErr ? C.red : C.green, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            if (isEmp) ...[
              const Divider(height: 22),
              Text(
                svc != null && svc.running
                    ? 'Syncing...'
                    : (last == null ? 'Not synced yet.' : 'Last synced ${clockText(last.millisecondsSinceEpoch)}.') + (pending > 0 ? ' $pending change${pending == 1 ? '' : 's'} waiting to be sent.' : ''),
                style: TextStyle(color: C.mute, fontSize: 12.5),
              ),
              if (svc != null && svc.hasError) Padding(padding: const EdgeInsets.only(top: 4), child: Text(svc.error, style: TextStyle(color: C.amber, fontSize: 12.5, fontWeight: FontWeight.w600))),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: svc != null && svc.running ? null : () => s.syncNow(),
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Sync now', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
            const SizedBox(height: 6),
            Text('Office: ${s.office.label}, ${s.office.radiusM.round()} m radius. Set by the company; it cannot be changed on the phone.', style: TextStyle(color: C.mute, fontSize: 12)),
          ]),
        );
      },
    );
  }
}
