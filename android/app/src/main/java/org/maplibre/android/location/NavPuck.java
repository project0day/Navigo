package org.maplibre.android.location;

import org.maplibre.android.maps.Style;
import org.maplibre.android.style.layers.Layer;
import org.maplibre.android.style.layers.TransitionOptions;

/**
 * The moving marker, drawn by the SDK's location layer. It takes its position
 * in the same frame as the camera, which a GeoJSON source cannot do. The layer
 * is package-private in the SDK, hence this package.
 */
public final class NavPuck {
    private static final String ID = "nav-puck";

    private final Style style;
    private final LocationIndicatorLayer layer;

    public NavPuck(Style style, String image) {
        this.style = style;
        Layer old = style.getLayer(ID);
        if (old != null) style.removeLayer(old);
        TransitionOptions now = new TransitionOptions(0, 0);
        layer = new LocationIndicatorLayer(ID);
        layer.setLocationTransition(now);
        layer.setBearingTransition(now);
        layer.setProperties(
            LocationPropertyFactory.bearingImage(image),
            LocationPropertyFactory.bearingImageSize(1f),
            LocationPropertyFactory.perspectiveCompensation(0.9f),
            LocationPropertyFactory.imageTiltDisplacement(0f),
            LocationPropertyFactory.accuracyRadius(0f));
        style.addLayer(layer);
    }

    public void move(double lat, double lon, double bearing) {
        if (!style.isFullyLoaded()) return;
        layer.setProperties(
            LocationPropertyFactory.location(new Double[] {lat, lon, 0d}),
            LocationPropertyFactory.bearing(bearing));
    }

    public void remove() {
        if (style.isFullyLoaded()) style.removeLayer(layer);
    }
}
