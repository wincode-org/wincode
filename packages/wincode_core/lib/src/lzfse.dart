// lzfse for winCode (ADR-0018, step A): a decoder and a writer of uncompressed blocks.
//
// This file is a Dart port of parts of Apple's open-source LZFSE reference implementation (https://github.com/lzfse/lzfse,
// commit e634ca58b4821d9f3d560cdc6df5dec02ffc93fd): the block layouts of `lzfse_internal.h`, the block loop of
// `lzfse_decode_base.c` and the fallback of `lzfse_encode.c` that writes an uncompressed block. Apple's notice follows,
// as its licence requires of redistributions of the source:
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

import 'lzfse_fse.dart';
import 'lzfse_support.dart';
import 'lzvn.dart';

/// "bvx$": the end of a stream (`LZFSE_ENDOFSTREAM_BLOCK_MAGIC`, 0x24787662).
const int lzfseEndOfStreamMagic = 0x24787662;

/// "bvx-": a block of raw bytes (`LZFSE_UNCOMPRESSED_BLOCK_MAGIC`, 0x2d787662).
const int _uncompressedMagic = 0x2d787662;

/// "bvxn": a block compressed with LZVN (`LZFSE_COMPRESSEDLZVN_BLOCK_MAGIC`, 0x6e787662).
const int lzfseLzvnMagic = 0x6e787662;

/// The most the reference writes as an uncompressed block: it checks `original_size < INT32_MAX`.
const int _maxUncompressedBytes = 0x7ffffffe;

/// Writes [data] as an LZFSE stream that holds no compression at all: one uncompressed block (`bvx-`, a 32-bit count of
/// raw bytes, the bytes) and the end of the stream (`bvx$`). Every LZFSE decoder reads it. It is what the reference
/// writes for an input it cannot shrink, and it makes the stream [data].length + 12 bytes long. All integers are
/// little-endian, as the reference writes them on the little-endian machines it runs on.
///
/// Throws an [ArgumentError] for an input of 2^31 - 1 bytes or more, the limit of the reference's own fallback.
Uint8List lzfseEncodeUncompressed(Uint8List data) {
  if (data.length > _maxUncompressedBytes) {
    throw ArgumentError.value(
      data.length,
      'data.length',
      'is more than the $_maxUncompressedBytes bytes that one uncompressed block holds here',
    );
  }
  final out = Uint8List(data.length + 12);
  final view = ByteData.sublistView(out);
  view.setUint32(0, _uncompressedMagic, Endian.little);
  view.setUint32(4, data.length, Endian.little);
  out.setRange(8, 8 + data.length, data);
  view.setUint32(8 + data.length, lzfseEndOfStreamMagic, Endian.little);
  return out;
}

/// "bvx1": a block compressed with LZFSE, its frequency tables stored as they are (`LZFSE_COMPRESSEDV1_BLOCK_MAGIC`).
const int _compressedV1Magic = 0x31787662;

/// "bvx2": a block compressed with LZFSE, its frequency tables compressed (`LZFSE_COMPRESSEDV2_BLOCK_MAGIC`).
const int lzfseCompressedV2Magic = 0x32787662;

// The symbols and the states of the four FSE streams of a block (lzfse_internal.h).
const int lzfseLSymbols = 20;
const int lzfseMSymbols = 20;
const int lzfseDSymbols = 64;
const int lzfseLiteralSymbols = 256;
const int lzfseLStates = 64;
const int lzfseMStates = 64;
const int lzfseDStates = 256;
const int lzfseLiteralStates = 1024;

/// The most matches a block holds, and the most literal bytes (four for each match).
const int lzfseMatchesPerBlock = 10000;
const int lzfseLiteralsPerBlock = 4 * lzfseMatchesPerBlock;

/// The size of a `bvx1` header: 770 bytes of fields, and two bytes of padding at the end of the C structure.
const int _v1HeaderSize = 772;

