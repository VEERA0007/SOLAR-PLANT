import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'phone_auth.dart';

/// Firebase Phone Authentication (SMS one-time password). Initialised with the keys baked into
/// the build, so no google-services.json file is needed.
class FirebasePhoneAuth implements PhoneAuth {
  static Future<void> init() async {
    if (Firebase.apps.isNotEmpty) return;
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: kFirebaseApiKey,
        appId: kFirebaseAppId,
        messagingSenderId: kFirebaseSenderId,
        projectId: kFirebaseProjectId,
      ),
    );
  }

  final FirebaseAuth _auth = FirebaseAuth.instance;
  String? _verificationId;
  int? _resendToken;

  static String _message(FirebaseAuthException e) {
    // Firebase answers "internal-error ... BILLING_NOT_ENABLED" when the project is still on the free Spark plan
    final text = '${e.code} ${e.message ?? ''}'.toUpperCase();
    if (text.contains('BILLING')) {
      return 'SMS sign-in is not switched on for the company account yet. Please ask your admin to finish the Firebase billing step.';
    }
    switch (e.code) {
      case 'invalid-phone-number':
        return 'That mobile number is not valid.';
      case 'too-many-requests':
        return 'Too many attempts from this phone. Please wait for some time (up to an hour) and try again, and do not keep tapping Send code.';
      case 'quota-exceeded':
        return 'The SMS limit for today is used up. Try again later or contact the office.';
      case 'invalid-verification-code':
        return 'That code is not correct. Please try again.';
      case 'session-expired':
      case 'code-expired':
        return 'That code has expired. Tap Resend code.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'invalid-app-credential':
      case 'captcha-check-failed':
      case 'internal-error':
        return 'This app build is not registered with Firebase yet (check the package name and SHA-1 / SHA-256 fingerprints in the Firebase console). ${e.message ?? ''}'.trim();
      case 'user-disabled':
        return 'This account has been switched off. Contact the office.';
      default:
        return (e.message ?? 'Sign-in failed (${e.code}).');
    }
  }

  @override
  Future<void> sendCode(
    String e164, {
    required void Function() onCodeSent,
    required void Function() onAutoSignedIn,
    required void Function(String message) onFailed,
  }) async {
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: e164,
        forceResendingToken: _resendToken,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential cred) async {
          try {
            await _auth.signInWithCredential(cred);
            onAutoSignedIn();
          } on FirebaseAuthException catch (e) {
            onFailed(_message(e));
          }
        },
        verificationFailed: (FirebaseAuthException e) => onFailed(_message(e)),
        codeSent: (String id, int? token) {
          _verificationId = id;
          _resendToken = token;
          onCodeSent();
        },
        codeAutoRetrievalTimeout: (String id) {
          _verificationId = id;
        },
      );
    } on FirebaseAuthException catch (e) {
      onFailed(_message(e));
    } catch (e) {
      onFailed('Could not send the code: $e');
    }
  }

  @override
  Future<void> confirmCode(String code) async {
    final id = _verificationId;
    if (id == null) throw const PhoneAuthException('Ask for a new code first.');
    try {
      await _auth.signInWithCredential(PhoneAuthProvider.credential(verificationId: id, smsCode: code.trim()));
    } on FirebaseAuthException catch (e) {
      throw PhoneAuthException(_message(e));
    }
  }

  @override
  bool get signedIn => _auth.currentUser != null;

  @override
  Future<String?> idToken({bool forceRefresh = false}) async {
    final u = _auth.currentUser;
    if (u == null) return null;
    return u.getIdToken(forceRefresh);
  }

  @override
  Future<void> signOut() => _auth.signOut();
}
