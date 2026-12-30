/// Settings: a profile card and groups of rows, each opening its own page.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/journal.dart';
import '../core/journal_stats.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../map/map_catalog.dart';
import '../map/poi_chips.dart' show chipGlyph, drawSlide;
import '../places/place_text.dart';
import 'overhead_page.dart' show switchFlyby;
import '../route/nav_notifications.dart';
import '../route/voice.dart';
import 'offline_page.dart';
import 'page_parts.dart' show openLuxPage;
import 'saved_sheet.dart' show SavedPick, openSavedPage;
import 'voice_page.dart';
import 'widgets.dart' show LuxRoundButton, LuxSeg, luxThemeOf;
import 'about_page.dart';
import 'trips_page.dart';

/// Ways out of the settings into the map screen.
class SettingsLinks {
  const SettingsLinks({this.place, this.car, this.sky, this.earth, this.overhead});
  final void Function(SavedPick)? place;
  final VoidCallback? car, sky, earth, overhead;
}

Future<void> openSettings(BuildContext context, [SettingsLinks links = const SettingsLinks()]) =>
    openLuxPage<void>(context, SettingsPage(links: links));

/// Icons to wear instead of a photo.
const List<(IconData, Color)> kAvatars = [
  (Symbols.directions_car_rounded, Color(0xFF1E78FF)),
  (Symbols.two_wheeler_rounded, Color(0xFFE0703A)),
  (Symbols.pedal_bike_rounded, Color(0xFF2FA24F)),
  (Symbols.hiking_rounded, Color(0xFF8A6BD8)),
  (Symbols.rocket_launch_rounded, Color(0xFFE0484F)),
  (Symbols.sailing_rounded, Color(0xFF1E8FC4)),
  (Symbols.pets_rounded, Color(0xFFD99A1E)),
  (Symbols.public_rounded, Color(0xFF1E9E8A)),
];

