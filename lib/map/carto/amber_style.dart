/// The basemap. Few layers, one per thing the eye tells apart; the looks
/// differ in their colours only.
library;

import 'carto_palette.dart';
import 'carto_style.dart' 
    show
        kPlaceTrSource,
        kRegister,
        kRegisterNumber,
        kRegisterReal,
        kTranslitClasses,
        kTranslitLangs;
import 'place_layers.dart';

const _tiles = 'https://tiles.openfreemap.org/planet';
const _glyphs = 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf';


/// The colours of one look. The document under them is the same for all.
class Look {
  const Look({
    required this.name,
    required this.land,
    required this.town,
    required this.green,
    required this.wood,
    required this.water,
    required this.river,
    required this.shore,
    required this.sand,
    required this.care,
    required this.building,
    required this.edge,
    required this.shade,
    required this.runway,
    required this.casing,
    required this.street,
    this.walk,
    required this.main,
    required this.primary,
    required this.motorway,
    required this.glow,
    required this.rail,
    required this.border,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.waterInk,
    required this.shieldInk,
    required this.halo,
    required this.building3d,
    required this.shield,
  });

  final String name;

  /// Pavements and paths, where the colour of a street would be too loud.
  final String? walk;
  /// The grounds of hospitals.
  final String care;
  final String land, town, green, wood, water, river, shore, sand, building, edge, shade, runway, casing,
      street, main, primary, motorway, glow, rail, border, ink, inkSoft, inkFaint,
      waterInk, shieldInk, halo, building3d, shield;

  /// [a] moved [t] of the way to [b].
  static String blend(String a, String b, double t) {
    final x = int.parse(a.substring(1, 7), radix: 16);
    final y = int.parse(b.substring(1, 7), radix: 16);
    var c = 0;
    for (final shift in [16, 8, 0]) {
      final from = (x >> shift) & 255, to = (y >> shift) & 255;
      c |= (from + (to - from) * t).round() << shift;
    }
    return '#${c.toRadixString(16).padLeft(6, '0')}';
  }

  bool get dark {
    final c = int.parse(land.substring(1, 7), radix: 16);
    return ((c >> 16) & 255) * 0.3 + ((c >> 8) & 255) * 0.59 + (c & 255) * 0.11 < 110;
  }

  /// Low houses lighter, towers deeper; at night the towers warm, as if lit.
  List<Object> get houses => [
        'interpolate', ['linear'], ['coalesce', ['get', 'render_height'], 8],
        5, blend(building3d, dark ? '#000000' : '#FFFFFF', dark ? 0.1 : 0.16),
        25, building3d,
        80, blend(building3d, dark ? '#E8B872' : '#000000', dark ? 0.2 : 0.16),
      ];

  /// The colour of the big roads with [part] of it left over the land.
  String far(double part) {
    final a = int.parse(land.substring(1), radix: 16);
    final b = int.parse(motorway.substring(1), radix: 16);
    var c = 0;
    for (final shift in [16, 8, 0]) {
      final from = (a >> shift) & 255, to = (b >> shift) & 255;
      c |= (from + (to - from) * part).round() << shift;
    }
    return '#${c.toRadixString(16).padLeft(6, '0')}';
  }

  /// Greens lie deeper far off and freshen up close by.
  String get lawn {
    final up = chips.dark ? 14 : 8;
    final v = int.parse(green.substring(1), radix: 16);
    int part(int shift, int more) => (((v >> shift) & 255) + more).clamp(0, 255);
    final c = part(16, up ~/ 2) << 16 | part(8, up) << 8 | part(0, up ~/ 2);
    return '#${c.toRadixString(16).padLeft(6, '0')}';
  }

  /// The tones of the chips that go with it.
  CartoPalette get chips => switch (name) {
        'amber' => CartoPalette.ember,
        'day' => CartoPalette.day,
        'white' => CartoPalette.white,
        'black' => CartoPalette.black,
        _ => CartoPalette.night,
      };

