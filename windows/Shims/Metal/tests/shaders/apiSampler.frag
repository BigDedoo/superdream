layout(set = 0, binding = 33) uniform texture2D picture;
layout(set = 0, binding = 97) uniform sampler given;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { result = texture(sampler2D(picture, given), uv * 3 - 1); }
