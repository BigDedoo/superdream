#define TAME
#include "common.h"
// Whole entry points of the game, called as functions: hundreds of lines of scene code per result.
namespace evolution {
#include "Evolution.metal"
}
namespace legend {
#include "Legend.metal"
}
// Surf takes the sine of angles too, which must stay real: only its hash, sin(n*127.1+3.7), is tamed.
#undef sin
static inline float tameHash(float x) { return fabs(x) > 6.3f || x == 3.7f ? tame(x) : metal::sin(x); }
#define sin(x) tameHash(x)
namespace surf {
#include "Surf.metal"
}
#undef sin
#include "args.h"
#define SCENE(T) const device float4 *in [[buffer(0)]], device float4 *out [[buffer(1)]], constant T &s [[buffer(2)]], \
  device uchar *bytes [[buffer(3)]], uint id [[thread_position_in_grid]]
constant uint2 crownGrid = uint2(40, 20);   // not in a buffer: passed by value to a `constant T&` parameter
kernel void evolutionGrass(SCENE(evolution::Frame)) {
  OUT(0) = float4(evolution::hash(A.xy * 99.f), evolution::noise(A.zw * 20.f), evolution::fbm(B.xy * 5.f), evolution::hill(C.xy * 8.f, s));
  OUT(1) = float4(evolution::sunlight(s), evolution::budProfile(abs(A.x)));
  OUT(2) = float4(evolution::sky(normalize(A.xyz), s, true), evolution::breadth(int(id % 10u), abs(fract(A.y))));
  OUT(3) = float4(evolution::fold(A.xyz, s), evolution::billow(A.xy * 3.f, B.xy));
}
kernel void evolutionBud(SCENE(evolution::Frame)) {
  float taper = 0;
  OUT(0) = float4(evolution::current(id % 300u, abs(fract(A.x)), s, taper), taper);
  OUT(1) = float4(evolution::budAt(abs(fract(A.x)), A.y * 3.f, s), evolution::wall(s));
  OUT(2) = float4(evolution::haze(abs(A.xyz), B.xyz * 9.f, s), 0);
  OUT(3) = float4(evolution::lamp(A.xyz, s), evolution::shove(C.xy, s).x);
}
kernel void legendWaves(SCENE(legend::Legend)) {
  float2 slope = 0; float lift = 0;
  float h = legend::seaHeight(A.xy * 9.f, s, slope, lift);
  OUT(0) = float4(h, slope, lift);
  OUT(1) = float4(legend::legendSky(normalize(B.xyz), s), legend::lgHash(C.xy * 50.f));
  OUT(2) = float4(legend::legendLit(abs(A.xyz), B.xyz * 5.f, normalize(C.xyz), s, .4f, .3f), legend::lgWrap(A.xy * 7.f, 5, 2.f));
  OUT(3) = float4(legend::legendFog(abs(A.xyz), B.xyz * 20.f, s), legend::lgNoise3(D.xyz * 6.f, 4, 1.f));
}
kernel void surfing(SCENE(surf::Surf)) {
  surf::SurfOut o = surf::surfCrown(id % 800u, id & 1u, s, crownGrid);
  OUT(0) = o.clip; OUT(1) = float4(o.p, o.a.y); OUT(2) = float4(o.n, o.b.z);
  OUT(3) = float4(surf::wrapLace(A.xy * 4.f, 3, 1.f), surf::worldAt(B.xy, .5f, s));
}
