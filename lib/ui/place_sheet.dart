/// Place card: shows the picked POI / dropped pin / SELECTED BUILDING with
/// actions, live photos (Wikimedia Commons) and internet details (OSM).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:smooth_sheets/smooth_sheets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/dlog.dart';
import '../core/strings.dart';
import '../places/live_places.dart';
import '../places/photo_credits.dart';
import '../places/address.dart';
import '../places/opening_hours.dart';
import '../places/photo_cache.dart';
import '../places/pin_names.dart';
import '../places/place_text.dart';
import '../places/street_photos.dart';
import '../places/place_facts.dart';
import '../places/place_hours.dart';
import '../places/fuel.dart';
import '../places/geocoding.dart';
import '../places/opinions.dart';
import '../places/place_media.dart';
import '../places/site_picture.dart';
import '../places/station_facts.dart';
import '../places/wiki.dart';
import '../places/world_places.dart';
import '../route/nav_notifications.dart';
import 'kind_art.dart';
import 'fuel_parts.dart';
import 'go_buttons.dart';
import 'opinion_parts.dart';
import 'place_editor.dart';
import 'place_parts.dart';
import 'street_view.dart';
import 'widgets.dart';

class BuildingInfo {
  const BuildingInfo({this.type, this.levels, this.heightM});
  final String? type; // OSM building=* tag (apartments, house, retail…)
  final int? levels;
  final double? heightM;
}

Future<void> showPlaceSheet(
  BuildContext context,
  LuxPlace place, {
  required ValueChanged<LuxPlace> onRoute,
  required ValueChanged<LuxPlace> onFrom,
  LuxPlace? from,
  BuildingInfo? building,
}) {
  final sheet = SheetController();
  final street = ValueNotifier<StreetShot?>(null);
  return openLuxRoute(
    context,
    'place',
    ModalSheetRoute(
      swipeDismissible: true,
      swipeDismissSensitivity: const SwipeDismissSensitivity(
        dismissalOffset: SheetOffset.proportionalToViewport(0.34),
      ),
      barrierColor: const Color(0x14000000),
      transitionDuration: const Duration(milliseconds: 280),
      viewportBuilder: (_, child) =>
          CardStage(sheet: sheet, street: street, child: child),
      builder: (_) => _CardFrame(
        sheet: sheet,
        child: PlaceSheet(
          place: place,
          onRoute: onRoute,
          onFrom: onFrom,
          from: from,
          building: building,
          street: street,
        ),
      ),
    ),
  );
}

/// Opens to the middle of the screen, a pull takes it to the top.
class _CardFrame extends StatelessWidget {
  const _CardFrame({required this.sheet, required this.child});
  final SheetController sheet;
  final Widget child;

