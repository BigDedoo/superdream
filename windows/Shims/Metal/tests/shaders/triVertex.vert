// struct Vertex { packed_float3 at; packed_float3 color; } buffer 0. float4 place (x, y, scale, z) buffer 1
struct Vertex { float at[3]; float color[3]; };
layout(buffer_reference, scalar) readonly buffer Vertices { Vertex v[]; };
layout(buffer_reference, scalar) readonly buffer Place { vec4 v[]; };
layout(location = 0) out vec3 color;
void main() {
  Vertex v = Vertices(V(0)).v[gl_VertexIndex];
  vec4 p = Place(V(1)).v[gl_InstanceIndex];
  gl_Position = vec4(vec2(v.at[0], v.at[1]) * p.z + p.xy, v.at[2] + p.w, 1);
  color = vec3(v.color[0], v.color[1], v.color[2]);
}
