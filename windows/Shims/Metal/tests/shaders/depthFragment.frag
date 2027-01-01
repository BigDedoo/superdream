layout(set = 0, binding = 32) uniform texture2D depth;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { result = vec4(texelFetch(depth, ivec2(gl_FragCoord.xy), 0).rrr, 1); }
