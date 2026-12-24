// A test tool for packages/wincode_core/test/lzfse_test.dart (ADR-0018, step B), not part of winCode's product.
//
//   lzfse_encode_once <raw file> <stream file>
//
// Encodes the first file with Apple's reference encoder, once, into a buffer of the file's length plus 12 bytes, and
// writes the stream to the second file. The size of the buffer is part of what comes out: the encoder falls back to an
// uncompressed block when it is full, and the catalog compiler gives it this one (docs/formats/assets-car.md, section 12).
// Apple's own command-line tool starts with a buffer of the raw length and doubles it, so it can write another stream.
//
// Built by the "lzfse" job of dart.yml from Apple's source (https://github.com/lzfse/lzfse, at the commit that job pins):
//   cc -std=c99 -I lzfse/src tool/lzfse_encode_once.c lzfse/build/bin/liblzfse.a -o lzfse_encode_once

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include "lzfse.h"

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s <raw file> <stream file>\n", argv[0]);
    return 64;
  }
  FILE *in = fopen(argv[1], "rb");
  if (!in) {
    perror(argv[1]);
    return 66;
  }
  fseek(in, 0, SEEK_END);
  long size = ftell(in);
  fseek(in, 0, SEEK_SET);
  const size_t capacity = (size_t)size + 12;
  uint8_t *src = malloc(size > 0 ? (size_t)size : 1);
  uint8_t *dst = malloc(capacity);
  if (!src || !dst || fread(src, 1, (size_t)size, in) != (size_t)size) {
    perror("read");
    return 74;
  }
  fclose(in);

  size_t n = lzfse_encode_buffer(dst, capacity, src, (size_t)size, NULL);
  if (n == 0) return 2;

  FILE *out = fopen(argv[2], "wb");
  if (!out || fwrite(dst, 1, n, out) != n) {
    perror(argv[2]);
    return 73;
  }
  fclose(out);
  return 0;
}