/// Level by the whole distance driven, in kilometres.
String levelName(double km) {
  const steps = [100, 1000, 5000, 20000, 50000];
  var i = 0;
  while (i < steps.length && km >= steps[i]) {
    i++;
  }
  return pt('lv$i');
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.links = const SettingsLinks()});
  final SettingsLinks links;

  void _out(BuildContext context, VoidCallback? go) {
    if (go == null) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    go();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.effectiveTheme;
    void open(String title, List<Widget> Function(BuildContext, AppState) rows) =>
        openLuxPage<void>(context, _SubPage(title: title, rows: rows));

    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            _Head(S.of('settings')),
            const SizedBox(height: 18),
            const _Profile(),
            const SizedBox(height: 24),
            _SectionTitle(pt('grpRoad')),
            _Card(children: [
              _Row(
                icon: Symbols.map_rounded,
                tint: const Color(0xFF1E78FF),
                title: S.of('secMap'),
                subtitle: pt('catMapSub'),
                chevron: true,
                onTap: () => open(S.of('secMap'), _mapRows),
              ),
              _Row(
                icon: Symbols.navigation_rounded,
                tint: const Color(0xFF2FA24F),
                title: S.of('secNavigation'),
                subtitle: pt('catNavSub'),
                chevron: true,
                onTap: () => open(S.of('secNavigation'), _navRows),
              ),
              _Row(
                icon: Symbols.record_voice_over_rounded,
                tint: const Color(0xFFE0703A),
                title: pt('catVoice'),
                subtitle: pt('catVoiceSub'),
                chevron: true,
                onTap: () => open(pt('catVoice'), _voiceRows),
              ),
              _Row(
                icon: Symbols.download_for_offline_rounded,
                tint: const Color(0xFF1E9E8A),
                title: S.of('offlineMaps'),
                subtitle: pt('catOfflineSub'),
                chevron: true,
                onTap: () => openOfflineMaps(context),
              ),
            ]),
            const SizedBox(height: 24),
            _SectionTitle(pt('grpMine')),
            _Card(children: [
              if (links.place != null)
                _Row(
                  icon: Symbols.bookmark_rounded,
                  tint: const Color(0xFFE0484F),
                  title: pt('catPlaces'),
                  subtitle: pt('catPlacesSub'),
                  chevron: true,
                  onTap: () async {
                    final pick = await openSavedPage(context);
                    if (pick != null && context.mounted) _out(context, () => links.place!(pick));
                  },
                ),
              _Row(
                icon: Symbols.query_stats_rounded,
                tint: const Color(0xFF1E78FF),
                title: pt('myTrips'),
                subtitle: pt('myTripsRow'),
                chevron: true,
                onTap: () => openTrips(context),
              ),
              if (links.car != null)
                _Row(
                  icon: Symbols.directions_car_rounded,
                  tint: const Color(0xFFD99A1E),
                  title: pt('catCar'),
                  subtitle: pt('catCarSub'),
                  chevron: true,
                  onTap: () => _out(context, links.car),
                ),
              _Row(
                icon: Symbols.rocket_launch_rounded,
                tint: const Color(0xFF5E6AD2),
                title: pt('catSky'),
                subtitle: pt('catSkySub'),
                chevron: true,
                onTap: () => open(pt('catSky'), _skyRows),
              ),
            ]),
            const SizedBox(height: 24),
            _SectionTitle(pt('secApp')),
            _Card(children: [
              _Row(
                icon: Symbols.palette_rounded,
                tint: const Color(0xFF8A6BD8),
                title: pt('catLook'),
                subtitle: pt('catLookSub'),
                chevron: true,
                onTap: () => open(pt('catLook'), _lookRows),
              ),
              _Row(
                icon: Symbols.notifications_rounded,
                tint: const Color(0xFFE0484F),
                title: pt('catNotify'),
                subtitle: pt('catNotifySub'),
                chevron: true,
                onTap: () => open(pt('catNotify'), _notifyRows),
              ),
              _Row(
                icon: Symbols.save_rounded,
                tint: const Color(0xFF1E8FC4),
                title: pt('catCopy'),
                subtitle: pt('catCopySub'),
                chevron: true,
                onTap: () => open(pt('catCopy'), _copyRows),
              ),
              _Row(
                icon: Symbols.info_rounded,
                tint: const Color(0xFF6B778C),
                title: S.of('secAbout'),
                subtitle: pt('catAboutSub', {'v': kAppVersion}),
                chevron: true,
                onTap: () => openAbout(context),
              ),
            ]),
            const SizedBox(height: 22),
            Center(
              child: Text(
                '${S.of('appName')} $kAppVersion · ${pt('onPhoneOnly')}',
                style: TextStyle(fontSize: 12.5, color: t.textMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _mapRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    return [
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
                        selected: state.mapStyle == kMapStyleCatalog[i].style,
                        onTap: () => read.setMapStyle(kMapStyleCatalog[i].style),
                      ),
              ),
            ],
          ],
        ),
      ],
      const SizedBox(height: 12),
      _Card(children: [
        _Row(
          icon: Symbols.dark_mode_rounded,
          tint: const Color(0xFF5E6AD2),
          title: S.of('autoNightOn'),
          subtitle: S.of('autoNightSub'),
          trailing: _Toggle(value: state.autoNightOn, onChanged: read.setAutoNight),
        ),
        _Row(
          icon: Symbols.blur_on_rounded,
          tint: const Color(0xFF3E9BD6),
          title: pt('glassOn'),
          subtitle: pt('glassSub'),
          trailing: _Toggle(value: state.glassOn, onChanged: read.setGlass),
        ),
        _Row(
          icon: Symbols.travel_explore_rounded,
          tint: const Color(0xFF1E9E8A),
          title: S.of('onlineInfo'),
          subtitle: S.of('onlineInfoSub'),
          trailing: _Toggle(value: state.onlineInfoOn, onChanged: read.setOnlineInfo),
        ),
        _Row(
          icon: Symbols.view_in_ar_rounded,
          tint: const Color(0xFF1E78FF),
          title: pt('city3dOn'),
          subtitle: pt('city3dSub'),
          trailing: _Toggle(value: state.city3d, onChanged: read.setCity3d),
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
            trailing: _Toggle(value: state.riseOn, onChanged: read.setRise),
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
      ]),
      const SizedBox(height: 12),
      _Card(children: [
        _Row(
          icon: Symbols.park_rounded,
          tint: const Color(0xFF2FA24F),
          title: pt('smallOn'),
          subtitle: pt('smallSub'),
          trailing: _Toggle(value: state.smallIcons, onChanged: read.setSmallIcons),
          below: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: state.smallIcons ? 1 : 0.4,
            child: const _SmallLegend(),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _navRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    final t = state.effectiveTheme;
    return [
      _Card(children: [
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
          trailing: _Toggle(value: state.avoidTolls, onChanged: read.setAvoidTolls),
        ),
        _Row(
          icon: Symbols.add_road_rounded,
          tint: const Color(0xFF5E6AD2),
          title: S.of('noMotorways'),
          trailing: _Toggle(value: state.avoidMotorways, onChanged: read.setAvoidMotorways),
        ),
        _Row(
          icon: Symbols.directions_boat_rounded,
          tint: const Color(0xFF1E8FC4),
          title: S.of('noFerries'),
          trailing: _Toggle(value: state.avoidFerries, onChanged: read.setAvoidFerries),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(S.of('routeOptionsSub'), style: TextStyle(fontSize: 12.5, color: t.textMuted)),
      ),
      const SizedBox(height: 16),
      _Card(children: [
        _Row(
          icon: Symbols.speed_camera_rounded,
          tint: const Color(0xFFE0484F),
          title: S.of('camWarnOn'),
          subtitle: S.of('camWarnSub'),
          trailing: _Toggle(value: state.camWarnOn, onChanged: read.setCamWarn),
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
          icon: Symbols.local_parking_rounded,
          tint: const Color(0xFF1F6FEB),
          title: pt('carApart'),
          subtitle: pt('carApartSub'),
          trailing: _Toggle(value: state.carApartOn, onChanged: read.setCarApart),
        ),
      ]),
    ];
  }

  List<Widget> _voiceRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    return [
      _Card(children: [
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
          icon: Symbols.vibration_rounded,
          tint: const Color(0xFFC2459B),
          title: S.of('hapticsOn'),
          subtitle: S.of('hapticsSub'),
          trailing: _Toggle(value: state.hapticsOn, onChanged: read.setHaptics),
        ),
      ]),
    ];
  }

  List<Widget> _skyRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    return [
      _Card(children: [
        if (links.sky != null)
          _Row(
            icon: Symbols.nights_stay_rounded,
            tint: const Color(0xFF5E6AD2),
            title: pt('skyNow'),
            chevron: true,
            onTap: links.sky,
          ),
        if (links.overhead != null)
          _Row(
            icon: Symbols.satellite_alt_rounded,
            tint: const Color(0xFF4A6FC9),
            title: pt('overheadRow'),
            chevron: true,
            onTap: links.overhead,
          ),
        if (links.earth != null)
          _Row(
            icon: Symbols.public_rounded,
            tint: const Color(0xFF1E9E8A),
            title: pt('earthRow'),
            chevron: true,
            onTap: links.earth,
          ),
      ]),
      const SizedBox(height: 16),
      _Card(children: [
        _Row(
          icon: Symbols.satellite_alt_rounded,
          tint: const Color(0xFF4A6FC9),
          title: pt('flyRemind'),
          subtitle: pt('flyRemindSub'),
          trailing: _Toggle(value: state.flybyOn, onChanged: (v) => switchFlyby(read, v)),
        ),
        _Row(
          icon: Symbols.rocket_launch_rounded,
          tint: const Color(0xFFE0703A),
          title: pt('rocketRemind'),
          subtitle: pt('flyRemindSub'),
          trailing: _Toggle(value: state.rocketsOn, onChanged: (v) => switchFlyby(read, v, rockets: true)),
        ),
      ]),
    ];
  }

  List<Widget> _lookRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    return [
      _Card(children: [
        _Row(
          icon: Symbols.contrast_rounded,
          tint: const Color(0xFF7A6CD8),
          title: S.of('secLook'),
          below: LuxSeg<bool>(
            value: state.theme.id == kLuxThemes.last.id,
            onChanged: (dark) => read.setTheme(dark ? kLuxThemes.last : kLuxThemes.first),
            options: [
              (false, S.of('appLight'), Symbols.light_mode_rounded),
              (true, S.of('appDark'), Symbols.dark_mode_rounded),
            ],
          ),
        ),
        _Row(
          icon: Symbols.translate_rounded,
          tint: const Color(0xFF2F7DE1),
          title: S.of('language'),
          value: S.of(_langKey(state.locale.languageCode)),
          chevron: true,
          onTap: () => pickLanguage(context),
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
              options: [(true, S.of('metric'), null), (false, S.of('imperial'), null)],
            ),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _notifyRows(BuildContext context, AppState state) {
    final read = context.read<AppState>();
    return [
      _Card(children: [
        _Row(
          icon: Symbols.satellite_alt_rounded,
          tint: const Color(0xFF4A6FC9),
          title: pt('flyRemind'),
          subtitle: pt('flyRemindSub'),
          trailing: _Toggle(value: state.flybyOn, onChanged: (v) => switchFlyby(read, v)),
        ),
        _Row(
          icon: Symbols.rocket_launch_rounded,
          tint: const Color(0xFFE0703A),
          title: pt('rocketRemind'),
          subtitle: pt('flyRemindSub'),
          trailing: _Toggle(value: state.rocketsOn, onChanged: (v) => switchFlyby(read, v, rockets: true)),
        ),
        _Row(
          icon: Symbols.wb_twilight_rounded,
          tint: const Color(0xFFE59A2F),
          title: pt('sunWarn'),
          subtitle: pt('sunWarnSub'),
          trailing: _Toggle(value: state.sunWarnOn, onChanged: read.setSunWarn),
        ),
      ]),
    ];
  }

  List<Widget> _copyRows(BuildContext context, AppState state) => [
        _Card(children: [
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
        ]),
      ];

  static String _voiceSummary() {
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

  static Future<void> pickLanguage(BuildContext context) {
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

  static Future<void> _clearRecents(BuildContext context) async {
    await context.read<AppState>().clearRecents();
    if (context.mounted) _tell(context, S.of('recentsCleared'));
  }

  static void _tell(BuildContext context, String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );

  static Future<void> _saveCopy(BuildContext context) async {
    final d = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    String? told;
    try {
      final ok = await NavNotifications.saveFile(
        'navigo-${d.year}-${two(d.month)}-${two(d.day)}.json',
        await context.read<AppState>().exportPlaces(),
      );
      if (ok) told = pt('copySaved');
    } catch (e) {
      DLog.w('copy', 'save $e');
      told = pt('copyFail');
    }
    if (told != null && context.mounted) _tell(context, told);
  }

  static Future<void> _loadCopy(BuildContext context) async {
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


class _Head extends StatelessWidget {
  const _Head(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Row(
      children: [
        LuxRoundButton(
          icon: Symbols.arrow_back_rounded,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onTap: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: t.onBackground),
          ),
        ),
      ],
    );
  }
}

class _SubPage extends StatelessWidget {
  const _SubPage({required this.title, required this.rows});
  final String title;
  final List<Widget> Function(BuildContext, AppState) rows;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      backgroundColor: state.effectiveTheme.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [_Head(title), const SizedBox(height: 22), ...rows(context, state)],
        ),
      ),
    );
  }
}

/// The round picture of the profile: a photo or an icon.
class ProfileFace extends StatelessWidget {
  const ProfileFace({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final file = st.face.isEmpty ? null : File(st.face);
    final (icon, color) = kAvatars[st.avatar.clamp(0, kAvatars.length - 1)];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 2.5),
        image: file != null && file.existsSync()
            ? DecorationImage(image: FileImage(file), fit: BoxFit.cover)
            : null,
      ),
      child: file != null && file.existsSync()
          ? null
          : Icon(icon, size: size * 0.5, color: Colors.white, fill: 1),
    );
  }
}