  static const amber = Look(
    name: 'amber',
    land: '#1A1A1D',
    town: '#1F1F23',
    green: '#1C2820',
    wood: '#19241D',
    water: '#0C2229',
    river: '#123039',
    shore: '#1C3C45',
    sand: '#2A2620',
    care: '#33222A',
    building: '#26262B',
    edge: '#36363D',
    shade: '#141417',
    runway: '#2C2C32',
    casing: '#131316',
    street: '#3B3A3E',
    main: '#57534F',
    primary: '#7A7064',
    motorway: '#D69A4C',
    glow: '#E0A050',
    rail: '#3A3A40',
    border: '#6E675E',
    ink: '#F2EADC',
    inkSoft: '#B8AFA2',
    inkFaint: '#8F887E',
    waterInk: '#6FA3AE',
    shieldInk: '#1A1206',
    halo: '#141416',
    building3d: '#2E2E34',
    shield: '#D69A4C',
  );

  static const night = Look(
    name: 'night',
    land: '#304054',
    town: '#33455C',
    green: '#1C6058',
    wood: '#0A5E58',
    water: '#1C3280',
    river: '#24408F',
    shore: '#3A5AA6',
    sand: '#3B4656',
    care: '#4B4460',
    building: '#3B4964',
    edge: '#4F6188',
    shade: '#263448',
    runway: '#3A4558',
    casing: '#29374A',
    street: '#4A5673',
    main: '#5C6A88',
    primary: '#6E7D9C',
    motorway: '#A4AED0',
    glow: '#A4AED0',
    rail: '#4A5570',
    border: '#6F8B84',
    ink: '#E8EBF0',
    inkSoft: '#B4BDCC',
    inkFaint: '#8E9AAD',
    waterInk: '#8FAEEA',
    shieldInk: '#FFFFFF',
    halo: '#1B2433',
    building3d: '#48597A',
    shield: '#C8423B',
  );

  static const day = Look(
    name: 'day',
    land: '#F6F4EF',
    town: '#F1EEE8',
    green: '#CBE5B8',
    wood: '#B4DAA0',
    water: '#97CBEE',
    river: '#97CBEE',
    shore: '#CBE1E6',
    sand: '#F3E8CC',
    care: '#FAE3E3',
    building: '#EAE6DE',
    edge: '#D3CCC0',
    shade: '#DAD4C9',
    runway: '#E2DEE6',
    casing: '#D9D3C8',
    street: '#FFFFFF',
    walk: '#F6F2EA',
    main: '#FFFFFF',
    primary: '#FFEDB8',
    motorway: '#F6B84A',
    glow: '#F6B84A',
    rail: '#BFB9B0',
    border: '#B09CAC',
    ink: '#2F2C28',
    inkSoft: '#67625A',
    inkFaint: '#8E877C',
    waterInk: '#2F76A8',
    shieldInk: '#FFFFFF',
    halo: '#FFFFFF',
    building3d: '#E4DFD6',
    shield: '#D9822B',
  );

  static const white = Look(
    name: 'white',
    land: '#F9FAFB',
    town: '#F4F5F8',
    green: '#CFF1DC',
    wood: '#B4E8CB',
    water: '#97DCF0',
    river: '#97DCF0',
    shore: '#D2EFF6',
    sand: '#F7F1E2',
    care: '#FCE6E9',
    building: '#E9ECF2',
    edge: '#D3D9E4',
    shade: '#DDE2EA',
    runway: '#E2E8F0',
    casing: '#FFFFFF',
    street: '#D9E1EA',
    walk: '#E6ECF2',
    main: '#C6D3E1',
    primary: '#AFC2D8',
    motorway: '#7F9FC8',
    glow: '#7F9FC8',
    rail: '#C5CED8',
    border: '#8E9BA8',
    ink: '#24282F',
    inkSoft: '#56626F',
    inkFaint: '#8693A1',
    waterInk: '#1C7F9E',
    shieldInk: '#FFFFFF',
    halo: '#FFFFFF',
    building3d: '#E0E4EC',
    shield: '#4F77A6',
  );

