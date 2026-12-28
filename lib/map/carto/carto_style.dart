/// Navigo cartography: one clean vector style (OpenMapTiles schema, keyless
/// OpenFreeMap tiles) built in code for the Onyx (dark) and Atlas (light)
/// themes.
///
/// POIs come in class tiers: large venues at z14, everyday places at z15,
/// food and money at z16, the rest at z17. Layer order sets priority.
/// A POI is drawn as chip + label or not at all.
library;

import 'dart:convert';

import '../../places/place_text.dart' show categoryKey;
import 'carto_palette.dart';

const String kCartoTiles = 'https://tiles.openfreemap.org/planet';
/// Cut from the same tiles on the phone, a sixteenth each (NearTiles.kt).
const String kNearTiles = 'https://near.invalid/{z}/{x}/{y}.pbf';

/// House numbers, also of houses the basemap does not know.
const String kHomeTiles = 'https://homes.invalid/{z}/{x}/{y}.pbf';

/// A prepared map file is on the phone (CityTiles.kt): it has close tiles.
bool cityFile = false;
const String kCityTiles = 'https://city.invalid/{z}/{x}/{y}.pbf';
const String kCartoGlyphs =
    'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf';
const String kCartoAttribution =
    '© OpenStreetMap contributors · © OpenFreeMap';

/// GeoJSON source fed by the app with transliterated place names.
const String kPlaceTrSource = 'carto-place-tr';

/// Languages whose missing place names are transliterated on device.
const Set<String> kTranslitLangs = {'ru'};

/// Place classes covered by transliteration.
const List<String> kTranslitClasses = [
  'town', 'village', 'hamlet', 'suburb', 'quarter', 'neighbourhood',
];

/// Chip bitmaps are drawn edge to edge (poi_chips.dart); this scale gives a
/// ~21 dp disc on screen.
const double kChipIconSize = 0.32;

/// Style of the landmark names drawn over the basemap by [MapExtras].
({String park, String shop, String halo}) landmarkInk(bool dark, [bool plain = false]) {
  final p = CartoPalette.of(dark: dark, plain: plain);
  return (
    park: p.chipText('a-park'),
    shop: p.chipText('a-shop'),
    halo: p.halo,
  );
}

/// Style of station names, see [landmarkInk].
({String text, String halo}) stationInk(bool dark, [bool plain = false]) {
  final p = CartoPalette.of(dark: dark, plain: plain);
  return (text: p.label, halo: p.halo);
}

/// Line widths by zoom, as drawn everywhere.
const Map<String, List<double>> kRoadWidths = {
  'road-service': [14, 0.6, 18, 4],
  'road-minor': [12, 0.4, 14, 1.2, 18, 8],
  'road-tertiary': [10, 0.4, 14, 1.8, 18, 10],
  'road-secondary': [8, 0.4, 12, 1, 14, 2.2, 18, 12],
  'road-primary': [7, 0.4, 12, 1.4, 14, 2.6, 18, 14],
  'road-trunk': [5, 0.4, 10, 1.2, 14, 3, 18, 16],
  'road-motorway': [4, 0.4, 8, 0.9, 12, 2, 14, 3.4, 18, 18],
};

/// Tiles end at level 14: closer than this there is nothing more to see and
/// every frame gets several times dearer.
const double kClosest = 21;

/// Close up streets grow towards their real width, to hold what is on them.
const Map<String, List<double>> kRoadWide = {
  'service': [16, 1.65, 17, 4.5, 18, 11, 20, 42, 21, 84],
  'minor': [16, 3.3, 17, 9, 18, 22, 20, 86, 21, 172],
  'tertiary': [16, 4.3, 17, 10.5, 18, 25, 20, 96, 21, 192],
  'secondary': [16, 5.2, 17, 12.5, 18, 29, 20, 110, 21, 220],
  'primary': [16, 6.1, 17, 14, 18, 32, 20, 120, 21, 240],
  'trunk': [16, 7, 17, 15.5, 18, 34, 20, 130, 21, 260],
  'motorway': [16, 7.9, 17, 17, 18, 36, 20, 136, 21, 272],
};

/// Colours of a road and its edge. Close up the [wide] ones turn into asphalt,
/// so that markings show on them.
({Object fill, Object? edge}) roadInk(
    String id, bool dark, bool wide, [bool plain = false]) {
  final p = CartoPalette.of(dark: dark, plain: plain);
  final fill = switch (id) {
    'road-secondary' => p.secondary,
    'road-primary' => p.primary,
    'road-trunk' => p.trunk,
    'road-motorway' => p.motorway,
    _ => p.minor,
  };
  final fast = id == 'road-trunk' || id == 'road-motorway';
  final edge = fast ? p.motorwayCasing : p.casing;
  if (p.kerb case final kerb? when wide) {
    return (
      fill: fill,
      edge: ['interpolate', ['linear'], ['zoom'], 15.5, edge!, 17, kerb],
    );
  }
  if (!wide || fast) return (fill: fill, edge: edge);
  List<Object> blend(Object from, String to) => [
    'interpolate', ['linear'], ['zoom'],
    15.5, from, 17, to, //
  ];
  final main = id == 'road-primary' || id == 'road-secondary';
  if (dark) {
    return (
      fill: main
          ? blend(id == 'road-primary' ? '#5E6B88' : '#55617D', '#3B4F72')
          : blend('#4A5470', '#36465F'),
      edge: null,
    );
  }
  return (
    fill: blend(fill, main ? '#BDC8D9' : '#CAD2DF'),
    edge: blend(edge!, '#A9B5C7'),
  );
}

