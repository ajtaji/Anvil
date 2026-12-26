// SPDX-License-Identifier: MIT
// The curved shapes of the Neon Arcade Display Engine's Flutter-style kit, from the distance to
// their edge: GlUIFlutter.pbi's fragment shader, OpenGL's GLSL 1.40 translated to Vulkan's.
//
// There one program asks for the kind of every shape. Here every kind is a program of its own, made
// from this one by its constants: 16 pixels run together, and where they may differ all of them go
// through every kind's code. nvsWhat in neon_vk_shapes.pbi finds the number for a shape.
#version 450
layout(location = 0) in vec4 vPlace;
layout(location = 1) flat in vec4 vRadii;
layout(location = 2) flat in vec4 vColorA;
layout(location = 3) flat in vec4 vColorB;
layout(location = 4) flat in vec4 vExtra;
layout(location = 5) flat in vec4 vClip;
layout(location = 6) flat in vec4 vShape;
layout(location = 0) out vec4 oColor;
layout(constant_id = 0) const int WHAT = 0;
layout(constant_id = 1) const int CLIPPED = 0;
const int FILL = 0, BORDER = 1, GRADIENT = 2, SHADOW = 3, DISC = 4, RING = 5, ARC = 6, RIPPLE = 7, LINE = 8, HSV = 9,
          SHIMMER = 10, SLICE = 11, AREA = 12, BOX = 13;

float roundBox(vec2 p, vec2 b, vec4 r) {
  vec2 side = (p.x > 0.0) ? r.xy : r.zw;
  float radius = (p.y > 0.0) ? side.y : side.x;
  vec2 q = abs(p) - b + vec2(radius);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}
// How much of a pixel is inside, for a distance that is negative there.
float inside(float d) { float aa = max(fwidth(d), 0.5); return 1.0 - smoothstep(-aa, aa, d); }
vec3 fromHsv(vec3 c) {
  vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
  return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void main() {
  vec2 p = vPlace.xy, half_ = vShape.xy;
  float clipped = 1.0;
  if (CLIPPED != 0) {
    clipped = inside(roundBox(vPlace.zw - (vClip.xy + vClip.zw * 0.5), vClip.zw * 0.5, vec4(vShape.z)));
    if (clipped <= 0.001) discard;
  }
  vec4 color = vColorA;
  if (WHAT == BOX) {
  } else if (WHAT == FILL) {
    color.a *= inside(roundBox(p, half_, vRadii));
  } else if (WHAT == BORDER) {
    float d = roundBox(p, half_, vRadii), aa = max(fwidth(d), 0.5);
    color.a *= (1.0 - smoothstep(-aa, aa, d)) * smoothstep(-aa, aa, d + vExtra.x);
  } else if (WHAT == GRADIENT) {
    float t = (vExtra.y > 0.5) ? (p.x + half_.x) / max(half_.x * 2.0, 0.001) : (p.y + half_.y) / max(half_.y * 2.0, 0.001);
    color = mix(vColorA, vColorB, clamp(t, 0.0, 1.0)); color.a *= inside(roundBox(p, half_, vRadii));
  } else if (WHAT == SHADOW) {
    float blur = max(vExtra.x, 1.0), x = max(roundBox(p, half_, vRadii) + blur * 0.35, 0.0) / blur;
    color.a *= exp(-x * x * 1.8) * (1.0 - smoothstep(1.8, 2.25, x));
  } else if (WHAT == DISC) {
    color.a *= inside(length(p) - half_.x);
  } else if (WHAT == RING) {
    color.a *= inside(abs(length(p) - (half_.x - vExtra.x * 0.5)) - vExtra.x * 0.5);
  } else if (WHAT == ARC) {
    float thick = vExtra.x, sweep = vExtra.z, middle = half_.x - thick * 0.5;
    float turn = vExtra.y + sweep * 0.5, c = cos(turn), s = sin(turn);
    vec2 q = vec2(c * p.x + s * p.y, abs(c * p.y - s * p.x)), end = vec2(cos(sweep * 0.5), sin(sweep * 0.5));
    color.a *= inside(((end.y * q.x < end.x * q.y) ? length(q - end * middle) : abs(length(q) - middle)) - thick * 0.5);
  } else if (WHAT == RIPPLE) {
    float soft = max(vExtra.w, 2.0), d = length(p - vExtra.xy) - vExtra.z;
    color.a *= inside(roundBox(p, half_, vRadii)) * (1.0 - smoothstep(-soft, soft, d));
  } else if (WHAT == LINE) {
    vec2 pa = p - vColorB.xy, ba = vColorB.zw - vColorB.xy;
    color.a *= inside(length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0)) - vExtra.x);
  } else if (WHAT == SLICE) {
    float c = cos(vExtra.y), s = sin(vExtra.y), len = length(p), d = max(len - half_.x, vExtra.x - len);
    vec2 q = vec2(c * p.x + s * p.y, abs(c * p.y - s * p.x));
    if (vExtra.z < 3.1415) d = max(d, q.y * cos(vExtra.z) - q.x * sin(vExtra.z) + vExtra.w);
    color.a *= inside(d);
  } else if (WHAT == AREA) {
    float edge = mix(vExtra.x, vExtra.y, clamp((p.x / max(half_.x, 0.001) + 1.0) * 0.5, 0.0, 1.0));
    color.a *= inside(max(min(edge, vExtra.z) - p.y, p.y - max(edge, vExtra.z)));
  } else {
    vec2 uv = (p + half_) / max(half_ * 2.0, vec2(0.001));
    float cover = inside(roundBox(p, half_, vRadii));
    if (WHAT == HSV) {
      uv = clamp(uv, 0.0, 1.0);
      if (vExtra.y < 0.5) color = vec4(fromHsv(vec3(vExtra.x, uv.x, 1.0 - uv.y)), cover);
      else if (vExtra.y < 1.5) color = vec4(fromHsv(vec3(uv.x, 1.0, 1.0)), cover);
      else {
        vec2 cell = floor((p + half_) / 6.0);
        color = vec4(mix(mix(vec3(0.32), vec3(0.55), mod(cell.x + cell.y, 2.0)), vColorA.rgb, uv.x), cover);
      }
    } else {
      float x = (uv.x * 0.85 + uv.y * 0.25 - vExtra.x) / 0.18;
      color = mix(vColorA, vColorB, exp(-x * x)); color.a *= cover;
    }
  }
  oColor = vec4(color.rgb, color.a * clipped);
}
