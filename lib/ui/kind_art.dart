/// Pictures for the kinds of places, one style for the whole app.
library;

import 'package:flutter/material.dart';

import '../places/place_text.dart';

const _byKey = {
  'mall': 'shop',
  'subway': 'metro',
  'station': 'train',
  'airport': 'plane',
  'doctors': 'doctor',
  'university': 'school',
  'stadium': 'sport',
  'beauty': 'hair',
  'car_repair': 'repair',
  'veterinary': 'vet',
  'attraction': 'fun',
  'worship': 'church',
  'place': 'place',
};

const _own = {
  'bakery', 'bank', 'bar', 'bus', 'cafe', 'castle', 'charging', 'cinema',
  'dentist', 'fast_food', 'fuel', 'hospital', 'hotel', 'ice_cream', 'library',
  'museum', 'office', 'park', 'parking', 'pharmacy', 'police', 'post',
  'restaurant', 'school', 'shop', 'sport', 'supermarket', 'theatre', 'toilets',
  'tram',
};

/// Name of the picture for a place class or category.
String artOf(String cls) {
  final c = cls.toLowerCase();
  for (final (part, art) in const [
    ('scooters', 'scooter'),
    ('bikes', 'bicycle'),
    ('carshare', 'car'),
    ('toilet', 'toilets'),
    ('mosque', 'mosque'),
    ('synagogue', 'synagogue'),
    ('florist', 'flowers'),
    ('gallery', 'gallery'),
    ('fire_station', 'fire'),
    ('ferry', 'ferry'),
    ('bicycle', 'bicycle'),
    ('camp', 'camp'),
    ('drinking_water', 'water'),
    ('convenience', 'store'),
    ('kiosk', 'store'),
    ('townhall', 'museum'),
    ('town_hall', 'museum'),
  ]) {
    if (c.contains(part)) return art;
  }
  final key = categoryKey(c);
  return _byKey[key] ?? (_own.contains(key) ? key : 'place');
}

/// The bare picture.
class KindIcon extends StatelessWidget {
  const KindIcon(this.kind, {super.key, required this.size});

  final String kind;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/places/${artOf(kind)}.webp',
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => SizedBox.square(dimension: size),
      );
}

/// The picture on a soft tile in the colour of its kind.
class KindTile extends StatelessWidget {
  const KindTile(this.kind,
      {super.key, required this.color, required this.size, this.radius = 16});

  final String kind;
  final Color color;
  final double size, radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFFB9C2CF) : Colors.white;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(base, color, dark ? 0.22 : 0.14)!,
            Color.lerp(base, color, dark ? 0.55 : 0.34)!,
          ],
        ),
      ),
      child: KindIcon(kind, size: size * 0.7),
    );
  }
}
