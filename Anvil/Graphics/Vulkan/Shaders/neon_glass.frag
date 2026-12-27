// SPDX-License-Identifier: MIT
// What the engine's Flutter-style kit draws with a picture: glass that blurs what is behind it, a round
// picture, and the passes the blur is made of. The vertex shader is neon_shapes.vert, so the numbers are a
// shape's; what they mean here is said at each kind. Every kind is a program of its own, made by WHAT.
//
// THE BLUR is a bell curve, across and then down, 17 texels wide in 9 reads: between two texels the texture
// unit gives their weighted mean, so one read stands for two. The Neon Arcade Display Engine's OpenGL shader
// blurs with 13 reads of the full picture in one go; neon_vk_glass.pbi makes the curve as wide as that one.
#version 450
layout(location = 0) in vec4 vPlace;           // the shape's own coordinates, and the canvas's
layout(location = 1) flat in vec4 vRadii;
layout(location = 2) flat in vec4 vColorA;
layout(location = 3) flat in vec4 vColorB;
layout(location = 4) flat in vec4 vExtra;
layout(location = 5) flat in vec4 vClip;
layout(location = 6) flat in vec4 vShape;
layout(location = 0) out vec4 oColor;
layout(set = 0, binding = 0) uniform sampler2D uPicture;
layout(constant_id = 0) const int WHAT = 0;
layout(constant_id = 1) const int CLIPPED = 0;
const int BLUR = 0, HALVE = 1, GLASS = 2, INSIDE = 3, ROUND = 4;

float roundBox(vec2 p, vec2 b, vec4 r) {
  vec2 side = (p.x > 0.0) ? r.xy : r.zw;
  float radius = (p.y > 0.0) ? side.y : side.x;
  vec2 q = abs(p) - b + vec2(radius);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
}
float inside(float d) { float aa = max(fwidth(d), 0.5); return 1.0 - smoothstep(-aa, aa, d); }

// Two texels on either side, `far` steps out. Nothing beyond vClip is read: that is the edge of what was drawn.
vec3 both(vec2 at, float far) {
  vec2 off = vExtra.yz * far;
  return texture(uPicture, clamp(at + off, vClip.xy, vClip.zw)).rgb + texture(uPicture, clamp(at - off, vClip.xy, vClip.zw)).rgb;
}

void main() {
  if (WHAT == BLUR) {
    // own coordinates: the place in the picture. Extra: the middle's weight, a step. A: how far out, B: how much
    vec2 at = vPlace.xy;
    vec3 sum = texture(uPicture, at).rgb * vExtra.x;
    sum += both(at, vColorA.x) * vColorB.x;
    sum += both(at, vColorA.y) * vColorB.y;
    sum += both(at, vColorA.z) * vColorB.z;
    sum += both(at, vColorA.w) * vColorB.w;
    oColor = vec4(sum, 1.0);
    return;
  }
  if (WHAT == HALVE) {                         // the mean of four texels: the place is where they meet
    oColor = vec4(texture(uPicture, clamp(vPlace.xy, vClip.xy, vClip.zw)).rgb, 1.0);
    return;
  }
  float clipped = 1.0;
  if (CLIPPED != 0) {
    clipped = inside(roundBox(vPlace.zw - (vClip.xy + vClip.zw * 0.5), vClip.zw * 0.5, vec4(vShape.z)));
    if (clipped <= 0.001) discard;
  }
  if (WHAT == ROUND) {
    vec2 half_ = vShape.xy;
    vec4 color = texture(uPicture, clamp((vPlace.xy + half_) / max(half_ * 2.0, vec2(0.001)), 0.0, 1.0)) * vColorA;
    oColor = vec4(color.rgb, color.a * inside(length(vPlace.xy) - half_.x) * clipped);
    return;
  }
  // Glass. Extra: from the canvas to the place in the picture. B: how far it may be read. A: the tint, and how much of it
  vec3 behind = texture(uPicture, clamp(vPlace.zw * vExtra.xy + vExtra.zw, vColorB.xy, vColorB.zw)).rgb;
  float cover = (WHAT == GLASS) ? inside(roundBox(vPlace.xy, vShape.xy, vRadii)) : 1.0;
  oColor = vec4(mix(behind, vColorA.rgb, vColorA.a), cover * clipped);
}
