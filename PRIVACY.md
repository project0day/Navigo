# Privacy policy of Navigo

Last updated: 27 December 2026

Navigo is a map and navigation app for Android. It has no accounts, no ads, no
analytics and no trackers. Its author does not collect, store or sell data
about you.

## What stays on your phone

- Saved places, lists, home and work, the parked car, search history, trips
  and settings.
- Downloaded map areas, voices and cached pictures.
- A diagnostic log (`Android/data/com.navigo.navigo/files/navigo.log`). It can
  contain positions and place names. It is never sent anywhere by the app.

A backup of your places is only made when you ask for it, as a file that you
keep. Android itself may include app data in the device backup of your Google
account, if you have that switched on. Uninstalling the app deletes its data
from the phone.

## Location

Navigo uses your location to show where you are, to plan routes and to guide
you. During guidance it goes on with the screen locked or another app in front;
a notification shows this the whole time, and it stops with the trip. You can
refuse location access and still use the map, search and route planning.

## What is sent to online services

To answer a request, the app asks public services directly. They receive what
the request needs and, as with any internet connection, your IP address. No
name, account or advertising identifier is sent.

| Purpose | What is sent | Services |
|---|---|---|
| Map and aerial images | The area on the screen | OpenFreeMap, Esri, IGN and other national mapping agencies |
| Search and addresses | The search text, a point on the map | Photon, Nominatim, Base Adresse Nationale and other public French registers, Overpass |
| Routes | Start, stops and destination | OSRM and Valhalla servers of FOSSGIS e.V. and the OSRM project |
| Public transport | Start, destination and time | Transitous |
| Live traffic, detours, charging stations, web sites of places | The area on the screen, the line of your route, the place you opened | TomTom, through our relay; public road offices |
| Limits, cameras, crossings, places on the way | The area along the route or on the screen | Overpass (OpenStreetMap) |
| Pictures and facts about a place | The place you opened | Wikimedia, Wikidata, Panoramax, Mapillary, Mangrove, the web site of the place |
| Weather, air, fires, sky | The area you look at | Open-Meteo, Copernicus, NASA, NOAA, GDACS and similar |
| Voices | The voice you choose | Hugging Face |

**The relay.** Traffic requests go through a small server run by the author at
Cloudflare. It hides the access key and passes the request on, so TomTom sees
the address of the relay and not yours. The relay uses your IP address for up
to a minute to limit the number of requests. It keeps no log of requests.
Cloudflare processes the connection under its own policy.

Each service handles requests under its own privacy policy.

In the settings you can turn off online information about places. With a
downloaded area, routes and search also work without the internet.

## Permissions

- **Location:** see above.
- **Notifications:** guidance and the reminders you set.
- **Exact alarms and start after reboot:** reminders on time.
- **Storage, Android 12 and older:** export of saved places.

## Children

Navigo is not aimed at children and knowingly collects no data about anyone.

## Changes and contact

Changes to this policy are published on this page with a new date. For
questions, open an issue at <https://github.com/project0day/Navigo/issues>.
Please do not post personal data there.
