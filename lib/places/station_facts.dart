/// What a driver asks about a car park or a charger, from its OSM tags.
library;

import 'place_text.dart';

const _plugs = {
  'type2': 'Type 2',
  'type2_cable': 'Type 2',
  'type2_combo': 'CCS',
  'chademo': 'CHAdeMO',
  'typee': 'Type E',
  'schuko': 'Schuko',
  'tesla_supercharger': 'Tesla',
};

double? _kw(String raw) {
  final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*(k?)[wv]?', caseSensitive: false)
      .firstMatch(raw);
  if (m == null) return null;
  final v = double.parse(m[1]!.replaceAll(',', '.'));
  // A bare number in the thousands is watts.
  return m[2]!.isEmpty && v >= 1000 ? v / 1000 : v;
}

List<String> chargerFacts(Map<String, String> tags) {
  var kw = 0.0;
  final plugs = <String>{};
  for (final e in tags.entries) {
    final k = e.key;
    if (k.endsWith(':output') &&
        (k.startsWith('socket:') || k.startsWith('charging_station'))) {
      for (final part in e.value.split(';')) {
        final v = _kw(part) ?? 0;
        if (v > kw && v <= 1000) kw = v;
      }
    }
    final p = _plugs[k.startsWith('socket:') ? k.substring(7) : ''];
    if (p != null && e.value != 'no' && e.value != '0') plugs.add(p);
  }
  return [
    if (kw > 0)
      pt('power', {'n': kw.toStringAsFixed(kw == kw.roundToDouble() ? 0 : 1)}),
    ...plugs,
    ?_spots(tags),
    ?_fee(tags),
  ];
}

List<String> parkingFacts(Map<String, String> tags) => [
      ?_fee(tags),
      ?_spots(tags),
      if (tags['parking'] == 'underground') pt('underground'),
      if (tags['parking'] == 'multi-storey') pt('multistorey'),
    ];

List<String> stationFacts(String key, Map<String, String> tags) =>
    switch (key) {
      _ when tags['facts'] != null => tags['facts']!.split(' · '),
      'charging' => chargerFacts(tags),
      'parking' => parkingFacts(tags),
      _ => const [],
    };

String? _fee(Map<String, String> t) => switch (t['fee']) {
      null || '' => null,
      'no' => pt('feeNo'),
      _ => pt('feeYes'),
    };

String? _spots(Map<String, String> t) {
  final n = int.tryParse(t['capacity'] ?? '');
  return n == null || n <= 0 ? null : pt('spots', {'n': '$n'});
}
