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
const ChipTone _hospital = ChipTone('E5303D', 'F2545E', 'C92431', 'FF8088');
const ChipTone _transport = ChipTone('2F86EB', '5DA8F6', '1E6FD0', '7DBBFF');
const ChipTone _car = ChipTone('5B7BD9', '7A95E8', '4A67C2', '9AB0F5');
const ChipTone _education = ChipTone('A9784C', 'C49A72', '8A5D35', 'D9B38D');
const ChipTone _service = ChipTone('7D8798', '98A3B5', '5F6878', 'B4BDCC');
const ChipTone _worship = ChipTone('8A8C99', 'A2A4B2', '6B6D7A', 'BDBFCC');

const Map<String, ChipTone> kChipTones = {
  'a-food': _food,
  'a-cafe': _food,
  'a-bakery': _food,
  'a-burger': _food,
  'a-ice': _food,
  'a-bar': _food,
  'a-shop': _shop,
  'a-grocery': _shop,
  'a-clothes': _shop,
  'a-hair': _shop,
  'a-books': _shop,
  'a-flowers': _shop,
  'a-health': _health,
  'a-hospital': _hospital,
  'a-pharmacy': _health,
  'a-tooth': _health,
  'a-vet': _health,
  'a-bank': _service,
  'a-post': _service,
  'a-police': _service,
  'a-fire': _service,
  'a-toilets': _service,
  'a-civic': _service,
  'a-office': _service,
  'a-info': _service,
  'a-poi': _service,
  'a-school': _education,
  'a-book': _education,
  'a-star': _culture,
  'a-museum': _culture,
  'a-theatre': _culture,
  'a-cinema': _culture,
  'a-castle': _culture,
  'a-hotel': _lodging,
  'a-parking': _car,
  'a-fuel': _car,
  'a-charge': _car,
  'a-garage': _car,
  'a-bike': _car,
  'a-worship': _worship,
  'a-sport': _nature,
  'a-camp': _nature,
  'a-park': _nature,
  'a-bus': _transport,
  'a-train': _transport,
  'a-tram': _transport,
  'a-metro': _transport,
  'a-plane': _transport,
  'a-ferry': _transport,
};

const ChipTone _food2 = ChipTone('FF8126', 'F0B178', 'D65900', 'F0A868');
const ChipTone _shop2 = ChipTone('1E96F5', '74BCFF', '0B73CE', '8CC4F5');
const ChipTone _lodging2 = ChipTone('FF4BC8', 'F59ADB', 'D2189B', 'F59ADB');
const ChipTone _culture2 = ChipTone('AF66FF', 'D8A0F5', '8430CE', 'D8A0F5');
const ChipTone _nature2 = ChipTone('1FAE6C', '7FD49A', '0B8055', '8FD9A0');
const ChipTone _health2 = ChipTone('F24E58', 'F28B82', 'C5221F', 'F28B82');
const ChipTone _transport2 = ChipTone('4A6276', 'C8C8C8', '3C4F60', 'D3D9E1');
const ChipTone _car2 = ChipTone('5B6FE0', 'A8B8F5', '3F51C4', 'A8B8F5');
const ChipTone _service2 = ChipTone('78909C', 'A9BBC4', '546E7A', 'A9BBC4');

const Map<ChipTone, ChipTone> _plainTones = {
  _food: _food2,
  _shop: _shop2,
  _lodging: _lodging2,
  _culture: _culture2,
  _nature: _nature2,
  _health: _health2,
  _hospital: _hospital,
  _transport: _transport2,
  _car: _car2,
};

/// [plain] is the look of the white and the night-blue map.
ChipTone chipTone(String chip, {bool plain = false}) {
  final t = kChipTones[chip] ?? _service;
  return plain ? _plainTones[t] ?? _service2 : t;
}

List<dynamic> _z(List<Object> stops) => [
  'interpolate',
  ['linear'],
  ['zoom'],
  ...stops,
];

