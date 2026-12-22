// The LZVN decoder of lzfse (ADR-0018, step A): the payload of a `bvxn` block.
//
// This file is a Dart port of Apple's open-source LZFSE reference implementation (https://github.com/lzfse/lzfse, commit
// e634ca58b4821d9f3d560cdc6df5dec02ffc93fd): the LZVN decoder of `lzvn_decode_base.c` and the way `lzfse_decode_base.c`
// runs it. Apple's notice follows, as its licence requires of redistributions of the source:
//
//   Copyright (c) 2015-2016, Apple Inc. All rights reserved.
//
//   Redistribution and use in source and binary forms, with or without modification, are permitted provided that the
//   following conditions are met:
//
//   1.  Redistributions of source code must retain the above copyright notice, this list of conditions and the
//       following disclaimer.
//
//   2.  Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the
//       following disclaimer in the documentation and/or other materials provided with the distribution.
//
//   3.  Neither the name of the copyright holder(s) nor the names of any contributors may be used to endorse or promote
//       products derived from this software without specific prior written permission.
//
//   THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES,
//   INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
//   DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
//   SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
//   SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY,
//   WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
//   OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import 'dart:typed_data';

import 'lzfse_support.dart';

/// The kinds of instruction an LZVN opcode byte starts. The reference lists all 256 opcodes in a jump table; the kinds
/// follow the layout of the byte (lzvn_decode_base.c draws each one).
enum _Kind {
  /// `LLMMMDDD DDDDDDDD LITERAL`: a literal of 0 to 3 bytes, a match of 3 to 10, a distance of 11 bits.
  smallDistance,

  /// `101LLMMM DDDDDDMM DDDDDDDD LITERAL`: a literal of 0 to 3, a match of 3 to 34, a distance of 14 bits.
  mediumDistance,

  /// `LLMMM111 DDDDDDDD DDDDDDDD LITERAL`: as the small one, with a distance of 16 bits.
  largeDistance,

  /// `LLMMM110 LITERAL`: as the small one, on the previous distance.
  previousDistance,

  /// `1111MMMM`: a match of 1 to 15 bytes, on the previous distance.
  smallMatch,

  /// `11110000 MMMMMMMM`: a match of 16 to 271 bytes, on the previous distance.
  largeMatch,

  /// `1110LLLL LITERAL`: a literal of 1 to 15 bytes.
  smallLiteral,

  /// `11100000 LLLLLLLL LITERAL`: a literal of 16 to 271 bytes.
  largeLiteral,

  /// `00001110` and `00010110`: one byte that does nothing.
  noOperation,

  /// `00000110` and seven more bytes: the end of the payload.
  endOfStream,

  /// Every other byte: refused.
  undefined,
}

_Kind _kindOf(int opcode) {
  if (opcode >= 240) return opcode == 240 ? _Kind.largeMatch : _Kind.smallMatch;
  if (opcode >= 224) {
    return opcode == 224 ? _Kind.largeLiteral : _Kind.smallLiteral;
  }
  if (opcode >= 208) return _Kind.undefined;
  if (opcode >= 160 && opcode < 192) return _Kind.mediumDistance;
  if (opcode >= 112 && opcode < 128) return _Kind.undefined;
  // What is left (0 to 111, 128 to 159, 192 to 207) is one of the four distance kinds, by the low three bits, apart
  // from the opcodes 6 (the end), 14 and 22 (nothing to do), and 30, 38, 46, 54 and 62 (undefined).
  final low = opcode & 7;
  if (low < 6) return _Kind.smallDistance;
  if (low == 7) return _Kind.largeDistance;
  if (opcode == 6) return _Kind.endOfStream;
  if (opcode == 14 || opcode == 22) return _Kind.noOperation;
  if (opcode < 64) return _Kind.undefined;
  return _Kind.previousDistance;
}

final List<_Kind> _kinds = [for (var i = 0; i < 256; i++) _kindOf(i)];

