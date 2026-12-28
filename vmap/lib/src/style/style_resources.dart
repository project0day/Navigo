import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../text/glyphs/glyph_files.dart';
import '../text/glyphs/glyph_layout.dart';
import '../text/glyphs/vmap_font.dart';
import '../errors.dart';
import '../labels/labels.dart';
import '../options.dart';
import '../net/net.dart';
import '../platform.dart' show imagePixels;
import 'lasting_sheet.dart';
import 'sprites.dart';

/// What a style draws with besides its tiles: its sprite sheet, the fonts
/// labels are shaped with, and its glyph ranges when it is drawn as
/// MapLibre draws it. Each arrives on its own; [onChange] says so.
class StyleResources {
  StyleResources(
    this._labels,
    this._config, {
    required this.onSprites,
    required this.onChange,
    required this.onError,
  });

  final LabelEngine _labels;
  final VmapNetworkOptions _config;

  /// Called with the sprite sheet whenever it changes, null while none.
  final void Function(SpriteSheet? sheet) onSprites;
  final void Function() onChange;
  final void Function(VmapError error) onError;

  /// The font labels are shaped with when the app gives none: Vazirmatn,
  /// one variable font with every weight, for Arabic script and Latin.
  static const defaultGlyphFont =
      'packages/vmap/assets/fonts/Vazirmatn-Variable.ttf';

  /// Syriac, which Vazirmatn has no letters for: Assyrian names in
  /// Kurdistan, as in Ankawa and Duhok, are written in it.
  static const syriacGlyphFont =
      'packages/vmap/assets/fonts/NotoSansSyriacEastern-Variable.ttf';

  SpriteSheet? _styleSprites;

  /// The style's sheet with the app's images, while there are any.
  SpriteSheet? _joined;
  Map<String, VmapImage> _images = const {};

  /// The app's images where the style has no sheet of its own.
  LastingSheet? _own;
  bool _filling = false, _fillAgain = false;
  String? _spriteUrl;
  int _spritesLoading = 0;
  bool _closed = false;

  /// The fonts' bytes and families, sent to the tile workers so they
  /// shape labels; null when the workers do not shape.
  List<Uint8List>? fontBytes;
  List<String>? families;

  SpriteSheet? get sprites => _own ?? _joined ?? _styleSprites;

  /// Sprite sheets and glyph ranges asked for and not yet answered.
  int get loading => _spritesLoading + (_filling ? 1 : 0) + _labels.glyphs.rangesPending;

  /// Loads [given] and vmap's own fonts for labels. The tile workers shape
  /// with them unless [shapeInWorkers] is false.
  Future<void> loadFonts(
    List<VmapFont> given, {
    required bool shapeInWorkers,
  }) async {
    try {
      // One after the other: flutter_test answers an asset with a
      // SynchronousFuture, and Future.wait of those completes empty.
      final vazirmatn = await rootBundle.load(defaultGlyphFont);
      final syriac = await rootBundle.load(syriacGlyphFont);
      final all = [
        ...given,
        VmapFont('Vazirmatn', vazirmatn.buffer.asUint8List()),
        VmapFont('Noto Sans Syriac Eastern', syriac.buffer.asUint8List()),
      ];
      if (_closed) return;
      final faces = [for (final f in all) f.bytes];
      final names = [for (final f in all) f.family];
      if (shapeInWorkers) fontBytes = faces;
      families = names;
      _labels.useGlyphs(GlyphFonts(faces, families: names));
      onChange();
    } catch (e) {
      onError(VmapError(VmapErrorKind.fonts, e));
    }
  }

  /// Draws labels from the glyph ranges at [url], kept in the cache
  /// directory when there is one, or from font files when it is null.
  void useGlyphRanges(String? url) {
    final directory = _config.cacheDirectory;
    shared.kept = url == null || directory == null
        ? null
        : GlyphFiles(directory, url);
    _labels.useRanges(
      url,
      _config,
      () {
        if (!_closed) onChange();
      },
      onError: (e) => onError(VmapError(VmapErrorKind.fonts, e)),
      fetch: shared.fetch,
    );
  }

  /// Lets go of the fetched glyph ranges, sprite indexes and the glyphs
  /// drawn from them, so the style next loaded fetches them again.
  void forgetFetched() {
    shared.forget();
    _labels.useRanges(null, _config, () {});
    if (_labels.glyphs.fonts case final fonts?) _labels.useGlyphs(fonts);
  }

  /// What the page fetches once for itself and every tile worker.
  late final SharedFetches shared = SharedFetches(
    userAgent: _config.userAgent,
    headers: _config.headers,
  );

