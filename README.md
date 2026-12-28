# Navigo

![Release APK](https://github.com/project0day/Navigo/actions/workflows/release.yml/badge.svg)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/project0day)

Navigo is an offline-friendly navigator for Android, built with Flutter and
its own copy of the [vmap](https://github.com/ArinFaraj/vmap) map engine (`vmap/`, MIT). It is designed around one idea: a map should stay calm — smooth
pan and zoom, labels that do not jump around, and a badge only where a badge
means something.

Everything runs on free services and open data. There is nothing to sign up
for and nothing to pay.

## Screens

<table>
  <tr>
    <td align="center" valign="top">
      <img src="docs/screens/app-guidance.jpg" width="200" alt="Turn-by-turn guidance in Berlin"><br>
      Guidance with lanes and the speed limit
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/app-route.jpg" width="200" alt="Route from Berlin to Potsdam with three choices"><br>
      Fastest, shortest or another way
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/app-place.jpg" width="200" alt="Card of the Brandenburg Gate"><br>
      A place with photos and facts
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/app-nearby.jpg" width="200" alt="List of museums nearby"><br>
      What is around, nearest first
    </td>
  </tr>
</table>

## The map

Central Berlin in the six looks of the map.

<table>
  <tr>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-light.jpg" width="250" alt="Central Berlin, light map"><br>
      Light
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-white.jpg" width="250" alt="Central Berlin, white map"><br>
      White
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-satellite.jpg" width="250" alt="Central Berlin, satellite map"><br>
      Satellite
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-dark.jpg" width="250" alt="Central Berlin, dark map"><br>
      Dark
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-black.jpg" width="250" alt="Central Berlin, black map"><br>
      Black
    </td>
    <td align="center" valign="top">
      <img src="docs/screens/berlin-amber.jpg" width="250" alt="Central Berlin, amber map"><br>
      Amber
    </td>
  </tr>
</table>

## Features

- **Its own map style.** Two day looks, three night looks and satellite, built in code:
  own road hierarchy, own label ladder, own category chips drawn at runtime.
  Buildings are flat or 3D. The map turns dark in the evening and in tunnels.
- **Guidance.** Voice, lanes, speed limits, exact camera warnings with a
  switch, a lock-screen notification and a small window. In a tunnel the
  marker keeps moving without satellites.
- **Tolls, free or short.** Long trips show the fastest, the toll-free and the
  shorter way side by side, with the toll distance. Rerouting keeps the choice.
- **Stops on the way.** Fuel with prices, charging, food, toilets and parking
  along the road ahead, each with the minutes it adds.
- **Public transport, bike and foot.** Live delays, a reminder to leave,
  heights of the route and a flatter way when there is one.
- **Transit lines on the map.** Trams and metro in their own colours, side by
  side where they share a street; buses appear closer in.
- **Air and fires.** The European air quality index as a map layer, and the
  last 24 hours of NASA satellite hot spots.
- **Traffic without a key.** Live flow and closures from road authorities,
  wherever they publish open data. Jams colour the route; accidents and closures are announced with
  the distance to them.
- **Sky and Earth.** A live globe with day and
  night, city lights, clouds, fires, all Starlink satellites, the space station
  and coming SpaceX launches. One page tells what you can see from
  where you stand: when, which way to look and whether clouds allow it. The Moon, sunset and aurora for the week.
- **Sun in your eyes.** Guidance warns before a stretch that heads straight
  into a low sun.
- **Places.** Search, opening hours, photos, open reviews, lists of places,
  street panoramas and recent aerial imagery.
- **Offline.** Downloaded areas with search for streets and places, routing
  with street names in 46 European countries and on-device voices.
- **Home, work and car** on the launcher icon and in a widget with travel
  times. Monthly distance, time and fuel.
- **Five languages:** English, Spanish, German, French and Russian.
- **Private.** No account, no ads, no tracking. Saved places and trips stay on
  the phone; route points and searches go to the services that answer them.

## Build

```bash
flutter pub get
flutter build apk --release --split-per-abi
```

Known-good toolchain: Flutter 3.50.4, JDK 21, compileSdk 36 (Flutter's
default). The APKs appear in `build/app/outputs/flutter-apk/`.

Release signing uses a keystore that is deliberately **not** in this
repository. The CI job receives it from protected GitHub Actions secrets; see
the header of `.github/workflows/release.yml`. Without them the pipeline still
compiles an APK, but it cannot be published as an upgradeable release.

## Releases

Push a tag such as `v6.10.0` and GitHub Actions builds the APK and publishes
it to [Releases](https://github.com/project0day/Navigo/releases). The
**Run workflow** button produces the same APK as a downloadable artifact
without publishing.

## Installing an APK

A release carries one file, `…-arm64-v8a.apk`, for practically any phone of the
last eight years.

It is signed with the release key, so a new release installs over an
older one and keeps saved places, downloaded regions and settings. An APK built
on your own machine — or by a fork — is signed with a debug key instead, and
Android will refuse to install it over a released build, or the other way
round, until the existing app is removed. That is a signature rule, not a bug.

Navigo is not on Google Play, so allow this source when Android asks. Offline
maps and voices are stored on the device, so keep a few hundred megabytes free
before downloading regions.

## Data sources and licenses

- Map: © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors
  (ODbL), vector tiles by [OpenFreeMap](https://openfreemap.org).
- Map style: Atlas and Onyx, developed from an MIT-licensed style by dddevid.
- Aerial imagery: IGN, Esri, Vantor, Earthstar Geographics, swisstopo, PDOK,
  PNOA (CC BY 4.0), basemap.at.
- Routing: OSRM and Valhalla (FOSSGIS e.V.), BRouter and
  valhalla-mobile on the device (MIT), road files by MOTO-HUB from
  OpenStreetMap (ODbL).
- Places: Overture Maps, Nominatim, Photon, Base Adresse Nationale, Wikipedia, Wikidata,
  Wikimedia Commons, Mangrove, Alim'confiance. Street panoramas: Panoramax,
  Mapillary. Fuel prices: data.economie.gouv.fr. Transport: Transitous; lines
  on the map from OpenStreetMap.
- Weather and air quality: Open-Meteo (CC BY 4.0) with Copernicus CAMS data.
  Fires: EFFIS (Copernicus), NIFC, GDACS, NASA FIRMS (VIIRS).
- Speed cameras: OpenStreetMap and the list of the French Ministère de
  l'Intérieur (Licence Ouverte).
- Traffic: TomTom through the relay in `worker/` (`TRAFFIC_URL`), Bison Futé and the DIR road offices, Bordeaux Métropole, Rennes
  Métropole, Nantes Métropole, Strasbourg, Autobahn GmbH.
- Sky and Earth: NASA Blue Marble, Black Marble, GIBS and lunar imagery,
  orbits from CelesTrak and SpaceX, launches from The Space Devs, geomagnetic index from NOAA SWPC.
- Voice: sherpa-onnx (Apache-2.0) with Piper models downloaded on demand. The
  espeak-ng tables in `assets/tts/` are GPL-3.0; every voice keeps its licence.

Speed limits, cameras and opening hours come from open data and can be
incomplete. The signs on the road always come first.

## Privacy

No accounts, no ads, no trackers. What is sent and to whom: [PRIVACY.md](PRIVACY.md).

## Support

Navigo is free and has no ads. If you like it, you can buy me a coffee:

[![Support me on Ko-fi](https://img.shields.io/badge/Support_me_on_Ko--fi-FF5E5B?style=for-the-badge&logo=kofi&logoColor=white)](https://ko-fi.com/project0day)

Or send crypto:

| Coin | Address |
|---|---|
| Ethereum (ETH) | `0xfFf9ADb3C3043B1ACdbA7A03390d3d290466698f` |
| Bitcoin (BTC) | `bc1qlp2l088jrcj9k970ngrdst2y6ep7st3pqydnt7` |
| Gram (TON) | `UQAvfvh141q7M2ZmPE6YCmTFQW6pdoUXVTGrM2YBpt4iqOBF`<br>Comment, required: `126120282` |

## License

Navigo is free software under the [GNU General Public License v3.0](LICENSE).
You may use, study, change and share it; a changed version you distribute must
stay open under the same licence. Third-party code, map styles, voices and data
listed above keep their own licences.
