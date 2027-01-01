#define TAME
#include "common.h"
#include "Meadow.h"
#include "MeadowNature.h"
#include "Wind.h"
#include "Waterfall.h"
#include "AshField.h"
#include "GroveTransform.metal"
#undef groveSoil
#undef sin
#include "args.h"
// Mesh unpacking, noise, wind, terrain folds and the pop-up transformation, straight from the game's headers.
#define MESH const device float4 *in [[buffer(0)]], device float4 *out [[buffer(1)]], constant float4 *scene [[buffer(2)]], \
  const device geometry::Vertex *mesh [[buffer(3)]], uint id [[thread_position_in_grid]]
struct Blob { geometry::Draw draw; float4x4 palette[4]; meadow::Frame frame; Air air; Transform warp; TransformPiece pieces[3]; };
#define SCENE const device float4 *in [[buffer(0)]], device float4 *out [[buffer(1)]], constant Blob &s [[buffer(2)]], \
  const device geometry::Vertex *mesh [[buffer(3)]], uint id [[thread_position_in_grid]]
kernel void unpacking(MESH) {
  geometry::Vertex v = mesh[id];
  OUT(0) = float4(geometry::position(v), v.base);
  OUT(1) = float4(geometry::normal(v), v.wind);
  OUT(2) = float4(float3(geometry::color(v)), v.tree);
  float3 p = A.xyz, n = B.xyz;
  geometry::blend(p, n, v, .3f);
  OUT(3) = float4(p, n.z);
}
kernel void posing(SCENE) {
  float3 p = A.xyz, n = B.xyz;
  geometry::Skin bind = {uchar4(id & 3u, (id >> 1) & 3u, 2, 0), uchar4(100, 90, 50, 16)};
  geometry::deform(p, n, bind, s.palette);
  OUT(0) = float4(p, n.x);
  geometry::place(p, n, s.draw);
  OUT(1) = float4(p, n.y);
  OUT(2) = float4(geometry::uv(mesh[id], s.draw), 0, 0);
  OUT(3) = float4(meadow::canopyGap(A.xyz, s.frame.eye.xyz + float3(0, 3, 0), s.frame.player.xy, s.frame.contacts[3]), meadow::farAir(B.xyz, A.xyz * 40.f, s.frame));
}
kernel void noises(SCENE) {
  OUT(0) = float4(softNoise(A.xy * 9.f), windNoise(A.zw * 30.f, 61), outdoors::bump(B.x), windLattice(int(A.x * 50), int(A.y * 50), 62));
  OUT(1) = float4(windCloud(A.xy * 20.f, s.air, in), cloudValue(B.xy * 30.f, 61, in), meadow::grade(abs(A.xyz)).xy);
  OUT(2) = float4(meadow::rimNoise(A.xy * 4.f), value(B.xy * 5.f), crownLuck(C.xyz), veil(D.xy * 90.f, A.x));
  OUT(3) = float4(stones(A.xy, id & 1u), crownKeep(abs(A.x) * 20.f, .9f));
}
kernel void folding(SCENE) {
  float4 bank = float4(0, 2, -4, 6);
  float3 p = A.xyz * 3.f, n = normalize(B.xyz + float3(0, 3, 0));
  waterfallFold(p, n, bank);
  OUT(0) = float4(p, n.x);
  OUT(1) = float4(waterfallLight(abs(C.xyz), p, n, bank, float4(.3f, .2f, 1.7f, .6f), id & 1u, .8f), n.z);
  geometry::Vertex a = mesh[id];
  p = A.xyz;
  ashBlade(mesh, id, a, p, float4(3, .4f, 0, 0), float4(21845, 1234, .3f, .9f));
  OUT(2) = float4(p, a.wind);
  OUT(3) = float4(a.r, a.g, a.b, 0);
}
kernel void popping(SCENE) {
  float3 p = A.xyz * 2.f, n = normalize(B.xyz), cart = transformCart(p, s.warp);
  OUT(0) = float4(cart, transformSpread(A.xy * 200.f, s.warp));
  transformPop(p, n, cart, s.pieces[id % 3u], s.warp);
  OUT(1) = float4(p, cart.x);
  transformTurn(p, n, A.xy, s.pieces[1]);
  OUT(2) = float4(p, n.z);
  OUT(3) = float4(transformWhole(abs(A.x) * 9.f), transformDepth(B.x), transformFold(B.y), transformSink(s.warp));
}
