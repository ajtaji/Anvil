#version 450
// A rectangle over the whole target at one depth, as a strip of four vertices.
layout(push_constant) uniform P { vec4 color; float depth; } p;
void main() { gl_Position = vec4(vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 2.0 - 1.0, p.depth, 1.0); }
