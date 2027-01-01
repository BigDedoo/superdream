layout(location = 0) in vec2 uv;
layout(location = 0, index = 0) out vec4 light;
layout(location = 0, index = 1) out vec4 cover;
void main() { light = vec4(0, 0, .5, 1); cover = vec4(uv.x < .5 ? 1 : 0, uv.y < .5 ? 1 : 0, 1, 1); }