  static const black = Look(
    name: 'black',
    land: '#121B2C',
    town: '#162034',
    green: '#113A40',
    wood: '#0D4146',
    water: '#040B1E',
    river: '#0A1A3C',
    shore: '#16335E',
    sand: '#26304A',
    care: '#2C2440',
    building: '#1B2A48',
    edge: '#2A4470',
    shade: '#0C1322',
    runway: '#22304A',
    casing: '#0C1424',
    street: '#2C4060',
    walk: '#22334F',
    main: '#3B587D',
    primary: '#4D719E',
    motorway: '#78A9E0',
    glow: '#78A9E0',
    rail: '#30405A',
    border: '#6D7B98',
    ink: '#E3EBF7',
    inkSoft: '#A6B4C8',
    inkFaint: '#7D8DA5',
    waterInk: '#6F9BE8',
    shieldInk: '#081226',
    halo: '#0B1220',
    building3d: '#243A63',
    shield: '#78A9E0',
  );
}

/// The look being put together.
Look _k = Look.amber;

List<Object> _z(List<num> stops, {double base = 1.4}) => [
      'interpolate',
      ['exponential', base],
      ['zoom'],
      ...stops,
    ];

List<Object> _is(String key, List<String> any) => [
      'match',
      ['get', key],
      any,
      true,
      false,
    ];

const _solid = ['!=', ['get', 'brunnel'], 'tunnel'];

/// Footpaths and tracks through green, drawn dashed.
const _trail = [
  'any',
  ['==', ['get', 'class'], 'track'],
  [
    'all',
    ['==', ['get', 'class'], 'path'],
    ['match', ['get', 'subclass'], ['path', 'footway', 'bridleway'], true, false],
  ],
];

/// The document for the map; [lang] picks the names.
Map<String, Object?> amberStyle({required String lang, Look look = Look.amber}) {
  _k = look;
  return _document(lang);
}

