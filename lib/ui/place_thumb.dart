/// The picture of a place in a list, its kind until there is one.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../places/place_facts.dart';
import 'kind_art.dart';

class PlaceThumb extends StatefulWidget {
  const PlaceThumb(this.place,
      {super.key, required this.kind, required this.color, this.size = 76, this.radius = 16});

  final LuxPlace place;
  final String kind;
  final Color color;
  final double size, radius;

  @override
  State<PlaceThumb> createState() => _PlaceThumbState();
}

class _PlaceThumbState extends State<PlaceThumb> {
  Uint8List? _bytes;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    if (!context.read<AppState>().onlineInfoOn) return;
    _bytes = PlaceFacts.pictureNow(widget.place);
    if (_bytes != null) return;
    // Rows that only fly past ask for nothing.
    _soon = Timer(const Duration(milliseconds: 220), () async {
      final b = await PlaceFacts.picture(widget.place);
      if (mounted && b != null) setState(() => _bytes = b);
    });
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tile = KindTile(widget.kind, color: widget.color, size: widget.size, radius: widget.radius);
    final b = _bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: b == null
              ? tile
              : Image.memory(
                  b,
                  key: const ValueKey('picture'),
                  width: widget.size,
                  height: widget.size,
                  fit: BoxFit.cover,
                  cacheHeight: (widget.size * MediaQuery.devicePixelRatioOf(context)).round(),
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => tile,
                ),
        ),
      ),
    );
  }
}
