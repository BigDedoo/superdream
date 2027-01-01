layout(set = 0, binding = 32) uniform texture2D picture;
layout(set = 0, binding = 96) uniform sampler smoothly;
layout(buffer_reference, scalar) readonly buffer Scale { vec4 v; };
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { vec4 s = Scale(F(0)).v; result = s.w < 0 ? texture(sampler2D(picture, smoothly), uv * s.xy) : textureLod(sampler2D(picture, smoothly), uv * s.xy, s.w); }
