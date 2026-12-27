// Stands between the app and the traffic service, so the key stays here.
const HOST = 'https://api.tomtom.com';
const FRESH = 240;
const LANGS = ['ru-RU', 'en-GB', 'fr-FR', 'es-ES', 'de-DE'];
const TILE = /^\/(flow|events)\/(\d{1,2})\/(\d{1,7})\/(\d{1,7})\.pbf$/;
const ROUTE = /^\/route\/(-?\d{1,3}\.\d+,-?\d{1,3}\.\d+:-?\d{1,3}\.\d+,-?\d{1,3}\.\d+)$/;
const NEAR = /^\/near\/(-?\d{1,2}\.\d{3}),(-?\d{1,3}\.\d{3})$/;
const FIND = /^\/find\/(-?\d{1,2}\.\d{1,6},-?\d{1,3}\.\d{1,6}(?::-?\d{1,2}\.\d{1,6},-?\d{1,3}\.\d{1,6}){1,11})$/;
const CHARGE = /^\/charge\/(-?\d{1,2}\.\d{4}),(-?\d{1,3}\.\d{4})$/;
const SITE = /^\/site\/(-?\d{1,2}\.\d{4}),(-?\d{1,3}\.\d{4})$/;
const AVOID = ['tollRoads', 'motorways', 'ferries'];
const DAY = 86400;
const FIELDS =
  '{incidents{geometry{type,coordinates},properties{iconCategory,events{description,code,iconCategory},' +
  'startTime,endTime,from,to,length,delay,roadNumbers,numberOfReports}}}';

const no = (code) => new Response(null, { status: code });

async function pass(res, headers) {
  // The body of an error may name the key.
  if (!res.ok) return no(res.status);
  return new Response(res.body, { headers });
}

export default {
  async fetch(req, env, ctx) {
    const url = new URL(req.url);
    const who = req.headers.get('CF-Connecting-IP') ?? '';
    if (env.LIMIT && !(await env.LIMIT.limit({ key: who })).success) return no(429);

    const asked = url.searchParams.get('language');
    const lang = LANGS.includes(asked) ? asked : 'en-GB';

    /** One answer serves everybody for a few minutes. */
    const shared = async (id, from, type, age = FRESH) => {
      const key = new Request(url.origin + id);
      const hit = await caches.default.match(key);
      if (hit) return hit;
      const res = await pass(await fetch(`${HOST}${from}&key=${env.TRAFFIC_KEY}`), {
        'Content-Type': type,
        'Cache-Control': `public, max-age=${age}`,
      });
      if (res.ok) ctx.waitUntil(caches.default.put(key, res.clone()));
      return res;
    };

    const tile = url.pathname.match(TILE);
    if (tile && req.method === 'GET') {
      const [, kind, z, x, y] = tile;
      if (+z > 22 || +x >= 2 ** +z || +y >= 2 ** +z) return no(404);
      const type = 'application/x-protobuf';
      return kind === 'flow'
        ? shared(url.pathname, `/traffic/map/4/tile/flow/relative/${z}/${x}/${y}.pbf?tileSize=512`, type)
        : shared(
            `${url.pathname}?language=${lang}`,
            `/traffic/map/4/tile/incidents/${z}/${x}/${y}.pbf?language=${lang}`,
            type,
          );
    }

    // Everything known about the incidents within some 500 metres.
    const near = url.pathname.match(NEAR);
    if (near && req.method === 'GET') {
      const lat = +near[1], lon = +near[2];
      if (Math.abs(lat) > 85 || Math.abs(lon) > 179.9) return no(404);
      const dx = 0.005 / Math.cos((lat * Math.PI) / 180);
      const box = [lon - dx, lat - 0.005, lon + dx, lat + 0.005].map((v) => v.toFixed(5));
      return shared(
        `${url.pathname}?language=${lang}`,
        `/traffic/services/5/incidentDetails?bbox=${box}&fields=${encodeURIComponent(FIELDS)}` +
          `&language=${lang}&timeValidityFilter=present`,
        'application/json',
      );
    }

    // The fastest way now.
    const find = url.pathname.match(FIND);
    if (find && req.method === 'GET') {
      const heading = url.searchParams.get('heading') ?? '';
      const ask =
        (/^\d{1,3}$/.test(heading) && +heading < 360 ? `&vehicleHeading=${heading}` : '') +
        url.searchParams
          .getAll('avoid')
          .filter((a) => AVOID.includes(a))
          .slice(0, 3)
          .map((a) => `&avoid=${a}`)
          .join('');
      return pass(
        await fetch(
          `${HOST}/routing/1/calculateRoute/${find[1]}/json` +
            `?traffic=true&routeType=fastest&travelMode=car${ask}&key=${env.TRAFFIC_KEY}`,
        ),
        { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
      );
    }

    // The nearest charging station and how many of its plugs are free.
    const charge = url.pathname.match(CHARGE);
    if (charge && req.method === 'GET') {
      const found = await shared(
        url.pathname,
        `/search/2/nearbySearch/.json?lat=${charge[1]}&lon=${charge[2]}` +
          '&radius=90&categorySet=7309&limit=4',
        'application/json',
        DAY,
      );
      if (!found.ok) return found;
      const { results = [] } = await found.json();
      for (const p of results.slice(0, 2)) {
        const id = p.dataSources?.chargingAvailability?.id;
        if (!/^[\w-]{8,64}$/.test(id ?? '')) continue;
        const now = await shared(
          `/plugs/${id}`,
          `/search/2/chargingAvailability.json?chargingAvailability=${id}`,
          'application/json',
          120,
        );
        if (!now.ok) continue;
        const { connectors = [] } = await now.json();
        return Response.json({ name: p.poi?.name ?? '', connectors });
      }
      return Response.json({ connectors: [] });
    }

    // Own web site and phone of a place known by name.
    const site = url.pathname.match(SITE);
    if (site && req.method === 'GET') {
      const name = (url.searchParams.get('name') ?? '').replace(/[^\p{L}\p{N} '&.-]/gu, ' ').trim();
      if (name.length < 2 || name.length > 80) return no(404);
      const found = await shared(
        `${url.pathname}?name=${encodeURIComponent(name)}`,
        `/search/2/poiSearch/${encodeURIComponent(name)}.json?lat=${site[1]}&lon=${site[2]}&radius=120&limit=4`,
        'application/json',
        DAY,
      );
      if (!found.ok) return found;
      const { results = [] } = await found.json();
      return Response.json(
        results.map((p) => ({ name: p.poi?.name, url: p.poi?.url, phone: p.poi?.phone })),
      );
    }

    const way = url.pathname.match(ROUTE);
    if (way && req.method === 'POST') {
      const body = await req.text();
      const at = url.searchParams.get('at') ?? '';
      const when = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(at) ? `&departAt=${at}` : '';
      if (body.length > 200_000) return no(413);
      return pass(
        await fetch(
          `${HOST}/routing/1/calculateRoute/${way[1]}/json` +
            `?traffic=true&sectionType=traffic&travelMode=car${when}&key=${env.TRAFFIC_KEY}`,
          { method: 'POST', headers: { 'Content-Type': 'application/json' }, body },
        ),
        { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
      );
    }
    return no(404);
  },
};
