/// Picks the few car routes worth showing: the fastest, the one without
/// tolls and a clearly shorter one.
library;

import 'route_service.dart';

/// Ignored: a few metres of a toll road at a junction.
const _noToll = 300.0;

bool isTollFree(LuxRoute r) => r.tollM < _noToll && !r.hasToll;

List<LuxRoute> chooseCarRoutes(List<LuxRoute> pool, {bool freeOnly = false}) {
  if (freeOnly && pool.any(isTollFree)) {
    pool = pool.where(isTollFree).toList();
  }
  if (pool.isEmpty) return const [];
  LuxRoute quickest(Iterable<LuxRoute> l) =>
      l.reduce((a, b) => b.seconds < a.seconds ? b : a);

  final fast = quickest(pool);
  final out = [fast.as(RouteKind.fast)];
  final paid = !isTollFree(fast);
  LuxRoute? free;
  if (paid) {
    final all = pool.where(isTollFree);
    if (all.isNotEmpty) {
      free = quickest(all);
      out.add(free.as(RouteKind.free));
    }
  }

  // Shorter has to be worth it: 5% of the way for at most 15% of the time.
  final base = free ?? fast;
  LuxRoute? short;
  for (final r in pool) {
    if (r.meters > base.meters * 0.95 || r.seconds > base.seconds * 1.15) {
      continue;
    }
    if (free != null && !isTollFree(r)) continue;
    if (short == null || r.meters < short.meters) short = r;
  }
  if (short != null) {
    out.add(short.as(free != null ? RouteKind.freeShort : RouteKind.short));
  }

  if (out.length < 3 && paid) {
    // Between the two: most of the speed for a smaller bill.
    final less = pool.where((r) =>
        !isTollFree(r) &&
        r.tollM < fast.tollM * 0.75 &&
        r.seconds < fast.seconds * 1.35 &&
        (free == null || r.seconds < free.seconds * 0.9));
    if (less.isNotEmpty) out.add(quickest(less).as(RouteKind.lessToll));
  } else if (out.length < 3 && !paid) {
    final other = pool.where((r) =>
        r.seconds < fast.seconds * 1.3 &&
        out.every((o) =>
            (o.meters - r.meters).abs() > 150 ||
            (o.seconds - r.seconds).abs() > 90));
    if (other.isNotEmpty) out.add(quickest(other).as(RouteKind.other));
  }
  return out;
}
