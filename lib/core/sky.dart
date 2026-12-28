/// Positions of the Sun, the Moon and a low satellite, computed on the device.
library;

import 'dart:math' as math;

const _rad = math.pi / 180;

double _wrap(double a, [double full = 360]) => (a % full + full) % full;

/// Shortest signed way from [a] to [b], degrees.
double turnDeg(double a, double b) => _wrap(b - a + 180) - 180;

class SkyPoint {
  const SkyPoint(this.alt, this.az);

  /// Degrees above the horizon and clockwise from north.
  final double alt, az;
}

/// Equatorial coordinates in degrees, distance in kilometres.
class SkyBody {
  const SkyBody(this.ra, this.dec, this.km, this.lon);
  final double ra, dec, km;

  /// Ecliptic longitude.
  final double lon;
}

double julian(DateTime t) => t.millisecondsSinceEpoch / 86400000 + 2440587.5;

double siderealDeg(double jd) {
  final d = jd - 2451545.0, c = d / 36525;
  return _wrap(280.46061837 + 360.98564736629 * d + 0.000387933 * c * c);
}

SkyBody _equatorial(double jd, double lon, double lat, double km) {
  final e = (23.4392911 - 0.0130042 * (jd - 2451545) / 36525) * _rad;
  final l = lon * _rad, b = lat * _rad;
  final ra = math.atan2(
      math.sin(l) * math.cos(e) - math.tan(b) * math.sin(e), math.cos(l));
  final dec = math.asin(math.sin(b) * math.cos(e) +
      math.cos(b) * math.sin(e) * math.sin(l));
  return SkyBody(_wrap(ra / _rad), dec / _rad, km, _wrap(lon));
}

SkyBody sunAt(DateTime at) {
  final jd = julian(at), t = (jd - 2451545.0008) / 36525;
  final l = 280.46646 + 36000.76983 * t;
  final m = (357.52911 + 35999.05029 * t) * _rad;
  final c = (1.914602 - 0.004817 * t) * math.sin(m) +
      0.019993 * math.sin(2 * m) +
      0.000289 * math.sin(3 * m);
  final r = 1.000140 - 0.016708 * math.cos(m) - 0.000141 * math.cos(2 * m);
  return _equatorial(jd, l + c - 0.00569, 0, r * 149597870.7);
}

/// Main terms of the lunar theory, good to a few arc minutes.
SkyBody moonAt(DateTime at) {
  final jd = julian(at), t = (jd - 2451544.9992) / 36525;
  final lp = 218.3164477 + 481267.88123421 * t;
  final d = (297.8501921 + 445267.1114034 * t) * _rad;
  final m = (357.5291092 + 35999.0502909 * t) * _rad;
  final n = (134.9633964 + 477198.8675055 * t) * _rad;
  final f = (93.2720950 + 483202.0175233 * t) * _rad;
  double s(double x) => math.sin(x);
  double c(double x) => math.cos(x);
  final lon = lp +
      6.288774 * s(n) +
      1.274027 * s(2 * d - n) +
      0.658314 * s(2 * d) +
      0.213618 * s(2 * n) -
      0.185116 * s(m) -
      0.114332 * s(2 * f) +
      0.058793 * s(2 * d - 2 * n) +
      0.057066 * s(2 * d - m - n) +
      0.053322 * s(2 * d + n) +
      0.045758 * s(2 * d - m) -
      0.040923 * s(m - n) -
      0.034720 * s(d) -
      0.030383 * s(m + n) +
      0.015327 * s(2 * d - 2 * f) +
      0.010980 * s(n - 2 * f) +
      0.010675 * s(4 * d - n);
  final lat = 5.128122 * s(f) +
      0.280602 * s(n + f) +
      0.277693 * s(n - f) +
      0.173237 * s(2 * d - f) +
      0.055413 * s(2 * d - n + f) +
      0.046271 * s(2 * d - n - f) +
      0.032573 * s(2 * d + f) +
      0.017198 * s(2 * n + f);
  final km = 385000.56 -
      20905.355 * c(n) -
      3699.111 * c(2 * d - n) -
      2955.968 * c(2 * d) -
      569.925 * c(2 * n) +
      246.158 * c(2 * d - 2 * n) -
      152.138 * c(2 * d - m - n) -
      170.733 * c(2 * d + n) -
      204.586 * c(2 * d - m);
  return _equatorial(jd, lon, lat, km);
}