/// L, M and D are each a base value that an FSE symbol gives, plus extra bits (`l_extra_bits` and the rest of
/// lzfse_internal.h).
const List<int> lzfseLExtraBits = [
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, //
  2, 3, 5, 8,
];
const List<int> lzfseLBase = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
  16, 20, 28, 60,
];
const List<int> lzfseMExtraBits = [
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, //
  3, 5, 8, 11,
];
const List<int> lzfseMBase = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
  16, 24, 56, 312,
];
final List<int> lzfseDExtraBits = [
  for (var i = 0; i < lzfseDSymbols; i++) i ~/ 4,
];
const List<int> lzfseDBase = [
  0, 1, 2, 3, 4, 6, 8, 10, 12, 16, //
  20, 24, 28, 36, 44, 52, 60, 76, 92, 108, //
  124, 156, 188, 220, 252, 316, 380, 444, 508, 636, //
  764, 892, 1020, 1276, 1532, 1788, 2044, 2556, 3068, 3580, //
  4092, 5116, 6140, 7164, 8188, 10236, 12284, 14332, 16380, 20476, //
  24572, 28668, 32764, 40956, 49148, 57340, 65532, 81916, 98300, 114684, //
  131068, 163836, 196604, 229372,
];

/// How the compressed frequency table of a `bvx2` header stores a value: the number of bits it takes and the value, by
/// the low five bits of what comes next (`lzfse_decode_v1_freq_value`). A value of -1 is one of the two long forms.
const List<int> _freqBits = [
  2, 3, 2, 5, 2, 3, 2, 8, 2, 3, 2, 5, 2, 3, 2, 14, //
  2, 3, 2, 5, 2, 3, 2, 8, 2, 3, 2, 5, 2, 3, 2, 14,
];
const List<int> _freqValue = [
  0, 2, 1, 4, 0, 3, 1, -1, 0, 2, 1, 5, 0, 3, 1, -1, //
  0, 2, 1, 6, 0, 3, 1, -1, 0, 2, 1, 7, 0, 3, 1, -1,
];

/// What the header of a compressed block says (the fields of `lzfse_compressed_block_header_v1`).
class _BlockHeader {
  _BlockHeader({
    required this.rawBytes,
    required this.literals,
    required this.matches,
    required this.literalPayloadBytes,
    required this.lmdPayloadBytes,
    required this.literalBits,
    required this.literalStates,
    required this.lmdBits,
    required this.lState,
    required this.mState,
    required this.dState,
    required this.lFreq,
    required this.mFreq,
    required this.dFreq,
    required this.literalFreq,
  });

  /// The bytes the block decodes to.
  final int rawBytes;

  /// The literal bytes of the block (padded to a multiple of 4) and its number of matches.
  final int literals;
  final int matches;
  final int literalPayloadBytes;
  final int lmdPayloadBytes;

  /// The unused bits of the first word of each of the two streams, as `fse_in_init` takes them.
  final int literalBits;
  final int lmdBits;
  final List<int> literalStates;
  final int lState;
  final int mState;
  final int dState;
  final Uint16List lFreq;
  final Uint16List mFreq;
  final Uint16List dFreq;
  final Uint16List literalFreq;
}

/// `size` bits of [value] from the bit [offset] (`get_field`).
int _field(int value, int offset, int size) =>
    (value >>> offset) & ((1 << size) - 1);

