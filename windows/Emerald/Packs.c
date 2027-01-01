// Compact packs: the very bytes of a mesh file, rearranged so that they shrink to a sixth.
// Portable x64 C replacement for ios/Packages/Emerald/Sources/Packs.c (no <arm_neon.h>).
// Vertices are kept as differences from the one before (and from the pose before), byte by
// byte in columns. Indices are differences too. LZFSE then packs each block of about 1 MB.
#include <stdbool.h>
#include "Packs.h"
#include "PacksFormat.h"
#include <compression.h>
#include <stdlib.h>
#include <string.h>

uint64_t packSize(const void *pack, size_t length) {
    const PackHeader *h = pack;
    if (length < sizeof *h || h->magic != PACK_MAGIC) return 0;
    return (length - sizeof *h) / sizeof(PackBlock) >= h->blocks ? h->size : 0;
}

uint32_t packBlocks(const void *pack) { return ((const PackHeader *)pack)->blocks; }

// Bytes 0-9 are five little-endian 16-bit numbers with the sign in the lowest bit;
// bytes 10-15 are plain wrapping bytes. Safe when out aliases before.
static inline void step(uint8_t out[16], const uint8_t row[16], const uint8_t before[16]) {
    for (int k = 0; k < 5; k++) {
        uint16_t d, b;
        memcpy(&d, row + 2 * k, 2);
        memcpy(&b, before + 2 * k, 2);
        d = (uint16_t)((d >> 1) ^ (uint16_t)(0u - (d & 1u)));
        uint16_t v = (uint16_t)(d + b);
        memcpy(out + 2 * k, &v, 2);
    }
    for (int k = 10; k < 16; k++) out[k] = (uint8_t)(row[k] + before[k]);
}

// Adds what the pose before moved by, when there is one: a + b - c by field.
static inline void join(uint8_t out[16], const uint8_t a[16], const uint8_t b[16], const uint8_t c[16]) {
    for (int k = 0; k < 5; k++) {
        uint16_t av, bv, cv;
        memcpy(&av, a + 2 * k, 2);
        memcpy(&bv, b + 2 * k, 2);
        memcpy(&cv, c + 2 * k, 2);
        uint16_t v = (uint16_t)(av + bv - cv);
        memcpy(out + 2 * k, &v, 2);
    }
    for (int k = 10; k < 16; k++) out[k] = (uint8_t)(a[k] + b[k] - c[k]);
}

static void vertices(const uint8_t *in, size_t all, size_t at, size_t n, uint8_t *out, const uint8_t *before) {
    uint8_t last[16] = {0}, lastBefore[16] = {0};
    uint8_t end[4] = {0}, endBefore[4] = {0};
    for (size_t i = 0; i < n; i += 16) {
        size_t m = n - i < 16 ? n - i : 16;
        uint8_t rows[16][16];
        uint8_t tail[4][16];
        for (int k = 0; k < 16; k++) {
            const uint8_t *col = in + (size_t)k * all + at + i;
            for (size_t j = 0; j < m; j++) rows[j][k] = col[j];
        }
        for (int k = 0; k < 4; k++) memcpy(tail[k], in + (size_t)(16 + k) * all + at + i, m);
        for (size_t j = 0; j < m; j++) {
            uint8_t *o = out + (i + j) * 20;
            uint8_t e[4] = {tail[0][j], tail[1][j], tail[2][j], tail[3][j]};
            if (before) {
                const uint8_t *b = before + (i + j) * 20;
                uint8_t base[16];
                join(base, last, b, lastBefore);
                step(last, rows[j], base);
                memcpy(lastBefore, b, 16);
                for (int k = 0; k < 4; k++) e[k] = (uint8_t)(e[k] + end[k] + b[16 + k] - endBefore[k]);
                memcpy(endBefore, b + 16, 4);
            } else {
                step(last, rows[j], last);
                for (int k = 0; k < 4; k++) e[k] = (uint8_t)(e[k] + end[k]);
            }
            memcpy(o, last, 16);
            memcpy(o + 16, e, 4);
            memcpy(end, e, 4);
        }
    }
}

