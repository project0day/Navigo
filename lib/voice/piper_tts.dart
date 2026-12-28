/// The on-device speech engine.
///
/// Two hard facts shaped this file:
///  • `OfflineTts.generate()` is SYNCHRONOUS FFI — 0.2…2 s of CPU per
///    sentence. Running it on the UI isolate would stutter the map, so every
///    synthesis happens in one long-lived worker isolate (sherpa's bindings
///    are per-isolate, hence `initBindings()` inside the worker);
///  • sherpa only produces samples, it does not play them. The worker writes
///    a WAV into the app's own directory and the UI thread plays it with
///    audioplayers, so a nav call-to-talk never blocks navigation.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import 'package:path_provider/path_provider.dart';

import '../core/dlog.dart';
import 'numbers.dart';
import 'voice_packs.dart';

/// Sent to the worker: `load` builds the engine, `say` renders one sentence,
/// `free` releases it. Answers always carry the request id.
void _ttsWorker(SendPort main) {
  final rp = ReceivePort();
  main.send(rp.sendPort);

  sherpa.OfflineTts? tts;
  String loadedKey = '';

  rp.listen((dynamic msg) {
    if (msg is! Map) return;
    final id = msg['id'] as int? ?? -1;
    final op = msg['op'] as String? ?? '';
    try {
      switch (op) {
        case 'load':
          final key = '${msg['key']}';
          if (tts != null && loadedKey == key) {
            main.send({'id': id, 'ok': true, 'already': true});
            return;
          }
          tts?.free();
          tts = null;
          sherpa.initBindings();
          final many = msg['many'];
          tts = sherpa.OfflineTts(
            many is String
                ? sherpa.OfflineTtsConfig(
                    model: sherpa.OfflineTtsModelConfig(
                      supertonic: sherpa.OfflineTtsSupertonicModelConfig(
                        durationPredictor: '$many/duration_predictor.onnx',
                        textEncoder: '$many/text_encoder.onnx',
                        vectorEstimator: '$many/vector_estimator.onnx',
                        vocoder: '$many/vocoder.onnx',
                        ttsJson: '$many/tts.json',
                        unicodeIndexer: '$many/unicode_indexer.bin',
                        voiceStyle: '$many/voice.bin',
                      ),
                      numThreads: 2,
                      debug: false,
                      provider: 'cpu',
                    ),
                  )
                : sherpa.OfflineTtsConfig(
              model: sherpa.OfflineTtsModelConfig(
                vits: sherpa.OfflineTtsVitsModelConfig(
                  model: '${msg['model']}',
                  tokens: '${msg['tokens']}',
                  dataDir: '${msg['dataDir']}',
                ),
                numThreads: 2,
                debug: false,
                provider: 'cpu',
              ),
              // 0 = render the whole sentence in one go (no streaming split).
              maxNumSenetences: 0,
            ),
          );
          loadedKey = key;
          main.send({
            'id': id,
            'ok': true,
            'rate': tts!.sampleRate,
            'speakers': tts!.numSpeakers,
          });
        case 'say':
          final engine = tts;
          if (engine == null) throw 'голос не загружен';
          final lang = msg['lang'];
          final audio = lang is String
              ? engine.generateWithConfig(
                  text: '${msg['text']}',
                  config: sherpa.OfflineTtsGenerationConfig(
                    sid: msg['sid'] as int? ?? 0,
                    numSteps: 6,
                    extra: {'lang': lang},
                  ),
                )
              : engine.generate(text: '${msg['text']}', sid: 0, speed: 0.95);
          if (audio.samples.isEmpty) {
            throw 'пустой звук: проверьте espeak-ng-data и модель';
          }
          final out = '${msg['out']}';
          if (!sherpa.writeWave(
            filename: out,
            samples: audio.samples,
            sampleRate: audio.sampleRate,
          )) {
            throw 'не удалось записать $out';
          }
          main.send({'id': id, 'ok': true, 'out': out});
        case 'free':
          tts?.free();
          tts = null;
          loadedKey = '';
          main.send({'id': id, 'ok': true});
        default:
          throw 'неизвестная команда $op';
      }
    } catch (e) {
      main.send({'id': id, 'ok': false, 'err': '$e'});
    }
  });
}

/// Offline speech for one language at a time.
class PiperTts {
  PiperTts._();

  static final PiperTts I = PiperTts._();

  Isolate? _iso;
  ReceivePort? _rp;
  SendPort? _toWorker;
  final Map<int, Completer<Map<String, Object?>>> _replies = {};
  late final AudioPlayer _player = AudioPlayer();

  int _req = 0;
  int _slot = 0;
  Directory? _out;

  /// Who speaks in a voice of many, and in which language.
  int speaker = 5;
  String lang = 'en';
  bool _many = false;

  /// Lines rendered already, the one used last at the end.
  final Map<String, String> _ready = {};
  static const _keep = 40;

  /// Lines to render, by key; a line that has to be heard now goes first.
  final Map<String, ({String text, Completer<String?> done})> _wanted = {};
  final List<String> _order = [];
  bool _rendering = false;

  String _key(String text) => '$_loaded|${_many ? '$speaker|$lang' : ''}|$text';

  /// Id of the voice currently resident in the worker isolate.
  String? get loadedId => _loaded;
  String? _loaded;

  /// Last engine failure — the settings page shows it instead of silence.
  String lastError = '';

  Future<SendPort> _worker() async {
    final existing = _toWorker;
    if (existing != null) return existing;
    final rp = ReceivePort();
    _rp = rp;
    final portC = Completer<SendPort>();
    rp.listen((dynamic msg) {
      if (msg is SendPort) {
        if (!portC.isCompleted) portC.complete(msg);
        return;
      }
      if (msg is Map) {
        final id = msg['id'] as int? ?? -1;
        _replies.remove(id)?.complete(Map<String, Object?>.from(msg));
      }
    });
    _iso = await Isolate.spawn(_ttsWorker, rp.sendPort);
    return _toWorker = await portC.future;
  }

