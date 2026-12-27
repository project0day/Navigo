#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec3 uSun;
uniform float uFlip;
uniform sampler2D uTex;

out vec4 fragColor;

void main() {
  float r = min(uSize.x, uSize.y) * 0.5;
  vec2 p = (FlutterFragCoord().xy - uSize * 0.5) / r;
  p.y = -p.y;
  float d = length(p);
  float a = clamp((1.0 - d) * r, 0.0, 1.0);
  vec3 n = vec3(p, sqrt(max(0.0, 1.0 - d * d)));
  float light = pow(clamp(dot(n, uSun) * 2.6 + 0.02, 0.0, 1.0), 0.8);
  vec2 q = p * uFlip;
  float lon = atan(q.x, max(n.z, 0.0001));
  float lat = asin(clamp(q.y, -1.0, 1.0));
  vec3 c = texture(uTex, vec2(lon / 6.28318530718 + 0.5, 0.5 - lat / 3.14159265359)).rgb;
  float g = dot(c, vec3(0.3333));
  c = pow(clamp((vec3(g) * 0.75 + c * 0.25) * 1.05, 0.0, 1.0), vec3(1.35));
  c *= vec3(1.0, 0.985, 0.95) * (light + 0.045);
  fragColor = vec4(clamp(c, 0.0, 1.0) * a, a);
}
