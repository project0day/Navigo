/// Places as chips: which ones show at which zoom, and in what colours.
library;

import '../../places/place_text.dart' show categoryKey;
import 'carto_palette.dart';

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
  'a-hospital': ['hospital'],
  'a-health': ['clinic', 'doctors'],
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
  'a-bus': ['bus'],
  'a-tram': ['tram'],
  'a-train': ['railway'],
  'a-ferry': ['ferry_terminal', 'harbor'],
};

List<Object> _z(List<Object> stops) => [
      'interpolate',
      ['linear'],
      ['zoom'],
      ...stops,
    ];

/// Whether [input] is one of [values]. A lookup, where `in` compares with
/// each value in turn, for every feature and every layer.
List<Object> isOneOf(List<Object> input, Iterable<String> values) {
  final v = values.toSet().toList();
  if (v.isEmpty) return ['boolean', false];
  return ['match', input, v, true, false];
}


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
        'bikes': 'bicycle_rental',
        'scooters': 'bicycle_rental',
        'carshare': 'car_rental',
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

/// The place layers, the least important first.
/// Small things in parks and squares, drawn as small icons without names.
List<Map<String, Object>> smallLayers(CartoPalette palette) {
  const kinds = {
    'playground': 's-play',
    'drinking_water': 's-water',
    'bicycle_parking': 's-bike',
    'swimming_pool': 's-pool',
    'toilets': 's-wc',
    'monument': 's-monument',
    'cemetery': 's-grave',
  };
  final cls = ['get', 'class'], sub = ['get', 'subclass'];
  final sport = ['match', sub, 'soccer', 's-soccer', 'tennis', 's-tennis', 'basketball', 's-basket', 's-sport'];
  final icon = [
    'match', cls,
    for (final e in kinds.entries) ...[e.key, e.value],
    'pitch', sport,
    ['match', sub, for (final e in kinds.entries) ...[e.key, e.value], 'pitch', sport, ''],
  ];
  final all = [...kinds.keys, 'pitch'];
  String tint(String chip) => palette.chipText(chip);
  return [
    {
      'id': 'poi-small',
      'type': 'symbol',
      'source': 'openmaptiles',
      'source-layer': 'poi',
      'minzoom': 16,
      'filter': [
        'all',
        ['any', isOneOf(cls, all), isOneOf(sub, all)],
        // Pools without a name are mostly private ones in gardens.
        [
          'case',
          ['any', isOneOf(cls, ['swimming_pool']), isOneOf(sub, ['swimming_pool'])],
          ['has', 'name'],
          ['any', ['!', ['has', 'name']], isOneOf(cls, _hiddenClasses), isOneOf(sub, _hiddenSubclasses)],
        ],
      ],
      'layout': {
        'icon-image': icon,
        'icon-size': _z([16, 0.8, 18, 1.0, 20, 1.15]),
        'icon-padding': 1,
      },
      'paint': {
        'icon-color': [
          'match', icon,
          ['s-water', 's-pool'], tint('a-ferry'),
          ['s-bike', 's-wc'], tint('a-toilets'),
          ['s-monument'], tint('a-star'),
          ['s-grave'], tint('a-info'),
          tint('a-park'),
        ],
        'icon-halo-color': palette.rim,
        'icon-halo-width': 1.8,
        'icon-opacity': _z([16, 0, 16.3, 1]),
      },
    },
  ];
}

