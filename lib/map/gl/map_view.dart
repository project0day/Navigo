import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:vmap/vmap.dart';

import '../../core/dlog.dart';
import 'controller.dart';
import 'types.dart';

/// Where the map keeps its tiles, set before the first map.
String? tileFolder;

/// The map on the screen, driven through a [MapLibreMapController].
class MapLibreMap extends StatefulWidget {
  const MapLibreMap({
    super.key,
    required this.styleString,
    required this.initialCameraPosition,
    required this.onMapCreated,
    required this.onStyleLoadedCallback,
    this.minMaxZoomPreference = const MinMaxZoomPreference(null, null),
    this.onMapClick,
    this.onMapLongClick,
    this.onCameraIdle,
    this.onCameraMove,
  });

  final String styleString;
  final CameraPosition initialCameraPosition;
  final void Function(MapLibreMapController) onMapCreated;

  /// Adds the app's layers to a new style and ends it with
  /// [MapLibreMapController.commit].
  final Future<void> Function() onStyleLoadedCallback;
  final MinMaxZoomPreference minMaxZoomPreference;

  /// Physical pixels, as everywhere in the app.
  final void Function(math.Point<double>, LatLng)? onMapClick, onMapLongClick;
  final VoidCallback? onCameraIdle;
  final void Function(CameraPosition)? onCameraMove;

  @override
  State<MapLibreMap> createState() => _MapLibreMapState();
}

class _MapLibreMapState extends State<MapLibreMap> {
  late final VmapController _map;
  late final VmapEngine _engine;
  late final MapLibreMapController _c;
  Future<void> _turn = Future.value();
  String _wanted = '';

  @override
  void initState() {
    super.initState();
    final at = widget.initialCameraPosition;
    _map = VmapController(VmapCamera(
        center: at.target, zoom: at.zoom, bearing: at.bearing, pitch: at.tilt));
    _engine = VmapEngine(
      style: VmapStyle.json(const {'version': 8, 'sources': {}, 'layers': []}),
      network: VmapNetworkOptions(cacheDirectory: tileFolder, userAgent: 'nav/1.0'),
    )..onError = (e) => DLog.w('map', 'error $e');
    _c = MapLibreMapController.live = MapLibreMapController(_map, _engine);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated(_c);
      _load();
    });
  }

  @override
  void didUpdateWidget(MapLibreMap old) {
    super.didUpdateWidget(old);
    if (widget.styleString != _wanted && _wanted.isNotEmpty) _load();
  }

  /// One style after another, the ones passed over left out.
  void _load() {
    final doc = _wanted = widget.styleString;
    _turn = _turn.then((_) async {
      if (!mounted || doc != _wanted) return;
      _c.open(doc);
      await widget.onStyleLoadedCallback();
    }).catchError((Object e) => DLog.w('map', 'style $e'));
  }

  math.Point<double> _px(LatLng at) {
    final p = _map.toScreen(at) ?? Offset.zero, k = MapLibreMapController.dpr;
    return math.Point(p.dx * k, p.dy * k);
  }

  @override
  void dispose() {
    _c.dispose();
    _map.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_) => _engine.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        _c.layout(box.biggest);
        return Vmap(
          controller: _map,
          engine: _engine,
          minZoom: widget.minMaxZoomPreference.minZoom ?? 1,
          maxZoom: widget.minMaxZoomPreference.maxZoom ?? 22,
          maxPitch: 72,
          attribution: false,
          onTap: (at) => widget.onMapClick?.call(_px(at), at),
          onLongPress: (at) => widget.onMapLongClick?.call(_px(at), at),
          onCameraMove: (c) =>
              widget.onCameraMove?.call(MapLibreMapController.positionOf(c)),
          onCameraIdle: (_) => widget.onCameraIdle?.call(),
        );
      });
}
