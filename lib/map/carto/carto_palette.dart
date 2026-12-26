/// Colors of the Onyx (night) and Atlas (day) cartography and of the POI
/// chip categories. Values are '#RRGGBB' strings or MapLibre expressions.
library;

/// Category tone: chip fill and label text, for day and night.
class ChipTone {
  const ChipTone(this.badgeDay, this.badgeNight, this.textDay, this.textNight);

  final String badgeDay, badgeNight, textDay, textNight;
}

const ChipTone _food = ChipTone('F28C2B', 'F09A5B', 'D2701A', 'F7A86A');
const ChipTone _shop = ChipTone('E6A700', 'E8C86E', 'B07F00', 'F6DF73');
const ChipTone _lodging = ChipTone('9C5FE3', 'A981E6', '8448D2', 'BB97F5');
const ChipTone _culture = ChipTone('E2509F', 'E681C6', 'C83A8A', 'F08ED6');
const ChipTone _nature = ChipTone('44B05A', '6ACB7B', '2D8A44', '7DE08C');
const ChipTone _health = ChipTone('EE4F5C', 'F07580', 'D03543', 'FF8C95');
const ChipTone _transport = ChipTone('2F86EB', '5DA8F6', '1E6FD0', '7DBBFF');
const ChipTone _car = ChipTone('5B7BD9', '7A95E8', '4A67C2', '9AB0F5');
const ChipTone _education = ChipTone('A9784C', 'C49A72', '8A5D35', 'D9B38D');
const ChipTone _service = ChipTone('7D8798', '98A3B5', '5F6878', 'B4BDCC');
const ChipTone _worship = ChipTone('8A8C99', 'A2A4B2', '6B6D7A', 'BDBFCC');

const Map<String, ChipTone> kChipTones = {
  'a-food': _food,
  'a-cafe': _food,
  'a-bar': _food,
  'a-shop': _shop,
  'a-health': _health,
  'a-bank': _service,
  'a-post': _service,
  'a-civic': _service,
  'a-office': _service,
  'a-info': _service,
  'a-poi': _service,
  'a-school': _education,
  'a-book': _education,
  'a-star': _culture,
  'a-hotel': _lodging,
  'a-parking': _car,
  'a-fuel': _car,
  'a-worship': _worship,
  'a-sport': _nature,
  'a-camp': _nature,
  'a-park': _nature,
  'a-bus': _transport,
  'a-train': _transport,
  'a-plane': _transport,
  'a-ferry': _transport,
};

ChipTone chipTone(String chip) => kChipTones[chip] ?? _service;

List<dynamic> _z(List<Object> stops) => [
  'interpolate',
  ['linear'],
  ['zoom'],
  ...stops,
];

class CartoPalette {
  const CartoPalette._({
    required this.dark,
    required this.land,
    required this.wood,
    required this.grass,
    required this.park,
    required this.sand,
    required this.water,
    required this.aeroway,
    required this.building,
    required this.buildingOutline,
    required this.building3d,
    required this.path,
    required this.rail,
    required this.minor,
    required this.secondary,
    required this.primary,
    required this.trunk,
    required this.motorway,
    required this.casing,
    required this.motorwayCasing,
    required this.boundary,
    required this.label,
    required this.labelMuted,
    required this.halo,
    required this.roadLabel,
    required this.countryLabel,
    required this.waterLabel,
    required this.shield,
    required this.shieldText,
    required this.zonesLow,
    required this.zonesHigh,
  });

  final bool dark;
  final Object land, wood, grass, park, sand, water, aeroway;
  final String building, buildingOutline, building3d;
  final Object path, rail, minor, secondary, primary, trunk, motorway;

  /// Road casing (null: no casing pass).
  final String? casing, motorwayCasing;
  final String boundary, label, labelMuted, halo, roadLabel;
  final String countryLabel, waterLabel, shield, shieldText;

  /// Landuse zone colors at city (z12) and street (z17) zoom.
  final Map<String, String> zonesLow, zonesHigh;

  String chipText(String chip) {
    final t = chipTone(chip);
    return '#${dark ? t.textNight : t.textDay}';
  }

