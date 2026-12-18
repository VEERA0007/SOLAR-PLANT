import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../core/accounts.dart';
import '../core/admin_client.dart';
import '../core/server_client.dart';
import '../core/store.dart';
import 'admin_portal_page.dart';
import 'animated_solar_icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Sign-in: choose Customer or Employee, enter the mobile number, then the OTP.
class LoginPage extends StatefulWidget {
  final AppState state;
  /// Tests hand in a stand-in laptop server for the Admin Portal; the app uses the real network.
  final http.Client? adminHttp;
  const LoginPage({super.key, required this.state, this.adminHttp});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  UserRole role = UserRole.customer;
  final mobile = TextEditingController();
  final otp = TextEditingController();
  bool otpStep = false;
  String error = '';
  bool busy = false;
  int _logoTaps = 0;
  DateTime? _lastLogoTap;

  @override
  void dispose() {
    mobile.dispose();
    otp.dispose();
    super.dispose();
  }

  String get _roleName => role == UserRole.customer ? 'Customer' : 'Employee';
  AppState get s => widget.state;
  bool get _live => s.live;

  /// Live build: Firebase sends an SMS code to the number.
  Future<void> _sendCode() async {
    final m = normalizeMobile(mobile.text);
    if (m.length != 10) {
      setState(() => error = 'Enter your 10-digit mobile number.');
      return;
    }
    if (normalizeServerUrl(s.serverUrl).isEmpty) {
      setState(() => error = 'Set the server address first (tap "Server" below).');
      return;
    }
    setState(() {
      busy = true;
      error = '';
      s.loginNotice = '';
    });
    await s.liveSendCode(
      m,
      onSent: () {
        if (!mounted) return;
        setState(() {
          busy = false;
          otpStep = true;
          otp.clear();
        });
      },
      onAuto: () async {
        // the phone read the SMS by itself
        final err = await s.completeLiveLogin(role);
        if (mounted && err != null) setState(() {
          busy = false;
          error = err;
        });
      },
      onFailed: (msg) {
        if (!mounted) return;
        setState(() {
          busy = false;
          error = msg;
        });
      },
    );
  }

  Future<void> _verifyLive() async {
    if (otp.text.trim().length < 6) {
      setState(() => error = 'Type the 6-digit code from the SMS.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    final err = await s.liveConfirm(otp.text, role);
    if (mounted && err != null) {
      setState(() {
        busy = false;
        error = err;
      });
    }
  }

  /// Five quick taps on the logo open the admin sign-in popup. There is no visible button for it.
  void _onLogoTap() {
    final now = DateTime.now();
    final last = _lastLogoTap;
    if (last == null || now.difference(last) > const Duration(seconds: 3)) _logoTaps = 0;
    _lastLogoTap = now;
    _logoTaps++;
    if (_logoTaps >= 5) {
      _logoTaps = 0;
      _lastLogoTap = null;
      _openAdminLoginDialog();
    }
  }

  /// "Admin Portal Sign In": the PIN is the admin password of the laptop server. After it is
  /// accepted the Admin Portal opens on top of this page.
  Future<void> _openAdminLoginDialog() async {
    final client = AdminClient(baseUrl: () => s.serverUrl, client: widget.adminHttp);
    final ok = await showDialog<bool>(context: context, builder: (_) => _AdminPinDialog(client: client, state: s));
    if (ok == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminPortalPage(client: client)));
      await client.logout();
    }
  }

