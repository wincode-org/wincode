// The encoder of lzfse (ADR-0018, step B).
//
// This file is a Dart port of parts of Apple's open-source LZFSE reference implementation
// (https://github.com/lzfse/lzfse, commit e634ca58b4821d9f3d560cdc6df5dec02ffc93fd): `lzfse_encode.c`,
// `lzfse_encode_base.c` and `lzfse_encode_tables.h`, with the defaults of `lzfse_tunables.h`. Apple's notice follows, as
// its licence requires of redistributions of the source:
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

import 'dart:math';
import 'dart:typed_data';

import 'lzfse.dart';
import 'lzfse_fse.dart';
import 'lzvn_encode.dart';

/// Compresses [data] into an LZFSE stream, as Apple's `lzfse_encode_buffer` does with an output buffer of
/// [data].length + 12 bytes. That is the length of the stream of [lzfseEncodeUncompressed], which is what comes out when
/// the compressed one does not fit. So no input fails, and no stream is longer than that.
Uint8List lzfseEncode(Uint8List data) {
  // LZVN takes no fewer than 8 bytes, and lzfse takes over at LZFSE_ENCODE_LZVN_THRESHOLD.
  final compressed = data.length < 8
      ? null
      : data.length < 4096
      ? _encodeLzvn(data)
      : _LzfseEncoder(data).encode();
  return compressed ?? lzfseEncodeUncompressed(data);
}

/// One block of LZVN and the end of the stream, or null when that takes more than [data].length + 12 bytes.
Uint8List? _encodeLzvn(Uint8List data) {
  final out = Uint8List(data.length + 12);
  // The magic, the decoded size and the payload's size stand before the payload, and the end of the stream after it.
  final size = lzvnEncode(data, out, 12, out.length - 16);
  if (size == 0) return null;
  ByteData.sublistView(out)
    ..setUint32(0, lzfseLzvnMagic, Endian.little)
    ..setUint32(4, data.length, Endian.little)
    ..setUint32(8, size, Endian.little)
    ..setUint32(12 + size, lzfseEndOfStreamMagic, Endian.little);
  return out.sublist(0, 16 + size);
}

/// `LZFSE_ENCODE_HASH_BITS`, and the four positions that are kept for each hash (`LZFSE_ENCODE_HASH_WIDTH`).
const int _hashBits = 14;
const int _positions = 4;

/// A match of at least this length is written at once (`LZFSE_ENCODE_GOOD_MATCH`).
const int _goodMatch = 40;

/// The most that one L, M or D holds (`LZFSE_ENCODE_MAX_L_VALUE` and the others).
const int _maxL = 315;
const int _maxM = 2359;
const int _maxD = 262139;

/// The size of the reference's `bvx2` header structure, with two bytes for each frequency. The packed header is shorter,
/// but the encoder does not begin a block without this much room.
const int _fullHeaderSize = 752;

/// The symbol of every value from 0 to [last]: the last one whose base value is not above it (`l_base_from_value` and
/// the others).
Uint8List _symbols(List<int> base, int last) {
  final out = Uint8List(last + 1);
  for (var symbol = 0; symbol < base.length; symbol++) {
    out.fillRange(base[symbol], last + 1, symbol);
  }
  return out;
}

final Uint8List _lSymbolOf = _symbols(lzfseLBase, _maxL);
final Uint8List _mSymbolOf = _symbols(lzfseMBase, _maxM);
final Uint8List _dSymbolOf = _symbols(lzfseDBase, _maxD);

/// A match (`lzfse_match`): the [length] bytes at [at] are the same as those at [from].
typedef _Match = ({int at, int from, int length});

/// The encoder of `bvx2` blocks (`lzfse_encoder_state`). Every method that returns a bool returns false when the output
/// is full, and then the whole stream is given up.
class _LzfseEncoder {
  _LzfseEncoder(this._source)
    : _view = ByteData.sublistView(_source),
      _out = Uint8List(_source.length + 12);

  final Uint8List _source;
  final ByteData _view;
  final Uint8List _out;

  /// Where the next byte of [_out] goes.
  int _at = 0;

  /// The first byte of [_source] that no match of the block covers yet.
  int _literal = 0;

  // The block that is being collected: its literal bytes, and an L, an M and a D for each match.
  final Uint8List _literals = Uint8List(lzfseLiteralsPerBlock);
  int _literalCount = 0;
  final Int32List _l = Int32List(lzfseMatchesPerBlock);
  final Int32List _m = Int32List(lzfseMatchesPerBlock);
  final Int32List _d = Int32List(lzfseMatchesPerBlock);
  int _matchCount = 0;

  /// The stream, or null when it does not fit.
  Uint8List? encode() {
    if (!_findMatches()) return null;
    final left = _source.length - _literal;
    if (left > 0 && !_addLiterals(left)) return null;
    if (!_writeBlock() || _at + 4 > _out.length) return null;
    ByteData.sublistView(_out)
        .setUint32(_at, lzfseEndOfStreamMagic, Endian.little);
    return _out.sublist(0, _at + 4);
  }