Map<String, Object?> _document(String lang) => {
      'version': 8,
      'name': _k.name,
      'glyphs': _glyphs,
      'transition': {'duration': 0, 'delay': 0},
      // Seen only past 60 degrees of tilt: the sky and the haze at the horizon.
      'sky': {
        'sky-color': _k.chips.dark ? '#0A1322' : '#9FC9EF',
        'horizon-color': _k.chips.dark ? '#22324A' : '#E4EEF7',
        'sky-horizon-blend': 0.7,
        'fog-color': _k.land,
        'fog-ground-blend': 0.55,
        'horizon-fog-blend': 0.75,
        'atmosphere-blend': 0,
      },
      'sources': {
        'openmaptiles': {'type': 'vector', 'url': _tiles},
        'register': kRegister,
        if (kTranslitLangs.contains(lang)) kPlaceTrSource: {'type': 'geojson'},
      },
      'layers': [
        {
          'id': 'land',
          'type': 'background',
          'paint': {'background-color': _k.land},
        },
        _fill('built', 'landuse', _k.town,
            filter: _is('class', ['residential', 'suburb', 'neighbourhood', 'commercial', 'retail', 'industrial'])),
        _fill('care', 'landuse', _k.care, filter: _is('class', ['hospital']), minzoom: 11),
        _fill('wood', 'landcover', _k.wood, filter: _is('class', ['wood'])),
        {
          ..._fill('grass', 'landcover', _k.green,
              filter: _is('class', ['grass', 'farmland', 'wetland']), minzoom: 9),
          'paint': {
            'fill-color': ['interpolate', ['linear'], ['zoom'], 11, _k.green, 15, _k.lawn],
            'fill-antialias': false,
          },
        },
        _fill('sand', 'landcover', _k.sand, filter: _is('class', ['sand']), minzoom: 9),
        _fill('park', 'park', _k.green,
            filter: _is('class', ['national_park', 'nature_reserve']), minzoom: 9),
        _fill('garden', 'landuse', _k.green,
            filter: _is('class', ['cemetery', 'pitch', 'stadium', 'playground', 'zoo']), minzoom: 12),
        _line('river', 'waterway', _k.river, _z([8, 0.6, 14, 2.4, 18, 14]),
            filter: _solid, minzoom: 8),
        // The land pales towards the water; only the half ashore is seen.
        {
          ..._line('shore', 'water', _k.shore, _z([11, 3, 14, 9, 18, 30], base: 1.2),
              // Around a fountain it would be a star.
              filter: ['all', _solid, _is('class', ['river', 'ocean'])],
              minzoom: 11),
          'paint': {
            'line-color': _k.shore,
            'line-width': _z([11, 3, 14, 9, 18, 30], base: 1.2),
            'line-blur': _z([11, 2, 14, 6, 18, 20], base: 1.2),
            'line-opacity': 0.8,
          },
        },
        _fill('water', 'water', _k.water, filter: _solid),
        _line('runway', 'aeroway', _k.runway, _z([10, 0.8, 14, 14, 17, 90]),
            filter: _is('class', ['runway', 'taxiway']), minzoom: 10),
        {
          ..._fill('building-shade', 'building', _k.shade, minzoom: 15.5),
          'paint': {
            'fill-color': _k.shade,
            'fill-antialias': false,
            'fill-translate': [1.6, 2.2],
          },
        },
        {
          ..._fill('building', 'building', _k.building, minzoom: 14),
          'paint': {
            'fill-color': _k.building,
            'fill-outline-color': _k.edge,
            'fill-opacity': _z([14, 0, 15, 1], base: 1),
          },
        },
        _line('rail', 'transportation', _k.rail, _z([11, 0.6, 15, 1.4, 18, 3]),
            filter: ['all', _solid, _is('class', ['rail', 'transit'])], minzoom: 11),
        _line('path', 'transportation', _k.walk ?? _k.street, _z([15, 0.8, 18, 4, 20, 9]),
            filter: ['all', _solid, _is('class', ['path', 'track']), ['!', _trail]], minzoom: 15),
        _line('path-trail', 'transportation', _k.walk ?? _k.street, _z([15, 0.8, 18, 2.6, 20, 5]),
            filter: ['all', _solid, _trail], minzoom: 15, dash: const [1.6, 1.4]),
        _line('tunnel', 'transportation', _k.main, _z([11, 0.8, 14, 2.4, 18, 16]),
            filter: ['all', ['!', _solid], _is('class', ['motorway', 'trunk', 'primary', 'secondary', 'tertiary'])],
            minzoom: 11, opacity: 0.35),
        {
          'id': 'bridge-shade',
          'type': 'line',
          'source': 'openmaptiles',
          'source-layer': 'transportation',
          'minzoom': 14,
          'filter': ['all', ['==', ['get', 'brunnel'], 'bridge'],
            _is('class', ['motorway', 'trunk', 'primary', 'secondary', 'tertiary', 'minor'])],
          'layout': {'visibility': 'none', 'line-cap': 'butt', 'line-join': 'round'},
          'paint': {
            'line-color': '#000000',
            'line-opacity': _k.dark ? 0.45 : 0.3,
            'line-width': _z([14, 6, 16, 14, 18, 40, 20, 110]),
            'line-blur': _z([14, 3, 18, 12]),
            'line-translate': [0, 8],
            'line-translate-anchor': 'viewport',
          },
        },
        _road('street-edge', _k.casing, ['minor', 'service'], _z([14, 3, 16, 8, 18, 22, 20, 64]), minzoom: 14),
        _road('street', _k.street, ['minor', 'service'], _z([12, 0.5, 14, 1.8, 16, 6, 18, 18, 20, 58])),
        _road('main-edge', _k.casing, ['secondary', 'tertiary'], _z([12, 2.4, 14, 5, 16, 11, 18, 30, 20, 82]),
            minzoom: 12),
        _road('main', _k.main, ['secondary', 'tertiary'], _z([9, 0.5, 12, 1.4, 14, 3.4, 16, 8.5, 18, 26, 20, 76])),
        _road('primary-edge', _k.casing, ['primary'], _z([11, 2.6, 14, 6.4, 16, 13, 18, 34, 20, 90]), minzoom: 11),
        _road('primary', _k.primary, ['primary'], _z([7, 0.6, 11, 1.6, 14, 4.6, 16, 10.5, 18, 30, 20, 84])),
        {
          ..._road('glow', _k.glow, ['motorway', 'trunk'], _z([5, 3, 10, 9, 13, 16]), minzoom: 8),
          'maxzoom': 13,
          'paint': {
            'line-color': _k.glow,
            'line-width': _z([5, 3, 10, 9, 13, 16]),
            'line-blur': _z([5, 3, 10, 8, 13, 14]),
            'line-opacity': _z([8, 0, 10, 0.2, 12, 0.16, 13, 0], base: 1),
          },
        },
        _road('motorway-edge', _k.casing, ['motorway', 'trunk'],
            _z([9, 2.6, 12, 4.6, 14, 7.6, 16, 15, 18, 38, 20, 96]), minzoom: 9),
        // Far off the roads are a hint; a country is not a web.
        for (final (id, of, from) in [('trunk', 'trunk', 7.0), ('motorway', 'motorway', 5.0)])
          {
            ..._road(id, _k.motorway, [of], 1, minzoom: from),
            'paint': {
              'line-color': [
                'interpolate', ['linear'], ['zoom'],
                from, _k.far(of == 'trunk' ? 0.12 : 0.22),
                7.5, _k.far(of == 'trunk' ? 0.2 : 0.42),
                9.5, _k.far(0.8), 10.5, _k.motorway, //
              ],
              'line-width': _z([5, 0.6, 9, 1.3, 12, 2.8, 14, 5.4, 16, 12, 18, 33, 20, 88]),
            },
          },
        {
          'id': 'building-3d',
          'type': 'fill-extrusion',
          'source': 'openmaptiles',
          'source-layer': 'building',
          'minzoom': 15,
          'layout': {'visibility': 'none'},
          'paint': {
            'fill-extrusion-color': _k.houses,
            'fill-extrusion-height': ['coalesce', ['get', 'render_height'], 8],
            'fill-extrusion-base': ['coalesce', ['get', 'render_min_height'], 0],
            'fill-extrusion-opacity': 0.9,
          },
        },
        {
          ..._line('border', 'boundary', _k.border, _z([1, 0.6, 6, 1.2, 12, 2]),
              filter: ['all', ['==', ['get', 'admin_level'], 2], ['!=', ['get', 'maritime'], 1]]),
        },
        _text('house-number', 'housenumber', ['get', 'housenumber'], _k.inkFaint, _z([17, 10, 19, 13], base: 1),
            minzoom: 17, more: {'text-padding': 3}),
        {
          ..._text('house-more', 'adresses', kRegisterNumber, _k.inkFaint, _z([17, 10, 19, 13], base: 1),
              filter: kRegisterReal, minzoom: 17, more: {'text-padding': 3}),
          'source': 'register',
        },
        _text('road-label', 'transportation_name', _local(lang), _k.inkSoft, _z([15, 10.5, 18, 14], base: 1),
            filter: _is('class', ['minor', 'service', 'path', 'track']), minzoom: 15, more: _along),
        _text('main-label', 'transportation_name', _local(lang), _k.ink, _z([13, 10.5, 16, 12.5, 18, 15], base: 1),
            filter: _is('class', ['trunk', 'primary', 'secondary', 'tertiary']), minzoom: 13, more: _along),
        _text('water-line', 'water_name', _local(lang), _k.waterInk, _z([10, 11, 16, 15], base: 1),
            filter: ['==', ['geometry-type'], 'LineString'],
            italic: true,
            more: {'symbol-placement': 'line', 'symbol-spacing': 500, 'text-letter-spacing': 0.12}),
        _text('water-name', 'water_name', _local(lang), _k.waterInk, _z([1, 11, 6, 14, 14, 14], base: 1),
            filter: [
              'all',
              ['==', ['geometry-type'], 'Point'],
              _is('class', ['ocean', 'sea', 'lake', 'bay', 'strait']),
            ],
            italic: true,
            more: {'text-letter-spacing': 0.12, 'text-max-width': 6, 'text-padding': 10}),
        {
          ..._text('road-shield', 'transportation_name', ['get', 'ref'], _k.shieldInk, 10.5,
              filter: [
                'all',
                _is('class', ['motorway', 'trunk']),
                ['has', 'ref'],
                ['<=', ['length', ['coalesce', ['get', 'ref'], '']], 6],
              ],
              minzoom: 8,
              bold: true,
              more: {
                'symbol-placement': 'line',
                'symbol-spacing': 520,
                'text-rotation-alignment': 'viewport',
                'text-padding': 30,
              }),
          'paint': {
            'text-color': _k.shieldInk,
            'text-halo-color': _k.shield,
            'text-halo-width': 3,
          },
        },
        ...placeLayers(name: _local(lang), palette: _k.chips),
        _airport(lang),
        ..._name('place-village', ['village', 'hamlet'], lang, _z([11, 11, 16, 14], base: 1), minzoom: 11, soft: true),
        ..._name('place-suburb', ['suburb', 'quarter'], lang, _z([12, 11, 16, 14], base: 1), minzoom: 12, soft: true),
        ..._name('place-town', ['town'], lang, _z([8, 11, 14, 16], base: 1), minzoom: 8),
        ..._name('place-city', ['city'], lang, _z([4, 11, 8, 15, 12, 22], base: 1), minzoom: 4, maxzoom: 14, bold: true),
        ..._name('place-country', ['country'], lang, _z([1.5, 11, 6, 17], base: 1), maxzoom: 7, bold: true),
      ],
    };

