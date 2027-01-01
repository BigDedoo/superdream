// Incremental hashes over Windows CNG. Failures of CNG here mean exhausted memory and abort.
#pragma once
#include <stddef.h>

typedef enum { SD_SHA1 = 0, SD_SHA256 = 1 } sd_hash_kind;

void *sd_hash_new(sd_hash_kind kind);
void *sd_hash_copy(void *hash);
void sd_hash_update(void *hash, const void *bytes, size_t count);
/// Writes the digest. The hash may only be freed afterwards.
void sd_hash_finish(void *hash, unsigned char *digest, size_t size);
void sd_hash_free(void *hash);
