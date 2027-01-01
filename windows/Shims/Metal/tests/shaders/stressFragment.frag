layout(buffer_reference, scalar) readonly buffer Frame { vec4 v[16]; };
layout(buffer_reference, scalar) readonly buffer Draw { vec4 v[5]; };
layout(set = 0, binding = 32) uniform texture2D picture;
layout(set = 0, binding = 33) uniform texture2D depth;
layout(set = 0, binding = 96) uniform sampler smoothly;
layout(set = 0, binding = 97) uniform samplerShadow compare;
layout(location = 0) in vec3 normal;
layout(location = 1) in vec2 uv;
layout(location = 0) out vec4 result;
void main() {
  float lit = texture(sampler2DShadow(depth, compare), vec3(uv * .5 + .5, .5));
  result = vec4(texture(sampler2D(picture, smoothly), uv).rgb * Draw(F(3)).v[1].rgb * (max(0, dot(normal, Frame(F(2)).v[1].xyz)) + .3 + .2 * lit), 1);
}