class _Profile extends StatelessWidget {
  const _Profile();

  static String _km(AppState st, double m) {
    if (!st.metric) return st.formatDistance(m);
    final s = (m / 1000).round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (x) => '${x[1]} ');
    return '$s ${S.of('km')}';
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    return ListenableBuilder(
      listenable: Journal.I,
      builder: (context, _) {
        final all = Journal.I.trips;
        final now = DateTime.now();
        final total = Sums(all);
        final month = Sums(JournalStats.within(all, Span.month, now));
        final badges = JournalStats.badges(all);
        final done = badges.where((b) => b.done).length;
        const ink = Colors.white;
        final soft = Colors.white.withValues(alpha: 0.72);
        Widget stat(String label, String value) => Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(fontSize: 12, color: soft)),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(value,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: ink)),
                    ),
                  ],
                ),
              ),
            );
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E78FF), Color(0xFF123E8A)],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => _faceSheet(context),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          const ProfileFace(size: 64),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                              child: const Icon(Symbols.photo_camera_rounded,
                                  size: 15, color: Color(0xFF1E78FF), fill: 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _nameDialog(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.nick.isEmpty ? pt('profName') : st.nick,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: ink),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${levelName(total.meters / 1000)} · '
                              '${pt('profBadges', {'n': '$done', 'm': '${badges.length}'})}',
                              style: TextStyle(fontSize: 13.5, color: soft),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Row(
                  children: [
                    stat(pt('profTotal'), _km(st, total.meters)),
                    const SizedBox(width: 8),
                    stat(pt('profMonth'), _km(st, month.meters)),
                    const SizedBox(width: 8),
                    stat(pt('profCountries'), '${total.countries.length}'),
                  ],
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => openTrips(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                    child: Row(
                      children: [
                        const Icon(Symbols.query_stats_rounded, size: 19, color: ink),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(pt('myTrips'),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink)),
                        ),
                        Icon(Symbols.chevron_right_rounded, size: 22, color: soft),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _faceSheet(BuildContext context) {
    final st = context.read<AppState>();
    final t = st.effectiveTheme;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(24)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(pt('faceTitle'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: t.onBackground)),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: t.primary,
                  foregroundColor: t.onPrimary,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  try {
                    final path = await NavNotifications.pickFace();
                    if (path != null) {
                      imageCache.clear();
                      await st.setProfile(face: path);
                    }
                  } catch (e) {
                    DLog.w('face', '$e');
                  }
                },
                icon: const Icon(Symbols.photo_library_rounded),
                label: Text(pt('facePick')),
              ),
              if (st.face.isNotEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    final f = File(st.face);
                    if (f.existsSync()) f.deleteSync();
                    st.setProfile(face: '');
                  },
                  child: Text(pt('faceDrop')),
                ),
              const SizedBox(height: 12),
              Text(pt('faceOr'), style: TextStyle(fontSize: 13, color: t.textMuted)),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                runSpacing: 12,
                spacing: 12,
                children: [
                  for (final (i, (icon, color)) in kAvatars.indexed)
                    GestureDetector(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        st.setProfile(avatar: i, face: '');
                      },
                      child: Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: st.face.isEmpty && st.avatar == i ? t.onBackground : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: Icon(icon, color: Colors.white, size: 27, fill: 1),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _nameDialog(BuildContext context) async {
    final st = context.read<AppState>();
    final c = TextEditingController(text: st.nick);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(pt('nameTitle')),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: pt('profName')),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(c.text),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
    c.dispose();
    if (name != null) await st.setProfile(nick: name);
  }
}