/// Close up a pavement of about a fifth of the road runs on either side.
double roadKerb(double w) => roadCasing(w) + (w > 4 ? w * 0.4 : 0);

/// The edge line is this much wider than the road.
double roadCasing(double w) => w + (w < 1 ? 0.6 : 1.6);

/// Tap hit-test targets (top priority first).
const List<String> kCartoPoiLayers = [
  'poi-airport',
  'poi-station',
  'poi-subway',
  'poi-landmark',
  'poi-major',
  'poi-regular',
  'poi-regular-far',
  'poi-minor',
  'poi-minor-far',
  'poi-stop',
  'poi-tram',
  'place-city',
  'place-town',
  'place-village',
  'place-suburb',
];

/// POI classes never drawn.
const List<String> _hiddenClasses = [
  'entrance', 'aerialway', 'gate', 'lift_gate', 'bollard', 'cycle_barrier',
  'bicycle_parking', 'motorcycle_parking', 'recycling', 'waste_basket',
  'drinking_water', 'swimming_pool', 'sally_port', 'shelter', 'multi',
  'basin', 'brownfield', 'atm', 'bench', 'vending_machine',
];

/// POI subclasses never drawn (clutter).
const List<String> _hiddenSubclasses = [
  'atm',
  'post_box',
  'parking_space',
  'parking_entrance',
  'swimming_pool',
  'swimming_area',
  'vending_machine',
  'bench',
  'waste_basket',
  'bicycle_parking',
];

/// Tier 1 (z13.4): large venues by class or subclass.
const List<String> _tier1 = [
  'stadium', 'museum', 'attraction', 'castle', 'monument', 'zoo',
  'hospital', 'university', 'mall', 'department_store',
  'marketplace', 'theatre', 'cinema', 'aquarium', 'theme_park', 'golf',
  'golf_course', 'racetrack', 'college', 'sports_centre',
];

/// Tier 2 (z14.5): notable everyday places.
const List<String> _tier2 = [
  'lodging', 'hotel', 'library', 'town_hall', 'place_of_worship',
  'park', 'garden', 'post', 'police', 'fire_station', 'arts_centre',
  'art_gallery', 'fuel', 'parking', 'pharmacy', 'school', 'courthouse',
  'embassy', 'swimming', 'camp_site', 'supermarket',
];

/// Tier 3 (z16): food, drink and money.
const List<String> _tier3 = [
  'restaurant', 'fast_food', 'cafe', 'bar', 'beer', 'pub', 'ice_cream',
  'bakery', 'bank', 'doctors', 'dentist', 'clinic', 'cosmetics',
  'electronics', 'books', 'convenience', 'grocery',
];

const List<String> _transitClasses = ['bus', 'tram', 'railway', 'ferry_terminal'];

/// OpenMapTiles poi class -> chip image (registered by poi_chips.dart).
const Map<String, List<String>> _chipClasses = {
  'a-food': ['restaurant', 'food_court'],
  'a-burger': ['fast_food'],
  'a-bakery': ['bakery'],
  'a-cafe': ['cafe'],
  'a-ice': ['ice_cream'],
  'a-bar': ['bar', 'pub', 'beer', 'biergarten', 'nightclub'],
  'a-grocery': ['grocery', 'supermarket', 'convenience', 'marketplace'],
  'a-clothes': ['clothing_store', 'shoes', 'shoe'],
  'a-hair': ['hairdresser', 'beauty'],
  'a-books': ['books', 'stationery'],
  'a-flowers': ['florist'],
  'a-shop': [
    'mall', 'department_store', 'chemist',
    'shop', 'jewelry', 'laundry',
    'optician', 'outdoor', 'toys', 'mobile_phone', 'computer', 'electronics',
    'butcher', 'alcohol_shop', 'wine', 'kiosk', 'variety_store', 'pet',
    'gift', 'furniture', 'hardware', 'music', 'art',
  ],
  'a-pharmacy': ['pharmacy'],
  'a-tooth': ['dentist'],
  'a-vet': ['veterinary'],
  'a-health': ['hospital', 'clinic', 'doctors'],
  'a-bank': ['bank', 'bureau_de_change'],
  'a-post': ['post', 'post_office'],
  'a-police': ['police'],
  'a-fire': ['fire_station'],
  'a-civic': ['town_hall', 'courthouse', 'embassy'],
  'a-office': ['office'],
  'a-school': ['school', 'college', 'university', 'kindergarten'],
  'a-book': ['library'],
  'a-museum': ['museum', 'art_gallery', 'gallery'],
  'a-theatre': ['theatre', 'arts_centre'],
  'a-cinema': ['cinema'],
  'a-castle': ['castle'],
  'a-star': [
    'monument', 'memorial', 'attraction', 'viewpoint',
    'theme_park', 'zoo', 'aquarium',
  ],
  'a-hotel': ['lodging', 'hotel', 'hostel', 'motel', 'guest_house'],
  'a-parking': ['parking'],
  'a-charge': ['charging_station'],
  'a-garage': ['car', 'car_repair', 'car_rental'],
  'a-fuel': ['fuel'],
  'a-bike': ['bicycle_rental', 'bicycle'],
  'a-worship': ['place_of_worship'],
  'a-sport': [
    'stadium', 'sports', 'sports_centre', 'pitch', 'golf', 'ice_rink',
    'fitness', 'swimming',
  ],
  'a-camp': ['campsite', 'picnic_site'],
  'a-park': ['park', 'garden', 'playground', 'dog_park', 'nature_reserve'],
  'a-toilets': ['toilets'],
  'a-info': ['information'],
  'a-bus': ['bus', 'tram'],
  'a-train': ['railway'],
  'a-ferry': ['ferry_terminal', 'harbor'],
};