  /// Goes over the source once (`lzfse_encode_base`, and the pending match of `lzfse_encode_finish`).
  bool _findMatches() {
    final source = _source;
    // The table is filled with a position that is too far back for any match.
    final positions = Int32List(_positions << _hashBits)
      ..fillRange(0, _positions << _hashBits, -4 * _maxD);
    final values = Uint32List(_positions << _hashBits);
    _Match? pending;
    for (var at = 0; at < source.length - 8; at++) {
      final value = _view.getUint32(at, Endian.little);
      final line =
          ((value * 2654435761 & 0xFFFFFFFF) >> (32 - _hashBits)) * _positions;
      if (at >= _literal) {
        var length = 0;
        var from = 0;
        for (var k = line; k < line + _positions; k++) {
          if (values[k] != value || positions[k] + _maxD < at) continue;
          final same = _sameLength(positions[k], at);
          if (same > length) {
            length = same;
            from = positions[k];
          }
        }
        if (length == 0) {
          if (at - _literal > 8 * _maxL) {
            // Many literals wait: some have to go, so that they fit a block.
            if (pending != null) {
              if (!_addMatch(pending)) return false;
              pending = null;
            } else if (!_addLiterals(_maxL)) {
              return false;
            }
          }
        } else {
          length = min(length, 100 * _maxM);
          var begin = at;
          while (begin > _literal &&
              from > 0 &&
              source[from - 1] == source[begin - 1]) {
            begin--;
            from--;
          }
          final match = (at: begin, from: from, length: length + at - begin);
          final waiting = pending;
          if (match.length >= _goodMatch) {
            if (!_addMatch(match)) return false;
            pending = null;
          } else if (waiting == null) {
            pending = match;
          } else if (waiting.at + waiting.length <= match.at) {
            if (!_addMatch(waiting)) return false;
            pending = match;
          } else {
            // The two overlap: the longer one is written, and the other one dropped.
            if (!_addMatch(match.length > waiting.length ? match : waiting)) {
              return false;
            }
            pending = null;
          }
        }
      }
      // The newest position first; the oldest one goes.
      for (var k = line + _positions - 1; k > line; k--) {
        positions[k] = positions[k - 1];
        values[k] = values[k - 1];
      }
      positions[line] = at;
      values[line] = value;
    }
    return pending == null || _addMatch(pending);
  }

  /// How many bytes at [at] are the same as those at [from], of which the first four are. It does not look at the last
  /// bytes of the source.
  int _sameLength(int from, int at) {
    final most = _source.length - at - 8;
    var length = 4;
    while (length < most) {
      final difference =
          _view.getUint64(from + length, Endian.little) ^
          _view.getUint64(at + length, Endian.little);
      if (difference != 0) {
        // The lowest bit that differs is in the first byte that does.
        return length + (((difference & -difference).bitLength - 1) >> 3);
      }
      length += 8;
    }
    return length;
  }

  /// The next [count] bytes as literals (`lzfse_backend_literals`): a match of no bytes, at a distance of 1.
  bool _addLiterals(int count) {
    final at = _literal + count;
    return _addMatch((at: at, from: at - 1, length: 0));
  }

  /// Adds the literals before [match], and the match, to the block. When it is full, it is written first, and the next
  /// one takes them (`lzfse_backend_match`).
  bool _addMatch(_Match match) =>
      _collect(match) || _writeBlock() && _collect(match);

  /// Splits [match] into triples that each hold as much as an L and an M can (`lzfse_push_match`). Returns false, and
  /// changes nothing, when the block has no room for all of them.
  bool _collect(_Match match) {
    final (:at, :from, length: m) = match;
    final (matchesBefore, literalsBefore, literalBefore) = (
      _matchCount,
      _literalCount,
      _literal,
    );
    var literals = at - _literal;
    var length = m;
    var fits = true;
    while (fits && literals > _maxL) {
      fits = _collectTriple(_maxL, 0, 1);
      literals -= _maxL;
    }
    while (fits && length > _maxM) {
      fits = _collectTriple(literals, _maxM, at - from);
      literals = 0;
      length -= _maxM;
    }
    if (fits && (literals > 0 || length > 0)) {
      fits = _collectTriple(literals, length, at - from);
    }
    if (!fits) {
      _matchCount = matchesBefore;
      _literalCount = literalsBefore;
      _literal = literalBefore;
    }
    return fits;
  }

  /// `lzfse_push_lmd`, with the reference's margins: they decide where a block ends.
  bool _collectTriple(int l, int m, int d) {
    if (_matchCount + 1 + 8 > lzfseMatchesPerBlock ||
        _literalCount + l + 16 > lzfseLiteralsPerBlock) {
      return false;
    }
    _l[_matchCount] = l;
    _m[_matchCount] = m;
    _d[_matchCount] = d;
    _matchCount++;
    _literals.setRange(_literalCount, _literalCount + l, _source, _literal);
    _literalCount += l;
    _literal += l + m;
    return true;
  }