Map<String, Object> _fill(String id, String of, String color,
        {Object? filter, double? minzoom}) =>
    {
      'id': id,
      'type': 'fill',
      'source': 'openmaptiles',
      'source-layer': of,
      'filter': ?filter,
      'minzoom': ?minzoom,
      'paint': {'fill-color': color, 'fill-antialias': false},
    };

Map<String, Object> _line(String id, String of, String color, Object width,
        {Object? filter, double? minzoom, double? opacity, List<double>? dash}) =>
    {
      'id': id,
      'type': 'line',
      'source': 'openmaptiles',
      'source-layer': of,
      'filter': ?filter,
      'minzoom': ?minzoom,
      'layout': {'line-cap': dash == null ? 'round' : 'butt', 'line-join': 'round'},
      'paint': {
        'line-color': color,
        'line-width': width,
        'line-opacity': ?opacity,
        if (dash != null) 'line-dasharray': ['literal', dash],
      },
    };

Map<String, Object> _road(String id, String color, List<String> classes, Object width,
        {double? minzoom}) =>
    _line(id, 'transportation', color, width,
        filter: ['all', _solid, _is('class', classes)],
        minzoom: minzoom ?? const {'street': 12.0, 'main': 9.0, 'primary': 7.0}[id] ?? 5);

