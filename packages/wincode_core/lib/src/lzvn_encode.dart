// The LZVN encoder of lzfse (ADR-0018, step B): the payload of a `bvxn` block.
//
// This file is a Dart port of Apple's open-source LZFSE reference implementation (https://github.com/lzfse/lzfse, commit
// e634ca58b4821d9f3d560cdc6df5dec02ffc93fd): `lzvn_encode_base.c`, with the constants of `lzvn_encode_base.h`. Apple's
// notice follows, as its licence requires of redistributions of the source:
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

/// `LZVN_ENCODE_HASH_VALUES`, and the four positions that are kept for each hash.
const int _hashValues = 1 << 14;
const int _positions = 4;

/// The last bytes of the input, at which no match starts (`LZVN_ENCODE_MIN_MARGIN`).
const int _margin = 8;

/// How many literal bytes may wait before some are written (`LZVN_ENCODE_MAX_LITERAL_BACKLOG`), and the most that one
/// instruction holds.
const int _literalBacklog = 400;
const int _longest = 271;

/// The size of the end-of-stream instruction.
const int _endBytes = 8;

/// The four bytes of [bytes] at [at], little-endian.
int _load4(Uint8List bytes, int at) =>
    bytes[at] | bytes[at + 1] << 8 | bytes[at + 2] << 16 | bytes[at + 3] << 24;

/// How many bytes are the same in two values whose difference (XOR) is [diff], from the lowest one up (`nmatch4`).
int _sameBytes(int diff) => diff & 0xFF != 0
    ? 0
    : diff & 0xFF00 != 0
    ? 1
    : diff & 0xFF0000 != 0
    ? 2
    : diff != 0
    ? 3
    : 4;

/// A match (`lzvn_match_info`): the bytes from [begin] to [end] are the same as those [distance] bytes before. [gain] is
/// its length without what its distance takes.
typedef _Match = ({int begin, int end, int distance, int gain});

/// Writes the LZVN payload of [source] to [out] from [from] on, in at most [room] bytes. Returns its length, or 0 when it
/// does not fit (`lzvn_encode_buffer`).
///
/// [source] has 8 to 4,095 bytes: lzfse takes over above that (`LZFSE_ENCODE_LZVN_THRESHOLD`). So no distance is too long
/// for an instruction, and the reference's checks for that are not here.
int lzvnEncode(Uint8List source, Uint8List out, int from, int room) =>
    room < _endBytes ? 0 : _LzvnEncoder(source, out, from, room).encode();

class _LzvnEncoder {
  _LzvnEncoder(this._source, this._out, this._from, int room)
    : _at = _from,
      _end = _from + room - _endBytes;

  final Uint8List _source;
  final Uint8List _out;
  final int _from;

  /// Where the next instruction goes, and the first byte that none may reach.
  int _at;
  final int _end;

  /// The first byte of [_source] that no instruction covers yet.
  int _literal = 0;

  /// The distance of the last match that was written, or 0.
  int _distance = 0;

  int encode() {
    _writeMatches();
    // Everything that no instruction covers yet, also after a match that had no room.
    if (!_writeLiteral(_source.length - _literal)) return 0;
    _out.fillRange(_at, _at + _endBytes, 0);
    _out[_at] = 0x06;
    return _at + _endBytes - _from;
  }

  /// `lzvn_encode`: goes over the source once, and writes matches and long literals. It ends early when there is no room.
  void _writeMatches() {
    final source = _source;
    // The table is filled with the first position, at which no match is ever found: it is not before any other.
    final positions = Int32List(_hashValues * _positions);
    final values = Uint32List(_hashValues * _positions)
      ..fillRange(0, _hashValues * _positions, _load4(source, 0));
    _Match? pending;
    for (var at = 0; at < source.length - _margin; at++) {
      final value = _load4(source, at);
      final line =
          (((value & 0xFFFFFF) * (1 + (1 << 6) + (1 << 12))) >> 12) %
          _hashValues *
          _positions;
      if (at >= _literal) {
        _Match? incoming;
        void check(int before, int same, {bool isPrevious = false}) {
          final found = _find(before, at, same, isPrevious: isPrevious);
          if (found == null) return;
          final best = incoming;
          if (best == null ||
              found.gain > best.gain ||
              found.gain == best.gain && found.end > best.end + 1) {
            incoming = found;
          }
        }

        for (var k = 0; k < _positions; k++) {
          check(positions[line + k], _sameBytes(values[line + k] ^ value));
        }
        if (_distance != 0) {
          final before = at - _distance;
          check(
            before,
            _sameBytes(_load4(source, before) ^ value),
            isPrevious: true,
          );
        }

        final next = incoming;
        final waiting = pending;
        if (next == null) {
          if (at - _literal >= _literalBacklog) {
            if (waiting != null) {
              if (!_writeMatch(waiting)) return;
              pending = null;
            } else if (!_writeLiteral(_longest)) {
              return;
            }
          }
        } else if (waiting == null) {
          pending = next;
        } else if (waiting.end <= next.begin) {
          if (!_writeMatch(waiting)) return;
          pending = next;
        } else {
          // The two overlap: the better one is written, and the other one dropped.
          if (!_writeMatch(next.gain > waiting.gain ? next : waiting)) return;
          pending = null;
        }
      }
      // The newest position first; the oldest one goes.
      for (var k = _positions - 1; k > 0; k--) {
        positions[line + k] = positions[line + k - 1];
        values[line + k] = values[line + k - 1];
      }
      positions[line] = at;
      values[line] = value;
    }
  }

