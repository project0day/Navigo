/// Spoken guidance: the system engine or a downloaded offline voice.
///
/// Prompts wait for each other in a short queue, so a camera warning never
/// cuts a turn in half; only a turn that is due right now may interrupt.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../core/dlog.dart';
import '../core/strings.dart';
import '../voice/piper_tts.dart';
import '../voice/voice_packs.dart';

/// Higher values go first; [now] also interrupts.
enum VoiceLevel { info, camera, ahead, now }

class _Line {
  _Line(this.text, this.level, this.until);
  final String text;
  final VoiceLevel level;
  final DateTime until;
}

class NavVoice {
  NavVoice();

  static NavVoice? I;

  final FlutterTts _tts = FlutterTts();
  bool _ok = false;

  /// v6.2: the master switch, synced from AppState.voiceOn. When false,
  /// [speak] is a no-op — the button in the nav top bar finally rules the
  /// speaker.
  bool enabled = true;

  /// `auto` | `system` | `offline` — mirrors AppState.voiceEngine.
  String mode = 'auto';

  Locale _locale = const Locale('en');

  /// The offline voice picked for [_locale] (installed, maybe still loading).
  VoicePack? _pack;
  bool _offlineOk = false;
  Future<void>? _loading;

  /// v6.2: full-code first, bare code second — engines disagree on what
  /// «ru» means, «ru-RU» never fails on a phone that has Russian at all.
  static const Map<String, List<String>> _langs = {
    'ru': ['ru-RU', 'ru'],
    'fr': ['fr-FR', 'fr'],
    'es': ['es-ES', 'es'],
    'de': ['de-DE', 'de'],
    'en': ['en-US', 'en'],
    'pt': ['pt-BR', 'pt'],
    'tr': ['tr-TR', 'tr'],
    'pl': ['pl-PL', 'pl'],
  };

  Future<bool> init(Locale locale) async {
    _locale = locale;
    try {
      final code = locale.languageCode.toLowerCase();
      final candidates = [...?_langs[code], 'en-US', 'en'];
      var set = false;
      for (final cand in candidates) {
        try {
          if (await _tts.isLanguageAvailable(cand) == true) {
            await _tts.setLanguage(cand);
            set = true;
            break;
          }
        } catch (_) {
          // try the next candidate
        }
      }
      if (!set) {
        // Last resort: force English. If even that throws the engine is
        // broken and _ok stays false (silent no-op everywhere).
        await _tts.setLanguage('en-US');
      }
      try {
        await _tts.setSpeechRate(0.5);
      } catch (_) {}
      try {
        await _tts.setVolume(1.0);
      } catch (_) {}
      try {
        await _tts.setPitch(1.0);
      } catch (_) {}
      try {
        await _tts.awaitSpeakCompletion(true);
        await _tts.setAudioAttributesForNavigation();
      } catch (_) {}
      _ok = true;
    } catch (_) {
      _ok = false;
    }
    await pickVoice();
    return _ok || _offlineOk;
  }

  /// The interface language changed, or a voice was downloaded / deleted:
  /// re-pick the speaker.
  Future<void> pickVoice() async {
    final lang = _locale.languageCode.toLowerCase();
    PiperTts.I.lang = lang;
    VoicePack? pack;
    if (mode != 'system') {
      pack = await VoicePackStore.I.packFor(lang);
    }
    _pack = pack;
    if (pack == null) {
      _offlineOk = false;
      // Offline mode dropped: hand the model's tens of MB of RAM back.
      await PiperTts.I.forget();
      _loading = null;
      return;
    }
    final pending = _loading;
    if (pending != null) await pending;
    // ignore: discarded_futures
    final f = PiperTts.I.use(pack).then((live) {
      _offlineOk = live;
    });
    _loading = f;
    if (_offlineOk) return;
    await f;
  }

  void setLocale(Locale locale) => _locale = locale;

  /// Has lines that will be said soon ready in time.
  void prepare(Iterable<String> texts) {
    if (enabled && _offlineOk) texts.forEach(PiperTts.I.prepare);
  }

