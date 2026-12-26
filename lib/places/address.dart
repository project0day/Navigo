/// Address lines the way they are written in the country of the place.
library;

class Address {
  const Address({this.street = '', this.city = '', this.postcode = ''});

  /// From the `address` object of Nominatim.
  factory Address.osm(Map<dynamic, dynamic> a) {
    String pick(List<String> keys) => keys
        .map((k) => a[k])
        .whereType<String>()
        .map((e) => e.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    final city = pick(const ['city', 'town', 'village', 'municipality']);
    final road = pick(const [
      'road', 'pedestrian', 'square', 'path', 'footway', 'cycleway',
    ]);
    return Address(
      street: line(road, pick(const ['house_number']),
          country: pick(const ['country_code'])),
      city: city,
      postcode: pick(const ['postcode']),
    );
  }

  final String street, city, postcode;

  /// "75004 Paris"
  String get town => [postcode, city].where((e) => e.isNotEmpty).join(' ');

  static const _numberFirst = {'fr', 'lu', 'mc', 'gb', 'ie', 'us', 'ca', 'au', 'nz'};
  static final _cyrillic = RegExp(r'[\u0400-\u04FF]');

  static String line(String road, String number, {String country = ''}) {
    if (road.isEmpty || number.isEmpty) return road;
    if (_numberFirst.contains(country.toLowerCase())) return '$number $road';
    return _cyrillic.hasMatch(road) ? '$road, $number' : '$road $number';
  }

  static String point(double lat, double lon) =>
      '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
}
