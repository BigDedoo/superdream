struct Vertex { float at[3]; float normal[3]; };
layout(buffer_reference, scalar) readonly buffer Vertices { Vertex v[]; };
layout(buffer_reference, scalar) readonly buffer Frame { vec4 v[16]; };
layout(buffer_reference, scalar) readonly buffer Draw { vec4 v[5]; };
layout(location = 0) out vec3 normal;
layout(location = 1) out vec2 uv;
void main() {
  Vertex a = Vertices(V(0)).v[gl_VertexIndex], b = Vertices(V(1)).v[gl_VertexIndex];
  Frame f = Frame(V(2));
  Draw d = Draw(V(3));
  vec3 p = mix(vec3(a.at[0], a.at[1], a.at[2]), vec3(b.at[0], b.at[1], b.at[2]), f.v[0].x) * d.v[0].w + d.v[0].xyz;
  gl_Position = vec4(p.xy, p.z * .5 + .5, 1);
  normal = vec3(a.normal[0], a.normal[1], a.normal[2]);
  uv = p.xy;
}
