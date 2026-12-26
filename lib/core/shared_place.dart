/// Places that other apps hand over: `geo:` links, navigation links, map
/// links and plain shared text.
library;

class SharedPlace {
  const SharedPlace({this.lat, this.lon, this.text = '', this.navigate = false});
  final double? lat, lon;

  /// The label of the point, or what to search for when there is no point.
  final String text;

  /// The other app asked for guidance, not just for the map.
  final bool navigate;

  bool get hasPoint => lat != null && lon != null;

  static const _num = r'(-?\d{1,3}(?:\.\d+)?)';
  static final _pair = RegExp('^\\s*$_num\\s*,\\s*$_num\\s*(?:\\((.*)\\))?\\s*\$');
  static final _inUrl = [
    RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
    RegExp(r'[?&](?:q|query|ll|daddr|destination)=(?:loc:)?(-?\d+\.\d+),(-?\d+\.\d+)'),
    RegExp(r'[#?&]m?lat=(-?\d+\.\d+)&m?lon=(-?\d+\.\d+)'),
    RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'),
  ];
  static final _link = RegExp(r'https?://\S+');

  static SharedPlace? _point(String s, {String label = '', bool nav = false}) {
    final m = _pair.firstMatch(s);
    if (m == null) return null;
    final lat = double.parse(m[1]!), lon = double.parse(m[2]!);
    if (lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) return null;
    return SharedPlace(
        lat: lat, lon: lon, text: (m[3] ?? label).trim(), navigate: nav);
  }

  static String _decode(String s) {
    try {
      return Uri.decodeComponent(s.replaceAll('+', ' '));
    } catch (_) {
      return s;
    }
  }

  /// The name or the words inside a map link.
  static String _named(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return '';
    final seg = u.pathSegments;
    final i = seg.indexWhere((s) => s == 'place' || s == 'search');
    final path = i >= 0 && i + 1 < seg.length ? seg[i + 1] : '';
    final text = path.isNotEmpty && !path.startsWith('@')
        ? path.replaceAll('+', ' ')
        : u.queryParameters['query'] ??
            u.queryParameters['q'] ??
            u.queryParameters['destination'] ??
            '';
    return RegExp(r'^[-\d.,\s]*$').hasMatch(text) ? '' : text.trim();
  }

  static SharedPlace? parse(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final geo = s.startsWith('geo:');
    if (geo || s.startsWith('google.navigation:')) {
      final body = s.substring(s.indexOf(':') + 1).replaceFirst('//', '');
      final cut = body.indexOf('?');
      final args = geo ? (cut < 0 ? '' : body.substring(cut + 1)) : body;
      final q = _decode(args
          .split(RegExp('[&?]'))
          .firstWhere((a) => a.startsWith('q='), orElse: () => 'q=')
          .substring(2));
      final at = _point(q, nav: !geo);
      if (at != null) return at;
      final own = geo
          ? _point(
              (cut < 0 ? body : body.substring(0, cut)).split(';').first,
              label: q)
          : null;
      if (own != null) return own;
      return q.isEmpty ? null : SharedPlace(text: q, navigate: !geo);
    }
    final plain = _point(s);
    if (plain != null) return plain;
    final url = _link.firstMatch(s)?[0];
    final label = s.replaceAll(_link, '').split('\n').first.trim();
    if (url != null) {
      final u = _decode(url);
      for (final r in _inUrl) {
        final m = r.firstMatch(u);
        final at = m == null
            ? null
            : _point('${m[1]},${m[2]}',
                label: label.isEmpty ? _named(url) : label);
        if (at != null) return at;
      }
    }
    final named = label.isEmpty && url != null ? _named(url) : label;
    return named.isEmpty ? null : SharedPlace(text: named);
  }

  /// The link to open first when the text itself holds no point.
  static Uri? shortLink(String raw) {
    final u = Uri.tryParse(_link.firstMatch(raw)?[0] ?? '');
    const hosts = {'maps.app.goo.gl', 'goo.gl', 'osm.org'};
    return u != null && hosts.contains(u.host) ? u : null;
  }
}