/// Decodes the payload `src[start, end)` of one `bvxn` block into [out], as `lzvn_decode` does for a block of
/// [rawBytes] decoded bytes. Matches may reach back into everything [out] holds, the earlier blocks' bytes included,
/// and the distance of the previous match starts at 0 in every block.
///
/// The reference stops at the first thing that does not fit; so does this, with a [FormatException], and so it does when
/// the payload does not end exactly with the end of stream, or does not decode to exactly [rawBytes] bytes. It also
/// refuses a match on the previous distance when there is none, which the reference leaves to chance.
void lzvnDecode(
  Uint8List src,
  int start,
  int end,
  LzfseOutput out,
  int rawBytes,
) {
  if (start >= end || rawBytes == 0) {
    throw lzfseError('an LZVN block with no payload or no output');
  }
  final limit = out.length + rawBytes;
  var pos = start;
  var distance = 0;

  Never tooShort() => throw lzfseError(
    'an LZVN instruction needs more bytes than the payload has',
  );
  void addLiteral(int count) {
    if (out.length + count > limit) {
      throw lzfseError(
        'an LZVN block decodes to more than its $rawBytes bytes',
      );
    }
    out.addBytes(src, pos, count);
    pos += count;
  }

  void addMatch(int count) {
    if (distance == 0 || distance > out.length) {
      throw lzfseError(
        'an LZVN match at the distance $distance, with ${out.length} bytes before it',
      );
    }
    if (out.length + count > limit) {
      throw lzfseError(
        'an LZVN block decodes to more than its $rawBytes bytes',
      );
    }
    out.addMatch(distance, count);
  }

  while (true) {
    if (pos >= end) {
      throw lzfseError('an LZVN payload ends without its end-of-stream mark');
    }
    final opcode = src[pos];
    // The reference requires one byte more than an instruction and its literal: the next opcode, or the end mark.
    final left = end - pos;
    switch (_kinds[opcode]) {
      case _Kind.smallDistance:
        final literal = opcode >> 6;
        if (left <= 2 + literal) tooShort();
        distance = ((opcode & 7) << 8) | src[pos + 1];
        pos += 2;
        addLiteral(literal);
        addMatch(((opcode >> 3) & 7) + 3);
      case _Kind.mediumDistance:
        final literal = (opcode >> 3) & 3;
        if (left <= 3 + literal) tooShort();
        final next = src[pos + 1] | (src[pos + 2] << 8);
        final match = (((opcode & 7) << 2) | (next & 3)) + 3;
        distance = next >> 2;
        pos += 3;
        addLiteral(literal);
        addMatch(match);
      case _Kind.largeDistance:
        final literal = opcode >> 6;
        if (left <= 3 + literal) tooShort();
        distance = src[pos + 1] | (src[pos + 2] << 8);
        pos += 3;
        addLiteral(literal);
        addMatch(((opcode >> 3) & 7) + 3);
      case _Kind.previousDistance:
        final literal = opcode >> 6;
        if (left <= 1 + literal) tooShort();
        pos += 1;
        addLiteral(literal);
        addMatch(((opcode >> 3) & 7) + 3);
      case _Kind.smallMatch:
        if (left <= 1) tooShort();
        pos += 1;
        addMatch(opcode & 15);
      case _Kind.largeMatch:
        if (left <= 2) tooShort();
        final match = src[pos + 1] + 16;
        pos += 2;
        addMatch(match);
      case _Kind.smallLiteral:
        final literal = opcode & 15;
        if (left <= 1 + literal) tooShort();
        pos += 1;
        addLiteral(literal);
      case _Kind.largeLiteral:
        if (left <= 2) tooShort();
        final literal = src[pos + 1] + 16;
        if (left <= 2 + literal) tooShort();
        pos += 2;
        addLiteral(literal);
      case _Kind.noOperation:
        if (left <= 1) tooShort();
        pos += 1;
      case _Kind.endOfStream:
        if (left < 8) tooShort();
        pos += 8;
        if (pos != end) {
          throw lzfseError(
            'an LZVN payload has bytes after its end-of-stream mark',
          );
        }
        if (out.length != limit) {
          throw lzfseError(
            'an LZVN block decodes to ${out.length - (limit - rawBytes)} bytes, not the $rawBytes it declares',
          );
        }
        return;
      case _Kind.undefined:
        throw lzfseError(
          'unknown opcode 0x${opcode.toRadixString(16)} in an LZVN payload',
        );
    }
  }
}
