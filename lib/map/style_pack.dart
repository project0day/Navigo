/// Basemap documents: the light and dark cartography and satellite imagery
/// with the same labels, all built in code (carto/carto_style.dart).
library;

import 'dart:convert';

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
  });

  /// URL of a hosted style, or an inline JSON document (starts with '{').
  final String styleString;

  /// Vector layers worth hit-testing for a named feature on tap.
  final List<String> poiLayerIds;

  /// Vector style: POI tap and the buildings toggle are meaningful.
  final bool vector;
}

StylePack packFor(MapStyle type) {
  final lang = S.current.languageCode;
  final doc = switch (type) {
    MapStyle.light => cartoStyle(dark: false, lang: lang),
    MapStyle.dark => cartoStyle(dark: true, lang: lang),
    MapStyle.white => cartoStyle(dark: false, plain: true, lang: lang),
    MapStyle.black => cartoStyle(dark: true, plain: true, lang: lang),
    MapStyle.satellite => cartoStyle(dark: true, lang: lang, satellite: true),
  };
  return StylePack(
    styleString: _tagChipIcons(doc, chipTagFor(type)),
    poiLayerIds: kCartoPoiLayers,
    vector: true,
  );
}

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