/// Reads the header of a `bvx1` block at [pos]: the structure of 772 bytes, little-endian.
_BlockHeader _readV1Header(ByteData view, int pos) {
  Uint16List freqs(int offset, int count) => Uint16List.fromList([
    for (var i = 0; i < count; i++)
      view.getUint16(pos + offset + 2 * i, Endian.little),
  ]);
  return _BlockHeader(
    rawBytes: view.getUint32(pos + 4, Endian.little),
    literals: view.getUint32(pos + 12, Endian.little),
    matches: view.getUint32(pos + 16, Endian.little),
    literalPayloadBytes: view.getUint32(pos + 20, Endian.little),
    lmdPayloadBytes: view.getUint32(pos + 24, Endian.little),
    literalBits: view.getInt32(pos + 28, Endian.little),
    literalStates: [
      for (var i = 0; i < 4; i++)
        view.getUint16(pos + 32 + 2 * i, Endian.little),
    ],
    lmdBits: view.getInt32(pos + 40, Endian.little),
    lState: view.getUint16(pos + 44, Endian.little),
    mState: view.getUint16(pos + 46, Endian.little),
    dState: view.getUint16(pos + 48, Endian.little),
    lFreq: freqs(50, lzfseLSymbols),
    mFreq: freqs(90, lzfseMSymbols),
    dFreq: freqs(130, lzfseDSymbols),
    literalFreq: freqs(258, lzfseLiteralSymbols),
  );
}

/// Reads the header of a `bvx2` block at [pos], [size] bytes long (`lzfse_decode_v1` applied to the packed header): the
/// numbers are packed in three 64-bit fields, and the frequency tables after them are compressed.
_BlockHeader _readV2Header(Uint8List stream, ByteData view, int pos, int size) {
  final v0 = view.getUint64(pos + 8, Endian.little);
  final v1 = view.getUint64(pos + 16, Endian.little);
  final v2 = view.getUint64(pos + 24, Endian.little);

  // The frequencies of the four tables (L, M, D and the literals), one after the other, from a bit stream that must end
  // exactly with the header. A header of 32 bytes has none: every table is empty.
  final freq = Uint16List(
    lzfseLSymbols + lzfseMSymbols + lzfseDSymbols + lzfseLiteralSymbols,
  );
  var at = pos + 32;
  final end = pos + size;
  if (at != end) {
    var accum = 0;
    var accumBits = 0;
    for (var i = 0; i < freq.length; i++) {
      while (at < end && accumBits + 8 <= 32) {
        accum |= stream[at] << accumBits;
        accumBits += 8;
        at++;
      }
      final index = accum & 31;
      final bits = _freqBits[index];
      var value = _freqValue[index];
      if (bits == 8) {
        value = 8 + ((accum >> 4) & 0xF);
      } else if (bits == 14) {
        value = 24 + ((accum >> 4) & 0x3FF);
      }
      if (bits > accumBits) {
        throw lzfseError(
          'the compressed frequency tables of a block run past its header',
        );
      }
      freq[i] = value;
      accum >>= bits;
      accumBits -= bits;
    }
    if (accumBits >= 8 || at != end) {
      throw lzfseError(
        'the compressed frequency tables of a block do not end with its header',
      );
    }
  }

  return _BlockHeader(
    rawBytes: view.getUint32(pos + 4, Endian.little),
    literals: _field(v0, 0, 20),
    literalPayloadBytes: _field(v0, 20, 20),
    matches: _field(v0, 40, 20),
    literalBits: _field(v0, 60, 3) - 7,
    literalStates: [for (var i = 0; i < 4; i++) _field(v1, 10 * i, 10)],
    lmdPayloadBytes: _field(v1, 40, 20),
    lmdBits: _field(v1, 60, 3) - 7,
    lState: _field(v2, 32, 10),
    mState: _field(v2, 42, 10),
    dState: _field(v2, 52, 10),
    lFreq: Uint16List.sublistView(freq, 0, lzfseLSymbols),
    mFreq: Uint16List.sublistView(
      freq,
      lzfseLSymbols,
      lzfseLSymbols + lzfseMSymbols,
    ),
    dFreq: Uint16List.sublistView(
      freq,
      lzfseLSymbols + lzfseMSymbols,
      lzfseLSymbols + lzfseMSymbols + lzfseDSymbols,
    ),
    literalFreq: Uint16List.sublistView(
      freq,
      lzfseLSymbols + lzfseMSymbols + lzfseDSymbols,
    ),
  );
}

