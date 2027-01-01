// Comes before the game files under test; args.h comes after them.
#pragma once
#include <metal_stdlib>
using namespace metal;
#ifdef TAME
// Hashes of the form fract(sin(x)*43758) magnify the last bit of sin(), which no two processors share.
// Both sides use this gentle replacement, so that everything around the hash can be compared exactly.
static inline float tame(float x) { return x * .0000317f; }
static inline float2 tame(float2 x) { return x * .0000317f; }
static inline float3 tame(float3 x) { return x * .0000317f; }
static inline float4 tame(float4 x) { return x * .0000317f; }
#define sin(x) tame(x)
#endif
