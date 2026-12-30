/// The parked car: where it is, on what floor, and how to walk back.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/car_link.dart';
import '../core/car_spot.dart';
import '../core/geo_math.dart';
import '../core/lux_theme.dart';
import '../core/strings.dart';
import '../places/place_text.dart';
import '../route/nav_notifications.dart';
import 'page_parts.dart';
import 'widgets.dart';

/// Where the phone is; [rough] when the satellites are out of sight.
typedef CarHere = ({double lat, double lon, bool rough});

const _blue = Color(0xFF2F7DE1);

/// Marks the car where the phone stands.
Future<void> parkHere(AppState st, CarHere at, {double? heading}) => st.setCar(
      LuxPlace(
        name: pt('myCar'),
        lat: at.lat,
        lon: at.lon,
        icon: 'car',
        category: 'parking',
      ),
      rough: at.rough,
      heading: heading,
    );

Future<void> showCarSheet(
  BuildContext context, {
  required CarHere? Function() here,
  required ValueChanged<LuxPlace> onRoute,
}) =>
    showLuxSheet<void>(
      context: context,
      tag: 'car',
      builder: (_) => CarView(here: here, onRoute: onRoute),
    );

/// How long the car stands: "12 min", "3 h 5 min", "2 d 4 h".
String carStands(Duration d) {
  final h = d.inHours, m = d.inMinutes;
  if (m < 1) return pt('carNow');
  if (h < 1) return '$m ${S.of('min')}';
  if (h < 24) return '$h ${S.of('h')} ${m % 60} ${S.of('min')}';
  return '${d.inDays} ${pt('carDay')} ${h % 24} ${S.of('h')}';
}

class CarView extends StatefulWidget {
  const CarView({super.key, required this.here, required this.onRoute});
  final CarHere? Function() here;
  final ValueChanged<LuxPlace> onRoute;

  @override
  State<CarView> createState() => _CarViewState();
}

class _CarViewState extends State<CarView> {
  late final AppState _st = context.read<AppState>();
  late final _place = TextEditingController(text: _st.spot?.place);
  late final _note = TextEditingController(text: _st.spot?.note);
  Timer? _tick;
  double _turns = 0;
  double? _metres;
  bool _knowsWay = false, _busy = false;
  String _watched = '';