/// The satellite base. The native side puts better national surveys in place
/// of these tiles where there are any (SatTiles.kt).
///
/// From space up to tile zoom 12, from planes after that. Two sources, so that
/// one can dissolve into the other.
Map<String, dynamic> _satSource(int from, int to) => {
  'type': 'raster',
  'tiles': [
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}?best=4',
  ],
  'tileSize': 256,
  'minzoom': from,
  'maxzoom': to,
  'attribution': 'Esri, Vantor, IGN, swisstopo, PDOK, PNOA, basemap.at',
};

/// Road lines kept (faint) over satellite imagery.
const Set<String> _satRoads = {
  'road-motorway', 'road-trunk', 'road-primary', 'road-secondary',
  'boundary-country',
};

/// Builds the style document for [dark] / light in [lang] (ISO 639-1).
/// [satellite] draws imagery with the dark label set on top.
String buildCartoStyle({
  required bool dark,
  bool plain = false,
  String lang = 'en',
  bool satellite = false,
}) {
  if (satellite) {
    dark = true;
    plain = false;
  }
  final p = CartoPalette.of(dark: dark, plain: plain);
  final layers = <Map<String, dynamic>>[
    if (satellite) ...[
      {
        'id': 'background',
        'type': 'background',
        'paint': {'background-color': '#0B0F14'},
      },
      {'id': 'sat-far', 'type': 'raster', 'source': 'sat-far', 'paint': {}},
      {
        'id': 'sat-near',
        'type': 'raster',
        'source': 'sat-near',
        'minzoom': 11.6,
        'paint': {
          'raster-opacity': [
            'interpolate', ['linear'], ['zoom'], 11.7, 0, 12.8, 1,
          ],
        },
      },
    ],
  ];

  void add(
    String id,
    String type, {
    String? sourceLayer,
    String source = 'openmaptiles',
    double? minzoom,
    double? maxzoom,
    List<dynamic>? filter,
    Map<String, dynamic>? layout,
    Map<String, dynamic> paint = const {},
  }) {
    if (satellite) {
      if (type == 'fill' || type == 'fill-extrusion' || type == 'background') {
        return;
      }
      if (type == 'line') {
        if (!_satRoads.contains(id)) return;
        paint = {...paint, 'line-opacity': 0.55};
      }
    }
    layers.add({
      'id': id,
      'type': type,
      if (type != 'background') 'source': source,
      if (sourceLayer != null) 'source-layer': sourceLayer,
      if (minzoom != null) 'minzoom': minzoom,
      if (maxzoom != null) 'maxzoom': maxzoom,
      if (filter != null) 'filter': filter,
      if (layout != null) 'layout': layout,
      'paint': paint,
    });
  }

  List<dynamic> zoom(List<Object> stops) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    ...stops,
  ];
  List<dynamic> expZoom(List<Object> stops) => [
    'interpolate',
    ['exponential', 1.5],
    ['zoom'],
    ...stops,
  ];
  List<dynamic> cls(List<String> v) => isOneOf(['get', 'class'], v);
  List<dynamic> notIn(String key, List<String> v) =>
      ['!', isOneOf(['get', key], v)];
  final name = [
    'coalesce',
    ['get', 'name:$lang'],
    ['get', 'name:latin'],
    ['get', 'name'],
  ];
  const regular = ['literal', ['Noto Sans Regular']];
  const bold = ['literal', ['Noto Sans Bold']];

  // ── Land ──────────────────────────────────────────────────────────────
  add('background', 'background', paint: {'background-color': p.land});
  final ground = zoom([
    12, p.zonesLow['residential']!, 17, p.zonesHigh['residential']!, //
  ]);
  // Below everything green, or the small parks of a town disappear.
  add(
    'landuse-town',
    'fill',
    sourceLayer: 'landuse',
    minzoom: 9,
    filter: cls(['residential', 'suburb', 'quarter', 'neighbourhood']),
    paint: {'fill-color': ground},
  );
  add(
    'landcover-wood',
    'fill',
    sourceLayer: 'landcover',
    filter: cls(['wood', 'forest']),
    paint: {'fill-color': p.wood, 'fill-antialias': false},
  );
  add(
    'landcover-grass',
    'fill',
    sourceLayer: 'landcover',
    minzoom: 8,
    filter: cls(['grass', 'farmland', 'wetland']),
    paint: {'fill-color': p.grass, 'fill-antialias': false},
  );
  add(
    'landcover-sand-ice',
    'fill',
    sourceLayer: 'landcover',
    filter: cls(['sand', 'ice']),
    paint: {'fill-color': p.sand},
  );
  add(
    'landuse',
    'fill',
    sourceLayer: 'landuse',
    minzoom: 9,
    filter: cls([
      'commercial', 'retail', 'industrial', 'railway', 'hospital', 'school', 'college',
      'university', 'cemetery', 'stadium', 'pitch', 'military',
    ]),
    paint: {
      'fill-color': zoom([
        12,
        p.landuse(highZoom: false),
        17,
        p.landuse(highZoom: true),
      ]),
    },
  );
  add(
    'park',
    'fill',
    sourceLayer: 'park',
    filter: cls(['national_park', 'nature_reserve']),
    paint: {'fill-color': p.park},
  );
  add(
    'landuse-green',
    'fill',
    sourceLayer: 'landuse',
    minzoom: 11,
    filter: cls(['park', 'garden', 'playground', 'grass', 'recreation_ground']),
    paint: {'fill-color': p.park},
  );

  List<dynamic> walks(List<String> kinds) => [
    'all',
    // Squares and pavements come as areas: their outlines are no paths.
    ['==', ['geometry-type'], 'LineString'],
    ['!=', ['get', 'brunnel'], 'tunnel'],
    isOneOf(['coalesce', ['get', 'subclass'], ['get', 'class']], kinds),
  ];
  // In the colour of the ground: seen in parks and woods, not along streets.
  add(
    'path-park',
    'line',
    sourceLayer: 'transportation',
    minzoom: 14.5,
    filter: walks(['footway', 'path', 'cycleway', 'steps', 'bridleway']),
    layout: {'line-cap': 'round', 'line-join': 'round'},
    paint: {
      'line-color': ground,
      'line-width': expZoom([14.5, 0.6, 16, 1.4, 18, 3.4, 21, 14]),
    },
  );

  // ── Water ─────────────────────────────────────────────────────────────
  add(
    'waterway',
    'line',
    sourceLayer: 'waterway',
    minzoom: 8,
    filter: notIn('brunnel', ['tunnel']),
    layout: {'line-cap': 'round', 'line-join': 'round'},
    paint: {
      'line-color': p.water,
      'line-width': expZoom([8, 0.6, 12, 1.4, 16, 3.5, 19, 8]),
    },
  );
  add('water', 'fill', sourceLayer: 'water', paint: {'fill-color': p.water});

  // ── Aeroways ──────────────────────────────────────────────────────────
  add(
    'aeroway-area',
    'fill',
    sourceLayer: 'aeroway',
    minzoom: 11,
    filter: [
      '==',
      ['geometry-type'],
      'Polygon',
    ],
    paint: {'fill-color': p.aeroway},
  );
  add(
    'aeroway-line',
    'line',
    sourceLayer: 'aeroway',
    minzoom: 11,
    filter: cls(['runway', 'taxiway']),
    paint: {
      'line-color': p.aeroway,
      'line-width': expZoom([11, 2, 14, 8, 17, 30]),
    },
  );

  // ── Buildings ─────────────────────────────────────────────────────────
  add(
    'building',
    'fill',
    sourceLayer: 'building',
    minzoom: 14,
    paint: {
      'fill-color': p.building,
      'fill-outline-color': p.buildingOutline,
      'fill-opacity': zoom([14, 0, 14.6, 1]),
    },
  );
  add(
    'building-3d',
    'fill-extrusion',
    sourceLayer: 'building',
    minzoom: 15,
    layout: {'visibility': 'none'},
    paint: {
      'fill-extrusion-color': p.building3d,
      'fill-extrusion-height': ['coalesce', ['get', 'render_height'], 8],
      'fill-extrusion-base': ['coalesce', ['get', 'render_min_height'], 0],
      'fill-extrusion-opacity': 0.9,
    },
  );

  // ── Roads ─────────────────────────────────────────────────────────────
  add(
    'road-track',
    'line',
    sourceLayer: 'transportation',
    minzoom: 13.5,
    filter: walks(['track', 'path', 'bridleway']),
    layout: {'line-cap': 'round', 'line-join': 'round'},
    paint: {
      'line-color': p.path,
      'line-width': expZoom([13.5, 0.5, 16, 1.3, 18, 3, 21, 12]),
    },
  );
  add(
    'road-walk',
    'line',
    sourceLayer: 'transportation',
    minzoom: 14,
    filter: walks(['pedestrian']),
    layout: {'line-cap': 'round', 'line-join': 'round'},
    paint: {
      'line-color': p.path,
      'line-width': expZoom([14, 0.7, 16, 2.4, 18, 8, 21, 56]),
    },
  );
  add(
    'road-steps',
    'line',
    sourceLayer: 'transportation',
    minzoom: 16.5,
    filter: walks(['steps']),
    paint: {
      'line-color': p.labelMuted,
      'line-opacity': 0.55,
      'line-width': expZoom([16.5, 2, 18, 6, 21, 34]),
      'line-dasharray': ['literal', [0.12, 0.2]],
    },
  );
  final notTunnel = notIn('brunnel', ['tunnel']);
  final roads = <({
    String id,
    List<String> classes,
    Object color,
    List<double> widths,
    double minzoom,
    List<double>? dash,
    String? casing,
  })>[
    (id: 'rail', classes: ['rail', 'transit'], color: p.rail,
        widths: [10, 0.5, 14, 1, 18, 2], minzoom: 10, dash: null, casing: null),
    (id: 'road-service', classes: ['service'], color: p.minor,
        widths: kRoadWidths['road-service']!, minzoom: 14, dash: null, casing: p.casing),
    (id: 'road-minor', classes: ['minor'], color: p.minor,
        widths: kRoadWidths['road-minor']!, minzoom: 12, dash: null,
        casing: p.casing),
    (id: 'road-tertiary', classes: ['tertiary'], color: p.minor,
        widths: kRoadWidths['road-tertiary']!, minzoom: 10, dash: null,
        casing: p.casing),
    (id: 'road-secondary', classes: ['secondary'], color: p.secondary,
        widths: kRoadWidths['road-secondary']!, minzoom: 8, dash: null,
        casing: p.casing),
    (id: 'road-primary', classes: ['primary'], color: p.primary,
        widths: kRoadWidths['road-primary']!, minzoom: 7, dash: null,
        casing: p.casing),
    (id: 'road-trunk', classes: ['trunk'], color: p.trunk,
        widths: kRoadWidths['road-trunk']!, minzoom: 5, dash: null,
        casing: p.motorwayCasing),
    (id: 'road-motorway', classes: ['motorway'], color: p.motorway,
        widths: kRoadWidths['road-motorway']!, minzoom: 4,
        dash: null, casing: p.motorwayCasing),
  ];

  void roadLayer(
    String id,
    List<String> classes,
    Object color,
    List<double> widths,
    double minzoom,
    List<double>? dash,
  ) {
    add(
      id,
      'line',
      sourceLayer: 'transportation',
      minzoom: minzoom,
      filter: ['all', cls(classes), notTunnel],
      layout: {
        'line-cap': dash == null ? 'round' : 'butt',
        'line-join': 'round',
      },
      paint: {
        'line-color': color,
        'line-width': expZoom(widths),
        if (dash != null) 'line-dasharray': ['literal', dash],
      },
    );
  }

  for (final r in roads) {
    final c = r.casing;
    if (c == null) continue;
    final w = [
      for (var i = 0; i < r.widths.length; i++)
        i.isEven ? r.widths[i] : roadCasing(r.widths[i]),
    ];
    roadLayer('${r.id}-casing', r.classes, c, w, r.minzoom, null);
  }
  for (final r in roads) {
    roadLayer(r.id, r.classes, r.color, r.widths, r.minzoom, r.dash);
  }

  // ── Boundaries ────────────────────────────────────────────────────────
  add(
    'boundary-country',
    'line',
    sourceLayer: 'boundary',
    filter: [
      'all',
      ['==', ['get', 'admin_level'], 2],
      ['!=', ['get', 'maritime'], 1],
    ],
    paint: {
      'line-color': p.boundary,
      'line-width': zoom([3, 0.6, 10, 1.6]),
      'line-dasharray': ['literal', [3, 2]],
    },
  );

  // Drawn from small tiles, or from the usual ones while there is no network.
  void near(String id, String part, double minzoom, List<dynamic>? filter,
      Map<String, dynamic> layout, Map<String, dynamic> paint) {
    if (cityFile) {
      add(id, 'symbol',
          sourceLayer: part,
          minzoom: minzoom,
          filter: filter,
          layout: layout,
          paint: paint);
      return;
    }
    add('$id-far', 'symbol',
        sourceLayer: part,
        minzoom: minzoom,
        filter: filter,
        layout: {...layout, 'visibility': 'none'},
        paint: paint);
    add(id, 'symbol',
        source: part == 'housenumber' ? 'homes' : 'near',
        sourceLayer: part,
        minzoom: minzoom,
        filter: filter,
        layout: layout,
        paint: paint);
  }

  // ── Labels: streets ───────────────────────────────────────────────────
  near(
    'house-number',
    'housenumber',
    17,
    null,
    {
      'text-field': ['get', 'housenumber'],
      'text-font': regular,
      'text-size': zoom([17, 10, 19, 12.5]),
      'text-padding': 3,
      'text-max-width': 6,
    },
    {
      'text-color': p.labelMuted,
      'text-halo-color': p.halo,
      'text-halo-width': 1.0,
      'text-opacity': zoom([17, 0, 17.4, 0.9]),
    },
  );
  add(
    'road-label',
    'symbol',
    sourceLayer: 'transportation_name',
    minzoom: 15,
    filter: cls(['primary', 'secondary', 'tertiary', 'minor', 'trunk']),
    layout: {
      'symbol-placement': 'line',
      'text-field': name,
      'text-font': regular,
      'text-size': zoom([15, 10, 18, 12.5]),
      'text-letter-spacing': 0.06,
      if (dark && !plain) 'text-transform': 'uppercase',
      'text-max-angle': 30,
      // Copies double with every zoom and are all worked on, seen or not.
      'symbol-spacing': zoom([16, 320, 17, 400, 18, 600, 19, 900, 20, 1400]),
    },
    paint: {
      'text-color': p.roadLabel,
      'text-halo-color': p.halo,
      'text-halo-width': 1.4,
    },
  );
  add(
    'road-shield',
    'symbol',
    sourceLayer: 'transportation_name',
    minzoom: 8,
    filter: [
      'all',
      cls(['motorway', 'trunk']),
      ['has', 'ref'],
      ['<=', ['length', ['coalesce', ['get', 'ref'], '']], 6],
    ],
    layout: {
      'symbol-placement': 'line',
      'symbol-spacing': 500,
      'text-field': ['get', 'ref'],
      'text-font': bold,
      'text-size': 10,
      'text-rotation-alignment': 'viewport',
      'text-padding': 30,
    },
    paint: {
      'text-color': p.shieldText,
      'text-halo-color': ['match', ['get', 'network'], 'e-road', '#1E8A6E', p.shield],
      'text-halo-width': 3,
    },
  );

  // ── POIs ──────────────────────────────────────────────────────────────
  final chipImage = <dynamic>['match', ['get', 'class']];
  final chipText = <dynamic>['match', ['get', 'class']];
  final seen = <String>{};
  _chipClasses.forEach((chip, classes) {
    final fresh = classes.where(seen.add).toList();
    if (fresh.isEmpty) return;
    chipImage..add(fresh)..add(chip);
    chipText..add(fresh)..add(p.chipText(chip));
  });
  chipImage.add('a-poi');
  chipText.add(p.chipText('a-poi'));

  final visible = [
    'all',
    ['has', 'name'],
    notIn('class', _hiddenClasses),
    notIn('subclass', _hiddenSubclasses),
  ];

  void poi(String id, double minzoom, List<dynamic> filter, {
    dynamic padding = 6,
    dynamic size = kChipIconSize,
    dynamic label,
    String? icon,
    bool close = false,
  }) {
    final layout = {
        'icon-image': icon ?? chipImage,
        'icon-size': size,
        'icon-padding': padding,
        'text-field': label ?? name,
        'text-font': bold,
        'text-size': 12,
        'text-anchor': 'left',
        'text-justify': 'left',
        'text-offset': ['literal', [1.2, 0]],
        'text-max-width': 8,
        'text-line-height': 1.05,
        'text-padding': 2,
        // Close up a chip may do without its name.
        'text-optional': close ? ['step', ['zoom'], false, 18, true] : false,
    };
    final paint = {
        'text-color': chipText,
        'text-halo-color': p.halo,
        'text-halo-width': 1.6,
        'text-halo-blur': 0.3,
    };
    final which = [...visible, filter];
    if (close) {
      near(id, 'poi', minzoom, which, layout, paint);
      return;
    }
    add(id, 'symbol',
        sourceLayer: 'poi',
        minzoom: minzoom,
        filter: which,
        layout: layout,
        paint: paint);
  }

  final notTransit = notIn('class', _transitClasses);
  List<dynamic> tier(List<String> v) => [
    'any',
    isOneOf(['get', 'class'], v),
    isOneOf(['get', 'subclass'], v),
  ];
  List<dynamic> notTier(List<String> v) => ['!', tier(v)];
  // Every place is at least a dot; those with room around grow into chips.
  final loose = zoom([16, 8, 17, 4, 18, 2]);
  final growing = zoom([16, kChipIconSize * 0.82, 18, kChipIconSize]);
  if (!cityFile) {
    add(
      'poi-dots',
      'circle',
      source: 'near',
      sourceLayer: 'poi',
      minzoom: 16,
      filter: [...visible, notTransit],
      paint: {
        'circle-radius': zoom([16, 1.7, 18, 2.5, 20, 3.2]),
        'circle-color': chipText,
        'circle-stroke-color': p.halo,
        'circle-stroke-width': 0.8,
        'circle-opacity': zoom([16, 0, 16.4, 1]),
        'circle-stroke-opacity': zoom([16, 0, 16.4, 0.8]),
      },
    );
  }
  // Stops stay smaller than places.
  const stopSize = kChipIconSize * 0.6;
  poi('poi-stop', 14.5, cls(['bus']),
      padding: 4, size: stopSize, label: ['step', ['zoom'], '', 17, name]);
  poi('poi-tram', 14, [
    'any',
    cls(['tram']),
    ['==', ['get', 'subclass'], 'tram_stop'],
  ], padding: 8, size: stopSize, icon: 'a-tram');
  poi('poi-minor', 17, [
    'all',
    notTransit,
    notTier([..._tier1, ..._tier2, ..._tier3]),
  ], padding: loose, size: growing, close: true);
  poi('poi-regular', 16, [
    'all',
    notTransit,
    notTier([..._tier1, ..._tier2]),
    tier(_tier3),
  ], padding: loose, size: growing, close: true);
  poi('poi-major', 14.5, [
    'all',
    notTransit,
    notTier(_tier1),
    tier(_tier2),
  ], padding: 6);
  poi('poi-landmark', 13.4, [
    'all',
    notTransit,
    tier(_tier1),
  ], padding: 16);
  poi('poi-subway', 14, [
    'all',
    ['==', ['get', 'class'], 'railway'],
    isOneOf(['get', 'subclass'], ['subway', 'halt', 'light_rail']),
  ]);
  poi('poi-station', 12.5, [
    'all',
    ['==', ['get', 'class'], 'railway'],
    ['==', ['get', 'subclass'], 'station'],
  ], padding: 12);
  add(
    'poi-airport',
    'symbol',
    sourceLayer: 'aerodrome_label',
    minzoom: 9,
    filter: cls(['international', 'public', 'regional']),
    layout: {
      'icon-image': 'a-plane',
      'icon-size': kChipIconSize,
      'text-field': name,
      'text-font': bold,
      'text-size': 12,
      'text-anchor': 'left',
      'text-offset': ['literal', [1.2, 0]],
      'text-max-width': 9,
      'text-optional': true,
    },
    paint: {
      'text-color': p.chipText('a-plane'),
      'text-halo-color': p.halo,
      'text-halo-width': 1.6,
    },
  );

  // ── Labels: places ────────────────────────────────────────────────────
  final translit = kTranslitLangs.contains(lang);
  void place(
    String id,
    List<String> classes,
    List<Object> size, {
    double minzoom = 0,
    double? maxzoom,
    bool isBold = true,
    String? color,
    bool upper = false,
  }) {
    final tr = translit && classes.any(kTranslitClasses.contains);
    Map<String, dynamic> layout(Object field) => {
      'text-field': field,
      'text-font': isBold ? bold : regular,
      'text-size': zoom(size),
      'text-max-width': 8,
      if (upper) 'text-transform': 'uppercase',
      if (upper) 'text-letter-spacing': 0.12,
    };
    final paint = {
      'text-color': color ?? p.label,
      'text-halo-color': p.halo,
      'text-halo-width': 1.6,
    };
    add(
      id,
      'symbol',
      sourceLayer: 'place',
      minzoom: minzoom,
      maxzoom: maxzoom,
      filter: tr ? ['all', cls(classes), ['has', 'name:$lang']] : cls(classes),
      layout: layout(name),
      paint: paint,
    );
    if (tr) {
      add(
        '$id-tr',
        'symbol',
        source: kPlaceTrSource,
        minzoom: minzoom,
        maxzoom: maxzoom,
        filter: cls(classes),
        layout: layout(['get', 't']),
        paint: paint,
      );
    }
  }

  place('place-suburb', ['suburb', 'quarter', 'neighbourhood'],
      [12, 10, 16, 12],
      minzoom: 12.5, isBold: false, color: p.labelMuted, upper: true);
  place('place-village', ['village'], [10, 10, 15, 13],
      minzoom: 10, isBold: false, color: p.labelMuted);
  place('place-hamlet', ['hamlet'], [14, 10, 16, 12],
      minzoom: 14, isBold: false, color: p.labelMuted);
  place('place-town', ['town'], [8, 10, 14, 15], minzoom: 8);
  place('place-city', ['city'], [4, 11, 8, 14, 12, 22], minzoom: 4);
  place('place-state', ['state'], [4, 10, 7, 12],
      minzoom: 4.5, maxzoom: 8, isBold: false, color: p.labelMuted,
      upper: true);
  place('place-country', ['country'], [2, 10, 6, 15],
      minzoom: 2, maxzoom: 8, color: p.countryLabel, upper: true);

  List<dynamic> waterSize(double ocean, double sea, double other) => [
    'match',
    ['get', 'class'],
    'ocean',
    ocean,
    'sea',
    sea,
    other,
  ];

  add(
    'water-name',
    'symbol',
    sourceLayer: 'water_name',
    filter: ['==', ['geometry-type'], 'Point'],
    layout: {
      'text-field': name,
      'text-font': ['literal', ['Noto Sans Italic']],
      'text-size': zoom([
        1, waterSize(12, 10, 11),
        5, waterSize(18, 13, 11),
        8, waterSize(18, 15, 11),
        14, waterSize(18, 15, 13),
      ]),
      'text-letter-spacing': 0.15,
      'text-max-width': 6,
    },
    paint: {
      'text-color': p.waterLabel,
      'text-halo-color': p.water,
      'text-halo-width': 1,
    },
  );

  add(
    'water-name-line',
    'symbol',
    sourceLayer: 'water_name',
    filter: ['==', ['geometry-type'], 'LineString'],
    layout: {
      'symbol-placement': 'line',
      'text-field': name,
      'text-font': ['literal', ['Noto Sans Italic']],
      'text-size': 12,
      'text-letter-spacing': 0.1,
    },
    paint: {
      'text-color': p.waterLabel,
      'text-halo-color': p.water,
      'text-halo-width': 1,
    },
  );

  return jsonEncode({
    'version': 8,
    'name': satellite ? 'Navigo Satellite' : dark ? 'Navigo Dark' : 'Navigo Light',
    'glyphs': kCartoGlyphs,
    'sources': {
      if (satellite) ...{
        'sat-far': _satSource(0, 12),
        'sat-near': _satSource(13, 20),
      },
      'openmaptiles': {
        'type': 'vector',
        if (cityFile) ...{
          'tiles': [kCityTiles],
          'minzoom': 0,
          'maxzoom': 16,
        } else
          'url': kCartoTiles,
        'attribution': kCartoAttribution,
      },
      if (!cityFile) 'homes': {
        'type': 'vector',
        'tiles': [kHomeTiles],
        'minzoom': 16,
        'maxzoom': 16,
      },
      if (!cityFile) 'near': {
        'type': 'vector',
        'tiles': [kNearTiles],
        'minzoom': 16,
        'maxzoom': 16,
      },
      if (kTranslitLangs.contains(lang))
        kPlaceTrSource: {
          'type': 'geojson',
          'data': {'type': 'FeatureCollection', 'features': <Object>[]},
        },
    },
    'layers': layers,
  });
}