  /// Landuse fill by class.
  List<dynamic> landuse({required bool highZoom}) {
    final z = highZoom ? zonesHigh : zonesLow;
    return [
      'match',
      ['get', 'class'],
      ['residential', 'suburb', 'quarter', 'neighbourhood'],
      z['residential'],
      ['commercial', 'retail'],
      z['commercial'],
      ['industrial', 'railway', 'military'],
      z['industrial'],
      ['hospital'],
      z['hospital'],
      ['school', 'college', 'university'],
      z['education'],
      ['cemetery'],
      z['cemetery'],
      ['stadium', 'pitch'],
      z['sport'],
      z['residential'],
    ];
  }

  static final CartoPalette night = CartoPalette._(
    dark: true,
    land: _z([5, '#2F5A5A', 9, '#304054', 17, '#324258']),
    wood: _z([5, '#2F6E5E', 10, '#0A5E58', 14, '#005C58']),
    grass: _z([8, '#306454', 12, '#1C6058', 15, '#1C6058']),
    park: '#005C58',
    sand: '#3B4656',
    water: '#1C3280',
    aeroway: '#3A4558',
    building: '#3F4D6E',
    buildingOutline: '#4A5B7D',
    building3d: '#48597A',
    path: '#56607A',
    rail: '#4A5570',
    minor: _z([12, '#4A5470', 17, '#2E343F']),
    secondary: _z([10, '#55617D', 17, '#374B64']),
    primary: _z([8, '#5E6B88', 17, '#3A4E68']),
    trunk: '#8F9AC0',
    motorway: '#A4AED0',
    casing: null,
    motorwayCasing: null,
    boundary: '#6F8B84',
    label: '#E8EBF0',
    labelMuted: '#AEB6C4',
    halo: '#1B2433',
    roadLabel: '#8E9AAD',
    countryLabel: '#C9A3BC',
    waterLabel: '#7F9FE0',
    shield: '#C8423B',
    shieldText: '#FFFFFF',
    zonesLow: const {
      'residential': '#33455C',
      'commercial': '#4B4B74',
      'industrial': '#3A4558',
      'hospital': '#3F4560',
      'education': '#45475E',
      'cemetery': '#2C5450',
      'sport': '#2A5651',
    },
    zonesHigh: const {
      'residential': '#4D6785',
      'commercial': '#60607D',
      'industrial': '#45526A',
      'hospital': '#4E5470',
      'education': '#52546E',
      'cemetery': '#2F5C57',
      'sport': '#2C5E58',
    },
  );

  static final CartoPalette day = CartoPalette._(
    dark: false,
    land: _z([5, '#E2ECD6', 10, '#F3F2EE']),
    wood: '#C2E3B0',
    grass: '#CDE9BE',
    park: '#BFE5AE',
    sand: '#F3EBD3',
    water: '#92CDF6',
    aeroway: '#E6E4EC',
    building: '#E4E1DB',
    buildingOutline: '#D6D2CB',
    building3d: '#DDD9D2',
    path: '#D6D0C4',
    rail: '#C9C7CF',
    minor: '#FFFFFF',
    secondary: '#FFFFFF',
    primary: '#FFF3C4',
    trunk: '#FFE08A',
    motorway: '#FFD064',
    casing: '#D9D5CC',
    motorwayCasing: '#E5B04C',
    boundary: '#B9A6B5',
    label: '#3A3A3C',
    labelMuted: '#6E6E73',
    halo: '#FFFFFF',
    roadLabel: '#76767B',
    countryLabel: '#9A6A8C',
    waterLabel: '#3F86C2',
    shield: '#C8423B',
    shieldText: '#FFFFFF',
    zonesLow: const {
      'residential': '#F0EFEA',
      'commercial': '#F5EAF0',
      'industrial': '#ECEAE8',
      'hospital': '#F8E1E3',
      'education': '#F2ECDC',
      'cemetery': '#DCEBD3',
      'sport': '#D6EDD0',
    },
    zonesHigh: const {
      'residential': '#EDEBE6',
      'commercial': '#F3E6EE',
      'industrial': '#E8E6E4',
      'hospital': '#F6DCDF',
      'education': '#EFE8D6',
      'cemetery': '#D8E9CE',
      'sport': '#D1EBCA',
    },
  );
}
