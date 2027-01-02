// ASTC pictures (LDR, 2D blocks) to RGBA8, after the Khronos data format specification.
#include "core.h"
#include <algorithm>

namespace mvk {
namespace {
struct Bits {
  uint64_t low, high;
  uint32_t get(int at, int count) const {
    if (!count) return 0;
    uint64_t v = at >= 64 ? high >> (at - 64) : at ? low >> at | high << (64 - at) : low;
    return uint32_t(v & ((1ull << count) - 1));
  }
};
uint64_t reversed(uint64_t v) {
  v = (v >> 1 & 0x5555555555555555) | (v & 0x5555555555555555) << 1;
  v = (v >> 2 & 0x3333333333333333) | (v & 0x3333333333333333) << 2;
  v = (v >> 4 & 0x0f0f0f0f0f0f0f0f) | (v & 0x0f0f0f0f0f0f0f0f) << 4;
  return __builtin_bswap64(v);
}
// A range of integers: a power of two, by three or five if there is a trit or quint.
struct Range { int trit, quint, bits; };
const Range weightRanges[12] = {{0, 0, 1}, {1, 0, 0}, {0, 0, 2}, {0, 1, 0}, {1, 0, 1}, {0, 0, 3}, {0, 1, 1}, {1, 0, 2}, {0, 0, 4}, {0, 1, 2}, {1, 0, 3}, {0, 0, 5}};
const Range colorRanges[17] = {{0, 0, 8}, {1, 0, 6}, {0, 1, 5}, {0, 0, 7}, {1, 0, 5}, {0, 1, 4}, {0, 0, 6}, {1, 0, 4}, {0, 1, 3}, {0, 0, 5}, {1, 0, 3}, {0, 1, 2},
  {0, 0, 4}, {1, 0, 2}, {0, 1, 1}, {0, 0, 3}, {1, 0, 1}};
int length(Range r, int n) { return n * r.bits + (r.trit ? (8 * n + 4) / 5 : 0) + (r.quint ? (7 * n + 2) / 3 : 0); }

struct Value { uint8_t bits, digit; };
void integers(const Bits &b, int at, int end, Range r, int count, Value *out) {
  // Bits past the end of the sequence are zero.
  auto take = [&](int n) { int m = std::clamp(end - at, 0, n); uint32_t v = b.get(at, m); at += n; return v; };
  if (r.trit) {
    for (int i = 0; i < count; i += 5) {
      static const int parts[5] = {2, 2, 1, 2, 1};
      uint32_t T = 0, m[5];
      for (int k = 0, shift = 0; k < 5; k++) { m[k] = take(r.bits); T |= take(parts[k]) << shift; shift += parts[k]; }
      uint32_t C, t[5];
      if ((T >> 2 & 7) == 7) { C = (T >> 5 & 7) << 2 | (T & 3); t[4] = t[3] = 2; }
      else { C = T & 31; if ((T >> 5 & 3) == 3) { t[4] = 2; t[3] = T >> 7 & 1; } else { t[4] = T >> 7 & 1; t[3] = T >> 5 & 3; } }
      if ((C & 3) == 3) { t[2] = 2; t[1] = C >> 4 & 1; t[0] = (C >> 3 & 1) << 1 | ((C >> 2 & 1) & ~(C >> 3 & 1)); }
      else if ((C >> 2 & 3) == 3) { t[2] = 2; t[1] = 2; t[0] = C & 3; }
      else { t[2] = C >> 4 & 1; t[1] = C >> 2 & 3; t[0] = (C >> 1 & 1) << 1 | ((C & 1) & ~(C >> 1 & 1)); }
      for (int k = 0; k < 5 && i + k < count; k++) out[i + k] = {uint8_t(m[k]), uint8_t(t[k])};
    }
  } else if (r.quint) {
    for (int i = 0; i < count; i += 3) {
      static const int parts[3] = {3, 2, 2};
      uint32_t Q = 0, m[3];
      for (int k = 0, shift = 0; k < 3; k++) { m[k] = take(r.bits); Q |= take(parts[k]) << shift; shift += parts[k]; }
      uint32_t C, q[3];
      if ((Q >> 1 & 3) == 3 && !(Q >> 5 & 3)) {
        uint32_t n = ~Q & 1;
        q[2] = (Q & 1) << 2 | ((Q >> 4 & 1) & n) << 1 | ((Q >> 3 & 1) & n);
        q[1] = q[0] = 4;
      } else {
        if ((Q >> 1 & 3) == 3) { q[2] = 4; C = (Q >> 3 & 3) << 3 | (~(Q >> 5) & 3) << 1 | (Q & 1); }
        else { q[2] = Q >> 5 & 3; C = Q & 31; }
        if ((C & 7) == 5) { q[1] = 4; q[0] = C >> 3 & 3; } else { q[1] = C >> 3 & 3; q[0] = C & 7; }
      }
      for (int k = 0; k < 3 && i + k < count; k++) out[i + k] = {uint8_t(m[k]), uint8_t(q[k])};
    }
  } else for (int i = 0; i < count; i++) out[i] = {uint8_t(take(r.bits)), 0};
}
int spread(int v, int from, int to) {
  int out = 0;
  for (int have = 0; have < to; have += from) out |= to - have >= from ? v << (to - have - from) : v >> (from - (to - have));
  return out;
}
int color(Range r, Value v) {
  if (!r.trit && !r.quint) return spread(v.bits, r.bits, 8);
  int a = v.bits & 1, b = v.bits >> 1 & 1, c = v.bits >> 2 & 1, d = v.bits >> 3 & 1, e = v.bits >> 4 & 1, f = v.bits >> 5 & 1, B = 0, C = 0;
  if (r.trit) switch (r.bits) {
    case 1: C = 204; break;
    case 2: C = 93; B = b * 0b100010110; break;
    case 3: C = 44; B = c * 0b100001010 | b * 0b010000101; break;
    case 4: C = 22; B = d * 0b100000100 | c * 0b010000010 | b * 0b001000001; break;
    case 5: C = 11; B = e * 0b100000010 | d * 0b010000001 | c * 0b001000000 | b * 0b000100000; break;
    case 6: C = 5; B = f * 0b100000001 | e * 0b010000000 | d * 0b001000000 | c * 0b000100000 | b * 0b000010000; break;
  } else switch (r.bits) {
    case 1: C = 113; break;
    case 2: C = 54; B = b * 0b100001100; break;
    case 3: C = 26; B = c * 0b100000101 | b * 0b010000010; break;
    case 4: C = 13; B = d * 0b100000010 | c * 0b010000001 | b * 0b001000000; break;
    case 5: C = 6; B = e * 0b100000001 | d * 0b010000000 | c * 0b001000000 | b * 0b000100000; break;
  }
  int A = a ? 0x1ff : 0, T = (v.digit * C + B) ^ A;
  return (A & 0x80) | T >> 2;
}
int weight(Range r, Value v) {
  int w;
  if (!r.trit && !r.quint) w = spread(v.bits, r.bits, 6);
  else if (!r.bits) { static const int threes[] = {0, 32, 63}, fives[] = {0, 16, 32, 47, 63}; w = r.trit ? threes[v.digit] : fives[v.digit]; }
  else {
    int a = v.bits & 1, b = v.bits >> 1 & 1, c = v.bits >> 2 & 1, B = 0, C;
    if (r.trit) { C = r.bits == 1 ? 50 : r.bits == 2 ? 23 : 11; if (r.bits == 2) B = b * 0b1000101; if (r.bits == 3) B = c * 0b1000010 | b * 0b0100001; }
    else { C = r.bits == 1 ? 28 : 13; if (r.bits == 2) B = b * 0b1000010; }
    int A = a ? 0x7f : 0, T = (v.digit * C + B) ^ A;
    w = (A & 0x20) | T >> 2;
  }
  return w > 32 ? w + 1 : w;
}
int partitionOf(uint32_t seed, int x, int y, int count, bool small) {
  if (small) { x <<= 1; y <<= 1; }
  seed += (count - 1) * 1024;
  uint32_t p = seed;
  p ^= p >> 15; p -= p << 17; p += p << 7; p += p << 4; p ^= p >> 5; p += p << 16; p ^= p >> 7; p ^= p >> 3; p ^= p << 6; p ^= p >> 17;
  uint8_t s[8];
  for (int i = 0; i < 8; i++) { s[i] = p >> (4 * i) & 15; s[i] *= s[i]; }
  int one, two;
  if (seed & 1) { one = seed & 2 ? 4 : 5; two = count == 3 ? 6 : 5; } else { one = count == 3 ? 6 : 5; two = seed & 2 ? 4 : 5; }
  for (int i = 0; i < 8; i++) s[i] >>= i & 1 ? two : one;
  int a = (s[0] * x + s[1] * y + (p >> 14)) & 63, b = (s[2] * x + s[3] * y + (p >> 10)) & 63;
  int c = count < 3 ? 0 : (s[4] * x + s[5] * y + (p >> 6)) & 63, d = count < 4 ? 0 : (s[6] * x + s[7] * y + (p >> 2)) & 63;
  return a >= b && a >= c && a >= d ? 0 : b >= c && b >= d ? 1 : c >= d ? 2 : 3;
}
typedef int Color[4];
void contract(Color &c) { c[0] = (c[0] + c[2]) >> 1; c[1] = (c[1] + c[2]) >> 1; }
void transfer(int &a, int &b) { b = b >> 1 | (a & 0x80); a = a >> 1 & 0x3f; if (a & 0x20) a -= 0x40; }
bool endpoints(int mode, int *v, Color &p, Color &q) {
  auto set = [](Color &c, int r, int g, int b, int a) { c[0] = r; c[1] = g; c[2] = b; c[3] = a; };
  switch (mode) {
    case 0: set(p, v[0], v[0], v[0], 255); set(q, v[1], v[1], v[1], 255); break;
    case 1: { int l = v[0] >> 2 | (v[1] & 0xc0), h = l + (v[1] & 0x3f); set(p, l, l, l, 255); set(q, h, h, h, 255); break; }
    case 4: set(p, v[0], v[0], v[0], v[2]); set(q, v[1], v[1], v[1], v[3]); break;
    case 5: { transfer(v[1], v[0]); transfer(v[3], v[2]); int h = v[0] + v[1]; set(p, v[0], v[0], v[0], v[2]); set(q, h, h, h, v[2] + v[3]); break; }
    case 6: case 10:
      set(p, v[0] * v[3] >> 8, v[1] * v[3] >> 8, v[2] * v[3] >> 8, mode == 10 ? v[4] : 255);
      set(q, v[0], v[1], v[2], mode == 10 ? v[5] : 255);
      break;
    case 8: case 12: {
      int a = mode == 12 ? v[6] : 255, b = mode == 12 ? v[7] : 255;
      if (v[1] + v[3] + v[5] >= v[0] + v[2] + v[4]) { set(p, v[0], v[2], v[4], a); set(q, v[1], v[3], v[5], b); }
      else { set(p, v[1], v[3], v[5], b); set(q, v[0], v[2], v[4], a); contract(p); contract(q); }
      break;
    }
    case 9: case 13: {
      transfer(v[1], v[0]); transfer(v[3], v[2]); transfer(v[5], v[4]);
      int a = 255, b = 255;
      if (mode == 13) { transfer(v[7], v[6]); a = v[6]; b = v[6] + v[7]; }
      if (v[1] + v[3] + v[5] >= 0) { set(p, v[0], v[2], v[4], a); set(q, v[0] + v[1], v[2] + v[3], v[4] + v[5], b); }
      else { set(p, v[0] + v[1], v[2] + v[3], v[4] + v[5], b); set(q, v[0], v[2], v[4], a); contract(p); contract(q); }
      break;
    }
    default: return false;  // high dynamic range
  }
  for (int i = 0; i < 4; i++) { p[i] = std::clamp(p[i], 0, 255); q[i] = std::clamp(q[i], 0, 255); }
  return true;
}

bool decode(const uint8_t *data, int bw, int bh, bool srgb, uint8_t (*out)[4]) {
  Bits b;
  memcpy(&b, data, 16);
  uint32_t mode = b.get(0, 11);
  if ((mode & 0x1ff) == 0x1fc) {  // one colour
    uint32_t s0 = b.get(12, 13), s1 = b.get(25, 13), t0 = b.get(38, 13), t1 = b.get(51, 13);
    if ((mode & 0x200) || b.get(10, 2) != 3 || ((s0 & s1 & t0 & t1) != 0x1fff && (s0 >= s1 || t0 >= t1))) return false;
    uint8_t c[4];
    for (int i = 0; i < 4; i++) { uint32_t v = b.get(64 + 16 * i, 16); c[i] = srgb ? v >> 8 : (v * 255 + 32767) / 65535; }
    for (int i = 0; i < bw * bh; i++) memcpy(out[i], c, 4);
    return true;
  }
  int A = mode >> 5 & 3, B = mode >> 7 & 3, R, W, H;
  bool dual = mode >> 10 & 1, precise = mode >> 9 & 1;
  if (mode & 3) {
    R = (mode & 3) << 1 | (mode >> 4 & 1);
    switch (mode >> 2 & 3) {
      case 0: W = B + 4; H = A + 2; break;
      case 1: W = B + 8; H = A + 2; break;
      case 2: W = A + 2; H = B + 8; break;
      default: if (B & 2) { W = (B & 1) + 2; H = A + 2; } else { W = A + 2; H = (B & 1) + 6; }
    }
  } else {
    R = (mode >> 2 & 3) << 1 | (mode >> 4 & 1);
    switch (B) {
      case 0: W = 12; H = A + 2; break;
      case 1: W = A + 2; H = 12; break;
      case 2: W = A + 6; H = (mode >> 9 & 3) + 6; dual = precise = false; break;
      default: if (A > 1) return false; W = A ? 10 : 6; H = A ? 6 : 10;
    }
  }
  if (R < 2 || W > bw || H > bh) return false;
  Range wr = weightRanges[R - 2 + (precise ? 6 : 0)];
  int planes = dual ? 2 : 1, weights = W * H * planes, parts = int(b.get(11, 2)) + 1, weightBits = length(wr, weights);
  if (weights > 64 || weightBits < 24 || weightBits > 96 || (dual && parts == 4)) return false;

  int modes[4], start = 17, end = 128 - weightBits;
  if (parts == 1) modes[0] = b.get(13, 4);
  else {
    start = 29;
    uint32_t field = b.get(23, 6);
    if (!(field & 3)) std::fill(modes, modes + 4, int(field >> 2));
    else {
      int extra = 3 * parts - 4;
      end -= extra;
      uint32_t all = field >> 2 | b.get(end, extra) << 4;
      for (int i = 0; i < parts; i++) modes[i] = (((field & 3) - 1 + (all >> i & 1)) << 2) | (all >> (parts + 2 * i) & 3);
    }
  }
  int plane = -1;
  if (dual) { end -= 2; plane = b.get(end, 2); }
  int values = 0;
  for (int i = 0; i < parts; i++) values += ((modes[i] >> 2) + 1) * 2;
  if (values > 18) return false;
  const Range *cr = nullptr;
  for (auto &r : colorRanges) if (length(r, values) <= end - start) { cr = &r; break; }
  if (!cr) return false;
  Value raw[64];
  int v[18];
  integers(b, start, start + length(*cr, values), *cr, values, raw);
  for (int i = 0; i < values; i++) v[i] = color(*cr, raw[i]);
  Color low[4], high[4];
  bool bad[4] = {};  // high dynamic range gives the error colour, in its own part of the block only
  for (int i = 0, at = 0; i < parts; at += ((modes[i] >> 2) + 1) * 2, i++) bad[i] = !endpoints(modes[i], v + at, low[i], high[i]);

  Bits turned{reversed(b.high), reversed(b.low)};
  integers(turned, 0, weightBits, wr, weights, raw);
  int grid[2][12 * 12 + 14] = {};
  for (int i = 0; i < weights; i++) grid[i % planes][i / planes] = weight(wr, raw[i]);

  int ds = (1024 + bw / 2) / (bw - 1), dt = (1024 + bh / 2) / (bh - 1);
  uint32_t seed = parts > 1 ? b.get(13, 10) : 0;
  for (int y = 0; y < bh; y++)
    for (int x = 0; x < bw; x++) {
      int gs = (ds * x * (W - 1) + 32) >> 6, gt = (dt * y * (H - 1) + 32) >> 6, fs = gs & 15, ft = gt & 15, at = (gt >> 4) * W + (gs >> 4);
      int w11 = (fs * ft + 8) >> 4, w10 = ft - w11, w01 = fs - w11, w00 = 16 - fs - ft + w11, w[2];
      for (int k = 0; k < planes; k++) w[k] = (w00 * grid[k][at] + w01 * grid[k][at + 1] + w10 * grid[k][at + W] + w11 * grid[k][at + W + 1] + 8) >> 4;
      int p = parts > 1 ? partitionOf(seed, x, y, parts, bw * bh < 31) : 0;
      if (bad[p]) { static const uint8_t magenta[4] = {255, 0, 255, 255}; memcpy(out[y * bw + x], magenta, 4); continue; }
      for (int c = 0; c < 4; c++) {
        int t = w[c == plane ? 1 : 0], e0 = low[p][c], e1 = high[p][c];
        e0 = srgb ? e0 << 8 | 0x80 : e0 * 257;
        e1 = srgb ? e1 << 8 | 0x80 : e1 * 257;
        uint32_t mixed = (e0 * (64 - t) + e1 * t + 32) >> 6;
        out[y * bw + x][c] = srgb ? mixed >> 8 : (mixed * 255 + 32767) / 65535;
      }
    }
  return true;
}
}  // namespace

void decodeASTC(const uint8_t *from, size_t rowBytes, int block, int width, int height, bool srgb, uint8_t *to, size_t toRow) {
  struct Job { const uint8_t *from; size_t rowBytes; int bw, bh, width, height; bool srgb; uint8_t *to; size_t toRow; } job{from, rowBytes, block >> 4, block & 15, width, height, srgb, to, toRow};
  int rows = (height + job.bh - 1) / job.bh, columns = (width + job.bw - 1) / job.bw;
  parallel(rows, std::max(1, 8192 / columns), [](void *context, int first, int last) {
    auto &j = *static_cast<Job *>(context);
    uint8_t texels[144][4];
    for (int r = first; r < last; r++)
      for (int c = 0; c * j.bw < j.width; c++) {
        if (!decode(j.from + r * j.rowBytes + c * 16, j.bw, j.bh, j.srgb, texels))
          for (auto &t : texels) { t[0] = t[2] = t[3] = 255; t[1] = 0; }  // the error colour
        int w = std::min(j.bw, j.width - c * j.bw), h = std::min(j.bh, j.height - r * j.bh);
        for (int y = 0; y < h; y++) memcpy(j.to + (r * j.bh + y) * j.toRow + c * j.bw * 4, texels[y * j.bw], w * 4);
      }
  }, &job);
}
}  // namespace mvk
