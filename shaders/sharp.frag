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
  float a = -0.5;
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

// The same pixels, softly blurred: what the edges are measured against.
vec4 blur(float t) {
  float t2 = t * t;
  float t3 = t2 * t;
  float u = 1.0 - t;
  return vec4(u * u * u, 3.0 * t3 - 6.0 * t2 + 4.0, -3.0 * t3 + 3.0 * t2 + 3.0 * t + 1.0, t3) / 6.0;
}

void main() {
  vec2 p = uSrc.xy + FlutterFragCoord().xy / uSize * uSrc.zw - 0.5;
  vec2 base = floor(p);
  vec2 f = p - base;
  vec4 wx = weights(f.x);
  vec4 wy = weights(f.y);
  vec4 bx = blur(f.x);
  vec4 by = blur(f.y);
  vec3 c = vec3(0.0);
  vec3 soft = vec3(0.0);
  vec3 lo = vec3(1.0);
  vec3 hi = vec3(0.0);
  for (int j = 0; j < 4; j++) {
    float y = float(j) - 1.0;
    vec3 a0 = px(base + vec2(-1.0, y));
    vec3 a1 = px(base + vec2(0.0, y));
    vec3 a2 = px(base + vec2(1.0, y));
    vec3 a3 = px(base + vec2(2.0, y));
    float wj = j == 0 ? wy.x : j == 1 ? wy.y : j == 2 ? wy.z : wy.w;
    float bj = j == 0 ? by.x : j == 1 ? by.y : j == 2 ? by.z : by.w;
    c += (a0 * wx.x + a1 * wx.y + a2 * wx.z + a3 * wx.w) * wj;
    soft += (a0 * bx.x + a1 * bx.y + a2 * bx.z + a3 * bx.w) * bj;
    lo = min(lo, min(min(a0, a1), min(a2, a3)));
    hi = max(hi, max(max(a0, a1), max(a2, a3)));
  }
  // Never lighter or darker than the pixels around it: no halos.
  fragColor = vec4(clamp(c + (c - soft) * uAmount, lo, hi), 1.0);
}
