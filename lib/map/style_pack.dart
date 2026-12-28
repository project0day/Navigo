/// Basemap documents: the light and dark cartography and satellite imagery
/// with the same labels, all built in code.
library;

import 'dart:convert';

import '../core/app_state.dart';
import '../core/strings.dart';
import 'carto/amber_style.dart';
import 'carto/carto_palette.dart';
import 'carto/carto_style.dart';

final Map<String, String> _made = {};

String _new(Look look, String lang) =>
    _made['${look.name}|$lang'] ??= jsonEncode(amberStyle(lang: lang, look: look));

/// The document of a theme. The palette of everything drawn over the map
/// goes with it.
String styleFor(MapStyle type) {
  final lang = S.current.languageCode;
  CartoPalette.warm = type == MapStyle.amber;
  CartoPalette.wide = type != MapStyle.satellite;
  return switch (type) {
    MapStyle.amber => _new(Look.amber, lang),
    MapStyle.light => _new(Look.day, lang),
    MapStyle.dark => _new(Look.night, lang),
    MapStyle.white => _new(Look.white, lang),
    MapStyle.black => _new(Look.black, lang),
    MapStyle.satellite => cartoStyle(dark: true, lang: lang, satellite: true),
  };
}