  /// Loads the sprite [sheets], each its images' prefix and its address,
  /// when they are not the ones in use.
  void useSprites(List<(String, String)> sheets) {
    final key = sheets.isEmpty
        ? null
        : sheets.map((s) => '${s.$1} ${s.$2}').join('\n');
    if (key != _spriteUrl) _loadSprites(key, sheets);
  }

  /// Draws [images] by name as if they were in the style's sprite sheet.
  void useImages(Map<String, VmapImage> images) {
    if (_sameImages(images, _images)) return;
    _images = images;
    if (_styleSprites == null && _spritesLoading == 0 && !_crowded) {
      _fill();
      return;
    }
    _join();
    onChange();
  }

  /// The images did not fit into a lasting sheet.
  bool _crowded = false;

  /// Brings the lasting sheet in line with the images asked for.
  Future<void> _fill() async {
    if (_filling) {
      _fillAgain = true;
      return;
    }
    _filling = true;
    try {
      do {
        _fillAgain = false;
        final want = _images;
        final first = _own == null;
        final sheet = _own ?? LastingSheet();
        final fresh = [
          for (final e in want.entries)
            if (!sheet.holds(e.key, e.value)) e,
        ];
        final pixels = await Future.wait([
          for (final MapEntry(value: image) in fresh)
            imagePixels(image.image).catchError((Object _) => null),
        ]);
        if (_closed || _styleSprites != null || _spritesLoading > 0) return;
        final gone = [
          for (final name in sheet.names)
            if (!want.containsKey(name)) name,
        ]..forEach(sheet.take);
        final changed = {...gone};
        for (final (i, e) in fresh.indexed) {
          final read = pixels[i];
          if (read == null) continue;
          if (!sheet.put(e.key, e.value, read)) {
            _crowded = true;
            _own = null;
            _join();
            sheet.dispose();
            onChange();
            return;
          }
          changed.add(e.key);
        }
        if (changed.isEmpty) continue;
        sheet.changes++;
        if (first) {
          _joined?.dispose();
          _joined = null;
          _own = sheet;
          onSprites(sheet);
        } else {
          _labels.renewIcons(changed);
        }
        onChange();
      } while (_fillAgain);
    } finally {
      _filling = false;
    }
  }

  static bool _sameImages(Map<String, VmapImage> a, Map<String, VmapImage> b) =>
      a.length == b.length &&
      a.entries.every((e) {
        final o = b[e.key];
        return o != null &&
            identical(o.image, e.value.image) &&
            o.pixelRatio == e.value.pixelRatio &&
            o.sdf == e.value.sdf;
      });

  /// Hands on the style's sheet with the app's images joined to it.
  void _join() {
    final own = _own;
    _own = null;
    if (own != null) scheduleMicrotask(own.dispose);
    _joined?.dispose();
    _joined = _images.isEmpty ? null : SpriteSheet.join(_styleSprites, _images);
    onSprites(sprites);
  }

  /// Makes the next [useSprites] load again whatever it is given.
  void forgetSprites() => _spriteUrl = null;

  Future<void> _loadSprites(String? url, List<(String, String)> sheets) async {
    _spriteUrl = url;
    _styleSprites?.dispose();
    _styleSprites = null;
    if (url == null && _spritesLoading == 0 && !_crowded) {
      await _fill();
      return;
    }
    _join();
    if (url == null) return;
    SpriteSheet? loaded;
    _spritesLoading++;
    try {
      final each = await Future.wait([
        for (final (_, address) in sheets)
          SpriteSheet.load(
            address,
            cacheDirectory: _config.cacheDirectory,
            userAgent: _config.userAgent,
            headers: _config.headers,
            pixelRatio: _config.spritePixelRatio,
          ),
      ]);
      loaded = each.length == 1 && sheets.single.$1.isEmpty
          ? each.single
          : SpriteSheet.merge([
              for (var i = 0; i < each.length; i++)
                if (each[i] case final sheet?) (sheets[i].$1, sheet),
            ]);
    } catch (e) {
      onError(VmapError(VmapErrorKind.sprite, e));
    } finally {
      _spritesLoading--;
    }
    if (loaded == null) return;
    if (_closed || url != _spriteUrl) {
      loaded.dispose();
      return;
    }
    _styleSprites = loaded;
    _join();
    onChange();
  }

  void dispose() {
    _closed = true;
    shared.close();
    _labels.useRanges(null, _config, () {});
    _joined?.dispose();
    _styleSprites?.dispose();
  }
}
