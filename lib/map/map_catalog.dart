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

  String title() => titleKey.startsWith('map') ? pt(titleKey) : S.of(titleKey);
}

const List<MapStyleInfo> kMapStyleCatalog = [
  MapStyleInfo(
    style: MapStyle.amber,
    titleKey: 'mapAmber',
    dark: true,
    land: Color(0xFF1A1A1D),
    park: Color(0xFF1C2820),
    water: Color(0xFF0C2229),
    road: Color(0xFFD69A4C),
  ),
  MapStyleInfo(
    style: MapStyle.light,
    titleKey: 'appLight',
    dark: false,
    land: Color(0xFFF6F4EF),
    park: Color(0xFFCBE5B8),
    water: Color(0xFF97CBEE),
    road: Color(0xFFF6B84A),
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
    land: Color(0xFFF9FAFB),
    park: Color(0xFFCFF1DC),
    water: Color(0xFF97DCF0),
    road: Color(0xFF7F9FC8),
  ),
  MapStyleInfo(
    style: MapStyle.black,
    titleKey: 'mapBlack',
    dark: true,
    land: Color(0xFF121B2C),
    park: Color(0xFF113A40),
    water: Color(0xFF040B1E),
    road: Color(0xFF78A9E0),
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
