/// Settings that are fixed when the app is built (GitHub secrets / --dart-define), and the
/// phone-number sign-in contract. The real Firebase implementation lives in
/// firebase_phone_auth.dart and is only used by main.dart, so tests never touch Firebase.
const String kServerUrlBaked = String.fromEnvironment('SERVER_URL');
const String kFirebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
const String kFirebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
const String kFirebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const String kFirebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');

/// True when this build carries the Firebase keys, i.e. it is a "live" build.
const bool kFirebaseConfigured = kFirebaseApiKey != '' && kFirebaseAppId != '' && kFirebaseProjectId != '' && kFirebaseSenderId != '';

class PhoneAuthException implements Exception {
  final String message;
  const PhoneAuthException(this.message);
  @override
  String toString() => message;
}

/// Sends an SMS code to a phone number and signs in with it. Firebase proves the number belongs
/// to the person; the laptop server then decides what that number may do.
abstract class PhoneAuth {
  /// Sends the code to [e164] (for example +919533334645). Exactly one of the callbacks fires:
  /// [onCodeSent] (ask the person to type the code), [onAutoSignedIn] (the phone read the SMS
  /// itself and signed in) or [onFailed].
  Future<void> sendCode(
    String e164, {
    required void Function() onCodeSent,
    required void Function() onAutoSignedIn,
    required void Function(String message) onFailed,
  });

  /// Signs in with the typed code. Throws [PhoneAuthException] when it is wrong.
  Future<void> confirmCode(String code);

  bool get signedIn;

  /// A current Firebase ID token for the laptop server, or null when signed out.
  Future<String?> idToken({bool forceRefresh = false});

  Future<void> signOut();
}