/// Names follow their street; copies are far apart, as every one costs.
const _along = <String, Object>{
  'symbol-placement': 'line',
  'symbol-spacing': 420,
  'text-letter-spacing': 0.03,
  'text-max-angle': 30,
};

List<Object> _local(String lang) => [
      'coalesce',
      ['get', 'name:$lang'],
      ['get', 'name'],
    ];

Map<String, Object> _text(String id, String of, Object field, String color, Object size,
        {Object? filter,
        double? minzoom,
        bool bold = false,
        bool italic = false,
        Map<String, Object> more = const {}}) =>
    {
      'id': id,
      'type': 'symbol',
      'source': 'openmaptiles',
      'source-layer': of,
      'filter': ?filter,
      'minzoom': ?minzoom,
      'layout': {
        'text-field': field,
        'text-font': ['literal', ['Noto Sans ${bold ? 'Bold' : italic ? 'Italic' : 'Regular'}']],
        'text-size': size,
        ...more,
      },
      'paint': {
        'text-color': color,
        'text-halo-color': of == 'water_name' ? _k.water : _k.halo,
        'text-halo-width': 1.3,
      },
    };

Map<String, Object> _airport(String lang) => {
      'id': 'poi-airport',
      'type': 'symbol',
      'source': 'openmaptiles',
      'source-layer': 'aerodrome_label',
      'minzoom': 9,
      'filter': _is('class', ['international', 'public', 'regional']),
      'layout': {
        'icon-image': 'a-plane',
        'icon-size': 1,
        'text-field': _local(lang),
        'text-font': ['literal', ['Noto Sans Bold']],
        'text-size': 12,
        'text-anchor': 'left',
        'text-offset': ['literal', [1.2, 0]],
        'text-max-width': 9,
        'text-optional': true,
      },
      'paint': {
        'icon-color': _k.chips.chipDisc('a-plane'),
        'icon-halo-color': _k.chips.rim,
        'icon-halo-width': 1.3,
        'text-color': _k.chips.chipText('a-plane'),
        'text-halo-color': _k.halo,
        'text-halo-width': 1.5,
      },
    };

