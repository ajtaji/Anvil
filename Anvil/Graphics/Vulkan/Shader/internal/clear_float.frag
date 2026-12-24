#version 450
// The clear color for attachments the tile buffer keeps as fractions or half floats.
layout(push_constant) uniform P { vec4 color; } p;
layout(location = 0) out vec4 o;
void main() { o = p.color; }
