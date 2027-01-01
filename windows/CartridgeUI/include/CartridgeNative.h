// File metadata and signature checks for the graphics installer. ucrt's stat has a 32-bit size, no file identity and
// no change time, and it follows links. The installer's integrity checks need all four.
#pragma once
#include <stdint.h>

typedef struct {
  int64_t size;
  uint64_t device, identity;
  int64_t modified, changed;  // 100 ns since 1970
  uint32_t links;
  uint16_t mode;
} sdc_node;

enum { SDC_NOFOLLOW = 0x1000000, SDC_NOFOLLOW_ANY = 0x2000000, SDC_NONBLOCK = 0x4000000 };

// Paths are UTF-8. Failures return -1 (or null) and set errno.
int sdc_lstat(const char *_Nonnull path, sdc_node *_Nonnull out);
int sdc_hstat(void *_Nullable handle, sdc_node *_Nonnull out);
int sdc_open(const char *_Nonnull path, int flags);
int sdc_rename(const char *_Nonnull from, const char *_Nonnull to, int exclusive);
int sdc_unlink(const char *_Nonnull path);
char *_Nullable sdc_realpath(const char *_Nonnull path);  // release with free

// 1 when `signature` (64 bytes) is a valid Ed25519 signature of the message by `key` (32 bytes).
int sdc_ed25519_verify(const uint8_t *_Nonnull signature, const uint8_t *_Nullable message, int64_t count,
                       const uint8_t *_Nonnull key);
