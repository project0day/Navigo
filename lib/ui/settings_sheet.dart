/// Settings: a full-screen page of grouped cards (map, navigation, app).
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../map/map_catalog.dart';
import '../places/place_text.dart';
import 'overhead_page.dart' show switchFlyby;
import '../route/nav_notifications.dart';
import '../route/voice.dart';
import 'offline_page.dart';
import 'voice_page.dart';
import 'widgets.dart' show LuxRoundButton, LuxSeg, luxThemeOf;
import 'about_page.dart';
import 'trips_page.dart';

Future<void> openSettings(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => const SettingsPage(),
    transitionsBuilder: (_, a, _, child) {
      final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      );
    },
  ),
);

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.effectiveTheme;
    final read = context.read<AppState>();

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            Row(
              children: [
                LuxRoundButton(
                  icon: Symbols.arrow_back_rounded,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
                Text(
                  S.of('settings'),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: t.onBackground,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),

            _SectionTitle(S.of('secMap')),
            for (var n = 0; n < kMapStyleCatalog.length; n += 3) ...[
              if (n > 0) const SizedBox(height: 10),
              Row(
                children: [
                  for (var i = n; i < n + 3; i++) ...[
                    if (i > n) const SizedBox(width: 10),
                    Expanded(
                      child: i >= kMapStyleCatalog.length
                          ? const SizedBox()
                          : _ThemeCard(
                              info: kMapStyleCatalog[i],
                              selected:
                                  state.mapStyle == kMapStyleCatalog[i].style,
                              onTap: () =>
                                  read.setMapStyle(kMapStyleCatalog[i].style),
                            ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 12),
            _Card(
              children: [
                _Row(
                  icon: Symbols.dark_mode_rounded,
                  tint: const Color(0xFF5E6AD2),
                  title: S.of('autoNightOn'),
                  subtitle: S.of('autoNightSub'),
                  trailing: _Toggle(
                    value: state.autoNightOn,
                    onChanged: read.setAutoNight,
                  ),
                ),
                _Row(
                  icon: Symbols.blur_on_rounded,
                  tint: const Color(0xFF3E9BD6),
                  title: pt('glassOn'),
                  subtitle: pt('glassSub'),
                  trailing: _Toggle(
                    value: state.glassOn,
                    onChanged: read.setGlass,
                  ),
                ),
                _Row(
                  icon: Symbols.travel_explore_rounded,
                  tint: const Color(0xFF1E9E8A),
                  title: S.of('onlineInfo'),
                  subtitle: S.of('onlineInfoSub'),
                  trailing: _Toggle(
                    value: state.onlineInfoOn,
                    onChanged: read.setOnlineInfo,
                  ),
                ),
                _Row(
                  icon: Symbols.apartment_rounded,
                  tint: const Color(0xFFB07A4A),
                  title: S.of('buildingsMode'),
                  below: LuxSeg<BuildingsMode>(
                    value: state.buildingsMode,
                    onChanged: read.setBuildingsMode,
                    options: [
                      (BuildingsMode.flat, S.of('buildingsFlat'), null),
                      (BuildingsMode.threeD, '3D', null),
                      (BuildingsMode.off, S.of('buildingsOff'), null),
                    ],
                  ),
                ),
                if (state.buildingsMode == BuildingsMode.threeD)
                  _Row(
                    icon: Symbols.location_city_rounded,
                    tint: const Color(0xFF7C6BD6),
                    title: pt('riseOn'),
                    subtitle: pt('riseSub'),
                    trailing: _Toggle(
                      value: state.riseOn,
                      onChanged: read.setRise,
                    ),
                  ),
                _Row(
                  icon: Symbols.streetview_rounded,
                  tint: const Color(0xFF3D8BFF),
                  title: S.of('streetSource'),
                  below: LuxSeg<String>(
                    value: state.streetSource,
                    onChanged: read.setStreetSource,
                    options: [
                      ('pmx', 'Panoramax', null),
                      ('mly', 'Mapillary', null),
                      ('both', S.of('both'), null),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),

            _SectionTitle(S.of('secNavigation')),
            _Card(
              children: [
                _Row(
                  icon: Symbols.record_voice_over_rounded,
                  tint: const Color(0xFF1E9E8A),
                  title: S.of('voiceOn'),
                  trailing: _Toggle(
                    value: state.voiceOn,
                    onChanged: (v) {
                      read.setVoice(v);
                      NavVoice.I?.enabled = v;
                    },
                  ),
                ),
                _Row(
                  icon: Symbols.graphic_eq_rounded,
                  tint: const Color(0xFF2F7DE1),
                  title: S.of('voiceOffline'),
                  subtitle: _voiceSummary(),
                  chevron: true,
                  onTap: () => openVoiceSettings(context),
                ),
                _Row(
                  icon: Symbols.speed_camera_rounded,
                  tint: const Color(0xFFE0484F),
                  title: S.of('camWarnOn'),
                  subtitle: S.of('camWarnSub'),
                  trailing: _Toggle(
                    value: state.camWarnOn,
                    onChanged: read.setCamWarn,
                  ),
                ),
                _Row(
                  icon: Symbols.wb_twilight_rounded,
                  tint: const Color(0xFFE59A2F),
                  title: pt('sunWarn'),
                  subtitle: pt('sunWarnSub'),
                  trailing: _Toggle(
                    value: state.sunWarnOn,
                    onChanged: read.setSunWarn,
                  ),
                ),
                _Row(
                  icon: Symbols.satellite_alt_rounded,
                  tint: const Color(0xFF4A6FC9),
                  title: pt('flyRemind'),
                  subtitle: pt('flyRemindSub'),
                  trailing: _Toggle(
                    value: state.flybyOn,
                    onChanged: (v) => switchFlyby(read, v),
                  ),
                ),
                _Row(
                  icon: Symbols.rocket_launch_rounded,
                  tint: const Color(0xFFE0703A),
                  title: pt('rocketRemind'),
                  subtitle: pt('flyRemindSub'),
                  trailing: _Toggle(
                    value: state.rocketsOn,
                    onChanged: (v) => switchFlyby(read, v, rockets: true),
                  ),
                ),
                _Row(
                  icon: Symbols.vibration_rounded,
                  tint: const Color(0xFFC2459B),
                  title: S.of('hapticsOn'),
                  subtitle: S.of('hapticsSub'),
                  trailing: _Toggle(
                    value: state.hapticsOn,
                    onChanged: read.setHaptics,
                  ),
                ),
                _Row(
                  icon: Symbols.navigation_rounded,
                  tint: const Color(0xFFD99A1E),
                  title: S.of('puckStyle'),
                  subtitle: S.of('puckStyleSub'),
                  below: LuxSeg<PuckPref>(
                    value: state.puckPref,
                    onChanged: read.setPuckPref,
                    options: [
                      (PuckPref.auto, S.of('puckAuto'), Symbols.auto_mode_rounded),
                      (PuckPref.arrow, S.of('puckArrow'), Symbols.navigation_rounded),
                      (PuckPref.car, S.of('puckCar'), Symbols.directions_car_rounded),
                      (PuckPref.dot, S.of('puckDot'), Symbols.radio_button_checked_rounded),
                    ],
                  ),
                ),
                _Row(
                  icon: Symbols.straighten_rounded,
                  tint: const Color(0xFF7A6CD8),
                  title: S.of('units'),
                  trailing: SizedBox(
                    width: 128,
                    child: LuxSeg<bool>(
                      value: state.metric,
                      onChanged: read.setMetric,
                      options: [
                        (true, S.of('metric'), null),
                        (false, S.of('imperial'), null),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),

            _SectionTitle(S.of('routeOptions')),
            _Card(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: LuxSeg<RoutePref>(
                    value: state.routePref,
                    onChanged: read.setRoutePref,
                    options: [
                      (RoutePref.fast, S.of('prefFast'), null),
                      (RoutePref.short, S.of('prefShort'), null),
                    ],
                  ),
                ),
                _Row(
                  icon: Symbols.toll_rounded,
                  tint: const Color(0xFFD99A1E),
                  title: S.of('noTolls'),
                  trailing: _Toggle(
                    value: state.avoidTolls,
                    onChanged: read.setAvoidTolls,
                  ),
                ),
                _Row(
                  icon: Symbols.add_road_rounded,
                  tint: const Color(0xFF5E6AD2),
                  title: S.of('noMotorways'),
                  trailing: _Toggle(
                    value: state.avoidMotorways,
                    onChanged: read.setAvoidMotorways,
                  ),
                ),
                _Row(
                  icon: Symbols.directions_boat_rounded,
                  tint: const Color(0xFF1E8FC4),
                  title: S.of('noFerries'),
                  trailing: _Toggle(
                    value: state.avoidFerries,
                    onChanged: read.setAvoidFerries,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                S.of('routeOptionsSub'),
                style: TextStyle(fontSize: 12.5, color: t.textMuted),
              ),
            ),
            const SizedBox(height: 26),

            _SectionTitle(pt('secApp')),
            _Card(
              children: [
                _Row(
                  icon: Symbols.translate_rounded,
                  tint: const Color(0xFF2F7DE1),
                  title: S.of('language'),
                  value: S.of(_langKey(state.locale.languageCode)),
                  chevron: true,
                  onTap: () => _pickLanguage(context),
                ),
                _Row(
                  icon: Symbols.contrast_rounded,
                  tint: const Color(0xFF7A6CD8),
                  title: S.of('secLook'),
                  below: LuxSeg<bool>(
                    value: state.theme.id == kLuxThemes.last.id,
                    onChanged: (dark) => read.setTheme(
                        dark ? kLuxThemes.last : kLuxThemes.first),
                    options: [
                      (false, S.of('appLight'), Symbols.light_mode_rounded),
                      (true, S.of('appDark'), Symbols.dark_mode_rounded),
                    ],
                  ),
                ),
                _Row(
                  icon: Symbols.query_stats_rounded,
                  tint: const Color(0xFF2F7DE1),
                  title: pt('myTrips'),
                  subtitle: pt('myTripsRow'),
                  chevron: true,
                  onTap: () => openTrips(context),
                ),
                _Row(
                  icon: Symbols.download_for_offline_rounded,
                  tint: const Color(0xFF2FA24F),
                  title: S.of('offlineMaps'),
                  subtitle: S.of('offlineRowSub'),
                  chevron: true,
                  onTap: () => openOfflineMaps(context),
                ),
                _Row(
                  icon: Symbols.save_rounded,
                  tint: const Color(0xFF1E8FC4),
                  title: pt('copySave'),
                  subtitle: pt('copySaveSub'),
                  chevron: true,
                  onTap: () => _saveCopy(context),
                ),
                _Row(
                  icon: Symbols.settings_backup_restore_rounded,
                  tint: const Color(0xFF7A6CD8),
                  title: pt('copyLoad'),
                  chevron: true,
                  onTap: () => _loadCopy(context),
                ),
                _Row(
                  icon: Symbols.history_rounded,
                  tint: const Color(0xFFE0484F),
                  title: S.of('clearRecents'),
                  chevron: true,
                  onTap: () => _clearRecents(context),
                ),
              ],
            ),
            const SizedBox(height: 26),
            _Card(
              children: [
                _Row(
                  icon: Symbols.info_rounded,
                  tint: const Color(0xFF2FA24F),
                  title: S.of('secAbout'),
                  subtitle: '${S.of('appName')} $kAppVersion',
                  chevron: true,
                  onTap: () => openAbout(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _voiceSummary() {
    final v = NavVoice.I;
    if (v == null) return S.of('voiceOfflineSub');
    return switch (v.engineLabel) {
      'offline' =>
        '${S.of('voiceSpeakOffline')} · ${v.offlinePack?.label ?? ''}',
      'system' => S.of('voiceSpeakSystem'),
      _ => S.of('voiceSpeakNone'),
    };
  }

  static const _langs = [
    (kRu, 'langRu'),
    (kEn, 'langEn'),
    (kFr, 'langFr'),
    (kEs, 'langEs'),
    (kDe, 'langDe'),
  ];

  static String _langKey(String code) => _langs
      .firstWhere((l) => l.$1.languageCode == code, orElse: () => _langs[1])
      .$2;

  Future<void> _pickLanguage(BuildContext context) {
    final st = context.read<AppState>();
    final t = st.effectiveTheme;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Text(
                  S.of('language'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: t.onBackground,
                  ),
                ),
              ),
              for (final (code, key) in _langs)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(
                    S.of(key),
                    style: TextStyle(fontSize: 16, color: t.onBackground),
                  ),
                  trailing: st.locale.languageCode == code.languageCode
                      ? Icon(Symbols.check_rounded,
                          color: t.primary, weight: 700)
                      : null,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    st.setLocale(code);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearRecents(BuildContext context) async {
    await context.read<AppState>().clearRecents();
    if (context.mounted) _tell(context, S.of('recentsCleared'));
  }

  void _tell(BuildContext context, String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  Future<void> _saveCopy(BuildContext context) async {
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    String? told;
    try {
      final ok = await NavNotifications.saveFile(
        'navigo-${d.year}-${two(d.month)}-${two(d.day)}.json',
        context.read<AppState>().exportPlaces(),
      );
      if (ok) told = pt('copySaved');
    } catch (e) {
      DLog.w('copy', 'save $e');
      told = pt('copyFail');
    }
    if (told != null && context.mounted) _tell(context, told);
  }

  Future<void> _loadCopy(BuildContext context) async {
    final st = context.read<AppState>();
    String told;
    try {
      final text = await NavNotifications.openFile();
      if (text == null) return;
      told = pt('copyLoaded', {'n': '${await st.importPlaces(text)}'});
    } catch (e) {
      DLog.w('copy', 'load $e');
      told = pt('copyBad');
    }
    if (context.mounted) _tell(context, told);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.6,
        color: luxThemeOf(context).textMuted,
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (i, c) in children.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 64,
                color: t.onBackground.withValues(alpha: 0.06),
              ),
            c,
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.tint,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.below,
    this.chevron = false,
    this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String? subtitle, value;
  final Widget? trailing;
  final Widget? below;
  final bool chevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 34),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 19, color: Colors.white, fill: 1),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w500,
                            color: t.onBackground,
                          ),
                        ),
                        if (subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.3,
                                color: t.textMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (value != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      value!,
                      style: TextStyle(fontSize: 15, color: t.textMuted),
                    ),
                  ],
                  if (trailing != null) ...[
                    const SizedBox(width: 12),
                    trailing!,
                  ],
                  if (chevron) ...[
                    const SizedBox(width: 2),
                    Icon(
                      Symbols.chevron_right_rounded,
                      size: 22,
                      color: t.textMuted.withValues(alpha: 0.7),
                    ),
                  ],
                ],
              ),
            ),
            if (below != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: below,
              ),
          ],
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: 50,
          height: 30,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            color: value
                ? t.primary
                : t.onBackground.withValues(alpha: t.isDark ? 0.18 : 0.14),
            borderRadius: BorderRadius.circular(15),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 25,
              height: 25,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.info,
    required this.selected,
    required this.onTap,
  });

  final MapStyleInfo info;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: info.title(),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? t.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 74,
                  child: CustomPaint(
                    painter: _MiniMap(info),
                    size: Size.infinite,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                info.title(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.onBackground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniMap extends CustomPainter {
  const _MiniMap(this.i);
  final MapStyleInfo i;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = i.land);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s.width - 36, 8, 28, 20),
        const Radius.circular(6),
      ),
      Paint()..color = i.park,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, s.height * 0.62)
        ..quadraticBezierTo(18, s.height * 0.58, 34, s.height)
        ..lineTo(0, s.height)
        ..close(),
      Paint()..color = i.water,
    );
    canvas.drawLine(
      Offset(-4, s.height * 0.58),
      Offset(s.width + 4, s.height * 0.32),
      Paint()
        ..color = i.road
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MiniMap old) => old.i != i;
}