  bool get available => _ok || _offlineOk;

  /// Which speaker is live: `offline`, `system` or `none`.
  String get engineLabel => _offlineOk ? 'offline' : (_ok ? 'system' : 'none');

  /// The offline voice this language resolves to (null = none installed).
  VoicePack? get offlinePack => _pack;

  bool get usingOffline => _offlineOk;

  /// v6.7: is a speech engine actually available on this phone?
  ///
  /// [speak] is a silent no-op when the engine is missing, so the settings
  /// test button produced neither sound nor message. Proven on a device with
  /// no TTS app installed: logcat «speak failed: not bound to TTS engine»,
  /// `query-services -a android.intent.action.TTS_SERVICE` → none, and
  /// `getLanguages` comes back empty — that emptiness is the honest signal.
  /// v6.8: an installed offline voice answers the same question.
  Future<bool> engineReady() async {
    if (_offlineOk) return true;
    if (!_ok) return false;
    try {
      final langs = await _tts.getLanguages;
      return langs is List && langs.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> test([String? line]) async {
    final was = enabled;
    enabled = true;
    try {
      await speak(line ?? S.of('voiceCheck'));
    } finally {
      enabled = was;
    }
  }

  final List<_Line> _queue = [];
  _Line? _current;
  Completer<void>? _cut;

  /// Queues a prompt. One that waits longer than [ttl] is dropped as stale.
  Future<void> speak(
    String text, {
    VoiceLevel level = VoiceLevel.info,
    Duration ttl = const Duration(seconds: 7),
  }) async {
    if (text.isEmpty) return;
    if (!enabled) {
      DLog.w('voice', 'muted ${level.name}');
      return;
    }
    if (_queue.any((l) => l.text == text) || _current?.text == text) return;
    if (level == VoiceLevel.now) {
      _queue.removeWhere((l) => l.level != VoiceLevel.camera);
      if (_current != null && _current!.level != VoiceLevel.now) {
        await _stopCurrent();
      }
    }
    final at = _queue.indexWhere((l) => l.level.index < level.index);
    _queue.insert(at < 0 ? _queue.length : at,
        _Line(text, level, DateTime.now().add(ttl)));
    if (_current == null) await _drain();
  }

  /// Silence now, and forget what was waiting.
  Future<void> hush() async {
    _queue.clear();
    await _stopCurrent();
  }

  Future<void> _stopCurrent() async {
    if (_current == null) return;
    final cut = _cut;
    if (cut != null && !cut.isCompleted) cut.complete();
    try {
      _offlineOk ? await PiperTts.I.stop() : await _tts.stop();
    } catch (_) {}
  }

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final line = _queue.removeAt(0);
      if (!enabled || DateTime.now().isAfter(line.until)) continue;
      _current = line;
      final cut = _cut = Completer<void>();
      final t = Stopwatch()..start();
      try {
        await Future.any([
          _say(line.text, cut),
          cut.future,
          Future<void>.delayed(const Duration(seconds: 25)),
        ]);
      } catch (e) {
        DLog.w('voice', 'failed: $e');
      } finally {
        _current = null;
      }
      DLog.w('voice', '$engineLabel ${line.level.name} '
          '${t.elapsedMilliseconds}ms${cut.isCompleted ? ' cut' : ''}');
    }
  }

  Future<void> _say(String text, Completer<void> cut) async {
    // The first prompt after a cold start may catch the voice mid-load.
    if (_pack != null && !_offlineOk) await _loading;
    if (cut.isCompleted) return;
    if (_offlineOk) {
      await PiperTts.I.say(text, cancelled: () => cut.isCompleted);
      return;
    }
    if (!_ok) return;
    try {
      await _tts.speak(text, focus: true);
    } catch (_) {}
  }

  Future<void> shutdown() async {
    try {
      await _tts.stop();
    } catch (_) {}
    await PiperTts.I.shutdown();
    _offlineOk = false;
  }
}