  static const _tail = 400.0;
  static const _half = SheetOffset.proportionalToViewport(kCardHalf);

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final mq = MediaQuery.of(context);
    final full = mq.size.height - mq.viewPadding.top - 8;
    return Sheet(
      controller: sheet,
      initialOffset: _half,
      snapGrid: const SheetSnapGrid(snaps: [_half, SheetOffset(1)]),
      physics: const BouncingSheetPhysics(bounceExtent: 28),
      scrollConfiguration: const SheetScrollConfiguration(),
      decoration: SheetDecorationBuilder(
        size: SheetSize.fit,
        builder: (_, body) => Stack(clipBehavior: Clip.none, children: [
          Material(
            color: t.surface,
            elevation: 14,
            shadowColor: Colors.black54,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: body,
          ),
          // The spring lifts the card off the edge: its colour goes on below.
          Positioned(
            left: 0,
            right: 0,
            bottom: -_tail + 1,
            height: _tail,
            child: ColoredBox(color: t.surface),
          ),
        ]),
      ),
      child: SizedBox(
        height: full,
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => sheet.animateTo(
                (sheet.value ?? 0) > full * 0.8
                    ? _half
                    : const SheetOffset(1),
                curve: Curves.easeOutCubic,
              ),
              child: SizedBox(
                height: 24,
                width: double.infinity,
                child: Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: t.onBackground.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: mq.viewPadding.bottom + 16),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plain shops hardly ever have pictures of their own: no room is kept.
bool _likelyPictured(LuxPlace p) {
  if (p.kind != 'poi') return true;
  final c = '${p.subtitle} ${p.category ?? ''}'.toLowerCase();
  return const [
    'museum', 'attraction', 'monument', 'memorial', 'castle', 'artwork',
    'gallery', 'theatre', 'worship', 'church', 'cathedral', 'park', 'garden',
    'stadium', 'zoo', 'viewpoint', 'historic', 'university', 'town_hall',
    'station', 'aerodrome', 'library', 'cemetery', 'palace', 'tourism',
  ].any(c.contains);
}

IconData placeCategoryIcon(String cls) {
  final c = cls.toLowerCase();
  bool has(List<String> keys) => keys.any(c.contains);
  if (has(['bar', 'pub', 'wine', 'biergarten'])) {
    return Symbols.local_bar_rounded;
  }
  if (has(['fast_food', 'burger', 'kebab', 'sandwich'])) {
    return Symbols.lunch_dining_rounded;
  }
  if (has(['restaurant', 'food_court', 'food'])) {
    return Symbols.restaurant_rounded;
  }
  if (has(['ice_cream'])) return Symbols.icecream_rounded;
  if (has(['bakery', 'pastry', 'confectionery'])) {
    return Symbols.bakery_dining_rounded;
  }
  if (has(['cafe', 'coffee', 'tea'])) return Symbols.local_cafe_rounded;
  if (has([
    'supermarket', 'market', 'greengrocer', 'convenience',
    'department_store', 'mall', 'kiosk', 'newsstand', 'deli',
  ])) {
    return Symbols.storefront_rounded;
  }
  if (has([
    'clothes', 'shoes', 'books', 'gift', 'jewelry', 'toys', 'florist',
    'hardware', 'optician', 'charity', 'boutique', 'stationery', 'shop',
  ])) {
    return Symbols.shopping_bag_rounded;
  }
  if (has(['fuel', 'petrol', 'gas'])) return Symbols.local_gas_station_rounded;
  if (has(['charging'])) return Symbols.ev_station_rounded;
  if (has(['parking'])) return Symbols.local_parking_rounded;
  if (has(['airport', 'aerodrome'])) return Symbols.flight_rounded;
  if (has(['tram', 'light_rail'])) return Symbols.tram_rounded;
  if (has(['subway', 'underground', 'metro'])) {
    return Symbols.directions_subway_rounded;
  }
  if (has(['train', 'rail', 'station', 'halt'])) return Symbols.train_rounded;
  if (has(['bus'])) return Symbols.directions_bus_rounded;
  if (has(['ferry', 'dock'])) return Symbols.directions_boat_rounded;
  if (has(['pharmacy', 'chemist'])) return Symbols.local_pharmacy_rounded;
  if (has(['hospital', 'clinic'])) return Symbols.local_hospital_rounded;
  if (has(['dentist', 'doctors', 'medical'])) {
    return Symbols.medical_services_rounded;
  }
  if (has(['veterinary', 'pet'])) return Symbols.pets_rounded;
  if (has(['hotel', 'hostel', 'motel', 'guest_house', 'lodging'])) {
    return Symbols.hotel_rounded;
  }
  if (has(['bank', 'atm', 'bureau_de_change', 'money'])) {
    return Symbols.account_balance_rounded;
  }
  if (has(['post'])) return Symbols.local_post_office_rounded;
  if (has(['police'])) return Symbols.local_police_rounded;
  if (has(['fire_station', 'ambulance', 'emergency'])) {
    return Symbols.local_fire_department_rounded;
  }
  if (has(['museum', 'gallery', 'artwork', 'art_'])) return Symbols.museum_rounded;
  if (has(['castle', 'fort'])) return Symbols.castle_rounded;
  if (has(['theatre', 'theater'])) return Symbols.theater_comedy_rounded;
  if (has(['cinema', 'movie'])) return Symbols.movie_rounded;
  if (has(['attraction', 'tourist', 'monument', 'memorial', 'viewpoint'])) {
    return Symbols.tour_rounded;
  }
  if (has(['mosque'])) return Symbols.mosque_rounded;
  if (has(['synagogue'])) return Symbols.synagogue_rounded;
  if (has(['church', 'place_of_worship', 'temple', 'chapel', 'religious'])) {
    return Symbols.church_rounded;
  }
  if (has(['library'])) return Symbols.local_library_rounded;
  if (has(['school', 'university', 'college', 'kindergarten', 'education'])) {
    return Symbols.school_rounded;
  }
  if (has(['gym', 'fitness', 'sport'])) return Symbols.fitness_center_rounded;
  if (has(['hairdresser', 'beauty', 'salon'])) return Symbols.content_cut_rounded;
  if (has(['car_repair', 'car_wash', 'garage', 'tyre'])) {
    return Symbols.car_repair_rounded;
  }
  if (has(['bicycle'])) return Symbols.pedal_bike_rounded;
  if (has(['park', 'garden', 'playground', 'nature', 'pitch', 'forest'])) {
    return Symbols.park_rounded;
  }
  if (has(['drinking_water', 'fountain', 'water'])) {
    return Symbols.water_drop_rounded;
  }
  if (has(['government', 'courthouse', 'townhall', 'public_building'])) {
    return Symbols.account_balance_rounded;
  }
  if (has(['office', 'company', 'estate'])) {
    return Symbols.business_center_rounded;
  }
  return Symbols.place_rounded;
}

/// v5.9: icon for the OSM building=* type of a picked footprint.
IconData buildingTypeIcon(String? type) {
  final t = (type ?? '').toLowerCase();
  if (t.contains('apart')) return Symbols.apartment_rounded;
  if (t.contains('church') || t.contains('chapel')) {
    return Symbols.church_rounded;
  }
  if (t.contains('retail') || t.contains('commercial') || t.contains('kiosk')) {
    return Symbols.storefront_rounded;
  }
  if (t.contains('office')) return Symbols.business_center_rounded;
  if (t.contains('industrial') ||
      t.contains('factory') ||
      t.contains('warehouse')) {
    return Symbols.factory_rounded;
  }
  if (t.contains('hotel')) return Symbols.hotel_rounded;
  if (t.contains('garage') || t.contains('carport')) {
    return Symbols.garage_rounded;
  }
  if (t.contains('school') ||
      t.contains('university') ||
      t.contains('college')) {
    return Symbols.school_rounded;
  }
  if (t.contains('hospital')) return Symbols.local_hospital_rounded;
  if (t.contains('government') || t.contains('public')) {
    return Symbols.account_balance_rounded;
  }
  if (t.contains('house') ||
      t.contains('detached') ||
      t.contains('bungalow') ||
      t.contains('terrace') ||
      t.contains('hut') ||
      t.contains('shed') ||
      t.contains('residential')) {
    return Symbols.cottage_rounded;
  }
  return Symbols.location_city_rounded;
}

class PlaceSheet extends StatefulWidget {
  const PlaceSheet({
    super.key,
    required this.place,
    required this.onRoute,
    required this.onFrom,
    this.from,
    this.building,
    required this.street,
  });

  /// Where the street picture goes.
  final ValueNotifier<StreetShot?> street;

  final LuxPlace place;
  final ValueChanged<LuxPlace> onRoute;

  final ValueChanged<LuxPlace> onFrom;

  /// The start chosen earlier, see [GoButtons].
  final LuxPlace? from;

  /// v5.9: building specifics when the user picked a footprint on the map.
  final BuildingInfo? building;

  @override
  State<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<PlaceSheet> {
  /// v5.8: the pin color the user picked for this place (favorites).
  int _colorIdx = 0;

  /// Room is kept for photos of a named place while they are looked for.
  late bool _awaiting = _likelyPictured(widget.place) &&
      widget.place.name.isNotEmpty &&
      !_isGenericName(widget.place.name) &&
      context.read<AppState>().onlineInfoOn;
  bool _asking = true;
  Timer? _patience;
  final Stopwatch _clock = Stopwatch()..start();

  /// Seconds from the device to here.
  double? _trip;

  List<String> _photos = const [];
  final _shown = ValueNotifier<List<String>>(const []);

  final Set<String> _queued = {};

  /// Found but not loaded yet: the row asks for them as it is scrolled.
  final List<String> _later = [];
  int _loading = 0, _goal = 8;

  final Map<String, int> _photoRank = {};

  late String _name;
  late String _subtitle;

  /// Street beside a place that has no address of its own.
  String _near = '';

  /// v6.2: building specifics that grow when the full OSM tags arrive.
  late BuildingInfo? _bld;

  /// v6.2: the Wikipedia block as STATE (was a FutureBuilder): a pin or a
  /// building tapped WITHOUT a name can only run its strict wiki
  /// enrichment after Nominatim reveals the name — the card updates in
  /// place when that second pass answers.
  PlaceWiki? _wiki;
  PlaceDetails? _det;

  late final Future<PlaceDetails> _detF;
  late final Future<PlaceWiki?> _wikiF;

  @override
  void initState() {
    super.initState();
    final st = context.read<AppState>();
    final saved = st.favoriteAt(widget.place);
    _colorIdx = saved?.colorIdx ?? 0;
    _name = saved?.name ?? widget.place.name;
    _subtitle = widget.place.subtitle;
    _bld = widget.building;

    final guarded =
        widget.place.kind == 'poi' || widget.place.kind == 'place';
    final tappedName = guarded ? widget.place.name : '';

    if (st.onlineInfoOn && _kindKey == 'fuel') {
      FuelPrices.I.at(widget.place.lat, widget.place.lon).then((s) {
        if (mounted && s != null) setState(() => _fuel = s);
      });
    }
    if (st.onlineInfoOn && _kindKey == 'charging') {
      LivePlaces.plugs(widget.place.lat, widget.place.lon).then((l) {
        if (mounted && l.isNotEmpty) setState(() => _plugs = l);
      });
    }
    if (st.onlineInfoOn && _reviewed) {
      OpinionService()
          .of(widget.place.lat, widget.place.lon, widget.place.name, _kindKey)
          .then((o) {
        if (!mounted || o.isEmpty) return;
        _log('opinions ${o.reviews.length}');
        setState(() => _opinions = o);
        _queuePhotos([for (final r in o.reviews) ...r.photos], rank: 2);
      });
    }
    if (_awaiting) {
      _patience = Timer(const Duration(seconds: 4), _stopWaiting);
    }
    if (st.onlineInfoOn) {
      final split = PlaceMedia().bundleSplit(
        lat: widget.place.lat,
        lon: widget.place.lon,
        name: tappedName,
        category: widget.place.cls,
        locale: st.locale.languageCode,
        onPhotos: (urls, r) {
          if (mounted) _queuePhotos(urls, rank: r);
        },
        onWiki: (w) {
          if (mounted && _wiki == null) setState(() => _wiki = w);
        },
      );
      final cls = (widget.place.cls ?? widget.place.subtitle).toLowerCase();
      final cityTap = widget.place.kind != 'poi' &&
          const ['city', 'town', 'village', 'suburb', 'quarter', 'country',
                  'state', 'region']
              .any(cls.contains);
      if (!cityTap) {
        StreetPhotos.I.near(widget.place.lat, widget.place.lon, onPart: (u) {
          if (mounted) _queuePhotos(u, rank: 4);
        }).catchError((_) => const <String>[]);
      }
      _detF = split.details.timeout(
        const Duration(seconds: 10),
        onTimeout: () => const PlaceDetails(),
      );
      _wikiF = split.wiki.timeout(
        const Duration(seconds: 22),
        onTimeout: () => null,
      );
      // v6.2: the header grows in place — name + address land the moment
      // Nominatim answers, without ever delaying the card itself.
      _detF.then((det) {
        if (!mounted) return;
        _log('details');
        final byName = widget.place.kind == 'poi' &&
            tappedName.isNotEmpty &&
            det.isNeighbour;
        setState(() {
          _det = det;
          _asking = false;
          if (!byName) {
            _hours = PlaceHours.put(widget.place.lat, widget.place.lon, det);
          }
          if (det.address.isNotEmpty) {
            _subtitle = det.address;
          } else {
            unawaited(_askStreet());
          }
          final n = det.name;
          if (_isGenericName(_name)) {
            if (n != null && n.isNotEmpty && !det.street.contains(n)) {
              _name = n;
            } else if (det.street.isNotEmpty) {
              _name = det.street;
            }
          }
        });
        if (!byName) {
          _queuePhotos(PlaceMedia.picturesOf(det.tags), rank: 0);
          unawaited(_askSite(det));
        }
        if (byName) {
          _askByName(tappedName, st.locale.languageCode);
        }
        // Buildings additionally resolve the full OSM tags (type, floors,
        // exact height) — this is the fetch that used to BLOCK the tap
        // before the card was even allowed to appear.
        if (widget.place.kind == 'building' &&
            det.osmType != null &&
            det.osmId != null) {
          PlaceMedia()
              .osmTags(det.osmType!, det.osmId!)
              .then((tags) {
            if (!mounted || tags == null) return;
            final levels = int.tryParse('${tags['building:levels'] ?? ''}');
            final hRaw = '${tags['height'] ?? ''}'.replaceAll(',', '.');
            final h = double.tryParse(hRaw);
            final osmName = tags['name'] as String?;
            setState(() {
              if (osmName != null &&
                  osmName.isNotEmpty &&
                  _isGenericName(_name)) {
                _name = osmName;
              }
              _bld = BuildingInfo(
                type: tags['building'] as String?,
                levels: levels,
                heightM: h ?? _bld?.heightM,
              );
            });
          }).catchError((_) {});
        }
      }).catchError((_) {});
      // v6.2: the photo gate — candidates stream in and join the carousel
      // only as really-downloaded bytes; the wiki card lands here too.
      // ignore: discarded_futures
      _wikiF.then((w) {
        if (!mounted) return;
        if (w != null || _wiki == null) setState(() => _wiki = w ?? _wiki);
        _log('wiki');
        final more = w?.photos ?? const <String>[];
        _queuePhotos(more);
        if (more.isEmpty) _stopWaiting();
        _lateWikiIfNeeded();
      });
    } else {
      _asking = false;
      _detF = Future<PlaceDetails>.value(const PlaceDetails());
      _wikiF = Future<PlaceWiki?>.value(null);
    }
  }

  OpeningHours? _hours;
  FuelStation? _fuel;
  List<Plugs> _plugs = const [];
  ({String? site, String? phone})? _contact;
  Opinions? _opinions;

  static const _tables = {
    'restaurant', 'fast_food', 'cafe', 'bar', 'bakery', 'ice_cream', 'hotel',
    'museum', 'castle', 'attraction', 'theatre',
  };

  /// Kinds of places people write about.
  bool get _reviewed =>
      !_isGenericName(widget.place.name) &&
      (_tables.contains(_kindKey) ||
          const {
            'shop', 'supermarket', 'mall', 'cinema', 'pharmacy', 'doctors',
            'dentist', 'sport', 'park', 'veterinary',
          }.contains(_kindKey));

  Future<void> _askSite(PlaceDetails d) async {
    final p = widget.place;
    var site = d.website, phone = d.phone;
    if ((site == null || phone == null) &&
        PlaceFacts.searchable(p) &&
        !_isGenericName(p.name)) {
      final own = await WorldPlaces.I
          .at(p.name, p.lat, p.lon)
          .timeout(const Duration(seconds: 7), onTimeout: () => null);
      if (!mounted) return;
      if (own != null) {
        site ??= own.site.isEmpty ? null : own.site;
        phone ??= own.phone.isEmpty ? null : own.phone;
        setState(() => _contact = (site: site, phone: phone));
      }
    }
    if (!_reviewed) return;
    if (site == null || phone == null) {
      final c = await LivePlaces.contact(p.name, p.lat, p.lon);
      if (!mounted) return;
      site ??= c?.site;
      if (c != null) {
        setState(() => _contact = (site: site, phone: phone ?? c.phone));
      }
    }
    if (site == null) return;
    final got = await SitePicture().of(site);
    if (mounted) _queuePhotos(got, rank: 1);
  }

  String get _kindKey {
    final c = widget.place.cls;
    return c == null || c.isEmpty ? '' : categoryKey(c);
  }

  Future<void> _askByName(String name, String locale) async {
    final p = widget.place;
    final d =
        await PlaceMedia().byName(p.lat, p.lon, name, locale: locale);
    if (!mounted || d == null) return;
    _log('by name');
    _queuePhotos(PlaceMedia.picturesOf(d.tags), rank: 0);
    unawaited(_askSite(d));
    setState(() {
      _det = d;
      _hours = PlaceHours.put(p.lat, p.lon, d);
      if (d.address.isNotEmpty) _subtitle = d.address;
    });
  }

  Future<void> _askStreet() async {
    final p = widget.place, point = Address.point(p.lat, p.lon);
    try {
      final r = await Geocoding().reverse(p.lat, p.lon).timeout(const Duration(seconds: 6));
      final text = [
        if (r.name != _name && r.name != p.name) r.name,
        ...r.subtitle.split(' · ').where((e) => e.isNotEmpty && e != point),
      ].join(', ');
      if (mounted && text.isNotEmpty) setState(() => _near = text);
    } catch (_) {}
  }

  void _log(String what) =>
      DLog.w('place', '$what ${_clock.elapsedMilliseconds}ms');

  void _stopWaiting() {
    if (mounted && _awaiting) setState(() => _awaiting = false);
  }

  @override
  void dispose() {
    _patience?.cancel();
    _shown.dispose();
    super.dispose();
  }

  void _lateWikiIfNeeded() {
    if (_wiki != null || widget.place.kind == 'poi') return;
    // ignore: discarded_futures
    _detF.then((det) {
      final n = det.name?.trim() ?? '';
      if (n.isEmpty || n.length < 3) return;
      final st = context.read<AppState>();
      PlaceMedia()
          .bundleSplit(
        lat: widget.place.lat,
        lon: widget.place.lon,
        name: n,
        category: det.addrType,
        locale: st.locale.languageCode,
      )
          .wiki
          .timeout(const Duration(seconds: 18), onTimeout: () => null)
          .then((w2) {
        if (!mounted || _wiki != null) return;
        setState(() => _wiki = w2);
        _queuePhotos(w2?.photos ?? const <String>[]);
      });
    }).catchError((_) {});
  }

  String _savedName(String kind) {
    if (!_isGenericName(_name)) return _name;
    final addr = _subtitle.trim();
    final coords = RegExp(r'^-?[0-9.]+, ?-?[0-9.]+$').hasMatch(addr);
    return addr.isNotEmpty && !coords ? addr.split(',').first : S.of(kind);
  }

  /// The tapped point under its address as soon as that is known.
  LuxPlace get _place {
    final p = widget.place;
    if (!PinNames.isPin(p.name) || _isGenericName(_name)) return p;
    return p.copyWith(
      name: _name,
      subtitle: [
        if (_det?.address.isNotEmpty ?? false) _det!.address,
        Address.point(p.lat, p.lon),
      ].join(' · '),
    );
  }

  /// v6.2: names that a richer answer is allowed to replace.
  bool _isGenericName(String n) =>
      n.isEmpty || n == S.of('droppedPin') || n == S.of('building');

  /// v6.2: download every candidate; a URL joins [_photos] only when its
  /// bytes are in the cache — the section cannot flash and collapse.
  int _rankOf(String u) => _photoRank[u] ?? 1 << 20;

  void _queuePhotos(List<String> urls, {int rank = 3}) {
    for (final u in urls) {
      final r = rank * 1000 + _photoRank.length;
      if (!_photoRank.containsKey(u) || _photoRank[u]! > r) _photoRank[u] = r;
      if (_queued.add(u)) _later.add(u);
    }
    _feed();
  }

  void _morePhotos() {
    if (_later.isEmpty || _loading > 0) return;
    _goal = _photos.length + 6;
    _feed();
  }

  void _feed() {
    _later.sort((x, y) => _rankOf(x).compareTo(_rankOf(y)));
    final row = _photos.where((u) => !StreetPhotos.isStreet(u)).length;
    for (final u in [..._later]) {
      // Street pictures stand apart and never wait.
      final street = StreetPhotos.isStreet(u);
      if (!street && row + _loading >= _goal) continue;
      _later.remove(u);
      if (!street) _loading++;
      // ignore: discarded_futures
      PhotoCache.I.get(u).then((b) async {
        final good = b != null && (street || await PhotoCache.worthy(b));
        if (!street) _loading--;
        if (!mounted) return;
        if (!good) return _feed();
        if (_photos.contains(u)) return;
        final ordered = [..._photos, u]..sort(
          (x, y) => _rankOf(x).compareTo(_rankOf(y)),
        );
        if (_photos.length < 2) {
          _log(StreetPhotos.isStreet(u) ? 'street' : 'photo');
        }
        setState(() => _photos = ordered);
        _shown.value = ordered;
        _showStreet();
      });
    }
  }

  /// Street pictures stand above the card only, never in the row.
  String? get _streetShot => _photos.where(StreetPhotos.isStreet).firstOrNull;

  void _showStreet() {
    final u = _streetShot;
    if (u != null && widget.street.value == null) {
      widget.street.value = (url: u, onTap: () => _openPhoto(u));
    }
  }

  String _categoryLabel(String cls) {
    final own = pt('is_$cls');
    return own == 'is_$cls' ? pt(categoryKey(cls)) : own;
  }

  String? get _searchCat {
    final c = widget.place.category;
    if (c == null || c == 'street') return null;
    const cityLike = {'city', 'town', 'village', 'suburb', 'hamlet', 'locality'};
    return cityLike.contains(c) ? null : c;
  }

  Future<void> _launch(String url) async {
    try {
      final Uri u;
      if (url.startsWith('tel:') || url.startsWith('mailto:')) {
        u = Uri.parse(url);
      } else {
        u = Uri.parse(url.startsWith('http') ? url : 'https://$url');
      }
      await launchUrl(u, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of('error')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  String? _distanceText(AppState st) {
    final g = st.lastGps;
    if (g == null) return null;
    final p = widget.place;
    const r = 6371.0;
    final dLat = (p.lat - g.lat) * math.pi / 180;
    final dLon = (p.lon - g.lon) * math.pi / 180;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(g.lat * math.pi / 180) *
            math.cos(p.lat * math.pi / 180) *
            math.pow(math.sin(dLon / 2), 2);
    final km = 2 * r * math.asin(math.sqrt(a));
    if (km < 0.01 || km > 20000) return null;
    if (km < 1) {
      final mins = (km * 1000 / 80).ceil();
      return mins <= 20
          ? pt('walk', {'n': '$mins'})
          : '${(km * 1000).round()} ${S.of('m')}';
    }
    return '${km < 10 ? km.toStringAsFixed(1) : km.round()} ${S.of('km')}';
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(pt('copied')),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _share() {
    final p = widget.place;
    NavNotifications.shareText(
      _name,
      '$_name\n'
      'https://www.openstreetmap.org/?mlat=${p.lat}&mlon=${p.lon}#map=17/${p.lat}/${p.lon}',
    );
  }

  String _fixUrl(PlaceDetails? det) {
    final p = widget.place;
    if (det?.osmType != null && det?.osmId != null) {
      return 'https://www.openstreetmap.org/edit?${det!.osmType}=${det.osmId}';
    }
    return 'https://www.openstreetmap.org/note/new#map=19/${p.lat}/${p.lon}';
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    final place = _place;
    final isFav = state.isFavorite(place);
    final isBuilding = widget.building != null || place.kind == 'building';
    final det = _det;
    final tags = det?.tags ?? const <String, String>{};

    final IconData headIcon = isBuilding
        ? buildingTypeIcon(_bld?.type)
        : (place.kind == 'poi'
            ? placeCategoryIcon(place.cls!)
            : (_searchCat != null
                ? placeCategoryIcon(_searchCat!)
                : Symbols.location_on_rounded));

    final artKind = isBuilding
        ? null
        : place.kind == 'poi'
            ? place.cls
            : _searchCat;

    final hours = _hours;
    final phone = (det?.phone ?? _contact?.phone)?.split(';').first.trim();
    final site = det?.website ?? _contact?.site;
    final menu = tags['website:menu'] ?? tags['menu:url'] ?? tags['contact:menu'];
    final email = tags['email'] ?? tags['contact:email'];
    final insta = tags['contact:instagram'] ?? tags['instagram'];
    final amenities = amenitiesOf(tags);
    final facts = stationFacts(_kindKey, tags);
    final isCar = state.isCar(place);
    final dist = _distanceText(state);

    final category = place.kind == 'poi'
        ? _categoryLabel(place.cls!)
        : (isBuilding
            ? S.of('buildingPickSub')
            : (_searchCat != null && categoryKey(_searchCat!) != 'place'
                ? _categoryLabel(_searchCat!)
                : null));
    final meta = [?category, ?dist].join(' · ');
    final point = Address.point(place.lat, place.lon);
    final address = ((det?.address.isNotEmpty ?? false)
            ? det!.address
            : (place.kind == 'poi' || isBuilding ? '' : _subtitle))
        .replaceFirst(' · $point', '')
        .replaceFirst(point, '');

    // The point itself has its own row below.
    final third = [
      address,
      if (_near.isNotEmpty) '${pt('nearTo')} $_near',
      phone ?? '',
      Uri.tryParse(site ?? '')?.host.replaceFirst('www.', '') ?? '',
      det?.cuisine?.split(';').take(3).join(', ').replaceAll('_', ' ') ?? '',
    ].firstWhere((e) => e.isNotEmpty, orElse: () => '');

    final contacts = <Widget>[
      if (address.isNotEmpty)
        _DetailRow(
          icon: Symbols.location_on_rounded,
          label: pt('address'),
          value: address,
          trailing: Symbols.content_copy_rounded,
          onTap: () => _copy(address),
        ),
      if (phone != null && phone.isNotEmpty)
        _DetailRow(
          icon: Symbols.call_rounded,
          label: pt('phone'),
          value: phone,
          link: true,
          onTap: () => _launch('tel:${phone.replaceAll(RegExp(r'[^+\d]'), '')}'),
        ),
      if (site != null)
        _DetailRow(
          icon: Symbols.language_rounded,
          label: pt('site'),
          value: Uri.tryParse(site.startsWith('http') ? site : 'https://$site')
                  ?.host
                  .replaceFirst('www.', '') ??
              site,
          link: true,
          onTap: () => _launch(site),
        ),
      if (menu != null)
        _DetailRow(
          icon: Symbols.menu_book_rounded,
          label: pt('menu'),
          value: Uri.tryParse(menu)?.host ?? menu,
          link: true,
          onTap: () => _launch(menu),
        ),
      if (email != null)
        _DetailRow(
          icon: Symbols.mail_rounded,
          label: pt('email'),
          value: email,
          link: true,
          onTap: () => _launch('mailto:$email'),
        ),
      if (insta != null)
        _DetailRow(
          icon: Symbols.photo_camera_rounded,
          label: 'Instagram',
          value: insta.startsWith('http')
              ? '@${Uri.tryParse(insta)?.pathSegments.firstOrNull ?? insta}'
              : '@${insta.replaceAll('@', '')}',
          link: true,
          onTap: () => _launch(insta.startsWith('http')
              ? insta
              : 'https://instagram.com/${insta.replaceAll('@', '')}'),
        ),
      if (det?.cuisine != null)
        _DetailRow(
          icon: Symbols.restaurant_menu_rounded,
          label: pt('cuisine'),
          value: det!.cuisine!.replaceAll('_', ' '),
        ),
      _DetailRow(
        icon: Symbols.my_location_rounded,
        label: 'GPS',
        value:
            '${place.lat.toStringAsFixed(5)}, ${place.lon.toStringAsFixed(5)}',
        trailing: Symbols.content_copy_rounded,
        onTap: () => _copy(
            '${place.lat.toStringAsFixed(6)}, ${place.lon.toStringAsFixed(6)}'),
      ),
    ];

    final actions = <Widget>[
      PillAction(
        icon: Symbols.bookmark_rounded,
        label: isFav ? pt('saved') : pt('save'),
        color: isFav
            ? kFavPinColors[_colorIdx.clamp(0, kFavPinColors.length - 1)]
            : null,
        onTap: () async {
          final saved = await editPlace(context, place);
          if (mounted && saved != null) {
            setState(() {
              _name = saved.name;
              _colorIdx = saved.colorIdx;
            });
          }
        },
      ),
      if (isCar || place.kind == 'pin' || _kindKey == 'parking')
        PillAction(
          icon: Symbols.directions_car_rounded,
          label: pt(isCar ? 'carGone' : 'carHere'),
          color: isCar ? t.primary : null,
          onTap: () {
            if (isCar) {
              state.setCar(null);
              Navigator.of(context).pop();
              return;
            }
            state.setCar(LuxPlace(
              name: pt('myCar'),
              subtitle: address.isNotEmpty ? address : _name,
              lat: place.lat,
              lon: place.lon,
              icon: 'car',
              category: 'parking',
            ));
          },
        ),
      PillAction(
        icon: Symbols.ios_share_rounded,
        label: pt('share'),
        onTap: _share,
      ),
      if (!isBuilding && !isCar && PlaceFacts.searchable(widget.place))
        PillAction(
          icon: Symbols.travel_explore_rounded,
          label: pt('webFind'),
          onTap: () => _launch(
              PlaceFacts.webSearch(widget.place, address: address).toString()),
        ),
      if (!isBuilding && !isCar && PlaceFacts.searchable(widget.place))
        PillAction(
          icon: Symbols.smart_display_rounded,
          label: pt('videoFind'),
          onTap: () => _launch(
              PlaceFacts.videoSearch(widget.place, address: address).toString()),
        ),
      // These come with the details, so they join at the end.
      if (phone != null && phone.isNotEmpty)
        PillAction(
          icon: Symbols.call_rounded,
          label: pt('call'),
          onTap: () =>
              _launch('tel:${phone.replaceAll(RegExp(r'[^+\d]'), '')}'),
        ),
      if (site != null)
        PillAction(
          icon: Symbols.language_rounded,
          label: pt('site'),
          onTap: () => _launch(site),
        ),
    ];

    final row = [
      for (final u in _photos) if (!StreetPhotos.isStreet(u)) u,
    ];
    final muted = TextStyle(fontSize: 14, height: 1.4, color: t.textMuted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          layoutBuilder: (now, old) => Stack(
                            alignment: Alignment.topLeft,
                            children: [...old, ?now],
                          ),
                          child: Text(
                            _name,
                            key: ValueKey(_name),
                            maxLines: _isGenericName(widget.place.name) ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 23,
                              height: 1.2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: t.onBackground,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (artKind case final k? when artOf(k) != 'place')
                              KindIcon(k, size: 22)
                            else
                              Icon(headIcon, size: 18, color: t.primary, fill: 1),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                meta.isEmpty ? pt('place') : meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: muted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        // Always one line high: nothing below ever moves.
                        SizedBox(
                          height: 21,
                          width: double.infinity,
                          child: hours != null
                              ? HoursLine(hours: hours, trip: _trip)
                              : third.isNotEmpty
                                  ? Text(third,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: muted)
                                  : _asking
                                      ? const Align(
                                          alignment: Alignment.centerLeft,
                                          child: SizedBox(
                                            width: 170,
                                            height: 12,
                                            child: Shimmer(radius: 6),
                                          ),
                                        )
                                      : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  LuxRoundButton(
                    icon: Symbols.close_rounded,
                    tooltip: S.of('close'),
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              GoButtons(
                place: place,
                from: widget.from,
                onTime: (s) => setState(() => _trip = s),
                onTo: () {
                  Navigator.of(context).pop();
                  widget.onRoute(_place);
                },
                onFrom: () {
                  Navigator.of(context).pop();
                  widget.onFrom(_place);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: actions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => actions[i],
          ),
        ),
        PhotoStrip(
          photos: row,
          loading: _awaiting,
          onTap: _openPhoto,
          onNearEnd: _morePhotos,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
        if (isBuilding &&
            ((_bld?.levels ?? 0) > 0 || (_bld?.heightM ?? 0) > 0)) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if ((_bld?.levels ?? 0) > 0)
                _InfoChip(
                  icon: Symbols.layers_rounded,
                  label: '${S.of('floors')}: ${_bld!.levels}',
                ),
              if ((_bld?.heightM ?? 0) > 0)
                _InfoChip(
                  icon: Symbols.height_rounded,
                  label:
                      '${S.of('heightM')}: ${_bld!.heightM!.round()} ${S.of('m')}',
                ),
            ],
          ),
        ],
              if (_fuel != null)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      title: pt('fuelPrices'),
                      child: FuelCard(station: _fuel!, mine: state.fuel),
                    ),
                  ),
                ),
              if (_plugs.isNotEmpty)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      title: pt('plugsNow'),
                      child: PlugsCard(plugs: _plugs),
                    ),
                  ),
                ),
              if (facts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in facts)
                        _InfoChip(
                          icon: _kindKey == 'charging'
                              ? Symbols.ev_station_rounded
                              : Symbols.local_parking_rounded,
                          label: f,
                        ),
                    ],
                  ),
                ),
              if (hours != null || det?.openingHours != null)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: hours != null
                            ? HoursCard(hours: hours)
                            : Text('${pt('hours')}: ${plainHours(det!.openingHours!)}',
                                style: muted),
                      ),
                    ),
                  ),
                ),
              if (_opinions?.hygiene case final level?)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      child: HygieneRow(
                          level: level, at: _opinions!.checked!),
                    ),
                  ),
                ),
              if (_opinions?.reviews.isNotEmpty ?? false)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      title: pt('reviews'),
                      child: ReviewsCard(opinions: _opinions!),
                    ),
                  ),
                ),
        if (_wiki != null && _wiki!.hasAny)
          _Reveal(
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _WikiCard(
                wiki: _wiki!,
                onOpen: _wiki!.pageUrl == null
                    ? null
                    : () => _launch(_wiki!.pageUrl!),
              ),
            ),
          ),
              if (amenities.isNotEmpty)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _Group(
                      title: pt('amenities'),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final a in amenities) _AmenityChip(keyName: a),
                        ],
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _Group(
                  child: Column(
                    children: [
                      for (var i = 0; i < contacts.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 44,
                            color: t.outline.withValues(alpha: 0.35),
                          ),
                        contacts[i],
                      ],
                    ],
                  ),
                ),
              ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _SaveChip(
                icon: Symbols.home_rounded,
                label: S.of('home'),
                active: state.home != null &&
                    (state.home!.lat - place.lat).abs() < 1e-6 &&
                    (state.home!.lon - place.lon).abs() < 1e-6,
                onTap: () {
                  state.setHome(place.copyWith(
                      name: _savedName('home'), subtitle: _subtitle, kind: 'home'));
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(S.of('homeSet')),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SaveChip(
                icon: Symbols.work_rounded,
                label: S.of('work'),
                active: state.work != null &&
                    (state.work!.lat - place.lat).abs() < 1e-6 &&
                    (state.work!.lon - place.lon).abs() < 1e-6,
                onTap: () {
                  state.setWork(place.copyWith(
                      name: _savedName('work'), subtitle: _subtitle, kind: 'work'));
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(S.of('workSet')),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Symbols.info_rounded, size: 14, color: t.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                pt('sources'),
                style: TextStyle(fontSize: 11.5, color: t.textMuted),
              ),
            ),
            TextButton(
              onPressed: () => _launch(_fixUrl(det)),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                pt('fix'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: t.primary,
                ),
              ),
            ),
          ],
        ),
            ],
          ),
        ),
      ],
    );
  }

  void _openPhoto(String url) {
    final ref = streetRef(url);
    if (ref != null) {
      openStreetView(
        context,
        collection: ref.collection,
        id: ref.id,
        host: ref.host,
        targetLat: widget.place.lat,
        targetLon: widget.place.lon,
      );
      return;
    }
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => _PhotoViewer(
          photos: _shown,
          start: url,
          onNearEnd: _morePhotos,
        ),
        transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c),
      ),
    );
  }

}

