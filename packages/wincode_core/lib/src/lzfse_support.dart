// What the lzfse decoders share: the error they throw and the bytes they have decoded so far (ADR-0018, step A).
//
// The decoders themselves are Dart ports of Apple's open-source LZFSE reference implementation, and carry Apple's
// notice (lzfse.dart, lzvn.dart, lzfse_fse.dart). This file holds no code of Apple's.

import 'dart:typed_data';

/// What a decoder says about a stream it cannot read. Every failure of the lzfse decoder is a [FormatException].
FormatException lzfseError(String message) =>
    FormatException('lzfse: $message');

/// The bytes decoded so far. Matches look back into all of them, across blocks, so they are kept whole.
class LzfseOutput {
  LzfseOutput(this.limit, int estimate)
    : bytes = Uint8List(limit == null ? estimate : estimate.clamp(0, limit));

  /// The most bytes the caller allows, or null.
  final int? limit;
  Uint8List bytes;
  int length = 0;

  /// Makes room for [extra] more bytes, or throws when that would pass the limit.
  void reserve(int extra) {
    final needed = length + extra;
    final max = limit;
    if (max != null && needed > max) {
      throw lzfseError('the stream decodes to more than $max bytes');
    }
    if (needed > bytes.length) {
      var capacity = bytes.length < 64 ? 64 : bytes.length;
      while (capacity < needed) {
        capacity *= 2;
      }
      if (max != null && capacity > max) capacity = max;
      bytes = Uint8List(capacity)..setRange(0, length, bytes);
    }
  }

  /// Appends [count] bytes of [source], starting at [from].
  void addBytes(Uint8List source, int from, int count) {
    reserve(count);
    bytes.setRange(length, length + count, source, from);
    length += count;
  }

  /// Appends [count] bytes copied from [distance] bytes back, the way a byte-by-byte copy does: when the two ranges
  /// overlap, the bytes just written are copied again (distance 1 repeats the last byte).
  void addMatch(int distance, int count) {
    reserve(count);
    final from = length - distance;
    if (distance >= count) {
      bytes.setRange(length, length + count, bytes, from);
    } else {
      for (var i = 0; i < count; i++) {
        bytes[length + i] = bytes[from + i];
      }
    }
    length += count;
  }

  /// The decoded bytes, in a buffer of exactly their length.
  Uint8List result() =>
      length == bytes.length ? bytes : bytes.sublist(0, length);
}
