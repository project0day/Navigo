library;

import 'dart:async';

import 'fuel_parts.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/geo_math.dart';
import '../core/lux_theme.dart';
import '../core/place_icons.dart';
import '../core/strings.dart';
import '../places/brand_names.dart';
import '../places/chargers.dart';
import '../places/french_places.dart';
import '../places/address.dart';
import '../places/geocoding.dart';
import '../places/place_facts.dart';
import '../places/rentals.dart';
import '../places/fuel.dart';
import '../places/along.dart';
import '../places/nearby.dart';
import '../offline/place_index.dart';
import '../places/tiles_near.dart';
import '../places/pin_names.dart';
import '../places/place_text.dart';
import '../places/world_places.dart';
import '../places/search_text.dart';
import '../route/travel_times.dart';
import 'found_sheet.dart';
import 'kind_art.dart';
import 'place_sheet.dart' show placeCategoryIcon;
import 'widgets.dart';

Future<LuxPlace?> openPlaceSearch(BuildContext context,
        {LuxCam? camera,
        String query = '',
        String? hint,
        bool withDevice = false,
        ValueChanged<PastTrip>? onTrip,
        ValueChanged<FoundList>? onList,
        ValueChanged<String>? onAlong,
        String? kind,
        LuxPlace? around}) =>
    Navigator.of(context).push<LuxPlace>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlaceSearchPage(
          camera: camera,
          query: query,
          hint: hint,
          withDevice: withDevice,
          onTrip: onTrip,
          onList: onList,
          onAlong: onAlong,
          kind: kind,
          around: around,
        ),
      ),
    );

class PlaceSearchPage extends StatefulWidget {
  const PlaceSearchPage({
    super.key,
    this.camera,
    this.query = '',
    this.hint,
    this.withDevice = false,
    this.onTrip,
    this.onList,
    this.onAlong,
    this.kind,
    this.around,
  });

  /// Places of one kind go to the map; the page closes.
  final ValueChanged<FoundList>? onList;

  /// Places of a kind along the route, when there is one.
  final ValueChanged<String>? onAlong;

  /// Opens on places of this kind near [around].
  final String? kind;
  final LuxPlace? around;

  /// Lists the past trips; the page closes when one is chosen.
  final ValueChanged<PastTrip>? onTrip;

  final String? hint;

  /// Offers the current location as an answer.
  final bool withDevice;

  /// Searched for as soon as the page opens.
  final String query;

  /// Live camera — the anchor when there is no GPS fix yet.
  final LuxCam? camera;

  @override
  State<PlaceSearchPage> createState() => _PlaceSearchPageState();
}

