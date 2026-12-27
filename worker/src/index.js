// Stands between the app and the traffic service, so the key stays here.
const HOST = 'https://api.tomtom.com';
const FRESH = 240;
const LANGS = ['ru-RU', 'en-GB', 'fr-FR', 'es-ES', 'de-DE'];
const TILE = /^\/(flow|events)\/(\d{1,2})\/(\d{1,7})\/(\d{1,7})\.pbf$/;
const ROUTE = /^\/route\/(-?\d{1,3}\.\d+,-?\d{1,3}\.\d+:-?\d{1,3}\.\d+,-?\d{1,3}\.\d+)$/;
const NEAR = /^\/near\/(-?\d{1,2}\.\d{3}),(-?\d{1,3}\.\d{3})$/;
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
    const shared = async (id, from, type) => {
      const key = new Request(url.origin + id);
      const hit = await caches.default.match(key);
      if (hit) return hit;
      const res = await pass(await fetch(`${HOST}${from}&key=${env.TRAFFIC_KEY}`), {
        'Content-Type': type,
        'Cache-Control': `public, max-age=${FRESH}`,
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

    const way = url.pathname.match(ROUTE);
    if (way && req.method === 'POST') {
      const body = await req.text();
      if (body.length > 200_000) return no(413);
      return pass(
        await fetch(
          `${HOST}/routing/1/calculateRoute/${way[1]}/json` +
            `?traffic=true&sectionType=traffic&travelMode=car&key=${env.TRAFFIC_KEY}`,
          { method: 'POST', headers: { 'Content-Type': 'application/json' }, body },
        ),
        { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
      );
    }
    return no(404);
  },
};
