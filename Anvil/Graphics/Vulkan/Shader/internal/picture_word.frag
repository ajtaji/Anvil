#version 450
// A blit or a resolve of whole numbers, and of depth and stencil as the numbers they are kept as.
layout(constant_id = 0) const uint KIND = 2u;     // as in picture_float.frag
layout(constant_id = 1) const uint SMOOTH = 0u;
layout(push_constant) uniform P { layout(offset = 32) vec2 from; vec2 step; vec2 size; vec2 held; float slice; float last; vec2 corner; uvec2 most; } p;
layout(binding = 0) uniform usampler1DArray rows;
layout(binding = 1) uniform usampler2DArray picture;
layout(binding = 2) uniform usampler2DMS samples;
layout(location = 0) out uvec4 o;

void main() {
  vec2 at = p.from + (gl_FragCoord.xy - p.corner) * p.step;
  ivec2 i = ivec2(clamp(floor(at), vec2(0.0), p.size - 1.0)); int layer = int(clamp(floor(p.slice), 0.0, p.last));
  if (KIND == 4u) o = texelFetch(samples, i, 0);
  else if (KIND == 1u) o = texelFetch(rows, ivec2(i.x, layer), 0);
  else o = texelFetch(picture, ivec3(i, layer), 0);
  o = min(o, p.most.xxxy);                        // the largest numbers of the target, where the tile buffer has more bits
}
