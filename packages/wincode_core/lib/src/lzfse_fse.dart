// The finite state entropy coding of lzfse (ADR-0018): the tables and the bit streams of a `bvx1` or `bvx2` block.
//
// This file is a Dart port of parts of Apple's open-source LZFSE reference implementation
// (https://github.com/lzfse/lzfse, commit e634ca58b4821d9f3d560cdc6df5dec02ffc93fd): `lzfse_fse.h` and `lzfse_fse.c`
// (the tables, the bit streams, and the steps that decode and encode), and the bit stream of the packed tables in
// `lzfse_encode_base.c`. Apple's notice follows, as its licence requires of redistributions of the source:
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

import 'lzfse_support.dart';

/// Little-endian value of the [count] bytes of [src] at [pos] (8 bytes may give a negative number: all 64 bits are kept).
int _load(Uint8List src, int pos, int count) {
  var value = 0;
  for (var i = count - 1; i >= 0; i--) {
    value = (value << 8) | src[pos + i];
  }
  return value;
}

/// The bits of an FSE stream, read from the end of its bytes towards the start, 64 bits at a time (`fse_in_stream64`).
///
/// The accumulator holds [_bits] bits between 56 and 63 after [flush], which is why a decode step of up to 56 bits can
/// follow one flush. A stream may be read below its own first byte, down to [lowest]: the encoder leaves bits there
/// that no decode step uses, and the reference allows the reads, bounded by the start of the whole source.
class FseInput {
  /// Starts reading the stream that ends at [end] (exclusive). [bits] is the stream's header field (`literal_bits` or
  /// `lmd_bits`): the number of bits of the first 8-byte word that the stream does not use, minus 64, from -7 to 0.
  /// The first word must start at or above [firstLowest]; later words at or above [lowest].
  FseInput(this._src, int bits, int end, int firstLowest, this._lowest)
    : _pos = end {
    if (bits != 0) {
      if (_pos < firstLowest + 8) {
        throw lzfseError('an FSE stream starts before its block');
      }
      _pos -= 8;
      _accum = _load(_src, _pos, 8);
      _bits = bits + 64;
    } else {
      if (_pos < firstLowest + 7) {
        throw lzfseError('an FSE stream starts before its block');
      }
      _pos -= 7;
      _accum = _load(_src, _pos, 7);
      _bits = 56;
    }
    if (_bits < 56 || _bits >= 64 || (_accum >>> _bits) != 0) {
      throw lzfseError(
        'an FSE stream has bits set that its header says it does not use',
      );
    }
  }

  final Uint8List _src;
  final int _lowest;
  int _pos;
  int _accum = 0;
  int _bits = 0;

  /// Reads in new bytes, below the ones read so far, until the accumulator holds 56 to 63 bits again.
  void flush() {
    final add = (63 - _bits) & -8;
    final pos = _pos - (add >> 3);
    if (pos < _lowest) {
      throw lzfseError('an FSE stream is read below the start of the data');
    }
    _pos = pos;
    _accum = (_accum << add) | _load(_src, pos, add >> 3);
    _bits += add;
  }

  /// Takes the next [count] bits (at most the 56 that a flush guarantees).
  int pull(int count) {
    _bits -= count;
    final result = _accum >>> _bits;
    _accum &= (1 << _bits) - 1;
    return result;
  }
}

/// The bits of `fse_check_freq`: the frequencies of a table must not add up to more than its number of states.
int _checkedSum(Uint16List freq, int states) {
  var sum = 0;
  for (final f in freq) {
    sum += f;
  }
  if (sum > states) {
    throw lzfseError(
      'an FSE frequency table adds up to $sum, over its $states states',
    );
  }
  return sum;
}

/// Decodes plain symbols (the literals): one table of [states] states over the symbols 0 to `freq.length - 1`
/// (`fse_init_decoder_table`). A decode step takes the state, returns the symbol and the state after it.
class FseDecoder {
  FseDecoder(int states, Uint16List freq)
    : _filled = _checkedSum(freq, states),
      _bits = Uint8List(states),
      _symbols = Uint8List(states),
      _delta = Int16List(states) {
    var at = 0;
    for (var symbol = 0; symbol < freq.length; symbol++) {
      final f = freq[symbol];
      if (f == 0) continue;
      final k =
          states.bitLength -
          f.bitLength; // the shift that gives states <= (f << k) < 2 * states
      final j0 = ((2 * states) >> k) - f;
      for (var j = 0; j < f; j++) {
        _symbols[at] = symbol;
        if (j < j0) {
          _bits[at] = k;
          _delta[at] = ((f + j) << k) - states;
        } else {
          _bits[at] = k - 1;
          _delta[at] = (j - j0) << (k - 1);
        }
        at++;
      }
    }
  }

  final int _filled;
  final Uint8List _bits;
  final Uint8List _symbols;
  final Int16List _delta;

  /// One decode step from [state] (`fse_decode`). Returns `(next state << 8) | symbol`.
  int next(FseInput input, int state) {
    if (state >= _filled) {
      throw lzfseError('an FSE decoder is in a state that no symbol has');
    }
    final nextState = (_delta[state] + input.pull(_bits[state])) & 0xFFFF;
    return (nextState << 8) | _symbols[state];
  }
}

