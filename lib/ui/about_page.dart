/// About the app: what it is, what it can do, privacy, data and licences.
library;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/licenses.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import 'donate_page.dart';
import 'page_parts.dart';
import 'widgets.dart';

const _source = 'https://github.com/project0day/Navigo';

Future<void> openAbout(BuildContext context) =>
    openLuxPage(context, const AboutPage());

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const _can = [
    (Symbols.map_rounded, Color(0xFF1E9E8A), 'Map'),
    (Symbols.navigation_rounded, Color(0xFF2F7DE1), 'Drive'),
    (Symbols.toll_rounded, Color(0xFFD99A1E), 'Roads'),
    (Symbols.directions_bus_rounded, Color(0xFF5E6AD2), 'Transit'),
    (Symbols.streetview_rounded, Color(0xFF3D8BFF), 'Places'),
    (Symbols.download_for_offline_rounded, Color(0xFF2FA24F), 'Offline'),
  ];

  Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final chevron = Icon(Symbols.chevron_right_rounded, color: t.textMuted);
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(title: S.of('secAbout'), subtitle: pt('abLead')),
            LuxCard(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset('assets/brand/icon.png',
                        width: 72, height: 72, excludeFromSemantics: true),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          S.of('appName'),
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: t.onBackground,
                          ),
                        ),
                        Text(
                          pt('abVersion', {'v': kAppVersion}),
                          style: TextStyle(fontSize: 14, color: t.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            LuxCard(
              child: _About(
                Symbols.favorite_rounded,
                const Color(0xFFFF5E5B),
                pt('donate'),
                pt('donateRow'),
                trailing: chevron,
                onTap: () => openDonate(context),
              ),
            ),
            const SizedBox(height: 26),
            LuxSection(pt('abCan')),
            LuxCard(
              child: Column(
                children: [
                  for (final (i, (icon, tint, key)) in _can.indexed) ...[
                    if (i > 0) const LuxDivider(),
                    _About(icon, tint, pt('ab$key'), pt('ab${key}Sub')),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 26),
            LuxSection(pt('abPrivacy')),
            LuxCard(
              child: Column(
                children: [
                  _About(Symbols.lock_rounded, const Color(0xFF2FA24F),
                      pt('abLocal'), pt('abLocalSub')),
                  const LuxDivider(),
                  _About(Symbols.cloud_rounded, const Color(0xFF1E8FC4),
                      pt('abOnline'), pt('abOnlineSub')),
                ],
              ),
            ),
            const SizedBox(height: 26),
            LuxSection(pt('abLegal')),
            LuxCard(
              child: Column(
                children: [
                  _About(Symbols.code_rounded, const Color(0xFF4A5361),
                      pt('abSource'), _source.replaceFirst('https://', ''),
                      trailing: chevron, onTap: () => _open(_source)),
                  const LuxDivider(),
                  _About(
                    Symbols.public_rounded,
                    const Color(0xFF1E9E8A),
                    pt('abData'),
                    pt('abDataSub'),
                    trailing: chevron,
                    onTap: () => openLuxPage(context, const DataPage()),
                  ),
                  const LuxDivider(),
                  _About(
                    Symbols.gavel_rounded,
                    const Color(0xFF7A6CD8),
                    pt('abLicenses'),
                    pt('abLicensesSub'),
                    trailing: chevron,
                    onTap: () {
                      addLicenses();
                      showLicensePage(
                        context: context,
                        applicationName: S.of('appName'),
                        applicationVersion: kAppVersion,
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 18, 6, 0),
              child: LuxNote(Symbols.info_rounded, pt('abSafety')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everybody whose data is on the screen; the licences ask for it.
class DataPage extends StatelessWidget {
  const DataPage({super.key});

  static const _rows = [
    ('dataMap', '© OpenStreetMap (ODbL), OpenFreeMap, OpenMapTiles'),
    (
      'dataAir',
      'IGN, Esri, Vantor, Earthstar Geographics, swisstopo, PDOK, '
          'PNOA (CC BY 4.0), basemap.at'
    ),
    ('dataRoute', 'OSRM, Valhalla (FOSSGIS e.V.), valhalla-mobile, MOTO-HUB road data (ODbL), BRouter'),
    ('dataTransit', 'Transitous, GTFS, OpenStreetMap (ODbL)'),
    ('dataSky', 'Copernicus CAMS, Open-Meteo (CC BY 4.0), NASA FIRMS, EFFIS, NIFC, GDACS'),
    (
      'dataTraffic',
      '© TomTom, Bison Futé, DIR, Bordeaux Métropole, Rennes Métropole, '
          'Nantes Métropole, Strasbourg, Autobahn GmbH'
    ),
    (
      'dataSpace',
      'NASA (Blue Marble, Black Marble, GIBS, Moon), CelesTrak, SpaceX, '
          'The Space Devs, NOAA SWPC'
    ),
    (
      'dataPlaces',
      'Nominatim, Photon, Base Adresse Nationale, Wikipedia, Wikidata, '
          'Wikimedia Commons, Mangrove, Alim’confiance, Overture Maps Foundation'
    ),
    ('dataStreet', 'Panoramax, Mapillary'),
    ('dataRadars', 'OpenStreetMap (ODbL), Ministère de l’Intérieur (Licence Ouverte)'),
    ('dataFuel', 'data.economie.gouv.fr (Licence Ouverte)'),
    ('dataVoice', 'sherpa-onnx, Supertonic 3 (OpenRAIL-M), Piper, espeak-ng'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            LuxPageHeader(title: pt('abData'), subtitle: pt('dataLead')),
            LuxCard(
              child: Column(
                children: [
                  for (final (i, (key, names)) in _rows.indexed) ...[
                    if (i > 0)
                      Divider(
                          height: 1,
                          color: t.onBackground.withValues(alpha: 0.06)),
                    ListTile(
                      title: Text(
                        pt(key),
                        style: TextStyle(fontSize: 12.5, color: t.textMuted),
                      ),
                      subtitle: Text(
                        names,
                        style: TextStyle(
                            fontSize: 14.5, height: 1.35, color: t.onBackground),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _About extends StatelessWidget {
  const _About(this.icon, this.tint, this.title, this.text,
      {this.trailing, this.onTap});
  final IconData icon;
  final Color tint;
  final String title, text;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: trailing == null
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 20, color: Colors.white, fill: 1),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: t.onBackground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    text,
                    style: TextStyle(
                        fontSize: 13, height: 1.35, color: t.textMuted),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
