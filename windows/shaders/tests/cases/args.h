// Arguments of all GPU/CPU comparison kernels: 0 random float4 (4 per thread), 1 results (4 float4 per thread),
// 2 a block of moderate random floats to stand in for scene constants, 3 random bytes.
#pragma once
#define ARGS const device float4 *in [[buffer(0)]], device float4 *out [[buffer(1)]], constant float4 *scene [[buffer(2)]], \
  device uchar *bytes [[buffer(3)]], uint id [[thread_position_in_grid]]
#define A in[id * 4]
#define B in[id * 4 + 1]
#define C in[id * 4 + 2]
#define D in[id * 4 + 3]
#define OUT(k) out[id * 4 + k]