class _PlaceSearchPageState extends State<PlaceSearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  // Autofocus on a page that is still animating in is unreliable on some
  // devices (the IME never shows) — an explicit FocusNode + a post-frame
  // requestFocus is deterministic.
  final FocusNode _focus = FocusNode();
  final Geocoding _geo = Geocoding();
  Timer? _timer;
  int _token = 0;
  List<LuxPlace> _remote = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ctrl.text = widget.query;
    _ctrl.addListener(_onTextChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(PinNames.resolve(context.read<AppState>(), _geo));
      _askTimes();
      unawaited(_gather());
      if (widget.kind != null) {
        _showKind(widget.kind!);
      } else if (widget.query.isEmpty) {
        _focus.requestFocus();
      } else {
        _searchRemote(widget.query.trim(), submitted: true);
      }
    });
  }

  void _onTextChanged() => setState(() {});

  /// Names around are looked up on the phone itself.
  Future<void> _gather() async {
    final st = context.read<AppState>();
    final at = _anchor(st);
    if (at != null && st.onlineInfoOn) unawaited(WorldPlaces.I.gather(at.lat, at.lon));
    if (at == null || !await TilesNear.gather(at.lat, at.lon)) return;
    await PlaceIndex.build();
  }

  /// Travel time to home and to work, by their kind.
  final Map<String, double> _times = {};

  void _askTimes() {
    final st = context.read<AppState>();
    final from = st.lastGps;
    if (from == null) return;
    for (final p in [?st.home, ?st.work]) {
      TravelTimes.to(p, from, st.mode).then((s) {
        if (s != null && mounted) setState(() => _times[p.kind] = s);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// My position decides the ranking — a fix first, the visible map second.
  LuxCam? _anchor(AppState state) {
    final a = widget.around;
    if (a != null) return LuxCam(lat: a.lat, lon: a.lon, zoom: 15);
    return state.lastGps ?? widget.camera;
  }

  void _onChanged(String q) {
    _timer?.cancel();
    _kind = null;
    _timer = Timer(
      const Duration(milliseconds: 300),
      () => _searchRemote(q.trim()),
    );
  }

  final Nearby _nearby = Nearby();

  /// The category being shown, null for a text search.
  String? _kind;

  /// Lists places of one kind nearby, or in the town called [where].
  Future<void> _showKind(String key,
      {String where = '', Set<String> wants = const {}}) async {
    final onAlong = widget.onAlong;
    if (wants.contains('along') && onAlong != null && kAlong.contains(key)) {
      Navigator.of(context).pop();
      onAlong(key);
      return;
    }
    var at = _anchor(context.read<AppState>());
    if (at == null && where.isEmpty) return;
    _timer?.cancel();
    _focus.unfocus();
    final token = ++_token;
    setState(() {
      _kind = key;
      _stations = const [];
      _remote = [];
      _busy = true;
    });
    _ctrl.text = where.isEmpty ? pt(key) : '${pt(key)} · $where';
    if (where.isNotEmpty) {
      final town = await _geo.town(where,
          near: at, language: S.current.languageCode);
      if (!mounted || token != _token) return;
      if (town != null) at = LuxCam(lat: town.lat, lon: town.lon, zoom: 13);
    }
    if (key == 'fuel' && at != null) {
      if (await _showFuel(at.lat, at.lon, token)) return;
      if (!mounted || token != _token) return;
    }
    var res = at == null ? null : await _around(key, at.lat, at.lon);
    if (at != null && kNearby.containsKey(key) && (res == null || res.length < 3)) {
      // Far from towns the circle has to be wider than the map around.
      final more = await _nearby.find(key, at.lat, at.lon);
      if (more != null && more.length > (res?.length ?? 0)) res = more;
    }
    if (!mounted || token != _token) return;
    var shown = {...wants}..remove('along');
    if (shown.contains('free') && res != null) {
      final free = [
        for (final p in res)
          if (const {'no', 'free'}.contains(Nearby.tagsOf(p)['fee'])) p,
      ];
      if (free.isEmpty) {
        shown.remove('free');
      } else {
        res = free;
      }
    }
    final onList = widget.onList;
    if (onList != null && res != null && res.isNotEmpty) {
      onList(FoundList(key, res,
          wants: shown,
          title: !shown.contains('free')
              ? null
              : '${pt(key)} · ${pt('wantFree')}'));
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _remote = res ?? [];
      _busy = false;
    });
  }

  /// The open tables know hours and telephones, the map itself always
  /// answers: both are asked at once.
  Future<List<LuxPlace>?> _around(String key, double lat, double lon) async {
    if (Rentals.knows(key)) return Rentals.I.near(key, lat, lon);
    if (key == 'charging') {
      final own = await Chargers.I.near(lat, lon);
      if (own != null && own.isNotEmpty) return own;
    }
    final online = context.read<AppState>().onlineInfoOn;
    final wide = FrenchPlaces.I.near(key, lat, lon);
    final map = await TilesNear.find(key, lat, lon, max: 40);
    final full = await wide;
    if (full != null && full.length >= 3) {
      // Beyond the last known place the map would only add bare names.
      final end = full.last.distanceKm ?? 0;
      return PlaceFacts.merge(
          [for (final p in map ?? const <LuxPlace>[]) if ((p.distanceKm ?? 0) <= end) p], full);
    }
    final world = !online
        ? Future<List<LuxPlace>?>.value()
        : WorldPlaces.I
            .near(key, lat, lon)
            .timeout(const Duration(seconds: 7), onTimeout: () => null);
    if (map == null || map.isEmpty) return await world ?? map;
    // Elsewhere one request fills in the whole list, if a server answers.
    final far = (map.last.distanceKm ?? 1) * 1000 + 100;
    final known = await _nearby
        .all(key, lat, lon, far.clamp(300, 15000).ceil())
        .timeout(const Duration(seconds: 5), onTimeout: () => null)
        .catchError((Object _) => null);
    final rows = known == null || known.isEmpty ? map : PlaceFacts.merge(map, known);
    // Up to the last place of the map: past it the list would lose its order.
    return PlaceFacts.merge([
      for (final p in await world ?? const <LuxPlace>[])
        if (map.length < 5 || (p.distanceKm ?? 0) * 1000 <= far) p,
    ], rows);
  }

  /// Streets and house numbers of the first rows, one by one.
  void _fill(List<LuxPlace> rows, int token) {
    if (!context.read<AppState>().onlineInfoOn) return;
    for (final p in rows.take(8)) {
      final c = p.category;
      if (c == null || c == 'street' || Nearby.tagsOf(p)['name'] == null) continue;
      PlaceFacts.address(p).then((ok) {
        if (ok && mounted && token == _token) setState(() {});
      });
    }
  }

  List<FuelStation> _stations = const [];
  bool _cheap = false;

  /// Stations with their prices. False where the feed has none.
  Future<bool> _showFuel(double lat, double lon, int token) async {
    var all = await FuelPrices.I.near(lat, lon) ?? const <FuelStation>[];
    if (all.length < 6 && FuelPrices.covers(lat, lon)) {
      all = await FuelPrices.I.near(lat, lon, km: 30) ?? all;
    }
    if (!mounted || token != _token) return true;
    if (all.isEmpty) return false;
    List<LuxPlace> rows(List<LuxPlace> named) => [
          for (final s in all)
            LuxPlace(
              name: _brandAt(named, s) ?? pt('fuel'),
              subtitle: s.address,
              lat: s.lat,
              lon: s.lon,
              category: 'fuel',
              distanceKm: distanceM(lat, lon, s.lat, s.lon) / 1000,
            ),
        ];
    setState(() {
      _stations = all;
      _remote = rows(const []);
      _busy = false;
    });
    // The feed has no brands, the map does.
    final named = await _nearby.all('fuel', lat, lon,
        (distanceM(lat, lon, all.last.lat, all.last.lon) + 200).ceil());
    if (!mounted || token != _token || named == null) return true;
    setState(() => _remote = rows(named));
    return true;
  }

  static String? _brandAt(List<LuxPlace> named, FuelStation s) {
    String? best;
    var bestD = 150.0;
    for (final p in named) {
      final d = distanceM(s.lat, s.lon, p.lat, p.lon);
      if (d < bestD && p.name != pt('fuel')) {
        best = p.name;
        bestD = d;
      }
    }
    return best;
  }

  double? _priceOf(LuxPlace p, String fuel) =>
      FuelPrices.closest(_stations, p.lat, p.lon)?.prices[fuel]?.eur;

  /// Only stations that sell the fuel, in the chosen order.
  List<LuxPlace> _fuelRows(String fuel) {
    final out = [
      for (final p in _remote) if (_priceOf(p, fuel) != null) p,
    ];
    if (_cheap) {
      out.sort((a, b) {
        final c = _priceOf(a, fuel)!.compareTo(_priceOf(b, fuel)!);
        return c != 0 ? c : a.distanceKm!.compareTo(b.distanceKm!);
      });
    }
    return out;
  }

  Future<void> _searchRemote(String q, {bool submitted = false}) async {
    if (coordsIn(q) case (final a, final b)) {
      ++_token;
      final p = LuxPlace(
          name: Address.point(a, b), subtitle: pt('coordPoint'), lat: a, lon: b);
      if (submitted) return _pick(p);
      setState(() {
        _remote = [p];
        _busy = false;
      });
      return;
    }
    final kind = kindIn(q);
    if (submitted && kind != null && kind.exact) {
      return _showKind(kind.kind, wants: kind.wants);
    }
    final token = ++_token;
    if (q.length < 2) {
      setState(() {
        _remote = [];
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    final at = _anchor(context.read<AppState>());
    try {
      // A kind of place means those around, not whatever bears the word.
      var around = const <LuxPlace>[];
      if (kind != null && kind.where.isEmpty && at != null) {
        around = await _around(kind.kind, at.lat, at.lon) ?? const [];
        if (!mounted || token != _token) return;
        if (around.isNotEmpty) {
          setState(() => _remote = around);
          if (kind.exact) {
            setState(() => _busy = false);
            return;
          }
        }
      }
      final parts = _geo.live(
        q,
        near: at,
        language: S.current.languageCode,
        submitted: submitted,
      );
      await for (final res in parts) {
        if (!mounted || token != _token) return;
        setState(() => _remote = [...around.take(8), ...res]);
      }
      if (!mounted || token != _token) return;
      if (submitted && await _toMap(q, at, token)) return;
      if (!mounted || token != _token) return;
      setState(() => _busy = false);
      _fill(_remote, token);
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _remote = [];
        _busy = false;
      });
    }
  }

  /// "Search" on the keyboard: the places named by what was typed in full go
  /// to the map, a single one opens. A word only begun picks nothing: the
  /// list stays for the user to choose from.
  Future<bool> _toMap(String q, LuxCam? at, int token) async {
    final onList = widget.onList;
    if (onList == null || _remote.isEmpty) return false;
    final words = tokens(brandOf(q) ?? q);
    if (!_remote.any((p) => whole(words, p.name))) {
      _focus.unfocus();
      return false;
    }
    final all = [
      for (final p in await _geo.alike(q, _remote, near: at))
        if (whole(words, p.name)) p,
    ];
    if (!mounted || token != _token) return true;
    if (all.length > 1) {
      onList(FoundList(categoryKey(all.first.cls!), all, title: brandOf(q) ?? all.first.name));
      Navigator.of(context).pop();
      return true;
    }
    if (all.length == 1) {
      _pick(all.first);
      return true;
    }
    final named = [for (final p in _remote) if (whole(words, p.name)) p];
    if (_remote.length == 1 && named.length == 1) {
      _pick(named.first);
      return true;
    }
    _focus.unfocus();
    return false;
  }

  /// Saved places answer instantly, before the network does — that is half
  /// of why Google's list feels immediate.
  List<LuxPlace> _local(AppState state, String q) {
    if (q.length < 2) return [];
    final words = tokens(q);
    bool hit(LuxPlace p) {
      final own = p.kind == 'home' || p.kind == 'work' ? S.of(p.kind) : '';
      return hits(words, '$own ${p.name} ${p.subtitle}') == 1;
    }

    final mine = <LuxPlace?>[
      state.home,
      state.work,
      ...state.favorites,
    ].whereType<LuxPlace>().where(hit).toList();
    final seen = state.recents.where(hit).toList();
    return <LuxPlace>[...mine, ...seen];
  }

  final _wave = Wave();
  bool _noneYet = true;

  void _pick(LuxPlace p) {
    _focus.unfocus();
    Navigator.of(context).pop(p);
  }

  void _clear() {
    _ctrl.clear();
    _token++;
    _kind = null;
    _remote = [];
    _busy = false;
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final state = context.watch<AppState>();
    final q = _ctrl.text.trim();
    final searching = q.length >= 2;
    final local = _kind == null ? _local(state, q) : const <LuxPlace>[];
    final priced = _kind == 'fuel' && _stations.isNotEmpty;
    final remote = (priced ? _fuelRows(state.fuel) : _remote)
        .where((p) => !local.any((l) => l.lat == p.lat && l.lon == p.lon))
        .toList();
    if (_noneYet && remote.isNotEmpty) _wave.again();
    _noneYet = remote.isEmpty;
    final kind = searching && _kind == null ? kindIn(q) : null;
    final nothing = searching &&
        !_busy &&
        local.isEmpty &&
        remote.isEmpty &&
        kind == null;

    return Scaffold(
      backgroundColor: t.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Symbols.arrow_back_rounded,
                      size: 22,
                      color: t.onBackground,
                    ),
                  ),
                  Expanded(
                    child: _SearchField(
                      hint: widget.hint,
                      controller: _ctrl,
                      focusNode: _focus,
                      onChanged: _onChanged,
                      onSubmitted: (v) {
                        _timer?.cancel();
                        _searchRemote(v.trim(), submitted: true);
                      },
                      onClear: _clear,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 2,
              child: _busy && remote.isNotEmpty
                  ? LinearProgressIndicator(
                      color: t.primary,
                      backgroundColor: Colors.transparent,
                    )
                  : null,
            ),
            if (!searching || _kind != null)
              _KindChips(selected: _kind, onTap: _showKind),
            if (priced)
              FuelBar(
                state: state,
                cheap: _cheap,
                onCheap: (v) => setState(() => _cheap = v),
              ),
            Expanded(
              child: nothing
                  ? _EmptyState(query: q)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 20),
                      children: [
                        if (!searching)
                          ..._quickSection(state)
                        else ...[
                          if (kind != null)
                            _line(
                              art: kind.kind,
                              icon: placeCategoryIcon(kind.kind),
                              color: _catStyle(kind.kind, kind.kind, t).$2,
                              title: kind.where.isEmpty
                                  ? pt('kindNear', {'k': pt(kind.kind)})
                                  : '${pt(kind.kind)} · ${kind.where}',
                              onTap: () =>
                                  _showKind(kind.kind, where: kind.where, wants: kind.wants),
                              trailing: Icon(Symbols.chevron_right_rounded,
                                  size: 22, color: t.textMuted),
                            ),
                          if (local.isNotEmpty) ...[
                            for (final p in local.take(4)) _row(p, saved: true),
                          ],
                          if (remote.isNotEmpty || _busy) ...[
                            if (local.isNotEmpty) const _SectionGap(),
                            if (_busy && remote.isEmpty)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 18),
                                child: Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  ),
                                ),
                              )
                            else
                              for (final (i, p) in remote.indexed)
                                _wave(i, _row(p)),
                          ],
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _quickSection(AppState state) {
    final t = luxThemeOf(context);
    final own = [state.home, state.work].whereType<LuxPlace>().toList();
    final here = [
      if (widget.withDevice)
        _line(
          icon: Symbols.my_location_rounded,
          color: t.primary,
          title: S.of('myLocation'),
          onTap: () => _pick(devicePlace(state)),
        ),
      if (state.car case final car?)
        _line(
          icon: Symbols.directions_car_rounded,
          color: const Color(0xFF2F7DE1),
          title: pt('myCar'),
          sub: state.spot?.short.isNotEmpty ?? false
              ? state.spot!.short
              : car.subtitle,
          onTap: () => _pick(car),
          trailing: state.lastGps == null
              ? null
              : Text(
                  state.formatDistance(distanceM(state.lastGps!.lat,
                      state.lastGps!.lon, car.lat, car.lon)),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: t.textMuted,
                  ),
                ),
        ),
    ];
    final trips = widget.onTrip == null ? const <PastTrip>[] : state.trips;
    if (own.isEmpty &&
        state.favorites.isEmpty &&
        state.recents.isEmpty &&
        trips.isEmpty) {
      return [
        ...here,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 34),
          child: Center(
            child: Text(
              S.of('emptyFavorites'),
              style: TextStyle(color: t.textMuted, fontSize: 13.5),
            ),
          ),
        ),
      ];
    }
    return [
      ...here,
      for (final p in own) _row(p, saved: true),
      if (state.recents.isNotEmpty) ...[
        if (own.isNotEmpty) const _SectionGap(),
        _head(Symbols.history_rounded, S.of('recent')),
        for (final p in state.recents.take(8)) _row(p),
      ],
      if (trips.isNotEmpty) ...[
        if (own.isNotEmpty || state.recents.isNotEmpty) const _SectionGap(),
        _head(Symbols.route_rounded, pt('pastTrips')),
        for (final p in trips.take(_allTrips ? trips.length : 4))
          _tripRow(state, p),
        if (!_allTrips && trips.length > 4)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _allTrips = true),
              child: Text(pt('allTrips', {'n': '${trips.length}'})),
            ),
          ),
      ],
      if (state.favorites.isNotEmpty) ...[
        const _SectionGap(),
        _head(Symbols.star_rounded, S.of('favorites')),
        for (final p in state.favorites) _row(p, saved: true),
      ],
    ];
  }

  bool _allTrips = false;

  Widget _tripRow(AppState state, PastTrip trip) {
    final t = luxThemeOf(context);
    String name(LuxPlace p) => switch (p.kind) {
          'home' when state.home?.lat == p.lat => S.of('home'),
          'work' when state.work?.lat == p.lat => S.of('work'),
          _ => p.name,
        };
    final (icon, color) = switch (trip.mode) {
      TravelMode.car => (
          Symbols.directions_car_rounded,
          const Color(0xFF2F7DE1)
        ),
      TravelMode.bike => (
          Symbols.directions_bike_rounded,
          const Color(0xFFF08A24)
        ),
      TravelMode.foot => (
          Symbols.directions_walk_rounded,
          const Color(0xFF14A3A8)
        ),
      TravelMode.transit => (
          Symbols.directions_subway_rounded,
          const Color(0xFF8A5CF6)
        ),
    };
    final from = trip.from == null ? S.of('myLocation') : name(trip.from!);
    return Dismissible(
      key: ObjectKey(trip),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        decoration: BoxDecoration(
          color: const Color(0xFFE5484D),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Symbols.delete_rounded, color: Colors.white),
      ),
      onDismissed: (_) => state.removeTrip(trip),
      child: _line(
        icon: icon,
        color: color,
        title: [for (final s in trip.stops) name(s), name(trip.to)].join(' → '),
        sub: '${_tripTime(trip.at)} · ${pt('tripFrom', {'p': from})}',
        onTap: () {
          _focus.unfocus();
          Navigator.of(context).pop();
          widget.onTrip!(trip);
        },
        trailing: Icon(Symbols.directions_rounded,
            size: 24, fill: 1, color: t.primary),
      ),
    );
  }

  String _tripTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(d.year, d.month, d.day))
        .inDays;
    return switch (days) {
      0 => '${pt('today')}, ${two(d.hour)}:${two(d.minute)}',
      1 => '${pt('yesterday')}, ${two(d.hour)}:${two(d.minute)}',
      _ => '${two(d.day)}.${two(d.month)}',
    };
  }

  Widget _head(IconData icon, String text) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: t.textMuted),
          const SizedBox(width: 7),
          Text(
            text.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
              color: t.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(LuxPlace p, {bool saved = false}) {
    final t = luxThemeOf(context);
    final mine = p.kind == 'home' || p.kind == 'work'
        ? null
        : context.read<AppState>().favoriteAt(p);
    if (mine != null) {
      saved = true;
      if (p.name != mine.name || p.icon != mine.icon) p = mine;
    }
    final cat = p.cls;
    final key = cat == null
        ? null
        : (cat == 'street' ? 'street' : categoryKey(cat));
    final (IconData icon, Color color) = p.kind == 'home'
        ? (Symbols.home_rounded, const Color(0xFF2E9E62))
        : p.kind == 'work'
            ? (Symbols.work_rounded, const Color(0xFF8A5CF6))
            : saved
                ? (
                    placeIcon(p.icon),
                    kFavPinColors[
                        p.colorIdx.clamp(0, kFavPinColors.length - 1)],
                  )
                : _catStyle(key, cat, t);
    final catLabel = key == null || key == 'street' ? null : PlaceFacts.label(p);
    final addr = PlaceFacts.line(p);
    final live = saved ? null : Nearby.tagsOf(p)['facts'];
    final hours = live != null
        ? (open: true, text: live)
        : saved ? null : openState(Nearby.tagsOf(p));
    final own = p.kind == 'home'
        ? S.of('home')
        : p.kind == 'work'
            ? S.of('work')
            : null;
    final title = own ?? p.name;
    final named = own != null && !PinNames.isPin(p.name) && p.name != own;
    final sub = [
      ?catLabel,
      if (named) p.name,
      if (addr.isNotEmpty && addr != p.name) addr,
    ].join(' · ');
    final time = own == null ? null : _times[p.kind];
    final right = time != null
        ? context.read<AppState>().formatDuration(time)
        : p.distanceKm != null
            ? _distance(p.distanceKm!)
            : null;
    final price = _kind == 'fuel' && !saved
        ? _priceOf(p, context.read<AppState>().fuel)
        : null;
    return _line(
      art: saved || own != null || key == null || artOf(cat!) == 'place'
          ? null
          : cat,
      icon: icon,
      color: color,
      title: title,
      sub: price != null && addr.isNotEmpty ? addr : sub,
      hours: hours,
      onTap: () => _pick(p),
      trailing: price != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  FuelStation.text(price),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: t.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (right != null)
                  Text(right,
                      style: TextStyle(fontSize: 12.5, color: t.textMuted)),
              ],
            )
          : right == null
          ? null
          : Text(
              right,
              style: TextStyle(
                fontSize: time != null ? 14 : 12.5,
                fontWeight: time != null ? FontWeight.w700 : FontWeight.w600,
                color: time != null ? t.primary : t.textMuted,
              ),
            ),
    );
  }

  Widget _line({
    String? art,
    required IconData icon,
    required Color color,
    required String title,
    String sub = '',
    ({bool open, String text})? hours,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    final t = luxThemeOf(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: Row(
          children: [
            if (art != null)
              KindTile(art, color: color, size: 44, radius: 13)
            else
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, size: 23, color: Colors.white, fill: 1),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: t.onBackground,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sub,
                        maxLines: hours == null ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: t.textMuted),
                      ),
                    ),
                  if (hours != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        hours.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: hours.open
                              ? const Color(0xFF3FB26A)
                              : const Color(0xFFE0A030),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing],
          ],
        ),
      ),
    );
  }

  (IconData, Color) _catStyle(String? key, String? cat, LuxTheme t) {
    if (key == null) return (Symbols.location_on_rounded, const Color(0xFF8E96A3));
    if (key == 'street') return (Symbols.add_road_rounded, const Color(0xFF8E96A3));
    const cityLike = {'city', 'town', 'village', 'suburb', 'hamlet', 'locality', 'quarter', 'neighbourhood'};
    if (cityLike.contains(cat)) {
      return (Symbols.location_city_rounded, const Color(0xFF6B7A90));
    }
    final color = switch (key) {
      'restaurant' || 'fast_food' || 'cafe' || 'bar' || 'bakery' ||
      'ice_cream' => const Color(0xFFF08A24),
      'supermarket' || 'mall' || 'shop' => const Color(0xFF8A5CF6),
      'pharmacy' || 'hospital' || 'doctors' || 'dentist' ||
      'veterinary' => const Color(0xFFE5484D),
      'bus' || 'tram' || 'subway' || 'station' || 'airport' || 'parking' ||
      'fuel' || 'charging' => const Color(0xFF2F7DE1),
      'museum' || 'castle' || 'theatre' || 'cinema' || 'attraction' ||
      'worship' => const Color(0xFFD9468F),
      'park' || 'sport' || 'stadium' => const Color(0xFF2FA24F),
      'hotel' => const Color(0xFF7A6CD8),
      _ => t.primary,
    };
    return (placeCategoryIcon(cat ?? ''), color);
  }

  String _distance(double km) {
    // Same shape as AppState's own distance formatter (dot decimal + the
    // localized unit key).
    final text = km < 10 ? km.toStringAsFixed(1) : km.round().toString();
    return '$text ${S.of('km')}';
  }
}

