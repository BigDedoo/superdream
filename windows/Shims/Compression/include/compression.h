// The interface of Apple's <compression.h> for LZFSE, ZLIB (raw deflate) and BROTLI.
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  COMPRESSION_ZLIB = 0x205,
  COMPRESSION_LZFSE = 0x801,
  COMPRESSION_BROTLI = 0xB02,
} compression_algorithm;

typedef enum { COMPRESSION_STREAM_ENCODE = 0, COMPRESSION_STREAM_DECODE = 1 } compression_stream_operation;
typedef enum { COMPRESSION_STREAM_FINALIZE = 1 } compression_stream_flags;
typedef enum { COMPRESSION_STATUS_OK = 0, COMPRESSION_STATUS_ERROR = -1, COMPRESSION_STATUS_END = 1 } compression_status;

typedef struct {
  uint8_t *_Nonnull dst_ptr;
  size_t dst_size;
  const uint8_t *_Nonnull src_ptr;
  size_t src_size;
  void *_Nullable state;
} compression_stream;

/// Bytes written. Encoding returns 0 if the result does not fit, decoding fills the destination and truncates.
size_t compression_encode_buffer(uint8_t *_Nonnull dst, size_t dst_size, const uint8_t *_Nonnull src, size_t src_size,
  void *_Nullable scratch, compression_algorithm algorithm);
size_t compression_decode_buffer(uint8_t *_Nonnull dst, size_t dst_size, const uint8_t *_Nonnull src, size_t src_size,
  void *_Nullable scratch, compression_algorithm algorithm);
/// Scratch memory is allocated internally, so callers never need any.
size_t compression_encode_scratch_buffer_size(compression_algorithm algorithm);
size_t compression_decode_scratch_buffer_size(compression_algorithm algorithm);

compression_status compression_stream_init(compression_stream *_Nonnull stream, compression_stream_operation operation,
  compression_algorithm algorithm);
compression_status compression_stream_process(compression_stream *_Nonnull stream, int flags);
compression_status compression_stream_destroy(compression_stream *_Nonnull stream);

#ifdef __cplusplus
}
#endif