/// Decodes the compressed block (`bvx1` or `bvx2`) at [pos] into [out], and returns the position after it.
///
/// The block is two FSE streams, each read from its end towards its start: the literals (four interleaved streams of
/// plain bytes) and the L, M, D triples. Each triple says to copy L literals, then M bytes from D bytes back, and a D of
/// 0 means the distance of the triple before it. Matches may reach back into earlier blocks.
int _decodeFseBlock(
  Uint8List stream,
  ByteData view,
  int pos,
  bool packed,
  LzfseOutput out,
) {
  final int headerSize;
  final _BlockHeader h;
  if (packed) {
    // The fixed part, then the whole header: its size is the low 32 bits of the third packed field.
    if (pos + 32 > stream.length) {
      throw lzfseError('a compressed block with a truncated header');
    }
    headerSize = view.getUint32(pos + 24, Endian.little);
    if (headerSize < 32 || pos + headerSize > stream.length) {
      throw lzfseError(
        'a compressed block whose header of $headerSize bytes does not fit the stream',
      );
    }
    h = _readV2Header(stream, view, pos, headerSize);
  } else {
    headerSize = _v1HeaderSize;
    if (pos + headerSize > stream.length) {
      throw lzfseError('a compressed block with a truncated header');
    }
    h = _readV1Header(view, pos);
  }
  // The whole block must be in the stream (the reference requires it too).
  final literalStart = pos + headerSize;
  final lmdStart = literalStart + h.literalPayloadBytes;
  final lmdEnd = lmdStart + h.lmdPayloadBytes;
  if (lmdEnd > stream.length) {
    throw lzfseError(
      'a compressed block whose payload is more than the stream has left',
    );
  }
  // What lzfse_check_block_header_v1 requires.
  if (h.literals > lzfseLiteralsPerBlock ||
      h.matches > lzfseMatchesPerBlock ||
      h.literalStates.any((s) => s >= lzfseLiteralStates) ||
      h.lState >= lzfseLStates ||
      h.mState >= lzfseMStates ||
      h.dState >= lzfseDStates) {
    throw lzfseError('a compressed block header with a value out of range');
  }

  final literalDecoder = FseDecoder(lzfseLiteralStates, h.literalFreq);
  final lDecoder = FseValueDecoder(
    lzfseLStates,
    h.lFreq,
    lzfseLExtraBits,
    lzfseLBase,
  );
  final mDecoder = FseValueDecoder(
    lzfseMStates,
    h.mFreq,
    lzfseMExtraBits,
    lzfseMBase,
  );
  final dDecoder = FseValueDecoder(
    lzfseDStates,
    h.dFreq,
    lzfseDExtraBits,
    lzfseDBase,
  );

  // The literals: four interleaved streams, so a multiple of four of them is always decoded.
  final literals = Uint8List((h.literals + 3) & ~3);
  final literalInput = FseInput(stream, h.literalBits, lmdStart, 0, 0);
  var s0 = h.literalStates[0];
  var s1 = h.literalStates[1];
  var s2 = h.literalStates[2];
  var s3 = h.literalStates[3];
  for (var i = 0; i < literals.length; i += 4) {
    literalInput.flush();
    var r = literalDecoder.next(literalInput, s0);
    s0 = r >> 8;
    literals[i] = r & 0xFF;
    r = literalDecoder.next(literalInput, s1);
    s1 = r >> 8;
    literals[i + 1] = r & 0xFF;
    r = literalDecoder.next(literalInput, s2);
    s2 = r >> 8;
    literals[i + 2] = r & 0xFF;
    r = literalDecoder.next(literalInput, s3);
    s3 = r >> 8;
    literals[i + 3] = r & 0xFF;
  }

  // The triples. The first one's distance may not be 0 (the reference starts from a distance that no match can have).
  final input = FseInput(stream, h.lmdBits, lmdEnd, lmdStart, 0);
  var lState = h.lState;
  var mState = h.mState;
  var dState = h.dState;
  var distance = -1;
  var literalAt = 0;
  final blockStart = out.length;
  for (var i = 0; i < h.matches; i++) {
    input.flush();
    var r = lDecoder.next(input, lState);
    lState = r >>> 32;
    final l = r & 0xFFFFFFFF;
    r = mDecoder.next(input, mState);
    mState = r >>> 32;
    final m = r & 0xFFFFFFFF;
    r = dDecoder.next(input, dState);
    dState = r >>> 32;
    final newDistance = r & 0xFFFFFFFF;
    if (newDistance != 0) distance = newDistance;
    if (literalAt + l > literals.length) {
      throw lzfseError(
        'a compressed block uses more literal bytes than it holds',
      );
    }
    if (distance < 0 || distance > out.length + l) {
      throw lzfseError(
        'a match at the distance $distance, with ${out.length + l} bytes before it',
      );
    }
    out.addBytes(literals, literalAt, l);
    literalAt += l;
    out.addMatch(distance, m);
  }
  if (out.length - blockStart != h.rawBytes) {
    throw lzfseError(
      'a compressed block decodes to ${out.length - blockStart} bytes, not the ${h.rawBytes} it declares',
    );
  }
  return lmdEnd;
}