/// The field itself — a filled pill, the search glyph and a clear button.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    this.hint,
  });

  final String? hint;

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Container(
      height: 50,
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(25),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Icon(Symbols.search_rounded, size: 22, color: t.textMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              // Explicit colors: the inherited style can render
              // light-on-light depending on the active palette.
              style: TextStyle(color: t.onBackground, fontSize: 15.5),
              cursorColor: t.primary,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint ?? S.of('searchHint'),
                hintStyle: TextStyle(color: t.textMuted, fontSize: 14.5),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              onPressed: onClear,
              icon: Icon(Symbols.cancel_rounded, size: 21, color: t.textMuted),
            ),
        ],
      ),
    );
  }
}

class _KindChips extends StatelessWidget {
  const _KindChips({required this.selected, required this.onTap});
  final String? selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
        children: [
          for (final k in const [...kNearbyChips, ...kRentChips])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: k == selected ? t.primary : t.surfaceAlt,
                borderRadius: BorderRadius.circular(19),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onTap(k),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      children: [
                        KindIcon(k, size: 24),
                        const SizedBox(width: 7),
                        Text(
                          pt(k),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: k == selected ? t.onPrimary : t.onBackground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionGap extends StatelessWidget {
  const _SectionGap();

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Container(height: 0.7, color: t.outline.withValues(alpha: 0.5)),
    );
  }
}

/// Nothing matched — say it next to the words the user actually typed, so
/// an empty list is never ambiguous.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.travel_explore_rounded, size: 40, color: t.textMuted),
            const SizedBox(height: 12),
            Text(
              S.of('noResults'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '«$query»',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: t.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
