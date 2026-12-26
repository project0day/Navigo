/// Place card: shows the picked POI / dropped pin / SELECTED BUILDING with
/// actions, live photos (Wikimedia Commons) and internet details (OSM).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/strings.dart';
import '../core/lux_theme.dart';
import '../places/address.dart';
import '../places/opening_hours.dart';
import '../places/photo_cache.dart';
import '../places/pin_names.dart';
import '../places/place_text.dart';
import '../places/street_photos.dart';
import '../places/place_media.dart';
import '../places/wiki.dart';
import '../route/nav_notifications.dart';
import 'place_editor.dart';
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
  ValueChanged<LuxPlace>? onPlan,
  BuildingInfo? building,
}) {
  return showLuxSheet(
    context: context,
    tag: 'place',
    builder: (_) => PlaceSheet(
      place: place,
      onRoute: onRoute,
      onPlan: onPlan,
      building: building,
    ),
  );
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
    this.onPlan,
    this.building,
  });

  final LuxPlace place;
  final ValueChanged<LuxPlace> onRoute;

  final ValueChanged<LuxPlace>? onPlan;

  /// v5.9: building specifics when the user picked a footprint on the map.
  final BuildingInfo? building;

  @override
  State<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<PlaceSheet> {
  /// v5.8: the pin color the user picked for this place (favorites).
  int _colorIdx = 0;

  /// v5.9: photo carousel position.
  int _photoPage = 0;

  List<String> _photos = const [];

  final Set<String> _queued = {};

  final Map<String, int> _photoRank = {};

  late String _name;
  late String _subtitle;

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

    if (st.onlineInfoOn) {
      final split = PlaceMedia().bundleSplit(
        lat: widget.place.lat,
        lon: widget.place.lon,
        name: tappedName,
        category: widget.place.kind == 'poi'
            ? widget.place.subtitle
            : widget.place.category,
        locale: st.locale.languageCode,
        onPhotos: (urls, r) {
          if (mounted) _queuePhotos(urls, rank: r);
        },
        onWiki: (w) {
          if (mounted && _wiki == null) setState(() => _wiki = w);
        },
      );
      final cls = widget.place.subtitle.toLowerCase();
      final cityTap = widget.place.kind != 'poi' &&
          const ['city', 'town', 'village', 'suburb', 'quarter', 'country',
                  'state', 'region']
              .any(cls.contains);
      if (!cityTap) {
        final streetF = StreetPhotos.I.near(widget.place.lat, widget.place.lon);
        Future.wait<Object?>([
          streetF,
          split.wiki
              .timeout(const Duration(seconds: 7), onTimeout: () => null)
              .catchError((_) => null),
        ]).then((r) {
          final u = r[0] as List<String>;
          if (!mounted || u.isEmpty) return;
          final own = _photoRank.keys.where((k) => !StreetPhotos.isStreet(k));
          if (own.length >= 2) return;
          _queuePhotos(u.take(own.isEmpty ? 3 : 2).toList(), rank: 4);
        });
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
        setState(() {
          _det = det;
          if (det.address.isNotEmpty) _subtitle = det.address;
          final n = det.name;
          if (_isGenericName(_name)) {
            if (n != null && n.isNotEmpty && !det.street.contains(n)) {
              _name = n;
            } else if (det.street.isNotEmpty) {
              _name = det.street;
            }
          }
        });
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
        _queuePhotos(w?.photos ?? const <String>[]);
        _lateWikiIfNeeded();
      });
    } else {
      _detF = Future<PlaceDetails>.value(const PlaceDetails());
      _wikiF = Future<PlaceWiki?>.value(null);
    }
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
      if (_queued.contains(u)) continue;
      _queued.add(u);
      // ignore: discarded_futures
      PhotoCache.I.get(u).then((b) {
        if (!mounted) return;
        if (b == null) return; // dead URL — it was never shown at all
        if (_photos.contains(u)) return;
        final ordered = [..._photos, u]..sort(
          (x, y) => _rankOf(x).compareTo(_rankOf(y)),
        );
        setState(() => _photos = ordered);
      });
    }
  }

  String _categoryLabel(String cls) => pt(categoryKey(cls));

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
            ? placeCategoryIcon(place.subtitle)
            : (_searchCat != null
                ? placeCategoryIcon(_searchCat!)
                : Symbols.location_on_rounded));

    final hours = OpeningHours.parse(det?.openingHours);
    final phone = det?.phone?.split(';').first.trim();
    final site = det?.website;
    final menu = tags['website:menu'] ?? tags['menu:url'] ?? tags['contact:menu'];
    final email = tags['email'] ?? tags['contact:email'];
    final insta = tags['contact:instagram'] ?? tags['instagram'];
    final amenities = amenitiesOf(tags);
    final dist = _distanceText(state);

    final category = place.kind == 'poi'
        ? _categoryLabel(place.subtitle)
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
      _ActionBtn(
        icon: Symbols.directions_rounded,
        label: pt('route'),
        primary: true,
        onTap: () {
          Navigator.of(context).pop();
          widget.onRoute(place);
        },
      ),
      if (phone != null && phone.isNotEmpty)
        _ActionBtn(
          icon: Symbols.call_rounded,
          label: pt('call'),
          onTap: () =>
              _launch('tel:${phone.replaceAll(RegExp(r'[^+\d]'), '')}'),
        ),
      if (site != null)
        _ActionBtn(
          icon: Symbols.language_rounded,
          label: pt('site'),
          onTap: () => _launch(site),
        ),
      _ActionBtn(
        icon: Symbols.bookmark_rounded,
        label: isFav ? pt('saved') : pt('save'),
        active: isFav,
        activeColor:
            kFavPinColors[_colorIdx.clamp(0, kFavPinColors.length - 1)],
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
      _ActionBtn(
        icon: Symbols.ios_share_rounded,
        label: pt('share'),
        onTap: _share,
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _photos.isEmpty
              ? const SizedBox(width: double.infinity)
              : _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _hero(),
                  ),
                ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    t.primary.withValues(alpha: 0.26),
                    t.primary.withValues(alpha: 0.12),
                  ],
                ),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(headIcon, color: t.primary, size: 26, fill: 1),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Text(
                      _name,
                      key: ValueKey(_name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: t.textMuted,
                        ),
                      ),
                    ),
                  if (place.kind != 'poi' && !isBuilding && address.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                    ),
                  if (hours != null)
                    _Reveal(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: _StatusLine(hours: hours),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          child: Row(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: actions[i]),
              ],
            ],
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
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (det?.openingHours != null)
                _Reveal(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _HoursCard(
                      hours: hours,
                      raw: det!.openingHours!,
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
            ],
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
        if (widget.onPlan != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: t.onBackground,
                side: BorderSide(color: t.outline.withValues(alpha: 0.7)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () {
                Navigator.of(context).pop();
                widget.onPlan!(place);
              },
              icon: Icon(Symbols.alt_route_rounded,
                  size: 19, color: t.primary),
              label: Text(
                S.of('planRoute'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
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
          photos: _photos.where((u) => streetRef(u) == null).toList(),
          start: url,
        ),
        transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c),
      ),
    );
  }

  Widget _hero() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: 200,
        child: Stack(
          children: [
            PageView.builder(
              itemCount: _photos.length,
              onPageChanged: (i) => setState(() {
                _photoPage = i.clamp(0, _photos.length - 1);
              }),
              itemBuilder: (context, i) {
                final url = _photos[i];
                return GestureDetector(
                  onTap: () => _openPhoto(url),
                  child: _CachedPhoto(
                  key: ValueKey(url),
                  url: url,
                  onDead: () {
                    if (!mounted) return;
                    setState(() {
                      _photos = List.of(_photos)..remove(url);
                      if (_photoPage >= _photos.length) {
                        _photoPage = (_photos.length - 1).clamp(0, 1 << 30);
                      }
                    });
                  },
                ),
                );
              },
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 56,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0x66000000)],
                    ),
                  ),
                ),
              ),
            ),
            if (StreetPhotos.isStreet(_photos[_photoPage.clamp(0, _photos.length - 1)]))
              Positioned(
                left: 10,
                top: 10,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Symbols.threesixty_rounded,
                          size: 15,
                          color: Colors.white,
                          shadows: [Shadow(blurRadius: 4)]),
                      const SizedBox(width: 4),
                      Text(
                        _photos[_photoPage.clamp(0, _photos.length - 1)]
                                .contains('&s=mly')
                            ? 'Mapillary'
                            : 'Panoramax',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.9),
                          shadows: const [Shadow(blurRadius: 4)],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_photos.length > 8)
              Positioned(
                right: 10,
                bottom: 10,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${_photoPage + 1}/${_photos.length}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            if (_photos.length > 1 && _photos.length <= 8)
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                child: IgnorePointer(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _photos.length && i < 8; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == _photoPage ? 16 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                                alpha: i == _photoPage ? 0.95 : 0.55),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CachedPhoto extends StatefulWidget {
  const _CachedPhoto({
    super.key,
    required this.url,
    required this.onDead,
  });

  final String url;
  final VoidCallback onDead;

  @override
  State<_CachedPhoto> createState() => _CachedPhotoState();
}

class _CachedPhotoState extends State<_CachedPhoto> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final b = await PhotoCache.I.get(widget.url);
    if (!mounted) return;
    if (b == null) {
      // A dead URL is silently removed from the carousel by the parent.
      widget.onDead();
      return;
    }
    setState(() => _bytes = b);
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    if (b == null) {
      // Real photo incoming — the glowing placeholder lives INSIDE the
      // section, never instead of it.
      return const _ShimmerBox(height: double.infinity, radius: 0);
    }
    return Image.memory(
      b,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) {
        // Decoding failed although the download succeeded — same rule:
        // drop the page instead of showing a broken icon.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onDead();
        });
        return const SizedBox.shrink();
      },
    );
  }
}

