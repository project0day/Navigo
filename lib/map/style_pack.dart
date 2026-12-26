/// Basemap documents: the light and dark cartography and satellite imagery
/// with the same labels, all built in code (carto/carto_style.dart).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/app_state.dart';
import '../core/strings.dart';
import 'carto/carto_style.dart';

/// Hosted OpenMapTiles style, used only to size offline downloads (same tile
/// source as the in-code styles, so downloaded regions serve them too).
const String kStyleLiberty = 'https://tiles.openfreemap.org/styles/liberty';

/// A resolved basemap for the current settings.
class StylePack {
  const StylePack({
    required this.styleString,
    this.poiLayerIds = const [],
    this.vector = false,
    this.fallback = false,
  });

  /// URL of a hosted style, or an inline JSON document (starts with '{').
  final String styleString;

  /// Vector layers worth hit-testing for a named feature on tap.
  final List<String> poiLayerIds;

  /// Vector style: POI tap and the buildings toggle are meaningful.
  final bool vector;

  /// Simplified raster mode (after a failed primary load).
  final bool fallback;
}

StylePack packFor(MapStyle type) {
  final lang = S.current.languageCode;
  final doc = switch (type) {
    MapStyle.light => cartoStyle(dark: false, lang: lang),
    MapStyle.dark => cartoStyle(dark: true, lang: lang),
    MapStyle.satellite => cartoStyle(dark: true, lang: lang, satellite: true),
  };
  return StylePack(
    styleString: _tagChipIcons(doc, chipTagFor(type)),
    poiLayerIds: kCartoPoiLayers,
    vector: true,
  );
}

StylePack get fallbackPack =>
    StylePack(styleString: _fallbackDoc(), fallback: true);

/// The image-id namespace of one basemap's chips («a-food» -> «a-food~dark»).
///
/// Every basemap owns its chip ids: MapLibre keeps the bitmap it resolved
/// when a tile was placed, so re-adding an existing name after a theme switch
/// would leave the previous theme's chips on screen.
String chipTagFor(MapStyle s) => '~${s.name}';

final Map<String, String> _tagged = {};

String _tagChipIcons(String doc, String tag) =>
    _tagged['$tag|${doc.hashCode}'] ??= () {
      final json = jsonDecode(doc) as Map<String, dynamic>;
      for (final layer in (json['layers'] as List)) {
        final layout = (layer as Map<String, dynamic>)['layout'];
        if (layout is! Map<String, dynamic>) continue;
        final icon = layout['icon-image'];
        if (icon != null) layout['icon-image'] = _tagIconRef(icon, tag);
      }
      return jsonEncode(json);
    }();

dynamic _tagIconRef(dynamic v, String tag) {
  if (v is String) return v.startsWith('a-') ? '$v$tag' : v;
  if (v is List) return [for (final e in v) _tagIconRef(e, tag)];
  return v;
}

/// Pre-flight probe of a hosted URL; inline documents always pass.
Future<bool> probeStyle(
  String styleString, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  if (styleString.startsWith('{')) return true;
  try {
    final res = await http
        .get(Uri.parse(styleString))
        .timeout(timeout, onTimeout: () => http.Response('', 408));
    return res.statusCode == 200 && res.bodyBytes.isNotEmpty;
  } catch (_) {
    return false;
  }
}

String _fallbackDoc() => jsonEncode({
  'version': 8,
  'name': 'Navigo Simple',
  'sources': {
    'osm': {
      'type': 'raster',
      'tiles': ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],
      'tileSize': 256,
      'maxzoom': 19,
      'attribution': '© OpenStreetMap contributors',
    },
  },
  'layers': [
    {
      'id': 'bg',
      'type': 'background',
      'paint': {'background-color': '#f4f1ec'},
    },
    {
      'id': 'osm-raster',
      'type': 'raster',
      'source': 'osm',
      'paint': {'raster-opacity': 1},
    },
  ],
});