  /// The match of the bytes at [at] with those at [before], of which the first [same] are known to be equal, or null when
  /// it has fewer than three (`lzvn_find_matchN`). It is made longer in both directions, backwards over literals only. A
  /// distance takes two or three bytes, of which one is left when it [isPrevious], the one of the match before.
  _Match? _find(int before, int at, int same, {required bool isPrevious}) {
    final distance = at - before;
    if (same < 3 || distance <= 0) return null;
    final source = _source;
    var end = at + same;
    while (same == 4 && end + 4 < source.length) {
      same = _sameBytes(_load4(source, end) ^ _load4(source, end - distance));
      end += same;
    }
    var begin = at;
    while (begin > distance &&
        begin > _literal &&
        source[begin - 1] == source[begin - 1 - distance]) {
      begin--;
    }
    return (
      begin: begin,
      end: end,
      distance: distance,
      gain:
          end -
          begin -
          (isPrevious
              ? 1
              : distance < 0x600
              ? 2
              : 3),
    );
  }

  /// Writes the literals before [match], and the match (`lzvn_emit_match`). Returns false when there is no room.
  bool _writeMatch(_Match match) {
    final (:begin, :end, :distance, gain: _) = match;
    final out = _out;
    var at = _at;
    var literal = _literal;
    var literals = begin - literal;
    void copy(int count) {
      out.setRange(at, at + count, _source, literal);
      at += count;
      literal += count;
      literals -= count;
    }

    while (literals > 15) {
      final count = literals < _longest ? literals : _longest;
      if (at + count + 10 >= _end) return false;
      out[at++] = 0xE0;
      out[at++] = count - 16;
      copy(count);
    }
    if (literals > 3) {
      if (at + literals + 10 >= _end) return false;
      out[at++] = 0xE0 + literals;
      copy(literals);
    }
    // The first instruction of the match takes the last literals, of which there are at most three, and 3 to 10 bytes of
    // the match: what is over 3 goes into three bits.
    var left = end - begin;
    var count = left <= 10 - 2 * literals ? left : 10 - 2 * literals;
    left -= count;
    count -= 3;
    if (at + 8 >= _end) return false;
    if (distance == _distance) {
      out[at++] = literals == 0
          ? 0xF0 + count + 3
          : (literals << 6) + (count << 3) + 6;
    } else if (distance < 2048 - 2 * 256) {
      out[at++] = (distance >> 8) + (literals << 6) + (count << 3);
      out[at++] = distance & 0xFF;
    } else if (left == 0 || count + 3 + left > 34) {
      out[at++] = (literals << 6) + (count << 3) + 7;
      out[at++] = distance & 0xFF;
      out[at++] = distance >> 8;
    } else {
      count += left;
      left = 0;
      out[at++] = 0xA0 + (count >> 2) + (literals << 3);
      final low = distance << 2 | count & 3;
      out[at++] = low & 0xFF;
      out[at++] = low >> 8;
    }
    copy(literals);
    while (left > 15) {
      if (at + 2 >= _end) return false;
      final more = left < _longest ? left : _longest;
      out[at++] = 0xF0;
      out[at++] = more - 16;
      left -= more;
    }
    if (left > 0) {
      if (at + 1 >= _end) return false;
      out[at++] = 0xF0 + left;
    }
    if (at >= _end) return false;
    _at = at;
    _literal = end;
    _distance = distance;
    return true;
  }

  /// Writes the next [count] bytes of the source as literals (`lzvn_emit_literal`). Returns false when there is no room.
  bool _writeLiteral(int count) {
    var at = _at;
    var literal = _literal;
    while (count > 0) {
      final part = count < _longest ? count : _longest;
      if (at + part + 10 >= _end) return false;
      if (part > 15) {
        _out[at++] = 0xE0;
        _out[at++] = part - 16;
      } else {
        _out[at++] = 0xE0 + part;
      }
      _out.setRange(at, at + part, _source, literal);
      at += part;
      literal += part;
      count -= part;
    }
    if (at >= _end) return false;
    _at = at;
    _literal = literal;
    return true;
  }
}