/// Decodes an LZFSE stream, as `lzfse_decode_buffer` does: blocks one after the other until the end of the stream
/// (`bvx$`), which must be the last four bytes. [maxOutputBytes] stops a stream that decodes to more than that many
/// bytes, before it is made.
///
/// Stricter than the reference in a few ways, on purpose (`third_party/README.md` lists them): bytes after the end of the
/// stream are an error, a compressed block must decode to exactly the size its header declares, an LZVN match needs a
/// distance that was set, and a block may not use more literals than it holds or enter an FSE state that no symbol has.
/// Every failure is a [FormatException].
Uint8List lzfseDecode(Uint8List stream, {int? maxOutputBytes}) {
  final view = ByteData.sublistView(stream);
  final out = LzfseOutput(maxOutputBytes, stream.length * 2);
  var pos = 0;
  while (true) {
    if (pos + 4 > stream.length) {
      throw lzfseError('the stream ends without its end-of-stream block');
    }
    final magic = view.getUint32(pos, Endian.little);
    switch (magic) {
      case lzfseEndOfStreamMagic:
        pos += 4;
        if (pos != stream.length) {
          throw lzfseError(
            '${stream.length - pos} bytes after the end of the stream',
          );
        }
        return out.result();
      case _uncompressedMagic:
        if (pos + 8 > stream.length) {
          throw lzfseError('an uncompressed block with a truncated header');
        }
        final count = view.getUint32(pos + 4, Endian.little);
        pos += 8;
        if (count > stream.length - pos) {
          throw lzfseError(
            'an uncompressed block of $count bytes, but ${stream.length - pos} are left',
          );
        }
        out.addBytes(stream, pos, count);
        pos += count;
      case lzfseLzvnMagic:
        // The header: the magic, the decoded size and the payload size, three 32-bit integers.
        if (pos + 12 > stream.length) {
          throw lzfseError('an LZVN block with a truncated header');
        }
        final rawBytes = view.getUint32(pos + 4, Endian.little);
        final payloadBytes = view.getUint32(pos + 8, Endian.little);
        pos += 12;
        if (payloadBytes > stream.length - pos) {
          throw lzfseError(
            'an LZVN block of $payloadBytes payload bytes, but ${stream.length - pos} are left',
          );
        }
        lzvnDecode(stream, pos, pos + payloadBytes, out, rawBytes);
        pos += payloadBytes;
      case _compressedV1Magic:
        pos = _decodeFseBlock(stream, view, pos, false, out);
      case lzfseCompressedV2Magic:
        pos = _decodeFseBlock(stream, view, pos, true, out);
      default:
        throw lzfseError(
          'the block magic 0x${magic.toRadixString(16)} is unknown',
        );
    }
  }
}
