// Ed25519 verification (RFC 8032). The field and group arithmetic follow TweetNaCl 20140427, which is in the public
// domain (Bernstein, van Gastel, Janssen, Lange, Schwabe, Smetsers). SHA-512 comes from Windows CNG.
#define WIN32_LEAN_AND_MEAN
#include "CartridgeNative.h"
#include <windows.h>
#include <bcrypt.h>
#include <string.h>

typedef uint8_t u8;
typedef int64_t i64;
typedef i64 gf[16];

static const gf gf0, gf1 = {1},
  D = {0x78a3, 0x1359, 0x4dca, 0x75eb, 0xd8ab, 0x4141, 0x0a4d, 0x0070, 0xe898, 0x7779, 0x4079, 0x8cc7, 0xfe73, 0x2b6f, 0x6cee, 0x5203},
  D2 = {0xf159, 0x26b2, 0x9b94, 0xebd6, 0xb156, 0x8283, 0x149a, 0x00e0, 0xd130, 0xeef3, 0x80f2, 0x198e, 0xfce7, 0x56df, 0xd9dc, 0x2406},
  X = {0xd51a, 0x8f25, 0x2d60, 0xc956, 0xa7b2, 0x9525, 0xc760, 0x692c, 0xdc5c, 0xfdd6, 0xe231, 0xc0a4, 0x53fe, 0xcd6e, 0x36d3, 0x2169},
  Y = {0x6658, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666, 0x6666},
  I = {0xa0b0, 0x4a0e, 0x1b27, 0xc4ee, 0xe478, 0xad2f, 0x1806, 0x2f43, 0xd7a7, 0x3dfb, 0x0099, 0x2b4d, 0xdf0b, 0x4fc1, 0x2480, 0x2b83};

static void set(gf r, const gf a) { memcpy(r, a, sizeof(gf)); }

static void carry(gf o) {
  for (int i = 0; i < 16; i++) {
    o[i] += 1LL << 16;
    i64 c = o[i] >> 16;
    o[(i + 1) * (i < 15)] += c - 1 + 37 * (c - 1) * (i == 15);
    o[i] -= c * 65536;
  }
}

static void swap(gf p, gf q, int b) {
  i64 mask = ~((i64)b - 1);
  for (int i = 0; i < 16; i++) { i64 t = mask & (p[i] ^ q[i]); p[i] ^= t; q[i] ^= t; }
}

static void pack(u8 *o, const gf n) {
  gf m, t;
  set(t, n);
  carry(t); carry(t); carry(t);
  for (int j = 0; j < 2; j++) {
    m[0] = t[0] - 0xffed;
    for (int i = 1; i < 15; i++) { m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1); m[i - 1] &= 0xffff; }
    m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1);
    int b = (m[15] >> 16) & 1;
    m[14] &= 0xffff;
    swap(t, m, 1 - b);
  }
  for (int i = 0; i < 16; i++) { o[2 * i] = t[i] & 0xff; o[2 * i + 1] = (u8)(t[i] >> 8); }
}

static int differs(const gf a, const gf b) {
  u8 c[32], d[32];
  pack(c, a); pack(d, b);
  return memcmp(c, d, 32) != 0;
}

static int parity(const gf a) { u8 d[32]; pack(d, a); return d[0] & 1; }

static void unpack(gf o, const u8 *n) {
  for (int i = 0; i < 16; i++) o[i] = n[2 * i] + ((i64)n[2 * i + 1] << 8);
  o[15] &= 0x7fff;
}

static void add(gf o, const gf a, const gf b) { for (int i = 0; i < 16; i++) o[i] = a[i] + b[i]; }
static void sub(gf o, const gf a, const gf b) { for (int i = 0; i < 16; i++) o[i] = a[i] - b[i]; }

static void mul(gf o, const gf a, const gf b) {
  i64 t[31] = {0};
  for (int i = 0; i < 16; i++) for (int j = 0; j < 16; j++) t[i + j] += a[i] * b[j];
  for (int i = 0; i < 15; i++) t[i] += 38 * t[i + 16];
  memcpy(o, t, sizeof(gf));
  carry(o); carry(o);
}

static void inverse(gf o, const gf i) {
  gf c;
  set(c, i);
  for (int a = 253; a >= 0; a--) { mul(c, c, c); if (a != 2 && a != 4) mul(c, c, i); }
  set(o, c);
}

static void power2523(gf o, const gf i) {
  gf c;
  set(c, i);
  for (int a = 250; a >= 0; a--) { mul(c, c, c); if (a != 1) mul(c, c, i); }
  set(o, c);
}