class _ShimmerBox extends StatefulWidget {
  const _ShimmerBox({
    required this.height,
    required this.radius,
  });

  final double height;
  final double radius;

  @override
  State<_ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<_ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final glow = t.primary.withValues(alpha: 0.16);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Container(
        height: widget.height,
        color: t.surfaceAlt,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) {
              // The sweep travels from -40% to +140% of the width.
              final w = box.maxWidth;
              final dx = -0.4 * w + 1.8 * w * _c.value;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          glow.withValues(alpha: 0.0),
                          glow,
                          Colors.white.withValues(alpha: t.isDark ? 0.06 : 0.55),
                          glow,
                          glow.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.32, 0.5, 0.68, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: dx,
                    top: 0,
                    bottom: 0,
                    width: w * 0.7,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              Colors.transparent,
                              Colors.white.withValues(
                                  alpha: t.isDark ? 0.10 : 0.75),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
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
                    child: Image.network(
                      wiki.flagUrl!,
                      width: 42,
                      height: 28,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                if (wiki.flagUrl != null && wiki.emblemUrl != null)
                  const SizedBox(width: 8),
                if (wiki.emblemUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.network(
                      wiki.emblemUrl!,
                      width: 30,
                      height: 30,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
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

const _kOpen = Color(0xFF2FB869);
const _kClosed = Color(0xFFE5484D);

bool _allDay(OpeningHours h) => h.week
    .every((d) => d.length == 1 && d[0].$1 == 0 && d[0].$2 >= 1440);

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.hours});
  final OpeningHours hours;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final s = hours.statusAt(DateTime.now());
    final today = DateTime.now().weekday - 1;
    final String head;
    String? tail;
    if (_allDay(hours)) {
      head = pt('open24');
    } else if (s.open) {
      head = pt('open');
      if (s.changeAt != null) {
        tail = pt('until', {'t': OpeningHours.hhmm(s.changeAt!)});
      }
    } else {
      head = pt('closed');
      if (s.changeAt != null) {
        final tm = OpeningHours.hhmm(s.changeAt!);
        tail = s.changeDay == today
            ? pt('opensAt', {'t': tm})
            : pt('opensDay', {
                'd': pt('d${s.changeDay}').toLowerCase(),
                't': tm,
              });
      }
    }
    final c = s.open ? _kOpen : _kClosed;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: head,
            style: TextStyle(color: c, fontWeight: FontWeight.w700),
          ),
          if (tail != null)
            TextSpan(
              text: ' · $tail',
              style: TextStyle(color: t.textMuted),
            ),
        ],
      ),
      style: const TextStyle(fontSize: 13.5),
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

