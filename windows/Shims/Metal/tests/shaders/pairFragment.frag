layout(buffer_reference, scalar) buffer Marks { uint v[]; };
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 one;
layout(location = 1) out vec4 two;
void main() { atomicAdd(Marks(F(1)).v[uint(gl_FragCoord.y)], 1); one = vec4(uv, 0, 1); two = vec4(0, 4, uv.x, 1); }
