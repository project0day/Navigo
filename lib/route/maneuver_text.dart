/// Localized maneuver titles, shared by the voice and the screen.
library;

import '../core/strings.dart';

String maneuverTitle(String key) {
  final parts = key.split('|');
  final type = parts[0];
  final mod = parts.length > 1 ? parts[1] : '';
  final left = mod.contains('left');
  switch (type) {
    case 'roundabout' || 'rotary':
      final n = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
      final names = S.of('ordinals').split('|');
      if (n < 1 || n > names.length) return S.of('roundabout');
      return S.of('roundaboutExit').replaceAll('{n}', names[n - 1]);
    case 'arrive':
      return S.of('arriveFlag');
    case 'ferry':
      return S.of('takeFerry');
    case 'merge':
      return S.of('merge');
    case 'fork':
      if (mod == 'straight') return S.of('straight');
      return S.of(left ? 'forkLeft' : 'forkRight');
    case 'on ramp' || 'off ramp':
      if (mod == 'straight') return S.of('straight');
      return S.of(left ? 'exitLeft' : 'exitRight');
  }
  return S.of(switch (mod) {
    'left' => 'turnLeft',
    'right' => 'turnRight',
    'sharp left' => 'turnSharpLeft',
    'sharp right' => 'turnSharpRight',
    'slight left' => 'slightLeft',
    'slight right' => 'slightRight',
    'uturn' => 'uturn',
    _ => 'straight',
  });
}