/// v6: THE WIKI CARD — what Wikipedia / Wikidata know about the place:
/// one-line description, a short story, the flag + coat of arms of a city
/// and its population. Tap the header to open the full article.
class _WikiCard extends StatelessWidget {
  const _WikiCard({required this.wiki, this.onOpen});

  final PlaceWiki wiki;
  final VoidCallback? onOpen;

  String _fmt(int n) =>
      n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ' ');

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.outline.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: source + open-the-article action.
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                Icon(Symbols.menu_book_rounded, size: 16, color: t.primary),
                const SizedBox(width: 7),
                Text(
                  S.of('fromWikipedia'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                    color: t.primary,
                  ),
                ),
                const Spacer(),
                if (onOpen != null) ...[
                  Text(
                    S.of('readMore'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: t.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Symbols.chevron_right_rounded,
                      size: 17, color: t.primary),
                ],
              ],
            ),
          ),
          // Flag + coat of arms + the one-line description.
          if (wiki.flagUrl != null ||
              wiki.emblemUrl != null ||
              (wiki.description != null && wiki.description!.isNotEmpty) ||
              wiki.population != null) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (wiki.flagUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: CachedPicture(
                      url: wiki.flagUrl!,
                      width: 42,
                      height: 28,
                      fit: BoxFit.cover,
                    ),
                  ),
                if (wiki.flagUrl != null && wiki.emblemUrl != null)
                  const SizedBox(width: 8),
                if (wiki.emblemUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: CachedPicture(
                      url: wiki.emblemUrl!,
                      width: 30,
                      height: 30,
                      fit: BoxFit.contain,
                    ),
                  ),
                if ((wiki.flagUrl != null || wiki.emblemUrl != null) &&
                    (wiki.description != null && wiki.description!.isNotEmpty))
                  const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (wiki.description != null &&
                          wiki.description!.isNotEmpty)
                        Text(
                          wiki.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (wiki.population != null) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(Symbols.groups_rounded,
                                size: 13, color: t.textMuted),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${S.of('population')}: ${_fmt(wiki.population!)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: t.textMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
          // The story.
          if (wiki.extract != null && wiki.extract!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              wiki.extract!,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: t.onBackground.withValues(alpha: 0.88),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: t.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: t.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Chip that assigns the place as home / work. Green/red accents mirror the
/// map icons (lux-home / lux-work) so the connection is obvious.
class _SaveChip extends StatelessWidget {
  const _SaveChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final accent = icon == Symbols.home_rounded
        ? const Color(0xFF2E9E62)
        : const Color(0xFFE2543E);
    return Material(
      color: active ? accent.withValues(alpha: 0.16) : t.surfaceAlt,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? accent : t.outline.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: active ? accent : t.textMuted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  active ? '${S.of('set')} ✓' : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: active ? accent : t.onBackground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: c),
      ),
      child: child,
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.child, this.title});
  final Widget child;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: EdgeInsets.fromLTRB(14, title == null ? 4 : 12, 14, title == null ? 4 : 14),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: t.textMuted,
              ),
            ),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.trailing,
    this.link = false,
  });

  final IconData icon;
  final String label, value;
  final VoidCallback? onTap;
  final IconData? trailing;
  final bool link;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 20, color: t.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(fontSize: 11.5, color: t.textMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: link ? t.primary : t.onBackground,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Icon(trailing, size: 18, color: t.textMuted)
            else if (link)
              Icon(Symbols.chevron_right_rounded, size: 20, color: t.textMuted),
          ],
        ),
      ),
    );
  }
}

