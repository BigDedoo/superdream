// Standalone unit test for windows/Emerald/Packs.c: builds synthetic LRPK packs with
// PACK_PLAIN, PACK_VERTICES (single- and multi-pose, <16 / 16 / >16 counts), PACK_INDICES,
// and PACK_SKINS (both LZFSE-compressed and raw blocks), unpacks them with packUnpack,
// and verifies bit-for-bit equality plus rejection of malformed inputs.
#include "Packs.h"
#include "PacksFormat.h"
#include <compression.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;
static void check(const char *name, bool ok) {
    printf("%s %s\n", ok ? "ok    " : "FAILED", name);
    if (!ok) failures++;
}

static uint32_t rng_state = 0x12345678u;
static uint32_t next_u32(void) {
    uint32_t x = rng_state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    rng_state = x;
    return x;
}

static uint16_t zz16(uint16_t diff) {
    int16_t s = (int16_t)diff;
    return (uint16_t)(((uint16_t)s << 1) ^ (uint16_t)(s >> 15));
}

static uint32_t zz32(uint32_t diff) {
    int32_t s = (int32_t)diff;
    return ((uint32_t)s << 1) ^ (uint32_t)(s >> 31);
}

// Reference encoder matching ios/Packages/Emerald/Sources/Packs.c's exact inverse.
static void encode_vertices(const uint8_t *src, size_t n, const uint8_t *before,
                            uint8_t *vcol, size_t all, size_t at) {
    uint8_t last[16] = {0}, lastBefore[16] = {0};
    uint8_t end[4] = {0}, endBefore[4] = {0};
    for (size_t i = 0; i < n; i++) {
        const uint8_t *cur = src + i * 20;
        uint8_t base[16], ebase[4];
        if (before) {
            const uint8_t *b = before + i * 20;
            for (int k = 0; k < 5; k++) {
                uint16_t lv, bv, lbv;
                memcpy(&lv, last + 2 * k, 2);
                memcpy(&bv, b + 2 * k, 2);
                memcpy(&lbv, lastBefore + 2 * k, 2);
                uint16_t sum = (uint16_t)(lv + bv - lbv);
                memcpy(base + 2 * k, &sum, 2);
            }
            for (int k = 10; k < 16; k++) base[k] = (uint8_t)(last[k] + b[k] - lastBefore[k]);
            for (int k = 0; k < 4; k++) ebase[k] = (uint8_t)(end[k] + b[16 + k] - endBefore[k]);
            memcpy(lastBefore, b, 16);
            memcpy(endBefore, b + 16, 4);
        } else {
            memcpy(base, last, 16);
            memcpy(ebase, end, 4);
        }
        uint8_t row[16];
        for (int k = 0; k < 5; k++) {
            uint16_t cv, bv;
            memcpy(&cv, cur + 2 * k, 2);
            memcpy(&bv, base + 2 * k, 2);
            uint16_t z = zz16((uint16_t)(cv - bv));
            memcpy(row + 2 * k, &z, 2);
        }
        for (int k = 10; k < 16; k++) row[k] = (uint8_t)(cur[k] - base[k]);
        for (int k = 0; k < 16; k++) vcol[(size_t)k * all + at + i] = row[k];
        for (int k = 0; k < 4; k++) vcol[(size_t)(16 + k) * all + at + i] = (uint8_t)(cur[16 + k] - ebase[k]);
        memcpy(last, cur, 16);
        memcpy(end, cur + 16, 4);
    }
}

static void encode_indices(const uint8_t *src, size_t n, uint8_t *tcol, size_t all, size_t at) {
    uint32_t last = 0;
    for (size_t i = 0; i < n; i++) {
        uint32_t v;
        memcpy(&v, src + i * 4, 4);
        uint32_t z = zz32(v - last);
        last = v;
        tcol[at + i] = (uint8_t)(z & 0xff);
        tcol[all + at + i] = (uint8_t)((z >> 8) & 0xff);
        tcol[2 * all + at + i] = (uint8_t)((z >> 16) & 0xff);
        tcol[3 * all + at + i] = (uint8_t)((z >> 24) & 0xff);
    }
}

static void encode_skins(const uint8_t *src, size_t n, uint8_t *scol, size_t all, size_t at) {
    for (size_t i = 0; i < n; i++)
        for (int k = 0; k < 8; k++) scol[(size_t)k * all + at + i] = src[i * 8 + k];
}

