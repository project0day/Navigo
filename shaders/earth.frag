#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uCenter;
uniform float uRadius;
uniform vec2 uView;
uniform vec2 uSun;
uniform vec3 uShow;
uniform vec4 uBox;
uniform float uNear;
uniform sampler2D uDay;
uniform sampler2D uNight;
uniform sampler2D uCloud;
uniform sampler2D uFire;
uniform sampler2D uDayNear;
uniform sampler2D uNightNear;
uniform sampler2D uLines;
uniform sampler2D uLinesNear;

out vec4 fragColor;

const float PI = 3.14159265359;
const vec3 AIR = vec3(0.30, 0.56, 1.0);

void main() {
  vec2 p = (FlutterFragCoord().xy - uCenter) / uRadius;
  p.y = -p.y;
  float d = length(p);
  float cs = cos(uView.x);
  float sn = sin(uView.x);

  vec2 e = d > 1.0 ? p / d : p;
  vec3 n = vec3(e, sqrt(max(0.0, 1.0 - dot(e, e))));
  float y = n.y * cs + n.z * sn;
  float z = n.z * cs - n.y * sn;
  float lat = asin(clamp(y, -1.0, 1.0));
  float lon = atan(n.x, z) + uView.y;
  float sun = y * sin(uSun.x) + cos(lat) * cos(uSun.x) * cos(lon - uSun.y);
  float day = smoothstep(-0.14, 0.12, sun);

  if (d > 1.0) {
    float glow = exp(-(d - 1.0) * 26.0) * (0.16 + 0.60 * day);
    float cut = clamp((1.16 - d) * 8.0, 0.0, 1.0);
    glow *= cut;
    fragColor = vec4(AIR * glow, glow * 0.9);
    return;
  }

  vec2 uv = vec2(fract(lon / (2.0 * PI) + 0.5), 0.5 - lat / PI);
  vec3 ground = texture(uDay, uv).rgb;
  vec3 dark = texture(uNight, uv).rgb;
  float line = texture(uLines, uv).a;
  if (uNear > 0.0) {
    // A sharp picture of the part in view.
    vec2 q = vec2(uv.x * 360.0 - 180.0 - uBox.x, uBox.w - lat * 180.0 / PI);
    q /= vec2(uBox.z - uBox.x, uBox.w - uBox.y);
    vec2 edge = smoothstep(vec2(0.0), vec2(0.04), q) *
                smoothstep(vec2(0.0), vec2(0.04), 1.0 - q);
    float k = edge.x * edge.y * uNear;
    if (k > 0.0) {
      ground = mix(ground, texture(uDayNear, q).rgb, k);
      dark = mix(dark, texture(uNightNear, q).rgb, k);
      line = mix(line, texture(uLinesNear, q).a, k);
    }
  }
  float lum = max(dark.r, max(dark.g, dark.b));
  vec3 lamps = clamp(lum - 0.22, 0.0, 1.0) * vec3(1.25, 0.96, 0.52) * 1.35;
  vec3 night = ground * vec3(0.055, 0.075, 0.14) + dark * 0.55 * uShow.x + lamps * uShow.x;
  vec3 c = mix(night, ground * 1.18 * (0.48 + 0.62 * clamp(sun * 1.7, 0.0, 1.0)), day);

  if (uShow.y > 0.0) {
  vec3 cl = texture(uCloud, uv).rgb;
  float low = min(cl.r, min(cl.g, cl.b));
  // The daily picture ends where the Sun stays too low at noon.
  float noon = smoothstep(0.20, 0.42, cos(lat - uSun.x));
  float cover = smoothstep(0.40, 0.94, low) * noon * uShow.y;
  c = mix(c, vec3(0.95, 0.97, 1.0) * (0.10 + 0.92 * day), cover * 0.82);

  }
  if (uShow.z > 0.0) {
  float hot = texture(uFire, uv).a;
  c = mix(c, vec3(1.0, 0.42, 0.12), clamp(hot * 0.62, 0.0, 1.0));
  }
  c = mix(c, vec3(1.0), line * 0.36);

  float rim = pow(1.0 - n.z, 3.0);
  c += AIR * rim * 0.75 * (0.25 + 0.75 * day);
  float a = clamp((1.0 - d) * uRadius, 0.0, 1.0);
  fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * a + vec4(AIR * 0.5, 0.5) * (1.0 - a) * (0.2 + 0.6 * day);
}