class _HoursCard extends StatefulWidget {
  const _HoursCard({required this.hours, required this.raw});
  final OpeningHours? hours;
  final String raw;

  @override
  State<_HoursCard> createState() => _HoursCardState();
}

class _HoursCardState extends State<_HoursCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final h = widget.hours;
    final today = DateTime.now().weekday - 1;
    final summary = h == null
        ? widget.raw
        : (_allDay(h) ? pt('open24') : (h.dayText(today) ?? pt('dayOff')));
    return _Group(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: h == null || _allDay(h)
                ? null
                : () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(Symbols.schedule_rounded, size: 20, color: t.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pt('hours'),
                          style: TextStyle(fontSize: 11.5, color: t.textMuted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summary,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (h != null && !_allDay(h))
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: Icon(Symbols.expand_more_rounded,
                          color: t.textMuted),
                    ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_open || h == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      children: [
                        for (var d = 0; d < 7; d++) _dayRow(t, h, d, today),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _dayRow(LuxTheme t, OpeningHours h, int d, int today) {
    final txt = h.dayText(d);
    final isToday = d == today;
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: isToday ? t.primary.withValues(alpha: 0.12) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              pt('d$d'),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                color: isToday ? t.primary : t.onBackground,
              ),
            ),
          ),
          Text(
            txt ?? pt('dayOff'),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              color: txt == null ? _kClosed : (isToday ? t.primary : t.onBackground),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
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

class _ActionBtn extends StatelessWidget {
  const _ActionBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.active = false,
    this.activeColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary, active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final fg = primary
        ? t.onPrimary
        : (active ? (activeColor ?? t.primary) : t.primary);
    final bg = primary
        ? t.primary
        : (active
            ? (activeColor ?? t.primary).withValues(alpha: 0.16)
            : t.surfaceAlt);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: 62,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 23, color: fg, fill: primary || active ? 1 : 0),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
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
  const _PhotoViewer({required this.photos, required this.start});
  final List<String> photos;
  final String start;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _pc;
  late int _i;

  @override
  void initState() {
    super.initState();
    _i = widget.photos.indexOf(widget.start).clamp(0, widget.photos.length);
    _pc = PageController(initialPage: _i);
  }

  @override
  void dispose() {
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
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (_, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: FutureBuilder<Uint8List?>(
                  future: PhotoCache.I.get(widget.photos[i]),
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
          if (widget.photos.length > 1)
            Positioned(
              right: 16,
              top: top + 18,
              child: Text(
                '${_i + 1}/${widget.photos.length}',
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
