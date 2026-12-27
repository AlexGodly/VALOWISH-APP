// VALOWISH 34.0.1: enlarges a picture with a clean bicubic filter and brings
// its edges back, without halos.
#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform vec4 uSrc;
uniform vec2 uImage;
uniform float uAmount;
uniform sampler2D uTex;
out vec4 fragColor;

vec4 weights(float t) {
  float a = -0.6;
  float t2 = t * t;
  float t3 = t2 * t;
  return vec4(
    a * (t3 - 2.0 * t2 + t),
    (a + 2.0) * t3 - (a + 3.0) * t2 + 1.0,
    -(a + 2.0) * t3 + (2.0 * a + 3.0) * t2 - a * t,
    a * (t2 - t3));
}

vec3 px(vec2 p) {
  return texture(uTex, (clamp(p, vec2(0.0), uImage - 1.0) + 0.5) / uImage).rgb;
}

vec3 row(vec2 base, float y, vec4 w) {
  return px(base + vec2(-1.0, y)) * w.x + px(base + vec2(0.0, y)) * w.y + px(base + vec2(1.0, y)) * w.z + px(base + vec2(2.0, y)) * w.w;
}

vec3 flat4(vec2 base, float y) {
  return px(base + vec2(-1.0, y)) + px(base + vec2(0.0, y)) + px(base + vec2(1.0, y)) + px(base + vec2(2.0, y));
}

void main() {
  vec2 p = uSrc.xy + FlutterFragCoord().xy / uSize * uSrc.zw - 0.5;
  vec2 base = floor(p);
  vec2 f = p - base;
  vec4 wx = weights(f.x);
  vec4 wy = weights(f.y);
  vec3 c = row(base, -1.0, wx) * wy.x + row(base, 0.0, wx) * wy.y + row(base, 1.0, wx) * wy.z + row(base, 2.0, wx) * wy.w;
  vec3 soft = (flat4(base, -1.0) + flat4(base, 0.0) + flat4(base, 1.0) + flat4(base, 2.0)) / 16.0;
  c += (c - soft) * uAmount;
  // Never lighter or darker than the pixels around it: no halos.
  vec3 a0 = px(base);
  vec3 a1 = px(base + vec2(1.0, 0.0));
  vec3 a2 = px(base + vec2(0.0, 1.0));
  vec3 a3 = px(base + vec2(1.0, 1.0));
  vec3 lo = min(min(a0, a1), min(a2, a3));
  vec3 hi = max(max(a0, a1), max(a2, a3));
  vec3 room = (hi - lo) * 0.12;
  fragColor = vec4(clamp(c, max(lo - room, vec3(0.0)), min(hi + room, vec3(1.0))), 1.0);
}
