/// Tiles a source of the map holds, so that going back costs nothing.
class TilePool {
  TilePool(this.cap);

  /// Tiles kept at most, unless the view alone needs more.
  final int cap;
  final List<((int, int), bool)> _held = [];

  /// Whether every tile of [view] is on the map; the flag tells an old one.
  bool covers(List<((int, int), bool)> view) => view.every(_held.contains);

  /// The tiles of [view] first, then the last ones seen before.
  List<(int, int)> plus(List<((int, int), bool)> view) {
    final now = {for (final (t, _) in view) t};
    return [
      ...now,
      ..._held
          .map((h) => h.$1)
          .where((t) => !now.contains(t))
          .take(cap > now.length ? cap - now.length : 0),
    ];
  }

  void hold(List<((int, int), bool)> tiles) => _held
    ..clear()
    ..addAll(tiles);

  void clear() => _held.clear();
}