  Future<Map<String, Object?>> _ask(
    Map<String, Object?> msg, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final port = await _worker();
    final id = ++_req;
    final c = Completer<Map<String, Object?>>();
    _replies[id] = c;
    port.send({'id': id, ...msg});
    try {
      return await c.future.timeout(timeout);
    } on TimeoutException {
      _replies.remove(id);
      return {'ok': false, 'err': 'превышено время ожидания голоса'};
    }
  }

  Future<Directory> _outDir() async {
    final d = _out;
    if (d != null) return d;
    final sup = await getApplicationSupportDirectory();
    final dir = Directory('${sup.path}/navigo-tts/speech');
    // Left from a run that was cut off.
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    return _out = dir;
  }

  /// Loads [pack] into the engine. True when the voice can speak.
  Future<bool> use(VoicePack pack) async {
    final store = VoicePackStore.I;
    final many = pack.speakers > 1;
    final res = await _ask({
      'op': 'load',
      'key': pack.id,
      if (many) 'many': await store.folderOf(pack) else ...{
        'model': await store.modelPath(pack),
        'tokens': await store.tokensPath(pack),
        'dataDir': await store.espeakDataDir(),
      },
    }, timeout: const Duration(minutes: 2));
    if (res['ok'] == true) {
      lastError = '';
      _loaded = pack.id;
      _many = many;
      return true;
    }
    lastError = '${res['err']}';
    _loaded = null;
    return false;
  }

  bool _ducks = false;

  /// Music gets quieter while a prompt plays instead of stopping.
  Future<void> _duckOthers() async {
    if (_ducks) return;
    _ducks = true;
    try {
      await _player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          contentType: AndroidContentType.speech,
          usageType: AndroidUsageType.assistanceNavigationGuidance,
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
        ),
      ));
    } catch (_) {}
  }

  /// Renders [text] ahead of the moment it is needed.
  void prepare(String text) {
    if (_loaded != null && text.trim().isNotEmpty) unawaited(_render(text));
  }

  /// The file [text] is in, made now if there is none.
  Future<String?> _render(String text, {bool first = false}) {
    final key = _key(text);
    final path = _ready.remove(key);
    if (path != null) {
      _ready[key] = path;
      return Future.value(path);
    }
    final job = _wanted.putIfAbsent(
        key, () => (text: text, done: Completer<String?>()));
    _order.remove(key);
    first ? _order.insert(0, key) : _order.add(key);
    if (!_rendering) unawaited(_renderAll());
    return job.done.future;
  }

  Future<void> _renderAll() async {
    _rendering = true;
    try {
      final dir = await _outDir();
      while (_order.isNotEmpty) {
        final key = _order.removeAt(0);
        final job = _wanted[key];
        if (job == null) continue;
        String? path;
        // The voice was changed while the line was waiting.
        if (_loaded != null && key == _key(job.text)) {
          path = '${dir.path}/s${++_slot}.wav';
          final res = await _ask({
            'op': 'say',
            'text': _many ? spell(job.text, lang) : job.text,
            if (_many) ...{'sid': speaker, 'lang': lang},
            'out': path,
          }, timeout: const Duration(seconds: 90));
          if (res['ok'] == true) {
            lastError = '';
            _ready[key] = path;
            if (_ready.length > _keep) _drop(_ready.keys.first);
          } else {
            lastError = '${res['err']}';
            DLog.w('voice', 'synthesis failed: $lastError');
            path = null;
          }
        }
        _wanted.remove(key);
        job.done.complete(path);
      }
    } finally {
      _rendering = false;
    }
  }

  void _drop(String key) {
    final path = _ready.remove(key);
    if (path != null) File(path).delete().ignore();
  }

  /// Plays [text] and returns when it has been heard.
  Future<void> say(String text, {bool Function()? cancelled}) async {
    if (text.trim().isEmpty || _loaded == null) return;
    final wait = Stopwatch()..start();
    final had = _ready.containsKey(_key(text));
    final path = await _render(text, first: true);
    if (path == null) return;
    DLog.w('voice', had ? 'was ready' : 'made in ${wait.elapsedMilliseconds}ms');
    final heard = Completer<void>();
    StreamSubscription<void>? end;
    void finish() {
      if (!heard.isCompleted) heard.complete();
    }

    try {
      await _duckOthers();
      await _player.stop();
      if (cancelled?.call() ?? false) return;
      end = _player.onPlayerComplete
          .listen((_) => finish(), onError: (Object _) => finish());
      await _player.play(DeviceFileSource(path));
    } catch (e) {
      lastError = '$e';
      DLog.w('voice', 'play failed: $e');
      finish();
    }
    await Future.any(
        [heard.future, Future<void>.delayed(const Duration(seconds: 20))]);
    await end?.cancel();
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }

  /// Releases the model (tens of MB of RAM) and the isolate.
  Future<void> shutdown() async {
    if (_loaded != null) {
      await _ask({'op': 'free'}, timeout: const Duration(seconds: 5));
      _loaded = null;
    }
    await stop();
    _ready.keys.toList().forEach(_drop);
    _toWorker = null;
    _rp?.close();
    _rp = null;
    _iso?.kill(priority: Isolate.immediate);
    _iso = null;
  }

  /// The voice was deleted or swapped: drop whatever is in memory.
  Future<void> forget() async {
    if (_loaded == null) return;
    await _ask({'op': 'free'}, timeout: const Duration(seconds: 5));
    _loaded = null;
  }
}
