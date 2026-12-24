#version 450
// A blit or a resolve: one texel of the target out of an image of fractions or floats.
layout(constant_id = 0) const uint KIND = 2u;     // 1 rows of texels, 2 pictures, 4 pictures with four samples a pixel
layout(constant_id = 1) const uint SMOOTH = 0u;   // 1 between the texels, 0 the nearest one
// The source place of the target's corner, source texels a target texel; the source's size and what its memory holds;
// its slice or layer and the last one there is; the target's corner.
layout(push_constant) uniform P { layout(offset = 32) vec2 from; vec2 step; vec2 size; vec2 held; float slice; float last; vec2 corner; } p;
layout(binding = 0) uniform sampler1DArray rows;
layout(binding = 1) uniform sampler2DArray picture;
layout(binding = 2) uniform sampler2DMS samples;
layout(location = 0) out vec4 o;

vec4 soft(vec2 at, float layer) {
  at = clamp(at, vec2(0.5), p.size - 0.5) / p.held;
  return KIND == 1u ? textureLod(rows, vec2(at.x, layer), 0.0) : textureLod(picture, vec3(at, layer), 0.0);
}

void main() {
  vec2 at = p.from + (gl_FragCoord.xy - p.corner) * p.step;
  if (KIND == 4u) {
    ivec2 i = ivec2(at);
    o = (texelFetch(samples, i, 0) + texelFetch(samples, i, 1) + texelFetch(samples, i, 2) + texelFetch(samples, i, 3)) * 0.25;
  } else if (SMOOTH == 1u) {
    float z = clamp(p.slice - 0.5, 0.0, p.last), below = floor(z);
    o = mix(soft(at, below), soft(at, min(below + 1.0, p.last)), z - below);
  } else {
    ivec2 i = ivec2(clamp(floor(at), vec2(0.0), p.size - 1.0)); int layer = int(clamp(floor(p.slice), 0.0, p.last));
    if (KIND == 1u) o = texelFetch(rows, ivec2(i.x, layer), 0); else o = texelFetch(picture, ivec3(i, layer), 0);
  }
}