static void combine(gf p[4], gf q[4]) {
  gf a, b, c, d, t, e, f, g, h;
  sub(a, p[1], p[0]); sub(t, q[1], q[0]); mul(a, a, t);
  add(b, p[0], p[1]); add(t, q[0], q[1]); mul(b, b, t);
  mul(c, p[3], q[3]); mul(c, c, D2);
  mul(d, p[2], q[2]); add(d, d, d);
  sub(e, b, a); sub(f, d, c); add(g, d, c); add(h, b, a);
  mul(p[0], e, f); mul(p[1], h, g); mul(p[2], g, f); mul(p[3], e, h);
}

static void scale(gf p[4], gf q[4], const u8 *s) {
  set(p[0], gf0); set(p[1], gf1); set(p[2], gf1); set(p[3], gf0);
  for (int i = 255; i >= 0; i--) {
    int b = (s[i / 8] >> (i & 7)) & 1;
    for (int k = 0; k < 4; k++) swap(p[k], q[k], b);
    combine(q, p);
    combine(p, p);
    for (int k = 0; k < 4; k++) swap(p[k], q[k], b);
  }
}

static const i64 L[32] = {0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
                          0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10};

static void reduce(u8 *r) {
  i64 x[64], c;
  for (int i = 0; i < 64; i++) x[i] = r[i];
  for (int i = 63; i >= 32; i--) {
    int j;
    c = 0;
    for (j = i - 32; j < i - 12; j++) {
      x[j] += c - 16 * x[i] * L[j - (i - 32)];
      c = (x[j] + 128) >> 8;
      x[j] -= c * 256;
    }
    x[j] += c;
    x[i] = 0;
  }
  c = 0;
  for (int j = 0; j < 32; j++) { x[j] += c - (x[31] >> 4) * L[j]; c = x[j] >> 8; x[j] &= 255; }
  for (int j = 0; j < 32; j++) x[j] -= c * L[j];
  for (int i = 0; i < 32; i++) { x[i + 1] += x[i] >> 8; r[i] = x[i] & 255; }
}

static int unpack_negative(gf r[4], const u8 p[32]) {
  gf t, check, num, den, den2, den4, den6;
  set(r[2], gf1);
  unpack(r[1], p);
  mul(num, r[1], r[1]); mul(den, num, D);
  sub(num, num, r[2]); add(den, r[2], den);
  mul(den2, den, den); mul(den4, den2, den2); mul(den6, den4, den2);
  mul(t, den6, num); mul(t, t, den);
  power2523(t, t);
  mul(t, t, num); mul(t, t, den); mul(t, t, den); mul(r[0], t, den);
  mul(check, r[0], r[0]); mul(check, check, den);
  if (differs(check, num)) mul(r[0], r[0], I);
  mul(check, r[0], r[0]); mul(check, check, den);
  if (differs(check, num)) return -1;
  if (parity(r[0]) == (p[31] >> 7)) sub(r[0], gf0, r[0]);
  mul(r[3], r[0], r[1]);
  return 0;
}

static int sha512(const u8 *r, const u8 *key, const u8 *message, i64 count, u8 out[64]) {
  BCRYPT_HASH_HANDLE h;
  if (BCryptCreateHash(BCRYPT_SHA512_ALG_HANDLE, &h, NULL, 0, NULL, 0, 0)) return -1;
  int bad = BCryptHashData(h, (PUCHAR)r, 32, 0) || BCryptHashData(h, (PUCHAR)key, 32, 0)
    || (count && BCryptHashData(h, (PUCHAR)message, (ULONG)count, 0)) || BCryptFinishHash(h, out, 64, 0);
  BCryptDestroyHash(h);
  return bad ? -1 : 0;
}

int sdc_ed25519_verify(const u8 *signature, const u8 *message, i64 count, const u8 *key) {
  gf p[4], q[4], base[4];
  u8 h[64], t[32];
  if (count < 0 || count > 0x7fffffff || (count && !message)) return 0;
  // RFC 8032 rejects S >= L, which would make signatures malleable.
  int below = 0;
  for (int i = 31; i >= 0 && !below; i--) {
    if (signature[32 + i] > L[i]) return 0;
    below = signature[32 + i] < L[i];
  }
  if (!below || unpack_negative(q, key) || sha512(signature, key, message, count, h)) return 0;
  reduce(h);
  scale(p, q, h);
  set(base[0], X); set(base[1], Y); set(base[2], gf1); mul(base[3], X, Y);
  scale(q, base, signature + 32);
  combine(p, q);
  gf inverted, x, y;
  inverse(inverted, p[2]);
  mul(x, p[0], inverted); mul(y, p[1], inverted);
  pack(t, y);
  t[31] ^= parity(x) << 7;
  return memcmp(t, signature, 32) == 0;
}