static void test_roundtrip(bool compress, uint32_t v1_count, uint32_t v2_count, uint32_t v2_poses,
                           uint32_t idx_count, uint32_t skin_count, uint32_t plain_count,
                           const char *label) {
    // Lay out an expected target buffer with all 4 part kinds (including strided multi-pose vertices).
    uint32_t v2_stride = v2_count * 20 + 64; // non-tight stride to exercise p.stride
    size_t off_plain = 0;
    size_t off_v1 = (off_plain + plain_count + 15) & ~(size_t)15;
    size_t off_v2 = (off_v1 + (size_t)v1_count * 20 + 15) & ~(size_t)15;
    size_t off_idx = (off_v2 + (size_t)(v2_poses - 1) * v2_stride + (size_t)v2_count * 20 + 15) & ~(size_t)15;
    size_t off_skin = (off_idx + (size_t)idx_count * 4 + 15) & ~(size_t)15;
    size_t total_size = off_skin + (size_t)skin_count * 8;

    uint8_t *expected = calloc(1, total_size);
    // Fill with compressible-but-varied data (smooth ramps + occasional wild wraparound jumps).
    for (size_t i = 0; i < plain_count; i++) expected[off_plain + i] = (uint8_t)((i * 3) ^ (i >> 4));
    for (uint32_t i = 0; i < v1_count; i++) {
        uint8_t *p = expected + off_v1 + (size_t)i * 20;
        for (int k = 0; k < 5; k++) {
            uint16_t val = (i % 19 == 0) ? (uint16_t)next_u32() : (uint16_t)(i * 17 + k * 1000 - (i % 5) * 33);
            memcpy(p + 2 * k, &val, 2);
        }
        for (int k = 10; k < 20; k++) p[k] = (uint8_t)((i * 5 + k * 13) ^ ((i % 13 == 0) ? next_u32() : 0));
    }
    for (uint32_t pose = 0; pose < v2_poses; pose++) {
        uint8_t *base = expected + off_v2 + (size_t)pose * v2_stride;
        for (uint32_t i = 0; i < v2_count; i++) {
            uint8_t *p = base + (size_t)i * 20;
            for (int k = 0; k < 5; k++) {
                uint16_t val = (uint16_t)(i * 11 + pose * 29 + k * 500 + ((i + pose) % 17 == 0 ? (int16_t)next_u32() : 0));
                memcpy(p + 2 * k, &val, 2);
            }
            for (int k = 10; k < 20; k++) p[k] = (uint8_t)(i * 3 + pose * 7 + k * 19 + ((i % 11 == 0) ? next_u32() : 0));
        }
    }
    for (uint32_t i = 0; i < idx_count; i++) {
        uint32_t val = (i % 23 == 0) ? next_u32() : (i / 3) * 3 + (i % 3);
        memcpy(expected + off_idx + (size_t)i * 4, &val, 4);
    }
    for (uint32_t i = 0; i < skin_count; i++) {
        for (int k = 0; k < 8; k++) expected[off_skin + (size_t)i * 8 + k] = (uint8_t)(i + k * 31);
    }

    // Build two blocks: block 0 has plain + v1 + idx, block 1 has v2 (multi-pose) + skins.
    PackPart parts0[3] = {
        {off_plain, PACK_PLAIN, plain_count, 1, 0},
        {off_v1, PACK_VERTICES, v1_count, 1, 0},
        {off_idx, PACK_INDICES, idx_count, 1, 0},
    };
    PackPart parts1[2] = {
        {off_v2, PACK_VERTICES, v2_count, v2_poses, v2_stride},
        {off_skin, PACK_SKINS, skin_count, 1, 0},
    };

    size_t room0 = (size_t)v1_count * 20 + (size_t)idx_count * 4 + plain_count;
    uint8_t *flat0 = calloc(1, room0);
    encode_vertices(expected + off_v1, v1_count, NULL, flat0, v1_count, 0);
    encode_indices(expected + off_idx, idx_count, flat0 + (size_t)v1_count * 20, idx_count, 0);
    memcpy(flat0 + (size_t)v1_count * 20 + (size_t)idx_count * 4, expected + off_plain, plain_count);

    size_t v2_total = (size_t)v2_count * v2_poses;
    size_t room1 = v2_total * 20 + (size_t)skin_count * 8;
    uint8_t *flat1 = calloc(1, room1);
    for (uint32_t k = 0; k < v2_poses; k++) {
        const uint8_t *cur = expected + off_v2 + (size_t)k * v2_stride;
        const uint8_t *prev = k ? expected + off_v2 + (size_t)(k - 1) * v2_stride : NULL;
        encode_vertices(cur, v2_count, prev, flat1, v2_total, (size_t)k * v2_count);
    }
    encode_skins(expected + off_skin, skin_count, flat1 + v2_total * 20, skin_count, 0);

    uint8_t *pay0 = malloc(room0), *pay1 = malloc(room1);
    size_t sz0 = room0, sz1 = room1;
    if (compress) {
        size_t c0 = compression_encode_buffer(pay0, room0, flat0, room0, NULL, COMPRESSION_LZFSE);
        if (c0 > 0 && c0 < room0) sz0 = c0; else memcpy(pay0, flat0, room0);
        size_t c1 = compression_encode_buffer(pay1, room1, flat1, room1, NULL, COMPRESSION_LZFSE);
        if (c1 > 0 && c1 < room1) sz1 = c1; else memcpy(pay1, flat1, room1);
    } else {
        memcpy(pay0, flat0, room0);
        memcpy(pay1, flat1, room1);
    }

    size_t hdr_end = sizeof(PackHeader) + 2 * sizeof(PackBlock);
    size_t b0_at = hdr_end;
    size_t b1_at = b0_at + sizeof(parts0) + sz0;
    size_t pack_len = b1_at + sizeof(parts1) + sz1;
    uint8_t *pack = calloc(1, pack_len);
    PackHeader hdr = {PACK_MAGIC, 2, total_size};
    PackBlock blk0 = {b0_at, (uint32_t)sz0, 3, v1_count, idx_count, 0, plain_count};
    PackBlock blk1 = {b1_at, (uint32_t)sz1, 2, (uint32_t)v2_total, 0, skin_count, 0};
    memcpy(pack, &hdr, sizeof hdr);
    memcpy(pack + sizeof hdr, &blk0, sizeof blk0);
    memcpy(pack + sizeof hdr + sizeof blk0, &blk1, sizeof blk1);
    memcpy(pack + b0_at, parts0, sizeof parts0);
    memcpy(pack + b0_at + sizeof parts0, pay0, sz0);
    memcpy(pack + b1_at, parts1, sizeof parts1);
    memcpy(pack + b1_at + sizeof parts1, pay1, sz1);

    check(label, packSize(pack, pack_len) == total_size && packBlocks(pack) == 2);
    uint8_t *actual = calloc(1, total_size);
    bool ok0 = packUnpack(pack, pack_len, 0, actual);
    bool ok1 = packUnpack(pack, pack_len, 1, actual);
    bool eq = ok0 && ok1 && memcmp(actual, expected, total_size) == 0;
    check(label, eq);
    if (!eq) {
        printf("      ok0=%d ok1=%d sz0=%zu/%zu sz1=%zu/%zu\n", ok0, ok1, sz0, room0, sz1, room1);
        for (size_t i = 0; i < total_size; i++) {
            if (actual[i] != expected[i]) {
                printf("      first mismatch at byte %zu: got 0x%02x want 0x%02x\n", i, actual[i], expected[i]);
                break;
            }
        }
    }

    // Corrupt / truncated rejection checks on first call.
    if (compress) {
        check("reject bad magic", packSize(pack, pack_len - 1) == total_size && packSize("NOPE0123456789AB", 16) == 0);
        check("reject out-of-range block", !packUnpack(pack, pack_len, 2, actual));
        check("reject truncated pack", !packUnpack(pack, b1_at + sizeof(parts1) + sz1 - 1, 1, actual));
    }

    free(actual); free(pack); free(pay0); free(pay1); free(flat0); free(flat1); free(expected);
}

int main(void) {
    // Exercise non-multiple-of-16 vertex counts (1, 15, 16, 17, 37, 259) and multi-pose deltas.
    test_roundtrip(true,  259, 37, 4, 513, 89, 1024, "LZFSE compressed multi-block roundtrip");
    test_roundtrip(false,  15, 17, 3,  19,  7,   63, "raw uncompressed edge-size roundtrip");
    test_roundtrip(false,   1, 16, 2,   1,  1,    1, "minimal 1 & 16 vertex counts");
    printf("%s\n", failures ? "FAILED" : "all passed");
    return failures ? 1 : 0;
}