/// What the small icons in parks look like.
class _SmallLegend extends StatelessWidget {
  const _SmallLegend();

  static const _items = [
    ('s-play', 'sPlay', Color(0xFF2FA24F)),
    ('s-water', 'sWater', Color(0xFF1E8FC4)),
    ('s-bike', 'sBike', Color(0xFF6B778C)),
    ('s-wc', 'sWc', Color(0xFF6B778C)),
    ('s-soccer', 'sSoccer', Color(0xFF2FA24F)),
    ('s-tennis', 'sTennis', Color(0xFF2FA24F)),
    ('s-pool', 'sPool', Color(0xFF1E8FC4)),
    ('s-monument', 'sMonument', Color(0xFFC2459B)),
    ('s-grave', 'sGrave', Color(0xFF6B778C)),
    ('s-basket', 'sBasket', Color(0xFF2FA24F)),
  ];

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 4,
          childAspectRatio: 1.05,
          children: [
            for (final (chip, label, color) in _items)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 30,
                    height: 30,
                    child: chip == 's-play'
                        ? CustomPaint(painter: _Slide(color))
                        : chip == 's-wc'
                        ? Center(child: Text('WC', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: color)))
                        : Icon(chipGlyph(chip), size: 26, color: color, fill: 1),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    pt(label),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, height: 1.15, color: t.textMuted),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            SizedBox(
              width: 46,
              height: 10,
              child: CustomPaint(painter: _Dashes(t.textMuted)),
            ),
            const SizedBox(width: 10),
            Text(pt('sTrail'), style: TextStyle(fontSize: 12.5, color: t.textMuted)),
          ],
        ),
      ],
    );
  }
}

class _Slide extends CustomPainter {
  const _Slide(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size s) => drawSlide(canvas, s.center(Offset.zero), 26, color);

  @override
  bool shouldRepaint(_Slide o) => o.color != color;
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.4;
    for (var x = 0.0; x < s.width; x += 9) {
      canvas.drawLine(Offset(x, s.height / 2), Offset(x + 5, s.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes o) => o.color != color;
}
