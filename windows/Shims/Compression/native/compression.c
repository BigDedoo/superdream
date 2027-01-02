// Apple's compression interface over Brotli, zlib and LZFSE.
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include "compression.h"
#include "brotli/decode.h"
#include "brotli/encode.h"
#include "lzfse.h"
#include "zlib.h"

enum { Quality = 2, Window = 22, Level = 5 };  // as documented by Apple for BROTLI and ZLIB

static uInt clip(size_t n) { return n > UINT_MAX ? UINT_MAX : (uInt)n; }

// One pass of raw deflate or inflate over buffers of any size. Returns the last zlib status.
static int pump(z_stream *z, int (*step)(z_stream *, int), uint8_t **dst, size_t *room, const uint8_t **src, size_t *left, int finish) {
  int status = Z_OK;
  while (status == Z_OK) {
    uInt in = clip(*left), out = clip(*room);
    z->next_in = (Bytef *)*src; z->avail_in = in;
    z->next_out = *dst; z->avail_out = out;
    status = step(z, finish && in == *left ? Z_FINISH : Z_NO_FLUSH);
    *src += in - z->avail_in; *left -= in - z->avail_in;
    *dst += out - z->avail_out; *room -= out - z->avail_out;
    // Z_BUF_ERROR only says that this call ran out of input or space.
    if (status == Z_BUF_ERROR && *left && *room && (z->avail_in != in || z->avail_out != out)) status = Z_OK;
    if (status == Z_OK && (!*room || (!*left && !finish))) break;
  }
  return status;
}

static size_t deflated(uint8_t *dst, size_t room, const uint8_t *src, size_t left, int encode) {
  z_stream z = {0};
  size_t size = room;
  int status = encode ? deflateInit2(&z, Level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) : inflateInit2(&z, -15);
  if (status != Z_OK) return 0;
  status = pump(&z, encode ? deflate : inflate, &dst, &room, &src, &left, 1);
  if (encode) deflateEnd(&z); else inflateEnd(&z);
  // A full destination is a truncated, valid result when decoding.
  return status == Z_STREAM_END || (!encode && !room && status != Z_DATA_ERROR) ? size - room : 0;
}

size_t compression_encode_buffer(uint8_t *dst, size_t dst_size, const uint8_t *src, size_t src_size, void *scratch, compression_algorithm algorithm) {
  (void)scratch;
  switch (algorithm) {
  case COMPRESSION_LZFSE: return lzfse_encode_buffer(dst, dst_size, src, src_size, NULL);
  case COMPRESSION_ZLIB: return deflated(dst, dst_size, src, src_size, 1);
  case COMPRESSION_BROTLI: {
    size_t size = dst_size;
    return BrotliEncoderCompress(Quality, Window, BROTLI_MODE_GENERIC, src_size, src, &size, dst) ? size : 0;
  }
  }
  return 0;
}

size_t compression_decode_buffer(uint8_t *dst, size_t dst_size, const uint8_t *src, size_t src_size, void *scratch, compression_algorithm algorithm) {
  (void)scratch;
  switch (algorithm) {
  case COMPRESSION_LZFSE: return lzfse_decode_buffer(dst, dst_size, src, src_size, NULL);
  case COMPRESSION_ZLIB: return deflated(dst, dst_size, src, src_size, 0);
  case COMPRESSION_BROTLI: {
    BrotliDecoderState *state = BrotliDecoderCreateInstance(NULL, NULL, NULL);
    if (!state) return 0;
    size_t room = dst_size;
    BrotliDecoderResult result = BrotliDecoderDecompressStream(state, &src_size, &src, &room, &dst, NULL);
    BrotliDecoderDestroyInstance(state);
    return result == BROTLI_DECODER_RESULT_SUCCESS || result == BROTLI_DECODER_RESULT_NEEDS_MORE_OUTPUT ? dst_size - room : 0;
  }
  }
  return 0;
}

size_t compression_encode_scratch_buffer_size(compression_algorithm algorithm) { (void)algorithm; return 0; }
size_t compression_decode_scratch_buffer_size(compression_algorithm algorithm) { (void)algorithm; return 0; }

// MARK: Streams

typedef struct {
  compression_algorithm algorithm;
  int encode, ended;
  z_stream z;
  BrotliEncoderState *encoder;
  BrotliDecoderState *decoder;
  // LZFSE has no public streaming form: the input collects until the caller finalizes, then the result is handed out.
  uint8_t *input, *output;
  size_t count, capacity, size, sent;
} State;

compression_status compression_stream_init(compression_stream *stream, compression_stream_operation operation, compression_algorithm algorithm) {
  State *s = calloc(1, sizeof *s);
  if (!s) return COMPRESSION_STATUS_ERROR;
  s->algorithm = algorithm;
  s->encode = operation == COMPRESSION_STREAM_ENCODE;
  int ready = 0;
  switch (algorithm) {
  case COMPRESSION_LZFSE: ready = 1; break;
  case COMPRESSION_ZLIB:
    ready = (s->encode ? deflateInit2(&s->z, Level, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) : inflateInit2(&s->z, -15)) == Z_OK;
    break;
  case COMPRESSION_BROTLI:
    if (s->encode) {
      s->encoder = BrotliEncoderCreateInstance(NULL, NULL, NULL);
      ready = s->encoder && BrotliEncoderSetParameter(s->encoder, BROTLI_PARAM_QUALITY, Quality)
        && BrotliEncoderSetParameter(s->encoder, BROTLI_PARAM_LGWIN, Window);
    } else {
      s->decoder = BrotliDecoderCreateInstance(NULL, NULL, NULL);
      ready = s->decoder != NULL;
    }
  }
  stream->state = s;
  if (ready) return COMPRESSION_STATUS_OK;
  compression_stream_destroy(stream);
  return COMPRESSION_STATUS_ERROR;
}