class _AmenityChip extends StatelessWidget {
  const _AmenityChip({required this.keyName});
  final String keyName;

  static const _icons = <String, IconData>{
    'terrace': Symbols.deck_rounded,
    'wifi': Symbols.wifi_rounded,
    'cards': Symbols.credit_card_rounded,
    'wheelchair': Symbols.accessible_rounded,
    'wheelchairPart': Symbols.accessible_rounded,
    'dogs': Symbols.pets_rounded,
    'takeaway': Symbols.takeout_dining_rounded,
    'delivery': Symbols.delivery_dining_rounded,
    'vegetarian': Symbols.eco_rounded,
    'vegan': Symbols.eco_rounded,
    'aircon': Symbols.ac_unit_rounded,
    'nosmoking': Symbols.smoke_free_rounded,
    'toilets': Symbols.wc_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.outline.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icons[keyName] ?? Symbols.check_circle_rounded,
              size: 16, color: t.primary),
          const SizedBox(width: 6),
          Text(
            pt(keyName),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.photos,
    required this.start,
    required this.onNearEnd,
  });
  final ValueNotifier<List<String>> photos;
  final String start;
  final VoidCallback onNearEnd;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _pc;
  late int _i;
  final List<String> _all = [];

  /// Late pictures join at the end, so the open page never moves.
  void _join() {
    final more = [
      for (final u in widget.photos.value)
        if (streetRef(u) == null && !_all.contains(u)) u,
    ];
    if (more.isEmpty) return;
    _all.addAll(more);
    if (mounted) setState(() {});
  }

  void _turned(int i) {
    setState(() => _i = i);
    unawaited(_credit());
    if (i >= _all.length - 3) widget.onNearEnd();
  }

  Future<void> _credit() async {
    final near = _all.skip(math.max(0, _i - 5)).take(30);
    if (await PhotoCredits.I.ask(near) && mounted) setState(() {});
  }

  Widget _signature(BuildContext context) {
    final c = PhotoCredits.I.of(_all[_i]);
    if (c.line.isEmpty) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: c.page.isEmpty
          ? null
          : () => launchUrl(Uri.parse(c.page),
              mode: LaunchMode.externalApplication),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          c.line,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _all.addAll(widget.photos.value.where((u) => streetRef(u) == null));
    widget.photos.addListener(_join);
    _i = _all.indexOf(widget.start).clamp(0, _all.length);
    if (_i >= _all.length - 3) widget.onNearEnd();
    _pc = PageController(initialPage: _i);
    unawaited(_credit());
  }

  @override
  void dispose() {
    widget.photos.removeListener(_join);
    _pc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pc,
            itemCount: _all.length,
            onPageChanged: _turned,
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: FutureBuilder<Uint8List?>(
                  future: PhotoCache.I.get(_all[i]),
                  builder: (_, snap) => snap.data == null
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : Image.memory(snap.data!, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: top + 8,
            child: Material(
              color: Colors.black.withValues(alpha: 0.5),
              shape: const CircleBorder(),
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Symbols.close_rounded, color: Colors.white),
              ),
            ),
          ),
          if (_all.isNotEmpty)
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.paddingOf(context).bottom + 14,
              child: Center(child: _signature(context)),
            ),
          if (_all.length > 1)
            Positioned(
              right: 16,
              top: top + 18,
              child: Text(
                '${_i + 1}/${_all.length}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