SkyPoint altAz(SkyBody b, DateTime at, double lat, double lon) {
  final h = (siderealDeg(julian(at)) + lon - b.ra) * _rad;
  final p = lat * _rad, d = b.dec * _rad;
  final alt = math.asin(
      math.sin(p) * math.sin(d) + math.cos(p) * math.cos(d) * math.cos(h));
  final az = math.atan2(-math.cos(d) * math.sin(h),
      math.sin(d) * math.cos(p) - math.cos(d) * math.sin(p) * math.cos(h));
  // How much nearer to the horizon a close body looks from the surface.
  final low = math.asin(6378.14 / b.km) * math.cos(alt);
  return SkyPoint((alt - low) / _rad, _wrap(az / _rad));
}

SkyPoint sunPoint(DateTime at, double lat, double lon) =>
    altAz(sunAt(at), at, lat, lon);

SkyPoint moonPoint(DateTime at, double lat, double lon) =>
    altAz(moonAt(at), at, lat, lon);

/// Where the body stands in the zenith: latitude and longitude.
(double, double) under(SkyBody b, DateTime at) =>
    (b.dec, turnDeg(siderealDeg(julian(at)), b.ra));

/// The next moment in [span] when [alt] crosses [level], null if it never does.
DateTime? crossing(
  double Function(DateTime) alt,
  double level, {
  required bool rising,
  required DateTime from,
  Duration span = const Duration(hours: 30),
}) {
  const step = Duration(minutes: 10);
  var a = from;
  var va = alt(a) - level;
  final end = from.add(span);
  while (a.isBefore(end)) {
    final b = a.add(step);
    final vb = alt(b) - level;
    if (rising ? va < 0 && vb >= 0 : va >= 0 && vb < 0) {
      var lo = a, hi = b;
      while (hi.difference(lo).inSeconds > 5) {
        final mid = lo.add(hi.difference(lo) ~/ 2);
        if ((alt(mid) - level >= 0) == rising) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      return hi;
    }
    a = b;
    va = vb;
  }
  return null;
}

const kRiseSun = -0.833, kRiseMoon = -0.583 - 0.26, kGolden = 6.0, kDark = -18.0;

DateTime? sunEvent(DateTime from, double lat, double lon, double level,
        {required bool rising}) =>
    crossing((t) => sunPoint(t, lat, lon).alt, level,
        rising: rising, from: from);

DateTime? moonEvent(DateTime from, double lat, double lon,
        {required bool rising}) =>
    crossing((t) => moonPoint(t, lat, lon).alt, kRiseMoon,
        rising: rising, from: from);

class MoonPhase {
  const MoonPhase(this.angle, this.lit);

  /// 0 new, 90 first quarter, 180 full, 270 last quarter.
  final double angle;

  /// Lit share of the disc, 0…1.
  final double lit;

  bool get waxing => angle < 180;

  static const keys = [
    'moonNew',
    'moonWaxCrescent',
    'moonFirst',
    'moonWaxGibbous',
    'moonFull',
    'moonWaneGibbous',
    'moonLast',
    'moonWaneCrescent',
  ];

  String get key {
    // The four exact phases last about a day, the rest of the time between.
    for (var i = 0; i < 4; i++) {
      if (turnDeg(angle, i * 90).abs() < 7) return keys[i * 2];
    }
    return keys[(angle ~/ 90) * 2 + 1];
  }

  static MoonPhase at(DateTime t) {
    final a = _wrap(moonAt(t).lon - sunAt(t).lon);
    return MoonPhase(a, (1 - math.cos(a * _rad)) / 2);
  }

  /// The next moment when the phase angle passes [angle].
  static DateTime next(DateTime from, double angle) {
    var t = from;
    var left = _wrap(angle - at(t).angle);
    if (left < 0.5) left += 360;
    for (var i = 0; i < 6; i++) {
      t = t.add(Duration(seconds: (left / 360 * 29.530588 * 86400).round()));
      left = turnDeg(at(t).angle, angle);
    }
    return t;
  }
}

/// Dazzling when driving: low, but not yet behind the horizon.
bool sunDazzles(SkyPoint sun, double heading) =>
    sun.alt > 0.5 && sun.alt < 13 && turnDeg(heading, sun.az).abs() < 24;

class SatPlace {
  const SatPlace(this.x, this.y, this.z, this.lat, this.lon, this.height);

  /// Kilometres in the inertial frame.
  final double x, y, z;
  final double lat, lon, height;
}

/// SGP4 for orbits with a period below 225 minutes.
class Satellite {
  Satellite._(this.epoch, this._ndot, this._bstar, this._incl, this._node,
      this._ecc, this._argp, this._mean, double noKozai) {
    _init(noKozai);
  }

  /// [text] holds the two element lines, with or without a name above.
  static Satellite? parse(String text) {
    final rows = text.split('\n').map((l) => l.trimRight()).toList();
    final a = rows.where((l) => l.startsWith('1 ') && l.length > 60).firstOrNull;
    final b = rows.where((l) => l.startsWith('2 ') && l.length > 62).firstOrNull;
    if (a == null || b == null) return null;
    try {
      double n(String l, int from, int to) =>
          double.parse(l.substring(from, to).trim());
      final yy = int.parse(a.substring(18, 20));
      final day = n(a, 20, 32);
      final year = yy < 57 ? 2000 + yy : 1900 + yy;
      final epoch = DateTime.utc(year)
          .add(Duration(microseconds: ((day - 1) * 86400e6).round()));
      final m = double.parse('${a[53] == '-' ? '-' : ''}0.${a.substring(54, 59).trim()}');
      final bstar = m * math.pow(10, int.parse(a.substring(59, 61).trim()));
      final motion = n(b, 52, 63);
      if (motion < 6.4) return null;
      return Satellite._(
        epoch,
        n(a, 33, 43),
        bstar,
        n(b, 8, 16) * _rad,
        n(b, 17, 25) * _rad,
        double.parse('0.${b.substring(26, 33).trim()}'),
        n(b, 34, 42) * _rad,
        n(b, 43, 51) * _rad,
        motion * 2 * math.pi / 1440,
      );
    } on FormatException {
      return null;
    }
  }

  /// Elements in the comma separated form, which also has the newest numbers.
  static Satellite? fromRow(Map<String, String> r) {
    double? n(String k) => double.tryParse(r[k] ?? '');
    final epoch = DateTime.tryParse('${r['EPOCH']}Z');
    final motion = n('MEAN_MOTION'), ecc = n('ECCENTRICITY');
    final incl = n('INCLINATION'), node = n('RA_OF_ASC_NODE');
    final argp = n('ARG_OF_PERICENTER'), mean = n('MEAN_ANOMALY');
    if (epoch == null || motion == null || motion < 6.4 || ecc == null ||
        incl == null || node == null || argp == null || mean == null) {
      return null;
    }
    return Satellite._(
      epoch,
      n('MEAN_MOTION_DOT') ?? 0,
      n('BSTAR') ?? 0,
      incl * _rad,
      node * _rad,
      ecc,
      argp * _rad,
      mean * _rad,
      motion * 2 * math.pi / 1440,
    );
  }

  /// Mean height in kilometres.
  double get altitude => (math.pow(_ke / _no, 2 / 3) - 1) * _re;

  final DateTime epoch;
  final double _ndot, _bstar, _incl, _node, _ecc, _argp, _mean;

  /// Whether the orbit is being raised or falls, revolutions per day squared.
  double get drift => _ndot;

  static const _re = 6378.135, _ke = 0.07436691613317342;
  static const _j2 = 0.001082616, _j3 = -0.00000253881, _j4 = -0.00000165597;
  static const _j3j2 = _j3 / _j2;

  late double _no, _con41, _x1mth2, _x7thm1, _cosio, _sinio, _eta, _cc1, _cc4;
  late double _cc5, _mdot, _argpdot, _nodedot, _nodecf, _omgcof, _xmcof;
  late double _t2, _xlcof, _aycof, _delmo, _sinmao;
  late double _d2, _d3, _d4, _t3, _t4, _t5;
  late bool _simple;

  void _init(double no0) {
    final e2 = _ecc * _ecc, om = 1 - e2, rt = math.sqrt(om);
    _cosio = math.cos(_incl);
    _sinio = math.sin(_incl);
    final c2 = _cosio * _cosio, c4 = c2 * c2;
    final ak = math.pow(_ke / no0, 2 / 3).toDouble();
    final d1 = 0.75 * _j2 * (3 * c2 - 1) / (rt * om);
    var del = d1 / (ak * ak);
    final adel =
        ak * (1 - del * del - del * (1 / 3 + 134 * del * del / 81));
    del = d1 / (adel * adel);
    _no = no0 / (1 + del);
    final ao = math.pow(_ke / _no, 2 / 3).toDouble();
    final po = ao * om, con42 = 1 - 5 * c2;
    _con41 = -con42 - c2 - c2;
    final posq = po * po, rp = ao * (1 - _ecc);
    _simple = rp < 220 / _re + 1;
    var s4 = 78 / _re + 1;
    var qz = math.pow((120 - 78) / _re, 4).toDouble();
    final perige = (rp - 1) * _re;
    if (perige < 156) {
      final p = perige < 98 ? 20.0 : perige - 78;
      qz = math.pow((120 - p) / _re, 4).toDouble();
      s4 = p / _re + 1;
    }
    final pinv = 1 / posq, tsi = 1 / (ao - s4);
    _eta = ao * _ecc * tsi;
    final etasq = _eta * _eta, eeta = _ecc * _eta;
    final psisq = (1 - etasq).abs();
    final coef = qz * math.pow(tsi, 4), coef1 = coef / math.pow(psisq, 3.5);
    final cc2 = coef1 *
        _no *
        (ao * (1 + 1.5 * etasq + eeta * (4 + etasq)) +
            0.375 *
                _j2 *
                tsi /
                psisq *
                _con41 *
                (8 + 3 * etasq * (8 + etasq)));
    _cc1 = _bstar * cc2;
    final cc3 = _ecc > 1e-4
        ? -2 * coef * tsi * _j3j2 * _no * _sinio / _ecc
        : 0.0;
    _x1mth2 = 1 - c2;
    _cc4 = 2 *
        _no *
        coef1 *
        ao *
        om *
        (_eta * (2 + 0.5 * etasq) +
            _ecc * (0.5 + 2 * etasq) -
            _j2 *
                tsi /
                (ao * psisq) *
                (-3 * _con41 * (1 - 2 * eeta + etasq * (1.5 - 0.5 * eeta)) +
                    0.75 *
                        _x1mth2 *
                        (2 * etasq - eeta * (1 + etasq)) *
                        math.cos(2 * _argp)));
    _cc5 = 2 *
        coef1 *
        ao *
        om *
        (1 + 2.75 * (etasq + eeta) + eeta * etasq);
    final t1 = 1.5 * _j2 * pinv * _no, t2 = 0.5 * t1 * _j2 * pinv;
    final t3 = -0.46875 * _j4 * pinv * pinv * _no;
    _mdot = _no +
        0.5 * t1 * rt * _con41 +
        0.0625 * t2 * rt * (13 - 78 * c2 + 137 * c4);
    _argpdot = -0.5 * t1 * con42 +
        0.0625 * t2 * (7 - 114 * c2 + 395 * c4) +
        t3 * (3 - 36 * c2 + 49 * c4);
    final xhdot1 = -t1 * _cosio;
    _nodedot = xhdot1 +
        (0.5 * t2 * (4 - 19 * c2) + 2 * t3 * (3 - 7 * c2)) * _cosio;
    _omgcof = _bstar * cc3 * math.cos(_argp);
    _xmcof = _ecc > 1e-4 ? -2 / 3 * coef * _bstar / eeta : 0;
    _nodecf = 3.5 * om * xhdot1 * _cc1;
    _t2 = 1.5 * _cc1;
    _xlcof = -0.25 *
        _j3j2 *
        _sinio *
        (3 + 5 * _cosio) /
        ((_cosio + 1).abs() > 1.5e-12 ? 1 + _cosio : 1.5e-12);
    _aycof = -0.5 * _j3j2 * _sinio;
    _delmo = math.pow(1 + _eta * math.cos(_mean), 3).toDouble();
    _sinmao = math.sin(_mean);
    _x7thm1 = 7 * c2 - 1;
    _d2 = _d3 = _d4 = _t3 = _t4 = _t5 = 0;
    if (!_simple) {
      final q = _cc1 * _cc1;
      _d2 = 4 * ao * tsi * q;
      final temp = _d2 * tsi * _cc1 / 3;
      _d3 = (17 * ao + s4) * temp;
      _d4 = 0.5 * temp * ao * tsi * (221 * ao + 31 * s4) * _cc1;
      _t3 = _d2 + 2 * q;
      _t4 = 0.25 * (3 * _d3 + _cc1 * (12 * _d2 + 10 * q));
      _t5 = 0.2 *
          (3 * _d4 +
              12 * _cc1 * _d3 +
              6 * _d2 * _d2 +
              15 * q * (2 * _d2 + q));
    }
  }

  SatPlace? at(DateTime when) {
    final t = when.difference(epoch).inMicroseconds / 60e6;
    var mm = _mean + _mdot * t;
    var argpm = _argp + _argpdot * t;
    final t2 = t * t;
    final nodem = _node + _nodedot * t + _nodecf * t2;
    var tempa = 1 - _cc1 * t;
    var tempe = _bstar * _cc4 * t;
    var templ = _t2 * t2;
    if (!_simple) {
      final delm = _xmcof *
          (math.pow(1 + _eta * math.cos(mm), 3).toDouble() - _delmo);
      final temp = _omgcof * t + delm;
      mm += temp;
      argpm -= temp;
      final t3 = t2 * t, t4 = t3 * t;
      tempa -= _d2 * t2 + _d3 * t3 + _d4 * t4;
      tempe += _bstar * _cc5 * (math.sin(mm) - _sinmao);
      templ += _t3 * t3 + t4 * (_t4 + t * _t5);
    }
    final am = math.pow(_ke / _no, 2 / 3) * tempa * tempa;
    final em = math.max(1e-6, _ecc - tempe);
    if (em >= 1 || am < 0.95) return null;
    mm += _no * templ;
    final axnl = em * math.cos(argpm);
    var temp = 1 / (am * (1 - em * em));
    final aynl = em * math.sin(argpm) + temp * _aycof;
    final xl = mm + argpm + nodem + temp * _xlcof * axnl;
    final u = _wrap(xl - nodem, 2 * math.pi);
    var eo = u, sinE = 0.0, cosE = 0.0;
    for (var i = 0; i < 10; i++) {
      sinE = math.sin(eo);
      cosE = math.cos(eo);
      final d = (u - aynl * cosE + axnl * sinE - eo) /
          (1 - cosE * axnl - sinE * aynl);
      eo += d.clamp(-0.95, 0.95);
      if (d.abs() < 1e-12) break;
    }
    final ecose = axnl * cosE + aynl * sinE;
    final esine = axnl * sinE - aynl * cosE;
    final el2 = axnl * axnl + aynl * aynl;
    final pl = am * (1 - el2);
    if (pl < 0) return null;
    final rl = am * (1 - ecose), betal = math.sqrt(1 - el2);
    temp = esine / (1 + betal);
    final sinu = am / rl * (sinE - aynl - axnl * temp);
    final cosu = am / rl * (cosE - axnl + aynl * temp);
    final sin2u = 2 * sinu * cosu, cos2u = 1 - 2 * sinu * sinu;
    temp = 1 / pl;
    final k1 = 0.5 * _j2 * temp, k2 = k1 * temp;
    final r = rl * (1 - 1.5 * k2 * betal * _con41) + 0.5 * k1 * _x1mth2 * cos2u;
    if (r < 1) return null;
    final su = math.atan2(sinu, cosu) - 0.25 * k2 * _x7thm1 * sin2u;
    final node = nodem + 1.5 * k2 * _cosio * sin2u;
    final inc = _incl + 1.5 * k2 * _cosio * _sinio * cos2u;
    final sn = math.sin(node), cn = math.cos(node), ci = math.cos(inc);
    final ss = math.sin(su), cs = math.cos(su), km = r * _re;
    final x = km * (-sn * ci * ss + cn * cs);
    final y = km * (cn * ci * ss + sn * cs);
    final z = km * math.sin(inc) * ss;

    final lon = math.atan2(y, x) / _rad - siderealDeg(julian(when));
    final flat = math.sqrt(x * x + y * y);
    var lat = math.atan2(z, flat), c = 1.0;
    for (var i = 0; i < 4; i++) {
      c = 1 / math.sqrt(1 - 0.00669438 * math.pow(math.sin(lat), 2));
      lat = math.atan2(z + 6378.137 * c * 0.00669438 * math.sin(lat), flat);
    }
    return SatPlace(x, y, z, lat / _rad, turnDeg(0, lon),
        flat / math.cos(lat) - 6378.137 * c);
  }

  static (double, double, double) _ground(double lat, double side) {
    final p = lat * _rad, s = side * _rad;
    final c = 1 / math.sqrt(1 - 0.00669438 * math.pow(math.sin(p), 2));
    final r = 6378.137 * c * math.cos(p);
    return (
      r * math.cos(s),
      r * math.sin(s),
      6378.137 * c * (1 - 0.00669438) * math.sin(p)
    );
  }

  /// Seen from the ground at [lat], [lon].
  static SkyPoint look(SatPlace s, DateTime when, double lat, double lon) {
    final side = siderealDeg(julian(when)) + lon;
    final (gx, gy, gz) = _ground(lat, side);
    final dx = s.x - gx, dy = s.y - gy, dz = s.z - gz;
    final sp = math.sin(lat * _rad), cp = math.cos(lat * _rad);
    final ss = math.sin(side * _rad), cs = math.cos(side * _rad);
    final south = sp * cs * dx + sp * ss * dy - cp * dz;
    final east = -ss * dx + cs * dy;
    final up = cp * cs * dx + cp * ss * dy + sp * dz;
    final d = math.sqrt(dx * dx + dy * dy + dz * dz);
    return SkyPoint(math.asin(up / d) / _rad,
        _wrap(math.atan2(east, -south) / _rad));
  }

  /// Out of the Earth's shadow.
  static bool sunlit(SatPlace s, SkyBody sun) {
    final d = sun.dec * _rad, a = sun.ra * _rad;
    final ux = math.cos(d) * math.cos(a), uy = math.cos(d) * math.sin(a);
    final uz = math.sin(d);
    final along = s.x * ux + s.y * uy + s.z * uz;
    if (along > 0) return true;
    final r2 = s.x * s.x + s.y * s.y + s.z * s.z;
    return r2 - along * along > 6378.137 * 6378.137;
  }

  /// Passes that can be seen with the naked eye, brightest part above [peak].
  List<SatPass> passes(DateTime from, double lat, double lon,
      {int hours = 48, int max = 4, double floor = 10, double peak = 20}) {
    final out = <SatPass>[];
    final steps = hours * 180;
    DateTime? start;
    SkyPoint? a, top, last;
    var topAt = from, lastAt = from;
    void close() {
      if (start != null && top!.alt >= peak) {
        out.add(SatPass(start!, topAt, lastAt, a!, top!, last!));
      }
      start = null;
      top = null;
    }

    for (var i = 0; i <= steps && out.length < max; i++) {
      final t = from.add(Duration(seconds: i * 20));
      final s = at(t);
      if (s == null) return out;
      final p = look(s, t, lat, lon);
      final seen = p.alt > floor &&
          sunPoint(t, lat, lon).alt < -5 &&
          sunlit(s, sunAt(t));
      if (!seen) {
        close();
        // A satellite far below the horizon stays there for a while.
        if (p.alt < -25) i += 8;
        continue;
      }
      if (start == null) {
        start = t;
        a = p;
      }
      if (top == null || p.alt > top!.alt) {
        top = p;
        topAt = t;
      }
      last = p;
      lastAt = t;
    }
    close();
    return out;
  }
}

class NamedSat {
  const NamedSat(this.name, this.launch, this.orbit);

  /// [launch] is year and number, such as `2026-297`.
  final String name, launch;
  final Satellite orbit;

  static List<NamedSat> readAll(String csv) {
    final rows = csv.split('\n');
    final head = rows.first.trim().split(',');
    if (!head.contains('MEAN_MOTION')) return const [];
    final out = <NamedSat>[];
    for (final row in rows.skip(1)) {
      final c = row.trim().split(',');
      if (c.length != head.length) continue;
      final r = Map.fromIterables(head, c);
      final o = Satellite.fromRow(r);
      if (o == null) continue;
      final id = r['OBJECT_ID'] ?? '';
      out.add(NamedSat(r['OBJECT_NAME'] ?? '',
          id.length < 8 ? '' : id.substring(0, 8), o));
    }
    return out;
  }
}

class SatPass {
  const SatPass(this.start, this.peak, this.end, this.from, this.top, this.to);
  final DateTime start, peak, end;
  final SkyPoint from, top, to;
}

/// Latitude in the frame of the magnetic pole.
double magneticLat(double lat, double lon) {
  const pl = 80.8 * _rad, pn = -72.8 * _rad;
  final a = lat * _rad, b = lon * _rad;
  return math.asin(math.sin(a) * math.sin(pl) +
          math.cos(a) * math.cos(pl) * math.cos(b - pn)) /
      _rad;
}

/// The planetary index from which the aurora stands above the horizon here.
double auroraNeeds(double lat, double lon) =>
    ((66.5 - 5 - magneticLat(lat, lon).abs()) / 2.05).clamp(0.0, 10.0);
