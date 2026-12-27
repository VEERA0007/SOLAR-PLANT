import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'veera.dart';

/// The language the person picked in Settings, as the speech engines want it (they must be told the language:
/// they cannot guess it from the voice).
String speechLocaleFor(String lang) => switch (lang) {
      'te' => 'te_IN',
      'hi' => 'hi_IN',
      'or' => 'or_IN',
      'pa' => 'pa_IN',
      _ => 'en_IN',
    };

String speakLocaleFor(String lang) => speechLocaleFor(lang).replaceAll('_', '-');

String _languageName(String lang) => switch (lang) {
      'te' => 'Telugu',
      'hi' => 'Hindi',
      'or' => 'Odia',
      'pa' => 'Punjabi',
      _ => 'English',
    };

/// A long answer cut into pieces at sentence ends, so each piece is short enough for the phone's voice engine
/// (some engines refuse more than about 4000 characters at once).
List<String> speechChunks(String text, {int max = 1500}) {
  final out = <String>[];
  var cur = '';
  for (final m in RegExp(r'[^.!?\u0964\n]+[.!?\u0964]*\s*').allMatches(text)) {
    final part = m.group(0)!;
    if (cur.isNotEmpty && cur.length + part.length > max) {
      out.add(cur.trim());
      cur = '';
    }
    cur += part;
    while (cur.length > max) {
      out.add(cur.substring(0, max).trim());
      cur = cur.substring(max);
    }
  }
  if (cur.trim().isNotEmpty) out.add(cur.trim());
  return out;
}

/// Talking to Veera by voice: the microphone turns speech into text, and the phone's voice reads answers aloud.
/// Everything here is best effort: a phone, browser or computer without a microphone or a voice just gets a short
/// plain message back and the chat keeps working with the keyboard.
abstract class VeeraVoice {
  /// True while the microphone is open.
  ValueListenable<bool> get listening;

  /// True while an answer is being read.
  ValueListenable<bool> get speaking;

  /// Opens the microphone. [onWords] gets the words heard so far (and `done` when the sentence is final).
  /// Returns null when listening started, or a short message saying why it could not.
  Future<String?> startListening({required String lang, required void Function(String words, bool done) onWords});
  Future<void> stopListening();

  /// Reads [text] aloud in the person's language. Returns null, or a short message saying why it could not.
  Future<String?> speak(String text, {required String lang});
  Future<void> stopSpeaking();
  void dispose();
}

/// The real thing, on top of the phone's own speech recognition and voice. No audio leaves the app code: the phone
/// or browser does the recognising and the speaking.
class PlatformVeeraVoice implements VeeraVoice {
  SpeechToText? _stt;
  FlutterTts? _tts;
  bool _sttReady = false;
  final _listening = ValueNotifier<bool>(false);
  final _speaking = ValueNotifier<bool>(false);
  List<String> _queue = [];

  @override
  ValueListenable<bool> get listening => _listening;
  @override
  ValueListenable<bool> get speaking => _speaking;

  static const _noMic = 'Voice typing is not available on this device. Please allow the microphone in the phone settings, or type your question.';

  @override
  Future<String?> startListening({required String lang, required void Function(String words, bool done) onWords}) async {
    try {
      final stt = _stt ??= SpeechToText();
      if (!_sttReady) {
        _sttReady = await stt.initialize(
          onStatus: (s) {
            if (s == 'notListening' || s == 'done') _listening.value = false;
          },
          onError: (_) => _listening.value = false,
        );
        if (!_sttReady) return _noMic;
      }
      await stopSpeaking();
      final locale = await _pickLocale(stt, lang);
      _listening.value = true;
      await stt.listen(
        onResult: (r) {
          onWords(r.recognizedWords, r.finalResult);
          if (r.finalResult) _listening.value = false;
        },
        localeId: locale,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      );
      return null;
    } catch (_) {
      _listening.value = false;
      return _noMic;
    }
  }

  Future<String?> _pickLocale(SpeechToText stt, String lang) async {
    final want = speechLocaleFor(lang);
    String norm(String x) => x.replaceAll('-', '_').toLowerCase();
    try {
      final all = await stt.locales();
      for (final l in all) {
        if (norm(l.localeId) == norm(want)) return l.localeId;
      }
      final base = norm(want).split('_').first;
      for (final l in all) {
        if (norm(l.localeId).startsWith('${base}_')) return l.localeId;
      }
    } catch (_) {}
    return null; // the phone's own language
  }

  @override
  Future<void> stopListening() async {
    try {
      await _stt?.stop();
    } catch (_) {}
    _listening.value = false;
  }

  FlutterTts _makeTts() {
    final t = FlutterTts();
    t.setCompletionHandler(_next);
    t.setCancelHandler(() => _speaking.value = false);
    t.setErrorHandler((_) {
      _queue = [];
      _speaking.value = false;
    });
    return t;
  }

  Future<void> _next() async {
    if (_queue.isEmpty) {
      _speaking.value = false;
      return;
    }
    final piece = _queue.removeAt(0);
    try {
      await _tts?.speak(piece);
    } catch (_) {
      _queue = [];
      _speaking.value = false;
    }
  }

  @override
  Future<String?> speak(String text, {required String lang}) async {
    try {
      final tts = _tts ??= _makeTts();
      await stopSpeaking();
      final plain = veeraPlainText(text);
      if (plain.isEmpty) return null;
      var code = speakLocaleFor(lang);
      var have = true;
      try {
        final a = await tts.isLanguageAvailable(code);
        have = a == true || a == 1;
      } catch (_) {
        // some platforms cannot say: try to speak anyway
      }
      if (!have) {
        if (lang == 'en') {
          code = 'en-US';
        } else {
          return 'This phone has no ${_languageName(lang)} voice. Add it in the phone settings under Text-to-speech.';
        }
      }
      await tts.setLanguage(code);
      await tts.setSpeechRate(0.45);
      await tts.setPitch(1.0);
      _queue = speechChunks(plain);
      _speaking.value = true;
      await _next();
      return null;
    } catch (_) {
      _speaking.value = false;
      return 'Reading aloud is not available on this device.';
    }
  }

  @override
  Future<void> stopSpeaking() async {
    _queue = [];
    try {
      await _tts?.stop();
    } catch (_) {}
    _speaking.value = false;
  }

  @override
  void dispose() {
    stopListening();
    stopSpeaking();
  }
}

/// One voice for the whole app, made when it is first needed. Tests replace it with a pretend one.
VeeraVoice? _shared;
VeeraVoice get sharedVeeraVoice => _shared ??= PlatformVeeraVoice();
set sharedVeeraVoice(VeeraVoice? v) => _shared = v;
