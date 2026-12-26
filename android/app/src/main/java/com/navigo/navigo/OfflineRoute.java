package com.navigo.navigo;

import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import btools.router.FormatJson;
import btools.router.OsmNodeNamed;
import btools.router.OsmTrack;
import btools.router.RoutingContext;
import btools.router.RoutingEngine;

/** Routes over road tiles on the device. Plain Java, so it also runs in desktop checks. */
public final class OfflineRoute {
    private OfflineRoute() {}

    /**
     * @param points lat, lon pairs from start to finish
     * @param params profile switches such as avoid_toll
     * @param heading course of the car, or -1
     * @return GeoJSON with geometry, times and voice hints
     */
    public static String find(File tiles, File profile, double[] points,
            Map<String, String> params, int heading, long timeoutMs) {
        List<OsmNodeNamed> wps = new ArrayList<>();
        for (int i = 0; i + 1 < points.length; i += 2) {
            OsmNodeNamed n = new OsmNodeNamed();
            n.name = i == 0 ? "from" : i + 2 >= points.length ? "to" : "via" + i / 2;
            n.ilat = (int) Math.round((points[i] + 90.0) * 1e6);
            n.ilon = (int) Math.round((points[i + 1] + 180.0) * 1e6);
            wps.add(n);
        }
        RoutingContext rc = new RoutingContext();
        rc.localFunction = profile.getAbsolutePath();
        rc.memoryclass = 128;
        rc.outputFormat = "json";
        rc.turnInstructionMode = 1;
        if (!params.isEmpty()) rc.keyValues = params;
        if (heading >= 0) {
            rc.startDirection = heading;
            rc.forceUseStartDirection = true;
        }
        RoutingEngine engine = new RoutingEngine(null, null, tiles, wps, rc);
        engine.quite = true;
        engine.doRun(timeoutMs);
        if (engine.getErrorMessage() != null) {
            throw new IllegalStateException(engine.getErrorMessage());
        }
        OsmTrack track = engine.getFoundTrack();
        if (track == null) throw new IllegalStateException("no route");
        return new FormatJson(rc).format(track);
    }
}
