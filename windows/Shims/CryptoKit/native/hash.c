#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <stdio.h>
#include <stdlib.h>
#include "CryptoNative.h"

static void check(NTSTATUS status) {
  if (status >= 0) return;
  fprintf(stderr, "CryptoKit: CNG failed with status 0x%08lx\n", (unsigned long)status);
  abort();
}

void *sd_hash_new(sd_hash_kind kind) {
  BCRYPT_HASH_HANDLE hash = NULL;
  check(BCryptCreateHash(kind == SD_SHA1 ? BCRYPT_SHA1_ALG_HANDLE : BCRYPT_SHA256_ALG_HANDLE, &hash, NULL, 0, NULL, 0, 0));
  return hash;
}

void *sd_hash_copy(void *hash) {
  BCRYPT_HASH_HANDLE copy = NULL;
  check(BCryptDuplicateHash(hash, &copy, NULL, 0, 0));
  return copy;
}

void sd_hash_update(void *hash, const void *bytes, size_t count) {
  const unsigned char *at = bytes;
  while (count) {
    ULONG step = count > 1u << 30 ? 1u << 30 : (ULONG)count;
    check(BCryptHashData(hash, (PUCHAR)at, step, 0));
    at += step;
    count -= step;
  }
}

void sd_hash_finish(void *hash, unsigned char *digest, size_t size) { check(BCryptFinishHash(hash, digest, (ULONG)size, 0)); }
void sd_hash_free(void *hash) { BCryptDestroyHash(hash); }
