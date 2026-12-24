#version 450
// The clear color for attachments that take 32-bit numbers as they are.
layout(push_constant) uniform P { uvec4 color; } p;
layout(location = 0) out uvec4 o;
void main() { o = p.color; }
