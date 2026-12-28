/// The types and layer properties the rest of the app speaks to the map in.
library;

import 'package:flutter/foundation.dart';
import 'package:vmap/vmap.dart' show LatLng;

@immutable
class CameraPosition {
  const CameraPosition({
    required this.target,
    this.zoom = 0,
    this.tilt = 0,
    this.bearing = 0,
  });
  final LatLng target;
  final double zoom, tilt, bearing;
}

class CameraUpdate {
  const CameraUpdate._(this.position, this.level);
  factory CameraUpdate.newCameraPosition(CameraPosition p) => CameraUpdate._(p, true);

  /// Keeps the way the map is turned and tilted.
  factory CameraUpdate.newLatLngZoom(LatLng at, double zoom) =>
      CameraUpdate._(CameraPosition(target: at, zoom: zoom), false);

  final CameraPosition position;

  /// Bearing and tilt are part of the target.
  final bool level;
}

class LatLngBounds {
  const LatLngBounds({required this.southwest, required this.northeast});
  final LatLng southwest, northeast;
}

class LatLngQuad {
  const LatLngQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });
  final LatLng topLeft, topRight, bottomRight, bottomLeft;
}

class MinMaxZoomPreference {
  const MinMaxZoomPreference(this.minZoom, this.maxZoom);
  final double? minZoom, maxZoom;
}

class VectorSourceProperties {
  const VectorSourceProperties(
      {required this.tiles, this.minzoom, this.maxzoom, this.passing = false});

  /// Never kept on disk.
  final bool passing;
  final List<String> tiles;
  final int? minzoom, maxzoom;

  Map<String, Object?> toJson() => {
        'type': 'vector',
        'tiles': tiles,
        'minzoom': ?minzoom,
        'maxzoom': ?maxzoom,
        if (passing) 'volatile': true,
      };
}

/// What a layer looks like: its layout and its paint.
abstract class LayerProperties {
  const LayerProperties();
  Map<String, Object?> get layout;
  Map<String, Object?> get paint;
}

class SymbolLayerProperties extends LayerProperties {
  const SymbolLayerProperties({
    this.iconAllowOverlap,
    this.iconAnchor,
    this.iconColor,
    this.iconHaloColor,
    this.iconHaloWidth,
    this.iconIgnorePlacement,
    this.iconImage,
    this.iconOpacity,
    this.iconPadding,
    this.iconPitchAlignment,
    this.iconRotate,
    this.iconRotationAlignment,
    this.iconSize,
    this.symbolPlacement,
    this.symbolSortKey,
    this.symbolSpacing,
    this.textAllowOverlap,
    this.textAnchor,
    this.textColor,
    this.textField,
    this.textFont,
    this.textHaloColor,
    this.textHaloWidth,
    this.textJustify,
    this.textLineHeight,
    this.textMaxWidth,
    this.textOffset,
    this.textOpacity,
    this.textOptional,
    this.textPadding,
    this.textPitchAlignment,
    this.textRadialOffset,
    this.textRotationAlignment,
    this.textSize,
    this.textVariableAnchor,
  });

  final dynamic iconAllowOverlap, iconAnchor, iconColor, iconHaloColor;
  final dynamic iconHaloWidth, iconIgnorePlacement, iconImage, iconOpacity;
  final dynamic iconPadding, iconPitchAlignment, iconRotate;
  final dynamic iconRotationAlignment, iconSize;
  final dynamic symbolPlacement, symbolSortKey, symbolSpacing;
  final dynamic textAllowOverlap, textAnchor, textColor, textField, textFont;
  final dynamic textHaloColor, textHaloWidth, textJustify, textLineHeight;
  final dynamic textMaxWidth, textOffset, textOpacity, textOptional;
  final dynamic textPadding, textPitchAlignment, textRadialOffset;
  final dynamic textRotationAlignment, textSize, textVariableAnchor;