  Future<void> _editServer() async {
    final c = TextEditingController(text: s.serverUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Server address'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: c, autofocus: true, keyboardType: TextInputType.url, decoration: plainField().copyWith(hintText: 'https://solar.example.com')),
          const SizedBox(height: 8),
          Text('The address of the company laptop server, given by the office.', style: TextStyle(color: C.mute, fontSize: 12.5)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    final v = c.text;
    c.dispose();
    if (ok == true) {
      await s.setServerUrl(v);
      if (mounted) setState(() => error = '');
    }
  }

  void _continue() {
    if (_live) {
      _sendCode();
      return;
    }
    final m = normalizeMobile(mobile.text);
    if (m.length != 10) {
      setState(() => error = 'Enter your 10-digit mobile number.');
      return;
    }
    final a = accountFor(m);
    if (a == null) {
      setState(() => error = 'This mobile number is not registered. Please contact Gen Solar.');
      return;
    }
    if (a.role != role) {
      setState(() => error = 'This number is registered as ${a.role == UserRole.customer ? 'a Customer' : 'an Employee'}. Choose ${a.role == UserRole.customer ? 'Customer' : 'Employee'} above.');
      return;
    }
    setState(() {
      error = '';
      otpStep = true;
      otp.clear();
    });
  }

  void _verify() {
    if (_live) {
      _verifyLive();
      return;
    }
    final a = verifyLogin(mobile.text, otp.text);
    if (a == null || a.role != role) {
      setState(() => error = 'That OTP is not correct. Please try again.');
      return;
    }
    setState(() => busy = true);
    widget.state.login(a);
  }

  Widget _roleChip(UserRole r, IconData icon, String label) {
    final on = role == r;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          role = r;
          error = '';
          otpStep = false;
          otp.clear();
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: on ? C.orange : C.card2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? C.orange : C.line),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 20, color: on ? Colors.white : C.mute),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: on ? Colors.white : C.text)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(
                  child: GestureDetector(
                    key: const Key('login-logo'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _onLogoTap,
                    child: AnimatedSolarIcon(kind: SolarIconKind.brandEmblem, dark: C.dark, active: true, size: 86),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('SOLAR PLANT', textAlign: TextAlign.center, style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: .6)),
                const SizedBox(height: 2),
                Text('Gen Solar · Solar Planning & EPC Suite', textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 13.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 26),
                Panel(
                  radius: 26,
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('Sign in', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    Row(children: [
                      _roleChip(UserRole.customer, Icons.person_outline, 'Customer'),
                      const SizedBox(width: 10),
                      _roleChip(UserRole.employee, Icons.badge_outlined, 'Employee'),
                    ]),
                    const FieldLabel('Mobile number', icon: Icons.phone_outlined),
                    TextField(
                      controller: mobile,
                      enabled: !otpStep,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')), LengthLimitingTextInputFormatter(14)],
                      onSubmitted: (_) => otpStep ? null : _continue(),
                      decoration: plainField().copyWith(prefixText: '+91  '),
                    ),
                    if (otpStep) ...[
                      const FieldLabel('One-time password (OTP)', icon: Icons.lock_outline),
                      TextField(
                        controller: otp,
                        autofocus: true,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                        onSubmitted: (_) => _verify(),
                        decoration: plainField(),
                      ),
                      Row(children: [
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                    otpStep = false;
                                    error = '';
                                  }),
                          child: const Text('Change number'),
                        ),
                        if (_live) TextButton(onPressed: busy ? null : _sendCode, child: const Text('Resend code')),
                      ]),
                    ],
                    if (s.liveConfigured && !s.live)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(color: C.red.withValues(alpha: .1), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.red.withValues(alpha: .45))),
                        child: Text('Sign-in could not start in this build. ${s.liveError}', style: TextStyle(color: C.red, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    if (s.loginNotice.isNotEmpty && error.isEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(color: C.amber.withValues(alpha: .12), borderRadius: BorderRadius.circular(14), border: Border.all(color: C.amber.withValues(alpha: .5))),
                        child: Text(s.loginNotice, style: TextStyle(color: C.text, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    if (error.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: C.red.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: C.red.withValues(alpha: .45)),
                        ),
                        child: Text(error, style: TextStyle(color: C.red, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: busy ? null : (otpStep ? _verify : _continue),
                      style: FilledButton.styleFrom(
                        backgroundColor: C.orange,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      child: busy && _live
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                          : Text(otpStep ? 'Verify & sign in as $_roleName' : (_live ? 'Send code' : 'Continue'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: Divider(color: C.line)),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('or', style: TextStyle(color: C.mute, fontSize: 12.5))),
                      Expanded(child: Divider(color: C.line)),
                    ]),
                    const SizedBox(height: 14),
                    // Placeholder only: email / Google sign-in is not connected yet.
                    OutlinedButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Email sign-in'),
                          content: const Text('Google / email sign-in is not available yet. Please sign in with your mobile number and OTP.'),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
                        ),
                      ),
                      icon: const Icon(Icons.mail_outline, size: 20),
                      label: const Text('Continue with Google / Email'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.mute,
                        minimumSize: const Size.fromHeight(50),
                        side: BorderSide(color: C.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('Coming soon', textAlign: TextAlign.center, style: TextStyle(color: C.mute, fontSize: 11.5)),
                    if (_live)
                      TextButton.icon(
                        onPressed: busy ? null : _editServer,
                        icon: const Icon(Icons.dns_outlined, size: 16),
                        label: Text(s.serverUrl.isEmpty ? 'Server: not set' : 'Server: ${s.serverUrl}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}


/// The popup: one field for the Admin PIN, Cancel and Sign In. It owns its text box, so the box lives exactly as
/// long as the popup does (including while it fades away).
class _AdminPinDialog extends StatefulWidget {
  final AdminClient client;
  final AppState state;
  const _AdminPinDialog({required this.client, required this.state});
  @override
  State<_AdminPinDialog> createState() => _AdminPinDialogState();
}

class _AdminPinDialogState extends State<_AdminPinDialog> {
  final pin = TextEditingController();
  late final TextEditingController server = TextEditingController(text: widget.state.serverUrl);
  String err = '';
  bool busy = false;

  @override
  void dispose() {
    pin.dispose();
    server.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (normalizeServerUrl(server.text).isEmpty) {
      setState(() => err = 'Enter the laptop server address first, for example http://192.168.1.20:3000');
      return;
    }
    if (pin.text.trim().isEmpty) {
      setState(() => err = 'Enter the Admin PIN.');
      return;
    }
    setState(() {
      busy = true;
      err = '';
    });
    // the address typed here is remembered, so the next time only the PIN is needed
    await widget.state.setServerUrl(server.text);
    try {
      await widget.client.login(pin.text);
      if (mounted) Navigator.pop(context, true);
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        err = e.code == 'wrong_password' ? 'Wrong Admin PIN.' : e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(children: [
        Icon(Icons.admin_panel_settings_outlined, size: 22),
        SizedBox(width: 8),
        Flexible(child: Text('Admin Portal Sign In', style: TextStyle(fontWeight: FontWeight.w800))),
      ]),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const Key('admin-server'),
            controller: server,
            autofocus: widget.state.serverUrl.isEmpty,
            keyboardType: TextInputType.url,
            enabled: !busy,
            textInputAction: TextInputAction.next,
            decoration: plainField().copyWith(labelText: 'Laptop server address', hintText: 'http://192.168.1.20:3000'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('admin-pin'),
            controller: pin,
            autofocus: widget.state.serverUrl.isNotEmpty,
            obscureText: true,
            enabled: !busy,
            onSubmitted: (_) => _signIn(),
            decoration: plainField().copyWith(labelText: 'Admin PIN'),
          ),
          const SizedBox(height: 8),
          Text('The address and admin password of the laptop server. Works on the laptop or its Wi-Fi network.', style: TextStyle(color: C.mute, fontSize: 12)),
          if (err.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(err, key: const Key('admin-error'), style: TextStyle(color: C.red, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: busy ? null : _signIn,
          child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : const Text('Sign In'),
        ),
      ],
    );
  }
}