/// Decodes values, each a base value that the table gives plus extra bits from the stream (the L, M and D of a match):
/// as [FseDecoder], with the number of extra bits and the base value of each symbol (`fse_init_value_decoder_table`).
class FseValueDecoder {
  FseValueDecoder(
    int states,
    Uint16List freq,
    List<int> valueBits,
    List<int> valueBase,
  ) : _filled = _checkedSum(freq, states),
      _totalBits = Uint8List(states),
      _valueBits = Uint8List(states),
      _delta = Int16List(states),
      _base = Int32List(states) {
    var at = 0;
    for (var symbol = 0; symbol < freq.length; symbol++) {
      final f = freq[symbol];
      if (f == 0) continue;
      final k = states.bitLength - f.bitLength;
      final j0 = ((2 * states) >> k) - f;
      for (var j = 0; j < f; j++) {
        _valueBits[at] = valueBits[symbol];
        _base[at] = valueBase[symbol];
        if (j < j0) {
          _totalBits[at] = k + valueBits[symbol];
          _delta[at] = ((f + j) << k) - states;
        } else {
          _totalBits[at] = (k - 1) + valueBits[symbol];
          _delta[at] = (j - j0) << (k - 1);
        }
        at++;
      }
    }
  }

  final int _filled;
  final Uint8List _totalBits;
  final Uint8List _valueBits;
  final Int16List _delta;
  final Int32List _base;

  /// One decode step from [state] (`fse_value_decode`). Returns `(next state << 32) | value`.
  int next(FseInput input, int state) {
    if (state >= _filled) {
      throw lzfseError('an FSE decoder is in a state that no symbol has');
    }
    final bits = input.pull(_totalBits[state]);
    final valueBits = _valueBits[state];
    final nextState = (_delta[state] + (bits >>> valueBits)) & 0xFFFF;
    final value = _base[state] + (bits & ((1 << valueBits) - 1));
    return (nextState << 32) | value;
  }
}

/// Writes bits, the lowest ones first, to [_out] from [at] on (`fse_out_stream64`, and the packed frequency tables of a
/// `bvx2` header). At most 56 bits may go in between two flushes.
class FseOutput {
  FseOutput(this._out, this.at);

  final Uint8List _out;

  /// Where the next whole byte goes.
  int at;
  int _accum = 0;
  int _bits = 0;

  /// Adds the [count] bits of [value], which has no others.
  void push(int count, int value) {
    _accum |= value << _bits;
    _bits += count;
  }

  /// Writes the bytes that are whole, so that fewer than 8 bits are left.
  void flush() {
    while (_bits >= 8) {
      _out[at++] = _accum & 0xFF;
      _accum >>>= 8;
      _bits -= 8;
    }
  }

  /// Writes everything that is left. Returns the header field that [FseInput] takes: the bits of the last byte that are
  /// not used, as a number from -7 to 0.
  int finish() {
    flush();
    if (_bits == 0) return 0;
    _out[at++] = _accum;
    return _bits - 8;
  }
}

/// Encodes symbols with a table of [states] states, for the frequencies [freq] (`fse_init_encoder_table`).
class FseEncoder {
  FseEncoder(int states, Uint16List freq)
    : _s0 = Int32List(freq.length),
      _k = Int32List(freq.length),
      _delta0 = Int32List(freq.length),
      _delta1 = Int32List(freq.length) {
    var offset = 0;
    for (var symbol = 0; symbol < freq.length; symbol++) {
      final f = freq[symbol];
      if (f == 0) continue;
      final k =
          states.bitLength -
          f.bitLength; // the shift that gives states <= (f << k) < 2 * states
      _s0[symbol] = (f << k) - states;
      _k[symbol] = k;
      _delta0[symbol] = offset - f + (states >> k);
      // With a k of 0 the symbol has every state, and none is below s0: the second form is never used.
      if (k > 0) _delta1[symbol] = offset - f + (states >> (k - 1));
      offset += f;
    }
  }

  final Int32List _s0;
  final Int32List _k;
  final Int32List _delta0;
  final Int32List _delta1;

  /// The state after the last [encode]. A stream starts from 0, and its header holds the last one.
  int state = 0;

  /// Writes [symbol], and moves to the next state (`fse_encode`).
  void encode(FseOutput out, int symbol) => state = next(out, symbol, state);

  /// [encode] from the state [from]: for streams that share one table.
  int next(FseOutput out, int symbol, int from) {
    final high = from >= _s0[symbol];
    final bits = high ? _k[symbol] : _k[symbol] - 1;
    out.push(bits, from & ((1 << bits) - 1));
    return (high ? _delta0[symbol] : _delta1[symbol]) + (from >> bits);
  }
}

/// Turns how often each symbol occurs into frequencies that add up to [states], none of them 0 for a symbol that occurs
/// (`fse_normalize_freq`).
Uint16List normalizedFrequencies(int states, Uint32List occurrences) {
  final freq = Uint16List(occurrences.length);
  var total = 0;
  for (final count in occurrences) {
    total += count;
  }
  final step = total == 0 ? 0 : (1 << 31) ~/ total;
  final shift = 31 - states.bitLength;
  var remaining = states;
  var highest = 0;
  var mostFrequent = 0;
  for (var i = 0; i < freq.length; i++) {
    var f = (((occurrences[i] * step) >> shift) + 1) >> 1;
    if (f == 0 && occurrences[i] != 0) f = 1;
    freq[i] = f;
    remaining -= f;
    if (f > highest) {
      highest = f;
      mostFrequent = i;
    }
  }
  if (-remaining < highest >> 2) {
    freq[mostFrequent] += remaining;
    return freq;
  }
  // Too many states are given out: every symbol gives some back, in rounds that take more each time
  // (`fse_adjust_freqs`).
  var overrun = -remaining;
  for (var round = 3; overrun != 0; round--) {
    for (var i = 0; i < freq.length && overrun != 0; i++) {
      if (freq[i] <= 1) continue;
      final give = min((freq[i] - 1) >> round, overrun);
      freq[i] -= give;
      overrun -= give;
    }
  }
  return freq;
}