  @override
  Map<String, Object?> get layout => {
        'icon-allow-overlap': ?iconAllowOverlap,
        'icon-anchor': ?iconAnchor,
        'icon-ignore-placement': ?iconIgnorePlacement,
        'icon-image': ?iconImage,
        'icon-padding': ?iconPadding,
        'icon-pitch-alignment': ?iconPitchAlignment,
        'icon-rotate': ?iconRotate,
        'icon-rotation-alignment': ?iconRotationAlignment,
        'icon-size': ?iconSize,
        'symbol-placement': ?symbolPlacement,
        'symbol-sort-key': ?symbolSortKey,
        'symbol-spacing': ?symbolSpacing,
        'text-allow-overlap': ?textAllowOverlap,
        'text-anchor': ?textAnchor,
        'text-field': ?textField,
        'text-font': ?textFont,
        'text-justify': ?textJustify,
        'text-line-height': ?textLineHeight,
        'text-max-width': ?textMaxWidth,
        'text-offset': ?textOffset,
        'text-optional': ?textOptional,
        'text-padding': ?textPadding,
        'text-pitch-alignment': ?textPitchAlignment,
        'text-radial-offset': ?textRadialOffset,
        'text-rotation-alignment': ?textRotationAlignment,
        'text-size': ?textSize,
        'text-variable-anchor': ?textVariableAnchor,
      };

  @override
  Map<String, Object?> get paint => {
        'icon-color': ?iconColor,
        'icon-halo-color': ?iconHaloColor,
        'icon-halo-width': ?iconHaloWidth,
        'icon-opacity': ?iconOpacity,
        'text-color': ?textColor,
        'text-halo-color': ?textHaloColor,
        'text-halo-width': ?textHaloWidth,
        'text-opacity': ?textOpacity,
      };
}

class LineLayerProperties extends LayerProperties {
  const LineLayerProperties({
    this.lineBlur,
    this.lineCap,
    this.lineColor,
    this.lineDasharray,
    this.lineJoin,
    this.lineOffset,
    this.lineOpacity,
    this.lineSortKey,
    this.lineWidth,
  });
  final dynamic lineBlur, lineCap, lineColor, lineDasharray, lineJoin;
  final dynamic lineOffset, lineOpacity, lineSortKey, lineWidth;

  @override
  Map<String, Object?> get layout => {
        'line-cap': ?lineCap,
        'line-join': ?lineJoin,
        'line-sort-key': ?lineSortKey,
      };

  @override
  Map<String, Object?> get paint => {
        'line-blur': ?lineBlur,
        'line-color': ?lineColor,
        'line-dasharray': ?lineDasharray,
        'line-offset': ?lineOffset,
        'line-opacity': ?lineOpacity,
        'line-width': ?lineWidth,
      };
}

class CircleLayerProperties extends LayerProperties {
  const CircleLayerProperties({
    this.circleColor,
    this.circleOpacity,
    this.circleRadius,
    this.circleStrokeColor,
    this.circleStrokeOpacity,
    this.circleStrokeWidth,
  });
  final dynamic circleColor, circleOpacity, circleRadius;
  final dynamic circleStrokeColor, circleStrokeOpacity, circleStrokeWidth;

  @override
  Map<String, Object?> get layout => const {};

  @override
  Map<String, Object?> get paint => {
        'circle-color': ?circleColor,
        'circle-opacity': ?circleOpacity,
        'circle-radius': ?circleRadius,
        'circle-stroke-color': ?circleStrokeColor,
        'circle-stroke-opacity': ?circleStrokeOpacity,
        'circle-stroke-width': ?circleStrokeWidth,
      };
}

class FillLayerProperties extends LayerProperties {
  const FillLayerProperties({
    this.fillAntialias,
    this.fillColor,
    this.fillOpacity,
    this.fillOutlineColor,
  });
  final dynamic fillAntialias, fillColor, fillOpacity, fillOutlineColor;

  @override
  Map<String, Object?> get layout => const {};

  @override
  Map<String, Object?> get paint => {
        'fill-antialias': ?fillAntialias,
        'fill-color': ?fillColor,
        'fill-opacity': ?fillOpacity,
        'fill-outline-color': ?fillOutlineColor,
      };
}

class RasterLayerProperties extends LayerProperties {
  const RasterLayerProperties({this.rasterFadeDuration, this.rasterOpacity});
  final dynamic rasterFadeDuration, rasterOpacity;

  @override
  Map<String, Object?> get layout => const {};

  @override
  Map<String, Object?> get paint => {
        'raster-fade-duration': ?rasterFadeDuration,
        'raster-opacity': ?rasterOpacity,
      };
}
