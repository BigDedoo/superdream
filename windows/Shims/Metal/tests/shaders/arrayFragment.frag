layout(set = 0, binding = 32) uniform texture2DArray picture;
layout(set = 0, binding = 33) uniform textureCube sky;
layout(set = 0, binding = 34) uniform itexture2D whole;
layout(set = 0, binding = 96) uniform sampler smoothly;
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;
void main() {
  if (uv.y < .5) result = texture(sampler2DArray(picture, smoothly), vec3(uv * 2, floor(uv.x * 3)));
  else if (uv.x < .5) { vec2 a = uv * 2 - vec2(0, 1); result = texture(samplerCube(sky, smoothly), vec3(a.x < .33 ? 1 : -1, a.y < .5 ? .2 : -.2, a.x > .66 ? 3 : 0)); }
  else result = vec4(texelFetch(whole, ivec2(0), 0).xy / vec2(-100, 100), 0, 1);
}