class CartoPalette {
  const CartoPalette._({
    required this.dark,
    this.plain = false,
    this.kerb,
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

  static CartoPalette of({required bool dark, bool plain = false}) => plain
      ? (dark ? black : white)
      : dark
          ? (warm ? ember : night)
          : day;

  /// The dark map in graphite and amber stands in for the blue one.
  static bool warm = false;

  /// The map has the streets of the new document under it.
  static bool wide = false;

  final bool dark, plain;

  /// Pavements beside the streets, seen close up.
  final String? kerb;
  final Object land, wood, grass, park, sand, water, aeroway;
  final Object building, buildingOutline, building3d;
  final Object path, rail, minor, secondary, primary, trunk, motorway;

  /// Road casing (null: no casing pass).
  final String? casing, motorwayCasing;
  final String boundary, label, labelMuted, halo, roadLabel;
  final String countryLabel, waterLabel, shield, shieldText;

  /// Landuse zone colors at city (z12) and street (z17) zoom.
  final Map<String, String> zonesLow, zonesHigh;

  String chipText(String chip) {
    final t = chipTone(chip, plain: plain);
    return '#${dark ? t.textNight : t.textDay}';
  }

  String chipDisc(String chip) {
    final t = chipTone(chip, plain: plain);
    return '#${dark ? t.badgeNight : t.badgeDay}';
  }

  /// The edge of a chip and the figure cut in it.
  String get rim => !dark
      ? '#FFFFFF'
      : identical(this, ember)
          ? '#141416'
          : '#1B2230';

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

  static final CartoPalette white = CartoPalette._(
    dark: false,
    plain: true,
    kerb: '#FFFFFF',
    land: _z([
      5, '#BDEDD9', 8, '#CCF5DF', 10, '#F7F7F7', 13, '#F5F3F3', //
      16.5, '#F8F7F7',
    ]),
    wood: _z([5, '#A9E7CD', 9, '#AAECC8', 12, '#C1F1D4']),
    grass: _z([8, '#CCF5DF', 12, '#D3F8E2']),
    park: '#C3F1D5',
    sand: '#F5F0E4',
    water: _z([5, '#74D4E9', 8, '#82D7EC', 10, '#90DAEE']),
    aeroway: '#E2E8F0',
    building: _z([15, '#EFECEC', 16.5, '#E8E9ED']),
    buildingOutline: '#D6D9E6',
    building3d: '#E0E2E9',
    path: _z([15, '#CFD9E3', 18, '#C0CFDD']),
    rail: '#C8D1D8',
    minor: _z([12, '#DDE3E9', 14, '#D8E0E7', 15.5, '#D8E0E7', 16.7, '#C0CFDD', 18, '#ACBBCB']),
    secondary: _z([10, '#D3DAE1', 14, '#D8E0E7', 15.5, '#D8E0E7', 16.7, '#C0CFDD', 18, '#ACBBCB']),
    primary: _z([8, '#C5D0DE', 14, '#CFD9E3', 15.5, '#CFD9E3', 16.7, '#BDC9D6', 18, '#AAB9C9']),
    trunk: _z([6, '#A1B8CF', 12, '#ABBCD6', 18, '#A3B4CC']),
    motorway: _z([6, '#A1B8CF', 12, '#ABBCD6', 18, '#A3B4CC']),
    casing: '#FFFFFF',
    motorwayCasing: '#FFFFFF',
    boundary: '#8E9BA8',
    label: '#2F3034',
    labelMuted: '#5F6B78',
    halo: '#FFFFFF',
    roadLabel: '#4D5D6F',
    countryLabel: '#2F3034',
    waterLabel: '#1F86A3',
    shield: '#5B7FA8',
    shieldText: '#FFFFFF',
    zonesLow: const {
      'residential': '#F6F5F5',
      'commercial': '#F8F0DE',
      'industrial': '#EFECEC',
      'hospital': '#FCE8E6',
      'education': '#EFECEC',
      'cemetery': '#D3F8E2',
      'sport': '#A9EAC2',
    },
    zonesHigh: const {
      'residential': '#F8F7F7',
      'commercial': '#FDF9EF',
      'industrial': '#F1EFEF',
      'hospital': '#FCE8E6',
      'education': '#F1F3F4',
      'cemetery': '#D3F8E2',
      'sport': '#A9E5C5',
    },
  );

  static final CartoPalette black = CartoPalette._(
    dark: true,
    plain: true,
    kerb: '#26354D',
    land: _z([5, '#1C4854', 8, '#18414F', 10, '#1C2A40']),
    wood: _z([5, '#143D48', 9, '#144A57', 15, '#144A57', 17, '#133949']),
    grass: _z([8, '#18414F', 12, '#133949']),
    park: _z([12, '#144A57', 16, '#144A57', 17.5, '#133F4C']),
    sand: '#2F364C',
    water: '#00102E',
    aeroway: '#27364A',
    building: _z([15, '#23314F', 16.5, '#213D69']),
    buildingOutline: _z([15, '#23314F', 16.5, '#1D2F50']),
    building3d: '#27457A',
    path: _z([15, '#28394C', 18, '#3C4F66']),
    rail: '#344357',
    minor: _z([12, '#27364A', 13.5, '#344C66', 15, '#3E5A77']),
    secondary: _z([9, '#3C4F66', 11, '#3F5C7B', 15, '#3E5A77']),
    primary: _z([8, '#3C4F66', 11, '#47688A', 15, '#3E5A77']),
    trunk: _z([6, '#5C7EA1', 12, '#47688A', 17, '#456589']),
    motorway: _z([6, '#5C7EA1', 12, '#47688A', 17, '#456589']),
    casing: '#1C2A40',
    motorwayCasing: '#1C2A40',
    boundary: '#6D7B98',
    label: '#D3D9E1',
    labelMuted: '#A4AFBD',
    halo: '#14181F',
    roadLabel: '#C8CDD6',
    countryLabel: '#D3D9E1',
    waterLabel: '#6F93E0',
    shield: '#47688A',
    shieldText: '#FFFFFF',
    zonesLow: const {
      'residential': '#1C2A40',
      'commercial': '#23314F',
      'industrial': '#22354E',
      'hospital': '#3D3D57',
      'education': '#22354E',
      'cemetery': '#133949',
      'sport': '#155361',
    },
    zonesHigh: const {
      'residential': '#1C2A40',
      'commercial': '#23314F',
      'industrial': '#22304A',
      'hospital': '#34354F',
      'education': '#22304A',
      'cemetery': '#133949',
      'sport': '#155361',
    },
  );

  static final CartoPalette ember = CartoPalette._(
    dark: true,
    land: '#1A1A1D',
    wood: '#19241D',
    grass: '#1C2820',
    park: '#1C2820',
    sand: '#2A2620',
    water: '#0C2229',
    aeroway: '#2C2C32',
    building: '#26262B',
    buildingOutline: '#323238',
    building3d: '#2E2E34',
    path: '#3B3A3E',
    rail: '#3A3A40',
    minor: '#3B3A3E',
    secondary: '#57534F',
    primary: '#7A7064',
    trunk: '#D69A4C',
    motorway: '#D69A4C',
    casing: '#131316',
    motorwayCasing: '#131316',
    boundary: '#6E675E',
    label: '#F2EADC',
    labelMuted: '#B8AFA2',
    halo: '#141416',
    roadLabel: '#B8AFA2',
    countryLabel: '#F2EADC',
    waterLabel: '#6FA3AE',
    shield: '#D69A4C',
    shieldText: '#1A1206',
    zonesLow: const {'residential': '#1F1F23'},
    zonesHigh: const {'residential': '#1F1F23'},
  );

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
