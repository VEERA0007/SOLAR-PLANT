import 'package:flutter/material.dart';
import '../models/auth_models.dart';
import '../state/app_state.dart';

class LoginScreen extends StatefulWidget {
  final AppState state;
  const LoginScreen({super.key, required this.state});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _mobileCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  bool _otpStep = false;
  bool _showDummyEmail = false;
  UserRole _detectedRole = UserRole.customer;
  String? _error;

  @override
  void dispose() {
    _mobileCtrl.dispose();
    _otpCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  void _sendOtp() {
    final m = _mobileCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (m == kEmployeeDemoMobile) {
      setState(() {
        _detectedRole = UserRole.employee;
        _otpStep = true;
        _error = null;
      });
    } else if (m == kCustomerDemoMobile) {
      setState(() {
        _detectedRole = UserRole.customer;
        _otpStep = true;
        _error = null;
      });
    } else {
      setState(() {
        _error = 'Unregistered mobile number. Use Customer ($kCustomerDemoMobile) or Employee ($kEmployeeDemoMobile).';
      });
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpCtrl.text.trim();
    final expected = _detectedRole == UserRole.employee ? kEmployeeDemoOtp : kCustomerDemoOtp;
    if (otp != expected) {
      setState(() => _error = 'Invalid OTP. Please enter the authorized 6-digit OTP.');
      return;
    }
    await widget.state.login(
      role: _detectedRole,
      mobileNumber: _mobileCtrl.text.replaceAll(RegExp(r'\D'), ''),
      email: _detectedRole == UserRole.employee ? widget.state.employeeProfile.email : null,
    );
  }

  Future<void> _dummyEmailLogin() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter a valid email address for Email Access.');
      return;
    }
    await widget.state.login(
      role: UserRole.employee,
      mobileNumber: kEmployeeDemoMobile,
      email: email,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F2942), Color(0xFF0D4A4E), Color(0xFF059669)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Card(
                  elevation: 8,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF059669).withOpacity(0.14),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Icon(Icons.wb_sunny_rounded, color: Color(0xFF059669), size: 32),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'GEN SOLAR PLANNER',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 0.6),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Customer & Employee Mobile OTP Portal',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 22),

                        if (!_showDummyEmail) ...[
                          TextField(
                            controller: _mobileCtrl,
                            enabled: !_otpStep,
                            keyboardType: TextInputType.phone,
                            maxLength: 10,
                            decoration: const InputDecoration(
                              labelText: 'Registered Mobile Number',
                              prefixText: '+91 ',
                              prefixIcon: Icon(Icons.phone_android_rounded),
                              border: OutlineInputBorder(),
                              counterText: '',
                            ),
                          ),
                          if (_otpStep) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF059669).withOpacity(0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _detectedRole == UserRole.employee
                                    ? 'Employee Account Detected (Solar Manager) — Enter 6-digit OTP'
                                    : 'Customer Account Detected — Enter 6-digit OTP',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF065F46)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _otpCtrl,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              decoration: const InputDecoration(
                                labelText: '6-Digit OTP',
                                prefixIcon: Icon(Icons.lock_rounded),
                                border: OutlineInputBorder(),
                                counterText: '',
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            Text(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 12, fontWeight: FontWeight.w600)),
                          ],
                          const SizedBox(height: 16),
                          if (!_otpStep)
                            FilledButton.icon(
                              onPressed: _sendOtp,
                              icon: const Icon(Icons.sms_rounded),
                              label: const Text('Continue with Mobile OTP'),
                            )
                          else
                            Row(
                              children: [
                                OutlinedButton(
                                  onPressed: () => setState(() {
                                    _otpStep = false;
                                    _otpCtrl.clear();
                                    _error = null;
                                  }),
                                  child: const Text('Back'),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: _verifyOtp,
                                    icon: const Icon(Icons.verified_user_rounded),
                                    label: const Text('Verify OTP & Sign In'),
                                  ),
                                ),
                              ],
                            ),
                        ] else ...[
                          TextField(
                            controller: _emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Work / Google Email Address (Preview)',
                              prefixIcon: Icon(Icons.alternate_email_rounded),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 8),
                            Text(_error!, style: TextStyle(color: Colors.red.shade700, fontSize: 12)),
                          ],
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: _dummyEmailLogin,
                            icon: const Icon(Icons.mail_rounded),
                            label: const Text('Sign In with Email Access'),
                          ),
                        ],

                        const SizedBox(height: 14),
                        TextButton(
                          onPressed: () => setState(() {
                            _showDummyEmail = !_showDummyEmail;
                            _error = null;
                          }),
                          child: Text(
                            _showDummyEmail ? 'Use Mobile OTP Login Instead' : 'Sign in with Google / Corporate Email (Coming Soon)',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        const Divider(height: 22),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.person_rounded, size: 16),
                              label: const Text('Fill Customer Demo', style: TextStyle(fontSize: 11.5)),
                              onPressed: () => setState(() {
                                _showDummyEmail = false;
                                _mobileCtrl.text = kCustomerDemoMobile;
                                _otpCtrl.text = kCustomerDemoOtp;
                                _detectedRole = UserRole.customer;
                                _otpStep = true;
                                _error = null;
                              }),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.badge_rounded, size: 16),
                              label: const Text('Fill Employee Demo', style: TextStyle(fontSize: 11.5)),
                              onPressed: () => setState(() {
                                _showDummyEmail = false;
                                _mobileCtrl.text = kEmployeeDemoMobile;
                                _otpCtrl.text = kEmployeeDemoOtp;
                                _detectedRole = UserRole.employee;
                                _otpStep = true;
                                _error = null;
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
