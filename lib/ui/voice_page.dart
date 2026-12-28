/// Voice of the guidance: who speaks, a test, and the downloadable voices.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../route/nav_phrases.dart';
import '../route/voice.dart';
import '../voice/piper_tts.dart';
import '../voice/voice_packs.dart';
import 'page_parts.dart';
import 'widgets.dart';

Future<void> openVoiceSettings(BuildContext context) =>
    openLuxPage(context, const VoicePage());

class VoicePage extends StatefulWidget {
  const VoicePage({super.key});

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  final VoicePackStore _store = VoicePackStore.I;
  Set<String> _installed = {};
  int _used = 0;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
    _scan();
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  Future<void> _scan() async {
    final flags = await _store.installedAll();
    final used = await _store.usedBytes();
    if (!mounted) return;
    setState(() {
      _installed = {
        for (final (i, p) in VoicePacks.all.indexed)
          if (flags[i]) p.id,
      };
      _used = used;
    });
  }

  /// The speaker switches at once, without a restart.
  Future<void> _applied() async {
    await NavVoice.I?.pickVoice();
    if (!mounted) return;
    context.read<AppState>().touchVoice();
    await _scan();
  }

  Future<void> _download(VoicePack p) async {
    final ok = await _store.install(p);
    if (!mounted) return;
    if (!ok) return _toast('${S.of('voiceFailed')}: ${p.label}');
    await _applied();
  }

  Future<void> _remove(VoicePack p) async {
    await _store.remove(p);
    await PiperTts.I.forget();
    await _applied();
  }