static void indices(const uint8_t *in, size_t all, size_t at, size_t n, uint8_t *out) {
    uint32_t last = 0;
    for (size_t i = 0; i < n; i++) {
        const uint8_t *p = in + at + i;
        uint32_t d = p[0] | (uint32_t)p[all] << 8 | (uint32_t)p[2 * all] << 16 | (uint32_t)p[3 * all] << 24;
        last += (d >> 1) ^ (0u - (d & 1));
        memcpy(out + i * 4, &last, 4);
    }
}

bool packUnpack(const void *pack, size_t length, uint32_t block, uint8_t *out) {
    uint64_t size = packSize(pack, length);
    const uint8_t *base = pack;
    if (!size || block >= packBlocks(pack)) return false;
    PackBlock b;
    memcpy(&b, base + sizeof(PackHeader) + block * sizeof b, sizeof b);
    uint64_t room = (uint64_t)b.vertices * 20 + (uint64_t)b.indices * 4 + (uint64_t)b.skins * 8 + b.plain;
    if (room > PACK_ROOM || b.at > length || (uint64_t)b.parts * sizeof(PackPart) + b.packed > length - b.at) return false;
    const uint8_t *parts = base + b.at, *packed = parts + b.parts * sizeof(PackPart);
    size_t scratch = compression_decode_scratch_buffer_size(COMPRESSION_LZFSE);
    uint8_t *mine = b.packed == room ? NULL : malloc(room + scratch);
    uint8_t *flat = mine ? mine : (uint8_t *)packed;
    if (b.packed != room && (!mine || compression_decode_buffer(mine, room, packed, b.packed, mine + room, COMPRESSION_LZFSE) != room)) {
        free(mine);
        return false;
    }
    const uint8_t *v = flat, *t = v + (size_t)b.vertices * 20, *s = t + (size_t)b.indices * 4, *plain = s + (size_t)b.skins * 8;
    size_t nv = 0, nt = 0, ns = 0, np = 0;
    bool good = true;
    for (uint32_t i = 0; good && i < b.parts; i++) {
        PackPart p;
        memcpy(&p, parts + i * sizeof p, sizeof p);
        uint32_t poses = p.kind == PACK_VERTICES ? p.poses : 1;
        uint32_t each = p.kind == PACK_VERTICES ? 20 : p.kind == PACK_INDICES ? 4 : p.kind == PACK_SKINS ? 8 : 1;
        uint64_t count = (uint64_t)p.count * poses, span = (uint64_t)p.count * each;
        size_t *used = each == 20 ? &nv : each == 4 ? &nt : each == 8 ? &ns : &np;
        size_t most = each == 20 ? b.vertices : each == 4 ? b.indices : each == 8 ? b.skins : b.plain;
        good = poses > 0 && count <= most - *used && p.at <= size && span <= size - p.at
            && (uint64_t)(poses - 1) * p.stride <= size - p.at - span;
        if (!good) break;
        uint8_t *to = out + p.at;
        if (p.kind == PACK_VERTICES) {
            for (uint32_t k = 0; k < poses; k++) {
                vertices(v, b.vertices, nv + (size_t)k * p.count, p.count, to + (size_t)k * p.stride, k ? to + (size_t)(k - 1) * p.stride : NULL);
            }
        } else if (p.kind == PACK_INDICES) {
            indices(t, b.indices, nt, p.count, to);
        } else if (p.kind == PACK_SKINS) {
            for (uint32_t j = 0; j < p.count; j++) for (int k = 0; k < 8; k++) to[j * 8 + k] = s[k * (size_t)b.skins + ns + j];
        } else {
            memcpy(to, plain + np, p.count);
        }
        *used += count;
    }
    free(mine);
    return good;
}
