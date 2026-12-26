library;

/// Normalised GTFS mode.
enum TransitMode {
  walk,
  bus,
  subway,
  tram,
  rail,
  ferry,
  other,
}

/// One transfer point / intermediate stop.
class TransitStop {
  const TransitStop({
    required this.name,
    required this.lat,
    required this.lon,
    this.time,
  });
  final String name;
  final double lat, lon;
  final DateTime? time;
}

/// One leg of a transit itinerary: a walk segment or a ride on a line.
class TransitLeg {
  const TransitLeg({
    required this.mode,
    required this.fromName,
    required this.toName,
    required this.fromLat,
    required this.fromLon,
    required this.toLat,
    required this.toLon,
    required this.depart,
    required this.arrive,
    required this.durationSec,
    required this.distanceM,
    required this.points,
    this.line = '',
    this.color = '',
    this.textColor = '',
    this.headsign = '',
    this.agency = '',
    this.platform = '',
    this.realTime = false,
    this.tripId = '',
    this.planned,
    this.plannedEnd,
    this.stops = const [],
  });

  final TransitMode mode;
  final String fromName, toName;
  final double fromLat, fromLon, toLat, toLon;
  final DateTime depart, arrive;
  final int durationSec;
  final double distanceM;

  /// Decoded geometry, [lat, lon] pairs.
  final List<List<double>> points;

  /// Line short name («14», «C», «42», «RER A»…). Empty for walks.
  final String line;

  /// GTFS line colors ('#rrggbb'; may be '' → the UI falls back).
  final String color, textColor;

  /// Destination shown on the vehicle («Saint-Denis - Pleyel»).
  final String headsign;
  final String agency;
  final bool realTime;

  /// Id of the run, to ask for its delay again.
  final String tripId;

  /// Timetable times; [depart] and [arrive] already hold the delay.
  final DateTime? planned, plannedEnd;

  /// Minutes behind the timetable at boarding.
  int get lateMin => !realTime || planned == null
      ? 0
      : (depart.difference(planned!).inSeconds / 60).round();

  /// Where to board, when the feed knows it.
  final String platform;

  /// Board/intermediate/alight stops with times when available.
  final List<TransitStop> stops;

  bool get isWalk => mode == TransitMode.walk;
}

/// A complete door-to-door transit itinerary.
class TransitItinerary {
  const TransitItinerary({
    required this.depart,
    required this.arrive,
    required this.durationSec,
    required this.transfers,
    required this.legs,
  });

  final DateTime depart, arrive;
  final int durationSec;

  /// Number of VEHICLE changes (legs - 1 for rides).
  final int transfers;
  final List<TransitLeg> legs;

  double get meters {
    var s = 0.0;
    for (final l in legs) {
      s += l.distanceM;
    }
    return s;
  }

  int get walkSec {
    var s = 0;
    for (final l in legs) {
      if (l.isWalk) s += l.durationSec;
    }
    return s;
  }

  /// The delay of the first vehicle.
  int get lateMin => legs.where((l) => !l.isWalk).firstOrNull?.lateMin ?? 0;

  bool get hasRealTime => legs.any((l) => l.realTime);
}

/// When to travel; without a time it is right now.
class TransitWhen {
  const TransitWhen([this.at, this.arrive = false]);
  final DateTime? at;

  /// [at] is the time to be there, not the time to leave.
  final bool arrive;
}

enum TransitSort { fast, changes, walk }

List<TransitItinerary> sortTrips(
    List<TransitItinerary> list, TransitSort by, TransitWhen when) {
  int fast(TransitItinerary a, TransitItinerary b) => when.arrive
      ? b.depart.compareTo(a.depart)
      : a.arrive.compareTo(b.arrive);
  return [...list]..sort((a, b) {
      final c = switch (by) {
        TransitSort.fast => 0,
        TransitSort.changes => a.transfers.compareTo(b.transfers),
        TransitSort.walk => a.walkSec.compareTo(b.walkSec),
      };
      return c != 0 ? c : fast(a, b);
    });
}