  Future<void> _test() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final v = NavVoice.I;
      if (v != null && await v.engineReady()) {
        await v.test();
      } else if (mounted) {
        _toast(S.of('noVoiceEngine'));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  /// Picks a speaker and lets them say a line.
  Future<void> _choose(int n) async {
    final state = context.read<AppState>();
    await state.setSpeaker(n);
    final v = NavVoice.I;
    if (v == null || !v.usingOffline) return;
    await v.hush();
    await v.test(sampleText(metric: state.metric));
  }

  Widget _speakers(int chosen) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (from, key) in const [(5, 'voiceMan'), (0, 'voiceWoman')])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < 5; i++)
                    GestureDetector(
                      onTap: () => _choose(from + i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: chosen == from + i ? t.primary : t.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          pt(key, {'n': '${i + 1}'}),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: chosen == from + i ? t.onPrimary : t.onBackground,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  (String, Color) _speaker(AppState state) {
    final v = NavVoice.I;
    return switch (v?.engineLabel) {
      'offline' => (
          '${S.of('voiceSpeakOffline')} · ${v!.offlinePack?.label ?? ''}',
          kLuxGreen
        ),
      'system' => (S.of('voiceSpeakSystem'), luxThemeOf(context).primary),
      _ => (
          S.of(state.voiceEngine == 'offline' ? 'voiceSpeakNone' : 'noVoice'),
          kLuxRed
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = luxThemeOf(context);
    final lang = state.locale.languageCode.toLowerCase();
    final (speaker, color) = _speaker(state);
    int rank(VoicePack p) => _installed.contains(p.id) ? 0 : (p.speaks(lang) ? 1 : 2);
    final packs = [
      for (var r = 0; r < 3; r++)
        for (final p in VoicePacks.all)
          if (rank(p) == r) p,
    ];

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(
                title: S.of('voiceOffline'), subtitle: S.of('voiceOfflineSub')),
            LuxSection(S.of('voiceEngineBy')),
            LuxCard(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LuxSeg<String>(
                          value: state.voiceEngine,
                          onChanged: (v) async {
                            await state.setVoiceEngine(v);
                            await NavVoice.I?.pickVoice();
                            if (mounted) setState(() {});
                          },
                          options: [
                            ('auto', S.of('engineAuto'), null),
                            ('system', S.of('engineSystem'), null),
                            ('offline', S.of('engineOffline'), null),
                          ],
                        ),
                        const SizedBox(height: 12),
                        LuxNote(
                            Symbols.info_rounded, S.of('voiceEngineAutoSub')),
                      ],
                    ),
                  ),
                  const LuxDivider(),
                  LuxItemRow(
                    leading: LuxIconTile(Symbols.graphic_eq_rounded, color),
                    title: S.of('voiceTest'),
                    subtitle: speaker,
                    onTap: _test,
                    action: LuxActionButton(
                      icon: _testing
                          ? Symbols.volume_up_rounded
                          : Symbols.play_arrow_rounded,
                      color: t.primary,
                      tooltip: S.of('voiceTest'),
                      onTap: _test,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            LuxSection(S.of('voicePacks'),
                trailing: _used < 1 << 20 ? null : _human(_used)),
            LuxCard(
              child: Column(
                children: [
                  for (final (i, p) in packs.indexed) ...[
                    if (i > 0) const LuxDivider(),
                    _pack(p, lang),
                    if (p.speakers > 1 && _installed.contains(p.id))
                      _speakers(state.speaker),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            LuxNote(Symbols.info_rounded, S.of('voicePacksHint')),
          ],
        ),
      ),
    );
  }

  Widget _pack(VoicePack p, String lang) {
    final t = luxThemeOf(context);
    final have = _installed.contains(p.id);
    final using = have && NavVoice.I?.offlinePack?.id == p.id;
    final busy = _store.isBusy(p.id);
    final done = _store.progressOf(p.id) ?? 0;
    final failed = !busy && _store.errorOf(p.id).isNotEmpty;
    final status = busy
        ? '${S.of('downloading')} ${(done * 100).round()}%'
        : failed
            ? S.of('voiceFailed')
            : using
                ? S.of('voiceInUse')
                : have
                    ? S.of('voiceInstalled')
                    : [
                        _human(p.totalBytes),
                        p.license,
                        if (p.lang == lang && p.speakers == 1) S.of('voiceRecommend'),
                      ].join(' · ');
    return LuxItemRow(
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: have ? kLuxGreen : t.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
        ),
        child: p.speakers > 1
            ? Icon(Symbols.record_voice_over_rounded,
                size: 20, color: have ? Colors.white : t.textMuted)
            : Text(
          p.lang.toUpperCase(),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: have ? Colors.white : t.textMuted,
          ),
        ),
      ),
      title: p.speakers > 1 ? '${pt('voiceMany')} · ${p.speakers}' : p.label,
      subtitle: status,
      subtitleColor: busy
          ? t.primary
          : failed
              ? kLuxRed
              : using
                  ? kLuxGreen
                  : null,
      onTap: have || busy ? null : () => _download(p),
      action: have
          ? LuxActionButton(
              icon: Symbols.delete_rounded,
              color: kLuxRed,
              tooltip: S.of('voiceRemove'),
              onTap: () => _remove(p),
            )
          : LuxActionButton(
              icon: Symbols.download_rounded,
              color: t.primary,
              tooltip: S.of('voiceDownload'),
              progress: busy ? done : null,
              onTap: busy ? null : () => _download(p),
            ),
    );
  }
}

String _human(int bytes) {
  const unit = {
    'ru': 'МБ',
    'fr': 'Mo',
    'en': 'MB',
    'es': 'MB',
    'de': 'MB',
  };
  const kilo = {
    'ru': 'КБ',
    'fr': 'Ko',
    'en': 'KB',
    'es': 'KB',
    'de': 'KB',
  };
  final lang = S.current.languageCode;
  final mb = bytes / 1048576.0;
  if (mb >= 1) {
    return '${mb >= 10 ? mb.toStringAsFixed(0) : mb.toStringAsFixed(1)} '
        '${unit[lang] ?? 'MB'}';
  }
  return '${(bytes / 1024.0).toStringAsFixed(0)} ${kilo[lang] ?? 'KB'}';
}
