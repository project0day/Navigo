#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uYaw;
uniform float uPitch;
uniform float uFocal;
uniform vec2 uOrigin;
uniform float uScale;
uniform sampler2D uTex;

out vec4 fragColor;

void main() {
  vec2 q = (FlutterFragCoord().xy - uOrigin) / uScale + uOrigin;
  vec2 p = q - uSize * 0.5;
  vec3 d = normalize(vec3(p.x, -p.y, uFocal));
  float cp = cos(uPitch);
  float sp = sin(uPitch);
  d = vec3(d.x, d.y * cp + d.z * sp, -d.y * sp + d.z * cp);
  float cy = cos(uYaw);
  float sy = sin(uYaw);
  d = vec3(d.x * cy + d.z * sy, d.y, -d.x * sy + d.z * cy);
  float lon = atan(d.x, d.z);
  float lat = asin(clamp(d.y, -1.0, 1.0));
  vec2 uv = vec2(lon / 6.28318530718 + 0.5, 0.5 - lat / 3.14159265359);
  fragColor = texture(uTex, uv);
}