static compression_status lzfse_step(State *s, compression_stream *stream, int finish) {
  if (!s->output) {
    if (s->capacity - s->count < stream->src_size) {
      size_t capacity = (s->count + stream->src_size) * 2;
      uint8_t *grown = realloc(s->input, capacity);
      if (!grown) return COMPRESSION_STATUS_ERROR;
      s->input = grown; s->capacity = capacity;
    }
    if (stream->src_size) memcpy(s->input + s->count, stream->src_ptr, stream->src_size);
    s->count += stream->src_size;
    stream->src_ptr += stream->src_size;
    stream->src_size = 0;
    if (!finish) return COMPRESSION_STATUS_OK;
    size_t room = s->encode ? s->count + s->count / 8 + 4096 : s->count * 4 + 4096;
    for (;; room *= 2) {
      uint8_t *output = realloc(s->output, room);
      if (!output) return COMPRESSION_STATUS_ERROR;
      s->output = output;
      s->size = (s->encode ? lzfse_encode_buffer : lzfse_decode_buffer)(output, room, s->input, s->count, NULL);
      if (s->encode || s->size < room) break;  // a full buffer may be truncated
    }
    // Decoding cannot tell empty content from damage, but empty content is an end marker, which our encoder puts after an empty raw block.
    int empty = (s->count == 4 && !memcmp(s->input, "bvx$", 4)) || (s->count == 12 && !memcmp(s->input, "bvx-\0\0\0\0bvx$", 12));
    if (!s->size && (s->encode || !empty)) return COMPRESSION_STATUS_ERROR;
  }
  size_t n = s->size - s->sent < stream->dst_size ? s->size - s->sent : stream->dst_size;
  memcpy(stream->dst_ptr, s->output + s->sent, n);
  stream->dst_ptr += n; stream->dst_size -= n; s->sent += n;
  return s->sent == s->size ? COMPRESSION_STATUS_END : COMPRESSION_STATUS_OK;
}

compression_status compression_stream_process(compression_stream *stream, int flags) {
  State *s = stream->state;
  int finish = flags & COMPRESSION_STREAM_FINALIZE;
  if (!s) return COMPRESSION_STATUS_ERROR;
  if (s->ended) return COMPRESSION_STATUS_END;
  compression_status status = COMPRESSION_STATUS_ERROR;
  size_t in = stream->src_size, out = stream->dst_size;
  switch (s->algorithm) {
  case COMPRESSION_LZFSE: status = lzfse_step(s, stream, finish); break;
  case COMPRESSION_ZLIB: {
    int z = pump(&s->z, s->encode ? deflate : inflate, &stream->dst_ptr, &stream->dst_size, &stream->src_ptr, &stream->src_size, finish);
    status = z == Z_STREAM_END ? COMPRESSION_STATUS_END : z == Z_OK || z == Z_BUF_ERROR ? COMPRESSION_STATUS_OK : COMPRESSION_STATUS_ERROR;
    break;
  }
  case COMPRESSION_BROTLI:
    if (s->encode) {
      BROTLI_BOOL good = BrotliEncoderCompressStream(s->encoder, finish ? BROTLI_OPERATION_FINISH : BROTLI_OPERATION_PROCESS,
        &stream->src_size, &stream->src_ptr, &stream->dst_size, &stream->dst_ptr, NULL);
      status = !good ? COMPRESSION_STATUS_ERROR : BrotliEncoderIsFinished(s->encoder) ? COMPRESSION_STATUS_END : COMPRESSION_STATUS_OK;
    } else {
      BrotliDecoderResult result = BrotliDecoderDecompressStream(s->decoder, &stream->src_size, &stream->src_ptr,
        &stream->dst_size, &stream->dst_ptr, NULL);
      status = result == BROTLI_DECODER_RESULT_SUCCESS ? COMPRESSION_STATUS_END
        : result == BROTLI_DECODER_RESULT_ERROR ? COMPRESSION_STATUS_ERROR : COMPRESSION_STATUS_OK;
    }
  }
  // Truncated input: the caller promised no more bytes, there is room, and nothing moves.
  if (finish && !s->encode && status == COMPRESSION_STATUS_OK && !stream->src_size && stream->dst_size && in == stream->src_size
      && out == stream->dst_size) status = COMPRESSION_STATUS_ERROR;
  s->ended = status == COMPRESSION_STATUS_END;
  return status;
}

compression_status compression_stream_destroy(compression_stream *stream) {
  State *s = stream->state;
  if (!s) return COMPRESSION_STATUS_ERROR;
  if (s->algorithm == COMPRESSION_ZLIB) { if (s->encode) deflateEnd(&s->z); else inflateEnd(&s->z); }
  if (s->encoder) BrotliEncoderDestroyInstance(s->encoder);
  if (s->decoder) BrotliDecoderDestroyInstance(s->decoder);
  free(s->input); free(s->output); free(s);
  stream->state = NULL;
  return COMPRESSION_STATUS_OK;
}
