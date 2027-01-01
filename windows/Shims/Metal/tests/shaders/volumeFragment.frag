layout(set = 0, binding = 32) uniform texture3D volume;
layout(set = 0, binding = 96) uniform sampler smoothly;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() { vec2 cell = uv * 4; float z = (floor(cell.x) + 4 * floor(cell.y) + .5) / 16; result = vec4(texture(sampler3D(volume, smoothly), vec3(fract(cell), z)).rgb, 1); }