  @override
  void initState() {
    super.initState();
    _look();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _look());
    CarLink.watched().then((v) {
      if (mounted) setState(() => _watched = v);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  void _look() {
    final car = _st.car, me = widget.here();
    if (car == null || me == null) {
      if (_metres != null) setState(() => _metres = null);
      return;
    }
    final m = distanceM(me.lat, me.lon, car.lat, car.lon);
    final head = _st.deviceHeading;
    var by = 0.0;
    if (head != null) {
      final to = (bearingDeg(me.lat, me.lon, car.lat, car.lon) - head) / 360;
      by = to - _turns;
      by -= by.roundToDouble();
    }
    if (_metres != null &&
        (m - _metres!).abs() < 1 &&
        by.abs() < 0.008 &&
        _knowsWay == (head != null)) {
      return;
    }
    setState(() {
      _metres = m;
      _knowsWay = head != null;
      _turns += by;
    });
  }

  void _set(CarSpot Function(CarSpot) change) {
    final s = _st.spot;
    if (s != null) unawaited(_st.setSpot(change(s)));
  }

  Future<void> _park() async {
    final at = widget.here();
    if (at == null) return;
    if (_st.hapticsOn) unawaited(HapticFeedback.mediumImpact());
    await parkHere(_st, at);
    _look();
  }

  Future<void> _shoot() async {
    if (_busy) return;
    _busy = true;
    final path = await CarLink.photo();
    _busy = false;
    if (path != null) _set((s) => s.copyWith(photo: path));
  }

  void _share() {
    final car = _st.car!, s = _st.spot!;
    NavNotifications.shareText(
      pt('myCar'),
      [
        pt('myCar'),
        if (s.floor case final f?) '${pt('carFloor')}: ${CarSpot.floorText(f)}',
        if (s.place.isNotEmpty) '${pt('carPlace')}: ${s.place}',
        if (s.note.isNotEmpty) s.note,
        'https://www.openstreetmap.org/?mlat=${car.lat}&mlon=${car.lon}'
            '#map=18/${car.lat}/${car.lon}',
      ].join('\n'),
    );
  }

  Future<void> _pickRadio() async {
    if (_watched.isNotEmpty) {
      await CarLink.watch('', '');
      if (mounted) setState(() => _watched = '');
      return;
    }
    final all = await CarLink.devices();
    if (!mounted) return;
    if (all == null || all.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(pt(all == null ? 'carNoRadio' : 'carNoPairs')),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    final d = await showLuxSheet<(String, String)>(
      context: context,
      tag: 'carRadio',
      builder: (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
            child: Text(pt('carWhich'),
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: luxThemeOf(c).onBackground)),
          ),
          for (final d in all)
            ListTile(
              leading: Icon(Symbols.bluetooth_rounded,
                  color: luxThemeOf(c).textMuted),
              title: Text(d.$2,
                  style: TextStyle(color: luxThemeOf(c).onBackground)),
              onTap: () => Navigator.of(c).pop(d),
            ),
        ],
      ),
    );
    if (d == null) return;
    await CarLink.watch(d.$1, d.$2);
    // Marks set while the app is closed need the position at any time.
    unawaited(NavNotifications.requestPermissions());
    if (mounted) setState(() => _watched = d.$2);
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>();
    final t = luxThemeOf(context);
    final car = st.car, spot = st.spot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (car == null || spot == null)
          ..._none(st, t)
        else
          ..._parked(t, car, spot),
        const SizedBox(height: 12),
        _radio(t),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _radio(LuxTheme t) => LuxCard(
        child: LuxItemRow(
          leading: const LuxIconTile(Symbols.bluetooth_rounded, _blue),
          title: pt('carSelf'),
          subtitle: _watched.isEmpty ? pt('carSelfSub') : _watched,
          onTap: _pickRadio,
          action: Switch(
            value: _watched.isNotEmpty,
            onChanged: (_) => _pickRadio(),
          ),
        ),
      );

  List<Widget> _none(AppState st, LuxTheme t) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
          child: Text(
            pt('carAsk'),
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: t.onBackground),
          ),
        ),
        _Big(
          icon: Symbols.directions_car_rounded,
          label: pt('carHere'),
          onTap: widget.here() == null ? null : _park,
        ),
        if (st.carBefore) ...[
          const SizedBox(height: 6),
          TextButton(
            onPressed: () async {
              await st.bringCarBack();
              _place.text = st.spot?.place ?? '';
              _note.text = st.spot?.note ?? '';
              _look();
            },
            child: Text(pt('carBack')),
          ),
        ],
      ];

  List<Widget> _parked(LuxTheme t, LuxPlace car, CarSpot spot) {
    final m = _metres;
    final photo = spot.photo.isEmpty ? null : File(spot.photo);
    return [
      Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: _blue.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: _knowsWay && m != null && m > 12
                ? AnimatedRotation(
                    turns: _turns,
                    duration: const Duration(milliseconds: 260),
                    child: const Icon(Symbols.navigation_rounded,
                        size: 32, fill: 1, color: _blue),
                  )
                : const Icon(Symbols.directions_car_rounded,
                    size: 32, fill: 1, color: _blue),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m == null ? pt('myCar') : _st.formatDistance(m),
                  style: TextStyle(
                    fontSize: 24,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: t.onBackground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    '${pt('carFor')} ${carStands(DateTime.now().difference(spot.at))}',
                    if (car.subtitle.isNotEmpty) car.subtitle,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: t.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
      if (spot.rough) ...[
        const SizedBox(height: 12),
        LuxNote(Symbols.satellite_alt_rounded, pt('carRough')),
      ],
      const SizedBox(height: 16),
      LuxSection(pt('carFloor')),
      _Floors(
        value: spot.floor,
        onPick: (f) => _set((s) =>
            f == s.floor ? s.copyWith(noFloor: true) : s.copyWith(floor: f)),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: _Field(
              controller: _place,
              label: pt('carPlace'),
              big: true,
              onChanged: (v) => _set((s) => s.copyWith(place: v.trim())),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _Field(
              controller: _note,
              label: pt('carNote'),
              onChanged: (v) => _set((s) => s.copyWith(note: v.trim())),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (photo != null && photo.existsSync())
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            children: [
              GestureDetector(
                onTap: () => Navigator.of(context).push(
                  PageRouteBuilder<void>(
                    pageBuilder: (c, a, b) => _Photo(photo),
                    transitionsBuilder: (c, a, b, child) =>
                        FadeTransition(opacity: a, child: child),
                  ),
                ),
                child: Image.file(
                  photo,
                  height: 170,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  cacheWidth: 1080,
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: IconButton.filled(
                  onPressed: _shoot,
                  tooltip: pt('carPhoto'),
                  icon: const Icon(Symbols.photo_camera_rounded),
                ),
              ),
            ],
          ),
        )
      else
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            foregroundColor: t.onBackground,
            side: BorderSide(color: t.outline),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: _shoot,
          icon: const Icon(Symbols.photo_camera_rounded, size: 22),
          label: Text(pt('carPhoto')),
        ),
      const SizedBox(height: 14),
      _Big(
        icon: Symbols.directions_walk_rounded,
        label: pt('carWalk'),
        onTap: () {
          Navigator.of(context).pop();
          widget.onRoute(car);
        },
      ),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: t.onBackground),
            onPressed: _share,
            icon: const Icon(Symbols.ios_share_rounded, size: 19),
            label: Text(pt('share')),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: t.onBackground),
            onPressed: () async {
              await _st.setCar(null);
              _place.clear();
              _note.clear();
            },
            icon: const Icon(Symbols.close_rounded, size: 19),
            label: Text(pt('carTaken')),
          ),
        ],
      ),
    ];
  }
}

