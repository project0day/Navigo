/// What one needs to know to walk back to a parked car.
class CarSpot {
  const CarSpot({
    required this.at,
    this.floor,
    this.place = '',
    this.note = '',
    this.photo = '',
    this.rough = false,
    this.heading,
  });

  final DateTime at;

  /// Where the nose points, degrees from north.
  final double? heading;

  /// Null when nobody said; the street is 0.
  final int? floor;

  /// A number, a row or a zone, as it is written on the wall.
  final String place, note;

  /// Path of the picture taken there.
  final String photo;

  /// The satellites were out of sight: the mark is where they were last
  /// seen, most often the way in.
  final bool rough;

  bool get blank => floor == null && place.isEmpty && note.isEmpty && photo.isEmpty;

  /// "−3 · 401", as short as a button wants it.
  String get short => [
        if (floor case final f? when f != 0) floorText(f),
        if (place.isNotEmpty) place,
      ].join(' · ');

  static String floorText(int f) => f < 0 ? '−${-f}' : '$f';

  CarSpot copyWith({int? floor, bool noFloor = false, String? place, String? note, String? photo}) =>
      CarSpot(
        at: at,
        floor: noFloor ? null : floor ?? this.floor,
        place: place ?? this.place,
        note: note ?? this.note,
        photo: photo ?? this.photo,
        rough: rough,
        heading: heading,
      );

  Map<String, Object> toJson() => {
        'at': at.millisecondsSinceEpoch,
        'floor': ?floor,
        if (place.isNotEmpty) 'place': place,
        if (note.isNotEmpty) 'note': note,
        if (photo.isNotEmpty) 'photo': photo,
        if (rough) 'rough': true,
        'hd': ?heading,
      };

  static CarSpot? read(Object? j) => j is Map && j['at'] is num
      ? CarSpot(
          at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
          floor: (j['floor'] as num?)?.toInt(),
          place: '${j['place'] ?? ''}',
          note: '${j['note'] ?? ''}',
          photo: '${j['photo'] ?? ''}',
          rough: j['rough'] == true,
          heading: (j['hd'] as num?)?.toDouble(),
        )
      : null;
}