final Map<String, String> _cache = {};

/// The chip a place class wears on the map.
String chipOf(String cls) {
  for (final e in _chipClasses.entries) {
    if (e.value.contains(cls)) return e.key;
  }
  return 'a-poi';
}

/// The chip a tapped feature wears, stops by their own kind.
String chipOnMap(String cls, String subclass) => switch (subclass) {
      'tram_stop' || 'tram' || 'light_rail' => 'a-tram',
      'subway' => 'a-metro',
      'rail' || 'rer' || 'station' || 'halt' => 'a-train',
      _ => chipOf(cls),
    };

/// The same for a finer class of a place, or null without one of its own.
String? chipNear(String cls) {
  final own = chipOf(cls);
  if (own != 'a-poi') return own;
  final chip = chipOf(const {
        'shop': 'shop',
        'mall': 'mall',
        'supermarket': 'supermarket',
        'charging': 'charging_station',
        'station': 'railway',
        'tram': 'tram',
        'subway': 'railway',
        'post': 'post',
        'sport': 'sports',
        'beauty': 'beauty',
        'worship': 'place_of_worship',
        'attraction': 'attraction',
        'museum': 'museum',
        'doctors': 'doctors',
        'park': 'park',
        'bank': 'bank',
        'bar': 'bar',
        'cafe': 'cafe',
        'restaurant': 'restaurant',
        'school': 'school',
        'hotel': 'hotel',
      }[categoryKey(cls)] ??
      '');
  return chip == 'a-poi' ? null : chip;
}

/// Its label colour there.
String chipColorOf(String chip, {required bool dark, bool plain = false}) =>
    CartoPalette.of(dark: dark, plain: plain).chipText(chip);

/// Whether [input] is one of [values]. A lookup, where `in` compares with
/// each value in turn, for every feature and every layer.
List<dynamic> isOneOf(List<dynamic> input, Iterable<String> values) {
  final v = values.toSet().toList();
  if (v.isEmpty) return ['boolean', false];
  return ['match', input, v, true, false];
}

/// Cached style document for [dark] / [satellite] and [lang].
String cartoStyle({
  required bool dark,
  bool plain = false,
  required String lang,
  bool satellite = false,
}) =>
    _cache['$dark|$plain|$satellite|$lang'] ??= buildCartoStyle(
        dark: dark, plain: plain, lang: lang, satellite: satellite);
