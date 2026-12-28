import 'dart:ffi';
import 'dart:io';

import 'package:sherpa_onnx/sherpa_onnx.dart' as s;

/// Speaks the same guidance lines with several voices, to choose by ear.
/// dart run tool/voice_samples.dart <models> <out>
void main(List<String> a) {
  // Windows has an older copy of its own.
  DynamicLibrary.open(a[2]);
  s.initBindings();
  const text = 'Через триста метров поверните направо на улицу Риволи. '
      'Затем держитесь левее. На кругу второй съезд. '
      'Впереди камера, ограничение пятьдесят километров в час. '
      'Вы приехали, пункт назначения справа.';
  void say(String name, s.OfflineTts tts, int sid, {int steps = 5, double speed = 1}) {
    final w = Stopwatch()..start();
    final r = tts.generateWithConfig(
        text: text,
        config: s.OfflineTtsGenerationConfig(
            sid: sid, speed: speed, numSteps: steps, extra: const {'lang': 'ru'}));
    final sec = r.samples.length / r.sampleRate;
    s.writeWave(filename: '${a[1]}/$name.wav', samples: r.samples, sampleRate: r.sampleRate);
    stdout.writeln('$name ${sec.toStringAsFixed(1)} s, made in ${w.elapsedMilliseconds} ms');
  }

  for (final v in ['dmitri', 'ruslan', 'denis']) {
    final d = '${a[0]}/vits-piper-ru_RU-$v-medium';
    if (!File('$d/tokens.txt').existsSync()) continue;
    final t = s.OfflineTts(s.OfflineTtsConfig(
        model: s.OfflineTtsModelConfig(
            vits: s.OfflineTtsVitsModelConfig(
                model: '$d/ru_RU-$v-medium.onnx', tokens: '$d/tokens.txt', dataDir: '$d/espeak-ng-data'),
            numThreads: 2,
            debug: false)));
    say(v == 'dmitri' ? '0-now-dmitri' : 'old-kind-$v', t, 0, speed: 0.95);
    t.free();
  }
  final d = Directory(a[0]).listSync().firstWhere((e) => e.path.contains('supertonic')).path;
  final t = s.OfflineTts(s.OfflineTtsConfig(
      model: s.OfflineTtsModelConfig(
          supertonic: s.OfflineTtsSupertonicModelConfig(
              durationPredictor: '$d/duration_predictor.int8.onnx',
              textEncoder: '$d/text_encoder.int8.onnx',
              vectorEstimator: '$d/vector_estimator.int8.onnx',
              vocoder: '$d/vocoder.int8.onnx',
              ttsJson: '$d/tts.json',
              unicodeIndexer: '$d/unicode_indexer.bin',
              voiceStyle: '$d/voice.bin'),
          numThreads: 2,
          debug: false)));
  stdout.writeln('speakers ${t.numSpeakers} rate ${t.sampleRate}');
  for (var i = 0; i < t.numSpeakers; i++) {
    say('new-${i + 1}', t, i, steps: 8);
  }
  t.free();
}
