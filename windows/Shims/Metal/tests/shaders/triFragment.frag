layout(constant_id = 0) const bool inverted = false;
layout(constant_id = 3) const uint shift = 0;
layout(constant_id = 4) const float gain = 1;
layout(buffer_reference, scalar) readonly buffer Tint { vec4 v; };
layout(location = 0) in vec3 color;
layout(location = 0) out vec4 result;
void main() {
  vec3 c = color * Tint(F(0)).v.rgb * gain;
  if (inverted) c = 1 - c;
  for (uint i = 0; i < shift; i++) c = c.gbr;
  result = vec4(c, Tint(F(0)).v.a);
}
