#define TAME
#include "common.h"
namespace control_ {
#include "ControlSurface.metal"
}
namespace flight {
#include "Flight.metal"
}
namespace air {
#include "MoveAtmosphere.metal"
}
#undef sin
#include "args.h"
kernel void randoms(ARGS) {
  uint seed = id * 1973u + 17u;
  float x = control_::control::random(seed), y = control_::control::random(seed), z = control_::control::random(seed);
  OUT(0) = float4(x, y, z, float(seed >> 8));
  OUT(1) = float4(control_::control::hex(id * 7919u), control_::control::noise(A.xy * 9.f));
  OUT(2) = float4(control_::control::pill(A.xy, .3f), control_::control::box(B.xy, float2(.5f, .2f), .1f), control_::control::rolled(A.x, A.y, .2f), control_::control::cut(A.x, B.x, .1f));
  OUT(3) = float4(control_::control::cosine(normalize(A.xyz), fract(B.xy)), control_::control::shade(abs(A.x), .3f));
}
kernel void landscape(ARGS) {
  float2 x = A.xy * 60.f;
  OUT(0) = float4(flight::flTown(x), flight::flWorld(x));
  OUT(1) = float4(flight::flPlot(x), flight::flLot(x), flight::flHash(x));
  OUT(2) = float4(flight::flOak(x), flight::flGrid(id, 40));
  OUT(3) = float4(flight::flAir(normalize(A.xyz), normalize(B.xyz)), flight::flWeatherNoise(C.xyz, 8));
}
kernel void weather(ARGS) {
  OUT(0) = air::atmosphere::octave(abs(A.xyz) * 6.f, 8)   /* negative floats have no defined uint */;
  OUT(1) = air::atmosphere::random(uint3(id, id / 7u, 3), 15);
  OUT(2) = float4(air::atmosphere::planeSpace(A.xyz, B.x), air::atmosphere::bell(.1f, .3f, .8f, abs(A.x)));
  OUT(3) = float4(air::atmosphere::rotate(A.xy, B.x), air::atmosphere::largest(A.xyz), air::atmosphere::smallest(B.xyz));
}
