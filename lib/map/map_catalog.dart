/// The basemaps as the UI shows them: title and preview colors.
library;

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../places/place_text.dart';

class MapStyleInfo {
  const MapStyleInfo({
    required this.style,
    required this.titleKey,
    required this.dark,
    required this.land,
    required this.park,
    required this.water,
    required this.road,
  });

  final MapStyle style;
  final String titleKey;
  final bool dark;

  /// Preview palette (the real basemap values).
  final Color land, park, water, road;

  String title() => style.plain ? pt(titleKey) : S.of(titleKey);
}

const List<MapStyleInfo> kMapStyleCatalog = [
  MapStyleInfo(
    style: MapStyle.light,
    titleKey: 'appLight',
    dark: false,
    land: Color(0xFFF3F2EE),
    park: Color(0xFFBFE5AE),
    water: Color(0xFF92CDF6),
    road: Color(0xFFFFD064),
  ),
  MapStyleInfo(
    style: MapStyle.dark,
    titleKey: 'appDark',
    dark: true,
    land: Color(0xFF304054),
    park: Color(0xFF005C58),
    water: Color(0xFF1C3280),
    road: Color(0xFFA4AED0),
  ),
  MapStyleInfo(
    style: MapStyle.white,
    titleKey: 'mapWhite',
    dark: false,
    land: Color(0xFFF7F6F6),
    park: Color(0xFFC3F1D5),
    water: Color(0xFF90DAEE),
    road: Color(0xFFABBCD6),
  ),
  MapStyleInfo(
    style: MapStyle.black,
    titleKey: 'mapBlack',
    dark: true,
    land: Color(0xFF1C2A40),
    park: Color(0xFF144A57),
    water: Color(0xFF00102E),
    road: Color(0xFF47688A),
  ),
  MapStyleInfo(
    style: MapStyle.satellite,
    titleKey: 'satellite',
    dark: true,
    land: Color(0xFF3E4A32),
    park: Color(0xFF2B4226),
    water: Color(0xFF1B3346),
    road: Color(0xFFE2DCC4),
  ),
];

MapStyleInfo mapStyleInfo(MapStyle s) =>
    kMapStyleCatalog.firstWhere((i) => i.style == s);
