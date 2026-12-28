/// How much of their height standing buildings show at a zoom, so they come
/// up out of the ground on the way in.
abstract final class BuildingRise {
  /// Off, they stand at their full height wherever they are shown.
  static bool on = true;

  static const _from = 15.0, _to = 16.1;

  static double at(double zoom) {
    if (!on) return 1;
    final t = ((zoom - _from) / (_to - _from)).clamp(0.0, 1.0);
    // Never quite flat: a roof level with the ground would flicker with it.
    return 0.04 + 0.96 * t * t * (3 - 2 * t);
  }
}