  /// Writes the block that was collected, if there is anything in it, and starts a new one (`lzfse_encode_matches`).
  bool _writeBlock() {
    if (_literalCount == 0 && _matchCount == 0) return true;
    // Four streams of literals are written next to each other, so there is a multiple of four of them.
    while (_literalCount & 3 != 0) {
      _literals[_literalCount++] = 0;
    }

    final lCount = Uint32List(lzfseLSymbols);
    final mCount = Uint32List(lzfseMSymbols);
    final dCount = Uint32List(lzfseDSymbols);
    final literalCount = Uint32List(lzfseLiteralSymbols);
    var rawBytes = 0;
    var distance = 0;
    for (var i = 0; i < _matchCount; i++) {
      // A distance of 0 says that it is the one of the match before.
      if (_d[i] == distance) {
        _d[i] = 0;
      } else {
        distance = _d[i];
      }
      rawBytes += _l[i] + _m[i];
      lCount[_lSymbolOf[_l[i]]]++;
      mCount[_mSymbolOf[_m[i]]]++;
      dCount[_dSymbolOf[_d[i]]]++;
    }
    for (var i = 0; i < _literalCount; i++) {
      literalCount[_literals[i]]++;
    }
    final lFreq = normalizedFrequencies(lzfseLStates, lCount);
    final mFreq = normalizedFrequencies(lzfseMStates, mCount);
    final dFreq = normalizedFrequencies(lzfseDStates, dCount);
    final literalFreq = normalizedFrequencies(lzfseLiteralStates, literalCount);

    final start = _at;
    if (start + _fullHeaderSize > _out.length) return false;
    final header = FseOutput(_out, start + 32);
    for (final freq in [lFreq, mFreq, dFreq, literalFreq]) {
      for (final value in freq) {
        final (bits, code) = _frequencyCode(value);
        header
          ..push(bits, code)
          ..flush();
      }
    }
    header.finish();

    // Both payloads are written from the last symbol to the first, so that they are read from the first to the last.
    final literalEncoder = FseEncoder(lzfseLiteralStates, literalFreq);
    final literalOut = FseOutput(_out, header.at);
    final states = [0, 0, 0, 0];
    for (var i = _literalCount; i > 0; i -= 4) {
      if (literalOut.at + 16 > _out.length) return false;
      for (var k = 3; k >= 0; k--) {
        states[k] = literalEncoder.next(
          literalOut,
          _literals[i - 4 + k],
          states[k],
        );
      }
      literalOut.flush();
    }
    final literalBits = literalOut.finish();

    if (literalOut.at + 8 > _out.length) return false;
    _out.fillRange(literalOut.at, literalOut.at + 8, 0);
    final lEncoder = FseEncoder(lzfseLStates, lFreq);
    final mEncoder = FseEncoder(lzfseMStates, mFreq);
    final dEncoder = FseEncoder(lzfseDStates, dFreq);
    final out = FseOutput(_out, literalOut.at + 8);
    for (var i = _matchCount - 1; i >= 0; i--) {
      if (out.at + 16 > _out.length) return false;
      final d = _dSymbolOf[_d[i]];
      out.push(lzfseDExtraBits[d], _d[i] - lzfseDBase[d]);
      dEncoder.encode(out, d);
      final m = _mSymbolOf[_m[i]];
      out.push(lzfseMExtraBits[m], _m[i] - lzfseMBase[m]);
      mEncoder.encode(out, m);
      final l = _lSymbolOf[_l[i]];
      out.push(lzfseLExtraBits[l], _l[i] - lzfseLBase[l]);
      lEncoder.encode(out, l);
      out.flush();
    }
    final lmdBits = out.finish();

    // The fields that `_readV2Header` reads.
    ByteData.sublistView(_out)
      ..setUint32(start, lzfseCompressedV2Magic, Endian.little)
      ..setUint32(start + 4, rawBytes, Endian.little)
      ..setUint64(
        start + 8,
        _literalCount |
            (literalOut.at - header.at) << 20 |
            _matchCount << 40 |
            (7 + literalBits) << 60,
        Endian.little,
      )
      ..setUint64(
        start + 16,
        states[0] |
            states[1] << 10 |
            states[2] << 20 |
            states[3] << 30 |
            (out.at - literalOut.at) << 40 |
            (7 + lmdBits) << 60,
        Endian.little,
      )
      ..setUint64(
        start + 24,
        header.at - start |
            lEncoder.state << 32 |
            mEncoder.state << 42 |
            dEncoder.state << 52,
        Endian.little,
      );
    _at = out.at;
    _literalCount = 0;
    _matchCount = 0;
    return true;
  }
}

/// How a `bvx2` header stores the frequency [value]: a number of bits, and the bits (`lzfse_encode_v1_freq_value`).
(int, int) _frequencyCode(int value) => switch (value) {
  0 => (2, 0),
  1 => (2, 2),
  2 => (3, 1),
  3 => (3, 5),
  < 8 => (5, 3 + ((value - 4) << 3)),
  < 24 => (8, 7 + ((value - 8) << 4)),
  _ => (14, 15 + ((value - 24) << 4)),
};
