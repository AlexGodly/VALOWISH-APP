// VALOWISH 45.0: small drawn pictures (anime characters) made large. It looks
// which way a line runs and smooths along it, never across, so lines stay lines
// instead of turning into steps or blur. uSharp > 0 then brings contrast back,
// less where there already is some, and never past the pixels around it.
// uSharp < 0 evens out specks.
#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform vec4 uSrc;
uniform vec2 uImage;
uniform float uSharp;
uniform sampler2D uTex;
out vec4 fragColor;

vec3 px(vec2 p) {
  return texture(uTex, (clamp(p, vec2(0.0), uImage - 1.0) + 0.5) / uImage).rgb;
}

float lum(vec3 c) {
  return dot(c, vec3(0.299, 0.587, 0.114));
}

// How much one pixel counts: a narrow bell along the line's direction.
float weight(vec2 d, vec2 dir, vec2 len, float lob, float clp) {
  vec2 v = vec2(d.x * dir.x + d.y * dir.y, d.y * dir.x - d.x * dir.y) * len;
  float d2 = min(dot(v, v), clp);
  float b = 0.4 * d2 - 1.0;
  float a = lob * d2 - 1.0;
  b = 1.5625 * b * b - 0.5625;
  return b * a * a;
}

// The direction and strength of the line at one of the four pixels around.
vec3 edge(float w, float u, float l, float c, float r, float d) {
  float dx = r - l;
  float dy = d - u;
  float lx = clamp(abs(dx) / max(max(abs(r - c), abs(c - l)), 1e-4), 0.0, 1.0);
  float ly = clamp(abs(dy) / max(max(abs(d - c), abs(c - u)), 1e-4), 0.0, 1.0);
  return vec3(dx * w, dy * w, (lx * lx + ly * ly) * w);
}

void main() {
  vec2 p = uSrc.xy + FlutterFragCoord().xy / uSize * uSrc.zw - 0.5;
  if (uSharp < 0.0) {
    // The specks a small saved picture has around its lines: evened out with
    // the pixels of nearly the same colour, so the lines aren't touched.
    vec2 q = floor(p + 0.5);
    vec3 here = px(q);
    vec3 mix0 = vec3(0.0);
    float all0 = 0.0;
    for (int y = -2; y <= 2; y++) {
      for (int x = -2; x <= 2; x++) {
        vec3 o0 = px(q + vec2(float(x), float(y)));
        vec3 d0 = o0 - here;
        float w0 = exp(-dot(d0, d0) / (uSharp * uSharp) - float(x * x + y * y) * 0.18);
        mix0 += o0 * w0;
        all0 += w0;
      }
    }
    fragColor = vec4(mix0 / all0, 1.0);
    return;
  }
  if (uSharp > 0.0) {
    vec2 q = floor(p + 0.5);
    vec3 e = px(q);
    vec3 b = px(q + vec2(0.0, -1.0));
    vec3 d = px(q + vec2(-1.0, 0.0));
    vec3 f = px(q + vec2(1.0, 0.0));
    vec3 h = px(q + vec2(0.0, 1.0));
    vec3 lo = min(min(b, d), min(f, h));
    vec3 hi = max(max(b, d), max(f, h));
    vec3 hitMin = lo / max(4.0 * hi, vec3(1e-4));
    vec3 hitMax = (1.0 - hi) / min(4.0 * lo - 4.0, vec3(-1e-4));
    vec3 k = max(-hitMin, hitMax);
    // Flat colour stays flat: only real edges get crisper.
    vec3 span = hi - lo;
    float real = smoothstep(0.05, 0.22, max(span.r, max(span.g, span.b)));
    float lobe = real * max(-0.1875, min(max(k.r, max(k.g, k.b)), 0.0)) * uSharp;
    fragColor = vec4(clamp((lobe * (b + d + f + h) + e) / (4.0 * lobe + 1.0), 0.0, 1.0), 1.0);
    return;
  }
  vec2 o = floor(p);
  vec2 t = p - o;
  vec3 b = px(o + vec2(0.0, -1.0));
  vec3 c = px(o + vec2(1.0, -1.0));
  vec3 e = px(o + vec2(-1.0, 0.0));
  vec3 f = px(o);
  vec3 g = px(o + vec2(1.0, 0.0));
  vec3 h = px(o + vec2(2.0, 0.0));
  vec3 i = px(o + vec2(-1.0, 1.0));
  vec3 j = px(o + vec2(0.0, 1.0));
  vec3 k = px(o + vec2(1.0, 1.0));
  vec3 l = px(o + vec2(2.0, 1.0));
  vec3 n = px(o + vec2(0.0, 2.0));
  vec3 m = px(o + vec2(1.0, 2.0));
  vec3 s = edge((1.0 - t.x) * (1.0 - t.y), lum(b), lum(e), lum(f), lum(g), lum(j));
  s += edge(t.x * (1.0 - t.y), lum(c), lum(f), lum(g), lum(h), lum(k));
  s += edge((1.0 - t.x) * t.y, lum(f), lum(i), lum(j), lum(k), lum(n));
  s += edge(t.x * t.y, lum(g), lum(j), lum(k), lum(l), lum(m));
  float d2 = dot(s.xy, s.xy);
  vec2 dir = d2 < 3e-5 ? vec2(1.0, 0.0) : s.xy / sqrt(d2);
  float len = s.z * 0.5;
  len *= len;
  float stretch = 1.0 / max(abs(dir.x), abs(dir.y));
  vec2 len2 = vec2(1.0 + (stretch - 1.0) * len, 1.0 - 0.5 * len);
  float lob = 0.5 - 0.29 * len;
  float clp = 1.0 / lob;
  vec3 sum = vec3(0.0);
  float all = 0.0;
  float w;
  w = weight(vec2(0.0, -1.0) - t, dir, len2, lob, clp); sum += b * w; all += w;
  w = weight(vec2(1.0, -1.0) - t, dir, len2, lob, clp); sum += c * w; all += w;
  w = weight(vec2(-1.0, 1.0) - t, dir, len2, lob, clp); sum += i * w; all += w;
  w = weight(vec2(0.0, 1.0) - t, dir, len2, lob, clp); sum += j * w; all += w;
  w = weight(vec2(0.0, 0.0) - t, dir, len2, lob, clp); sum += f * w; all += w;
  w = weight(vec2(-1.0, 0.0) - t, dir, len2, lob, clp); sum += e * w; all += w;
  w = weight(vec2(1.0, 1.0) - t, dir, len2, lob, clp); sum += k * w; all += w;
  w = weight(vec2(2.0, 1.0) - t, dir, len2, lob, clp); sum += l * w; all += w;
  w = weight(vec2(2.0, 0.0) - t, dir, len2, lob, clp); sum += h * w; all += w;
  w = weight(vec2(1.0, 0.0) - t, dir, len2, lob, clp); sum += g * w; all += w;
  w = weight(vec2(1.0, 2.0) - t, dir, len2, lob, clp); sum += m * w; all += w;
  w = weight(vec2(0.0, 2.0) - t, dir, len2, lob, clp); sum += n * w; all += w;
  vec3 lo = min(min(f, g), min(j, k));
  vec3 hi = max(max(f, g), max(j, k));
  fragColor = vec4(clamp(sum / all, lo, hi), 1.0);
}
