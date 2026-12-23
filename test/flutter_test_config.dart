import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file. It loads the icon fonts that come inside libraries (the tab icons of the app
/// are "Tabler" icons). Without this the test pictures show empty boxes where those icons belong.
/// An icon is exactly as wide as its box, so nothing moves and no test result changes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  try {
    final manifest = json.decode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
    for (final entry in manifest) {
      final family = (entry as Map<String, dynamic>)['family'] as String;
      if (!family.startsWith('packages/')) continue;
      final loader = FontLoader(family);
      for (final font in entry['fonts'] as List<dynamic>) {
        loader.addFont(rootBundle.load((font as Map<String, dynamic>)['asset'] as String));
      }
      await loader.load();
    }
  } catch (_) {
    // pictures only; a missing manifest must never stop the tests
  }
  await testMain();
}
