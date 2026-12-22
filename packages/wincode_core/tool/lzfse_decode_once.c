// A test tool for packages/wincode_core/test/lzfse_test.dart (ADR-0018, step A), not part of winCode's product.
//
//   lzfse_decode_once <stream file> <output file>
//
// Decodes the LZFSE stream in the first file with Apple's reference decoder, once, into a buffer of 256 MiB, and writes
// the decoded bytes to the second file. Exit status 0: decoded. Exit status 2: the reference refused the stream (it
// returns 0 bytes), or the output did not fit. Apple's own command-line tool answers a refusal by doubling its buffer and
// trying again until memory runs out, which makes it useless for streams that are damaged on purpose.
//
// Built by the "lzfse" job of dart.yml from Apple's source (https://github.com/lzfse/lzfse, at the commit that job pins):
//   cc -std=c99 -I lzfse/src tool/lzfse_decode_once.c lzfse/build/bin/liblzfse.a -o lzfse_decode_once

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include "lzfse.h"

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s <stream file> <output file>\n", argv[0]);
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
  uint8_t *src = malloc(size > 0 ? (size_t)size : 1);
  if (!src || fread(src, 1, (size_t)size, in) != (size_t)size) {
    perror("read");
    return 74;
  }
  fclose(in);

  const size_t capacity = (size_t)256 << 20;
  uint8_t *dst = malloc(capacity);
  if (!dst) {
    perror("malloc");
    return 71;
  }
  size_t n = lzfse_decode_buffer(dst, capacity, src, (size_t)size, NULL);
  if (n == 0 || n == capacity) return 2;

  FILE *out = fopen(argv[2], "wb");
  if (!out || fwrite(dst, 1, n, out) != n) {
    perror(argv[2]);
    return 73;
  }
  fclose(out);
  return 0;
}
