// SPDX-License-Identifier: MIT
// One shape an instance: a quad that covers it, and what the fragment shader has to know about it.
// The Neon Arcade Display Engine's vertex shader (GlUIFlutter.pbi), with the numbers it gets as
// uniforms coming with the instance instead, so that one draw makes a whole list of shapes.
#version 450
layout(location = 0) in vec4 aRect;      // left, top, width, height on the canvas
layout(location = 1) in vec4 aLocal;     // the shape's own coordinates at the left, top, right and bottom
layout(location = 2) in vec4 aRadii;     // of the corners: top right, bottom right, top left, bottom left
layout(location = 3) in vec4 aColorA;
layout(location = 4) in vec4 aColorB;
layout(location = 5) in vec4 aExtra;
layout(location = 6) in vec4 aClip;      // left, top, width, height of the rounded clip
layout(location = 7) in vec4 aShape;     // half the shape's width and height, the clip's radius (< 0: no clip), the kind
layout(push_constant) uniform Place { vec4 toX; vec4 toY; } place;      // canvas to clip space, the panel's rotation in it
layout(location = 0) out vec4 vPlace;                                   // the shape's own coordinates, and the canvas's
layout(location = 1) flat out vec4 vRadii;
layout(location = 2) flat out vec4 vColorA;
layout(location = 3) flat out vec4 vColorB;
layout(location = 4) flat out vec4 vExtra;
layout(location = 5) flat out vec4 vClip;
layout(location = 6) flat out vec4 vShape;
void main() {
  vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
  vec3 at = vec3(aRect.xy + aRect.zw * corner, 1.0);
  gl_Position = vec4(dot(at, place.toX.xyz), dot(at, place.toY.xyz), 0.0, 1.0);
  vPlace = vec4(mix(aLocal.xy, aLocal.zw, corner), at.xy);
  vRadii = aRadii; vColorA = aColorA; vColorB = aColorB; vExtra = aExtra; vClip = aClip; vShape = aShape;
}