/// Names of places, and beside them those spelt out for readers of [lang].
List<Map<String, Object>> _name(String id, List<String> classes, String lang, Object size,
    {double? minzoom, double? maxzoom, bool bold = false, bool soft = false}) {
  final spelt = kTranslitLangs.contains(lang) && classes.any(kTranslitClasses.contains);
  Map<String, Object> layer(String id, Object field, Object filter, {bool ours = false}) => {
        'id': id,
        'type': 'symbol',
        'source': ours ? kPlaceTrSource : 'openmaptiles',
        if (!ours) 'source-layer': 'place',
        'filter': filter,
        'minzoom': ?minzoom,
        'maxzoom': ?maxzoom,
        'layout': {
          'text-field': field,
          'text-font': ['literal', [bold ? 'Noto Sans Bold' : 'Noto Sans Regular']],
          'text-size': size,
          'text-max-width': 8,
          'text-padding': 8,
          'symbol-sort-key': ['coalesce', ['get', 'rank'], 99],
        },
        'paint': {
          'text-color': soft ? _k.inkSoft : _k.ink,
          'text-halo-color': _k.halo,
          'text-halo-width': 1.4,
        },
      };
  final own = _is('class', classes);
  return [
    layer(id, _local(lang), spelt ? ['all', own, ['has', 'name:$lang']] : own),
    if (spelt) layer('$id-tr', ['get', 't'], own, ours: true),
  ];
}

/// Streets close up, as drawn above: width in points after each zoom.
const Map<String, List<double>> kAmberWide = {
  'service': [16, 6, 17, 11, 18, 18, 20, 58, 21, 58],
  'minor': [16, 6, 17, 11, 18, 18, 20, 58, 21, 58],
  'tertiary': [16, 8.5, 17, 15.8, 18, 26, 20, 76, 21, 76],
  'secondary': [16, 8.5, 17, 15.8, 18, 26, 20, 76, 21, 76],
  'primary': [16, 10.5, 17, 18.6, 18, 30, 20, 84, 21, 84],
  'trunk': [16, 12, 17, 20.8, 18, 33, 20, 88, 21, 88],
  'motorway': [16, 12, 17, 20.8, 18, 33, 20, 88, 21, 88],
};
