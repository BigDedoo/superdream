#include <metal_stdlib>
using namespace metal;
// Conventions that only exist while rasterizing: orientation, derivatives, facing, interpolation by name.
struct FromVertex { float2 uv; float4 at [[position]]; half3 tint; int kind [[flat]]; uint corner [[flat]]; };
struct IntoFragment { float4 pixel [[position]]; uint corner [[flat]]; half3 tint; float2 uv; };   // another struct, other order, a subset
struct Two { float4 a [[color(0)]]; float4 b [[color(1)]]; };
vertex FromVertex rasterVertex(uint id [[vertex_id]], constant float4 *points [[buffer(2)]]) {
  FromVertex o;
  o.at = float4(points[id].xy, .25f, 1);
  o.uv = points[id].zw;
  o.tint = half3(.25h, .5h, .75h);
  o.kind = -3; o.corner = id + 7;
  return o;
}
fragment Two rasterFragment(IntoFragment in [[stage_in]], bool front [[front_facing]]) {
  Two o;
  o.a = float4(in.pixel.xy, dfdx(in.pixel.x), dfdy(in.pixel.y));
  o.b = float4(in.uv, in.tint.z + in.corner, front);
  if (in.pixel.x < 1.f) discard_fragment();
  return o;
}