class _Big extends StatelessWidget {
  const _Big({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _blue,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(58),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 24, fill: 1),
        label: Text(label,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      );
}

class _Floors extends StatefulWidget {
  const _Floors({required this.value, required this.onPick});
  final int? value;
  final ValueChanged<int> onPick;

  @override
  State<_Floors> createState() => _FloorsState();
}

class _FloorsState extends State<_Floors> {
  static const _low = -6, _high = 10, _w = 58.0;
  // Underground first: the row opens with −3 at the left edge.
  late final _scroll = ScrollController(
      initialScrollOffset:
          (((widget.value ?? -2) - 1 - _low) * _w).clamp(0, 600).toDouble());

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return SizedBox(
      height: 52,
      child: ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        itemExtent: _w,
        itemCount: _high - _low + 1,
        itemBuilder: (_, i) {
          final f = _low + i, on = f == widget.value;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Material(
              color: on ? _blue : t.surfaceAlt,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => widget.onPick(f),
                child: Center(
                  child: Text(
                    CarSpot.floorText(f),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: on ? Colors.white : t.onBackground,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.onChanged,
    this.big = false,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textCapitalization: big
          ? TextCapitalization.characters
          : TextCapitalization.sentences,
      style: TextStyle(
        fontSize: big ? 20 : 15.5,
        fontWeight: big ? FontWeight.w700 : FontWeight.w500,
        color: t.onBackground,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 14, color: t.textMuted),
        filled: true,
        fillColor: t.surfaceAlt,
        contentPadding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        constraints: const BoxConstraints(minHeight: 58, maxHeight: 58),
        border: UnderlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo(this.file);
  final File file;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image.file(file)),
          ),
        ),
      );
}

/// The way to the car from the map: one tap to mark it, one to find it.
class CarButton extends StatelessWidget {
  const CarButton({super.key, required this.spot, required this.onTap});
  final CarSpot? spot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = luxThemeOf(context);
    final s = spot, words = s?.short ?? '';
    return Tooltip(
      message: pt('myCar'),
      child: Pressable(
        child: LiquidGlass(
          radius: 24,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onTap,
              child: Container(
                height: 48,
                constraints: const BoxConstraints(minWidth: 48, maxWidth: 170),
                padding: EdgeInsets.symmetric(horizontal: words.isEmpty ? 0 : 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Symbols.directions_car_rounded,
                      size: 23,
                      fill: s == null ? 0 : 1,
                      color: s == null ? t.onBackground : _blue,
                    ),
                    if (words.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          words,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: t.onBackground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