List<Map<String, Object>> placeLayers({required Object name, required CartoPalette palette}) {
  final image = <Object>['match', ['get', 'class']];
  final ink = <Object>['match', ['get', 'class']];
  final disc = <Object>['match', ['get', 'class']];
  final seen = <String>{};
  _chipClasses.forEach((chip, all) {
    final classes = all.where(seen.add).toList();
    if (classes.isEmpty) return;
    image..add(classes)..add(chip);
    ink..add(classes)..add(palette.chipText(chip));
    disc..add(classes)..add(palette.chipDisc(chip));
  });
  image.add('a-poi');
  ink.add(palette.chipText('a-poi'));
  disc.add(palette.chipDisc('a-poi'));

  List<Object> among(String key, List<String> v) => isOneOf(['get', key], v);
  List<Object> no(Object f) => ['!', f];
  List<Object> tier(List<String> v) => ['any', among('class', v), among('subclass', v)];
  final shown = [
    ['has', 'name'],
    no(among('class', _hiddenClasses)),
    no(among('subclass', _hiddenSubclasses)),
  ];
  final place = no(among('class', ['bus', 'tram', 'railway', 'ferry_terminal']));

  Map<String, Object> chips(String id, double from, List<Object> which,
          {Object padding = 6, Object size = 1, Object? label, Object? icon, bool close = false}) =>
      {
        'id': id,
        'type': 'symbol',
        'source': 'openmaptiles',
        'source-layer': 'poi',
        'minzoom': from,
        'filter': ['all', ...shown, ...which],
        'layout': {
          'icon-image': icon ?? image,
          'icon-size': size,
          'icon-padding': padding,
          'text-field': label ?? name,
          'text-font': ['literal', ['Noto Sans Bold']],
          'text-size': 12,
          'text-anchor': 'left',
          'text-justify': 'left',
          'text-offset': ['literal', [1.2, 0]],
          'text-max-width': 8,
          'text-line-height': 1.05,
          'text-padding': 2,
          'text-optional': close ? ['step', ['zoom'], false, 18, true] : false,
          'symbol-sort-key': ['coalesce', ['get', 'rank'], 999],
        },
        'paint': {
          'icon-color': disc,
          'icon-halo-color': palette.rim,
          'icon-halo-width': 1.3,
          'text-color': ink,
          'text-halo-color': palette.halo,
          'text-halo-width': 1.5,
        },
      };

  final loose = _z([16, 8, 17, 4, 18, 2]);
  final growing = _z([16, 0.82, 18, 1]);
  return [
    ...smallLayers(palette),
    // Every place is at least a dot; those with room grow into chips.
    {
      'id': 'poi-dots',
      'type': 'circle',
      'source': 'openmaptiles',
      'source-layer': 'poi',
      'minzoom': 16,
      'filter': ['all', ...shown, place],
      'paint': {
        'circle-radius': _z([16, 1.7, 18, 2.5, 20, 3.2]),
        'circle-color': ink,
        'circle-stroke-color': palette.halo,
        'circle-stroke-width': 0.8,
        'circle-opacity': _z([16, 0, 16.4, 1]),
        'circle-stroke-opacity': _z([16, 0, 16.4, 0.8]),
      },
    },
    chips('poi-stop', 15, [among('class', ['bus']), no(among('subclass', ['tram_stop']))],
        padding: 4, size: 0.62, label: ['step', ['zoom'], '', 17, name]),
    chips('poi-tram', 14.5, [
      ['any', among('class', ['tram']), among('subclass', ['tram_stop'])],
    ], padding: 8, size: 0.62, icon: 'a-tram'),
    chips('poi-minor', 17, [place, no(tier([..._tier1, ..._tier2, ..._tier3]))],
        padding: loose, size: growing, close: true),
    chips('poi-regular', 16, [place, no(tier([..._tier1, ..._tier2])), tier(_tier3)],
        padding: loose, size: growing, close: true),
    chips('poi-major', 14.5, [place, no(tier(_tier1)), tier(_tier2)]),
    chips('poi-landmark', 13.4, [place, tier(_tier1)], padding: 16),
    chips('poi-subway', 14, [
      among('class', ['railway']),
      among('subclass', ['subway', 'halt', 'light_rail']),
    ], icon: ['match', ['get', 'subclass'], 'subway', 'a-metro', 'a-train']),
    chips('poi-station', 12.5, [
      among('class', ['railway']),
      among('subclass', ['station']),
    ], padding: 12),
  ];
}
