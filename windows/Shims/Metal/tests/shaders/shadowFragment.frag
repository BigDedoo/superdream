layout(set = 0, binding = 32) uniform texture2D depth;
layout(set = 0, binding = 96) uniform samplerShadow compare;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { float lit = texture(sampler2DShadow(depth, compare), vec3(uv, .5)); result = vec4(vec3(lit), 1); }
