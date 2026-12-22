// The lzfse port (ADR-0018, step A), tested at its public functions: with what the format says, and against Apple's own
// C reference, built from source (the "lzfse" job of dart.yml, Linux only: it sets WINCODE_LZFSE_REFERENCE to the built
// `lzfse` tool and WINCODE_REQUIRE_LZFSE_REFERENCE to 1, so that a missing reference fails there instead of skipping).
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

final String? _reference = Platform.environment['WINCODE_LZFSE_REFERENCE'];
final bool _referenceRequired =
    Platform.environment['WINCODE_REQUIRE_LZFSE_REFERENCE'] == '1';
final Object _skipWithoutReference = _reference == null
    ? 'no built reference: set WINCODE_LZFSE_REFERENCE to the lzfse tool'
    : false;

/// A tool of ours (tool/lzfse_decode_once.c) that links Apple's library and decodes a stream once: Apple's own command-line
/// tool answers a stream it refuses by growing its buffer until memory runs out, so it cannot take damaged streams.
final String? _decodeOnce = Platform.environment['WINCODE_LZFSE_DECODE_ONCE'];
final Object _skipWithoutDecodeOnce = _decodeOnce == null
    ? 'no built one-shot decoder: set WINCODE_LZFSE_DECODE_ONCE'
    : false;

late Directory _scratch;

/// Apple's tool: `lzfse -encode|-decode -i <file> -o <file>`. A decode that the tool refuses returns null.
Uint8List? _referenceRun(String mode, Uint8List input) {
  final dir = _scratch.createTempSync('run');
  try {
    final source = File('${dir.path}/in')..writeAsBytesSync(input);
    final target = '${dir.path}/out';
    final done = Process.runSync(_reference!, [
      mode,
      '-i',
      source.path,
      '-o',
      target,
    ]);
    if (done.exitCode != 0) return null;
    return File(target).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Apple's decoder, once, on any stream: null when it refuses the stream.
Uint8List? _referenceDecodeOnce(Uint8List stream) {
  final dir = _scratch.createTempSync('once');
  try {
    final source = File('${dir.path}/in')..writeAsBytesSync(stream);
    final target = '${dir.path}/out';
    final done = Process.runSync(_decodeOnce!, [source.path, target]);
    if (done.exitCode == 2) return null;
    if (done.exitCode != 0) {
      fail('the one-shot decoder failed (${done.exitCode}): ${done.stderr}');
    }
    return File(target).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

Uint8List _referenceEncode(Uint8List data) => _referenceRun('-encode', data)!;

Uint8List? _referenceDecode(Uint8List stream) =>
    _referenceRun('-decode', stream);

void main() {
  setUpAll(() => _scratch = Directory.systemTemp.createTempSync('lzfse_test'));
  tearDownAll(() => _scratch.deleteSync(recursive: true));

  test('a missing reference fails where CI asks for it', () {
    if (_referenceRequired && _reference == null) {
      fail('WINCODE_REQUIRE_LZFSE_REFERENCE is 1 and no reference is built');
    }
  });

  group('the writer of uncompressed blocks', () {
    test(
      'writes the bvx- block and the bvx\$ end of stream, little-endian',
      () {
        expect(lzfseEncodeUncompressed(Uint8List.fromList([1, 2, 3])), [
          ...[0x62, 0x76, 0x78, 0x2d], // "bvx-", the magic 0x2d787662
          ...[3, 0, 0, 0], // the number of raw bytes
          ...[1, 2, 3],
          ...[0x62, 0x76, 0x78, 0x24], // "bvx$", the magic 0x24787662
        ]);
      },
    );

    test('writes an empty stream as 12 bytes, as the reference does', () {
      expect(lzfseEncodeUncompressed(Uint8List(0)), [
        ...[0x62, 0x76, 0x78, 0x2d],
        ...[0, 0, 0, 0],
        ...[0x62, 0x76, 0x78, 0x24],
      ]);
    });

    test('is decoded by Apple\'s reference to the same bytes', () {
      for (final size in [1, 7, 8, 100, 4095, 4096, 1 << 20]) {
        final data = _bytes(size, seed: size);
        expect(
          _referenceDecode(lzfseEncodeUncompressed(data)),
          data,
          reason: 'size $size',
        );
      }
    }, skip: _skipWithoutReference);

    test(
      'is the stream that Apple\'s encoder writes for an input under 8 bytes',
      () {
        // Below 8 bytes the reference does not try to compress: it writes this block (lzfse_encode.c, try_uncompressed).
        for (var size = 1; size < 8; size++) {
          final data = _bytes(size, seed: 40 + size);
          expect(
            _referenceEncode(data),
            lzfseEncodeUncompressed(data),
            reason: 'size $size',
          );
        }
      },
      skip: _skipWithoutReference,
    );
  });

  group('the decoder, on uncompressed blocks', () {
    test('gives back what the writer was given, from nothing to 1 MiB', () {
      for (final size in [0, 1, 7, 8, 100, 4096, 1 << 20]) {
        final data = _bytes(size, seed: size + 3);
        expect(
          lzfseDecode(lzfseEncodeUncompressed(data)),
          data,
          reason: 'size $size',
        );
      }
    });

    test('joins the blocks of a stream that has several', () {
      Uint8List block(List<int> bytes) =>
          lzfseEncodeUncompressed(Uint8List.fromList(bytes))
              .sublist(0, 8 + bytes.length);
      final stream = Uint8List.fromList([
        ...block([1, 2, 3]),
        ...block([]),
        ...block([4, 5]),
        ...[0x62, 0x76, 0x78, 0x24],
      ]);
      expect(lzfseDecode(stream), [1, 2, 3, 4, 5]);
    });

    test('decodes what Apple\'s encoder wrote', () {
      for (var size = 1; size < 8; size++) {
        final data = _bytes(size, seed: 40 + size);
        expect(lzfseDecode(_referenceEncode(data)), data);
      }
    }, skip: _skipWithoutReference);

    group('refuses, with a FormatException,', () {
      final good = lzfseEncodeUncompressed(Uint8List.fromList([9, 8, 7, 6]));

      test('every stream cut short', () {
        for (var cut = 0; cut < good.length; cut++) {
          expect(
            () => lzfseDecode(good.sublist(0, cut)),
            throwsFormatException,
            reason: 'cut at $cut of ${good.length}',
          );
        }
      });

      test('a block with a magic it does not know', () {
        final bad = Uint8List.fromList(good)..[3] = 0x71; // "bvxq"
        expect(() => lzfseDecode(bad), throwsFormatException);
      });

      test('bytes after the end of the stream', () {
        expect(
          () => lzfseDecode(Uint8List.fromList([...good, 0])),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('after the end of the stream'),
            ),
          ),
        );
      });

      test('a stream that never ends', () {
        expect(
          () => lzfseDecode(good.sublist(0, good.length - 4)),
          throwsFormatException,
        );
      });

      test('a block that claims more bytes than the stream holds', () {
        final bad = Uint8List.fromList(good);
        ByteData.sublistView(bad).setUint32(4, 5, Endian.little);
        expect(() => lzfseDecode(bad), throwsFormatException);
      });

      test('more output than the caller allows', () {
        expect(lzfseDecode(good, maxOutputBytes: 4), [9, 8, 7, 6]);
        expect(
          () => lzfseDecode(good, maxOutputBytes: 3),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('more than 3 bytes'),
            ),
          ),
        );
      });
    });
  });

  group('the decoder, on LZVN blocks (what the reference writes below 4096 bytes)', () {
    // LZVN is the compression of a `bvxn` block: a stream of opcodes (a literal, a match, or both) that ends with an
    // eos opcode. The layouts below are the ones the reference's comments draw (lzvn_decode_base.c).
    final eos = [0x06, 0, 0, 0, 0, 0, 0, 0];
    List<int> literalRun(List<int> bytes) {
      // A small literal opcode holds up to 15 bytes, a large one 16 to 271.
      final out = <int>[];
      for (var i = 0; i < bytes.length;) {
        final take = (bytes.length - i).clamp(1, 271);
        out.addAll(take < 16 ? [0xE0 | take] : [0xE0, take - 16]);
        out.addAll(bytes.sublist(i, i + take));
        i += take;
      }
      return out;
    }

    final prime = [for (var i = 0; i < 1100; i++) (i * 7 + 3) & 0xFF];
    List<int> apply(
      List<int> done, {
      List<int> literal = const [],
      int distance = 0,
      int length = 0,
    }) {
      final out = [...done, ...literal];
      for (var i = 0; i < length; i++) {
        out.add(out[out.length - distance]);
      }
      return out;
    }

    final a = [0x61];
    final abc = [0x61, 0x62, 0x63];
    final abcabcabc = apply(abc, distance: 3, length: 6);
    final cases = <String, ({List<int> payload, List<int> expected})>{
      'a small literal (1110LLLL)': (
        payload: [0xE5, 0x68, 0x65, 0x6C, 0x6C, 0x6F, ...eos],
        expected: 'hello'.codeUnits,
      ),
      'a large literal (11100000 LLLLLLLL, 16 to 271)': (
        payload: [0xE0, 4, for (var i = 1; i <= 20; i++) i, ...eos],
        expected: [for (var i = 1; i <= 20; i++) i],
      ),
      'a small distance (LLMMMDDD DDDDDDDD), a match alone': (
        payload: [...literalRun(abc), 0x18, 0x03, ...eos],
        expected: abcabcabc,
      ),
      'a small distance with two literals, distance 1 (a run)': (
        payload: [...literalRun(a), 0x88, 0x01, 0x70, 0x71, ...eos],
        expected: apply(a, literal: [0x70, 0x71], distance: 1, length: 4),
      ),
      'a medium distance (101LLMMM DDDDDDMM DDDDDDDD), 300 back': (
        payload: [
          ...literalRun(prime.sublist(0, 300)),
          0xAC,
          0xB1,
          0x04,
          0x5A,
          ...eos,
        ],
        expected: apply(
          prime.sublist(0, 300),
          literal: [0x5A],
          distance: 300,
          length: 20,
        ),
      ),
      'a large distance (LLMMM111 DDDDDDDD DDDDDDDD), 1000 back': (
        payload: [...literalRun(prime), 0x97, 0xE8, 0x03, 0x41, 0x42, ...eos],
        expected: apply(
          prime,
          literal: [0x41, 0x42],
          distance: 1000,
          length: 5,
        ),
      ),
      'the previous distance (LLMMM110) after a small distance': (
        payload: [...literalRun(abc), 0x18, 0x03, 0x56, 0x7A, ...eos],
        expected: apply(abcabcabc, literal: [0x7A], distance: 3, length: 5),
      ),
      'a small match (1111MMMM), on the previous distance': (
        payload: [...literalRun(abc), 0x18, 0x03, 0xF7, ...eos],
        expected: apply(abcabcabc, distance: 3, length: 7),
      ),
      'a large match (11110000 MMMMMMMM, 16 to 271), on the previous distance':
          (
            payload: [...literalRun(abc), 0x18, 0x03, 0xF0, 24, ...eos],
            expected: apply(abcabcabc, distance: 3, length: 40),
          ),
      'no-ops between instructions (0x0E and 0x16)': (
        payload: [0x0E, 0xE1, 0x78, 0x16, 0xE1, 0x79, ...eos],
        expected: [0x78, 0x79],
      ),
      'an eos whose seven trailing bytes are not zero': (
        payload: [0xE1, 0x61, 0x06, 1, 2, 3, 4, 5, 6, 7],
        expected: a,
      ),
    };

    Uint8List block(List<int> payload, int rawBytes) {
      final out = ByteData(12 + payload.length + 4);
      out.setUint32(0, 0x6e787662, Endian.little); // "bvxn"
      out.setUint32(4, rawBytes, Endian.little);
      out.setUint32(8, payload.length, Endian.little);
      final bytes = out.buffer.asUint8List()
        ..setRange(12, 12 + payload.length, payload);
      out.setUint32(12 + payload.length, 0x24787662, Endian.little); // "bvx$"
      return bytes;
    }

    for (final entry in cases.entries) {
      test('decodes ${entry.key}', () {
        expect(
          lzfseDecode(block(entry.value.payload, entry.value.expected.length)),
          entry.value.expected,
        );
      });
    }

    test(
      'is, for each of these streams, what Apple\'s reference decodes too',
      () {
        for (final entry in cases.entries) {
          expect(
            _referenceDecode(
              block(entry.value.payload, entry.value.expected.length),
            ),
            entry.value.expected,
            reason: entry.key,
          );
        }
      },
      skip: _skipWithoutReference,
    );

    test('knows exactly the opcodes that the reference calls undefined', () {
      // The reference's `udef` list: 30, 38, 46, 54, 62; 112 to 127; 208 to 223. Whatever follows one, it is refused.
      final undefined = {
        30, 38, 46, 54, 62, //
        for (var i = 112; i <= 127; i++) i,
        for (var i = 208; i <= 223; i++) i,
      };
      for (var opcode = 0; opcode < 256; opcode++) {
        final payload = [0xE1, 0x61, opcode, ...List.filled(12, 0), ...eos];
        Object? failure;
        try {
          lzfseDecode(block(payload, 1));
        } on FormatException catch (e) {
          failure = e.message;
        }
        expect(
          failure.toString().contains('opcode'),
          undefined.contains(opcode),
          reason: 'opcode $opcode: $failure',
        );
      }
    });

    group('refuses, with a FormatException,', () {
      Matcher refused([String? part]) => throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          part == null ? isNotEmpty : contains(part),
        ),
      );

      test('a match that reaches back before the first byte', () {
        expect(
          () => lzfseDecode(block([...literalRun(a), 0x18, 0x05, ...eos], 7)),
          refused('distance'),
        );
      });

      test('a match at distance 0', () {
        expect(
          () => lzfseDecode(block([...literalRun(a), 0x18, 0x00, ...eos], 7)),
          refused('distance'),
        );
      });

      test('a match on the previous distance when there was none', () {
        expect(
          () => lzfseDecode(block([...literalRun(a), 0xF3, ...eos], 4)),
          refused('distance'),
        );
      });

      test('a block that decodes to more or less than it declares', () {
        final payload = [...literalRun(abc), ...eos];
        expect(() => lzfseDecode(block(payload, 2)), refused());
        expect(() => lzfseDecode(block(payload, 4)), refused());
      });

      test('a payload that does not end with eos, cut at every byte', () {
        final payload = [...literalRun(abc), 0x18, 0x03, ...eos];
        for (var cut = 0; cut < payload.length; cut++) {
          expect(
            () => lzfseDecode(block(payload.sublist(0, cut), 9)),
            refused(),
            reason: 'cut at $cut',
          );
        }
      });

      test('a block that declares no output, even with just an eos', () {
        expect(() => lzfseDecode(block([...eos], 0)), refused());
      });

      test('bytes in the payload after the eos', () {
        expect(
          () => lzfseDecode(block([0xE1, 0x61, ...eos, 0x00], 1)),
          refused(),
        );
      });
    });

    test(
      'decodes what Apple\'s encoder writes for inputs under 4096 bytes',
      () {
        // Apple's encoder picks the block kind: a raw block for the tiny inputs, LZVN for the rest that it can shrink.
        for (final data in _compressible(4095)) {
          final stream = _referenceEncode(data);
          if (data.length >= 100) {
            expect(stream.sublist(0, 4), [
              0x62,
              0x76,
              0x78,
              0x6e,
            ], reason: 'a bvxn block for size ${data.length}');
          }
          expect(lzfseDecode(stream), data, reason: 'size ${data.length}');
        }
      },
      skip: _skipWithoutReference,
    );
  });

  group(
    'the decoder, on LZFSE blocks (what the reference writes from 4096 bytes)',
    () {
      test(
        'decodes what Apple\'s encoder writes, for inputs of every shape',
        () {
          var blocks = 0;
          for (final entry in _large().entries) {
            final stream = _referenceEncode(entry.value);
            if (_hasBlock(stream, 0x32)) blocks++; // "bvx2"
            expect(lzfseDecode(stream), entry.value, reason: entry.key);
          }
          // Not every shape ends up in an FSE block (Apple's encoder falls back to a raw one for noise), but most do.
          expect(
            blocks,
            greaterThanOrEqualTo(8),
            reason: 'inputs that made a bvx2 block',
          );
        },
        skip: _skipWithoutReference,
      );

      test(
        'decodes a stream of many blocks, where matches reach back across them',
        () {
          final data =
              _large()['a mix of all of them, in several blocks (about 3 MB)']!;
          final stream = _referenceEncode(data);
          final kinds = _blocks(stream).map((b) => b.magic).toList();
          expect(
            kinds.where((m) => m == 0x32787662).length,
            greaterThan(20),
            reason: 'bvx2 blocks in the stream',
          );
          expect(lzfseDecode(stream), data);
        },
        skip: _skipWithoutReference,
      );

      test('decodes the same blocks with their frequency tables stored as they are (bvx1)', () {
        // Apple's encoder writes bvx2 only. The older bvx1 header holds the same numbers, unpacked, and the same
        // payloads follow it: so each bvx2 block of a stream is rewritten as a bvx1 block, and Apple's decoder, which
        // reads both, says what the result must decode to.
        for (final name in [
          '200 KB of text',
          'a 256 x 256 bitmap',
          'noise, then a copy of it (far matches)',
          'a mix of all of them, in several blocks (about 3 MB)',
        ]) {
          final data = _large()[name]!;
          final stream = _referenceEncode(data);
          final converted = _toV1(stream);
          expect(converted.length, greaterThan(stream.length), reason: name);
          expect(
            _referenceDecode(converted),
            data,
            reason: 'the reference on $name as bvx1',
          );
          expect(lzfseDecode(converted), data, reason: name);
        }
      }, skip: _skipWithoutReference);
    },
  );

  group('damaged streams', () {
    // Bytes of a real stream are changed (a header byte, a payload byte, a cut), and Apple's decoder says what the stream
    // is now. Mine must agree: refuse what it refuses, give the same bytes for what it decodes. It may refuse more, but
    // only for the checks that the reference leaves out and this decoder adds on purpose.
    final stricter = <String, RegExp>{
      'bytes after the end of the stream': RegExp(
        r'after the end of the stream',
      ),
      'a block that decodes to other than it declares': RegExp(
        r'decodes to \d+ bytes, not the \d+ it declares',
      ),
      'bytes after the LZVN end mark': RegExp(
        r'bytes after its end-of-stream mark',
      ),
      'an LZVN match on a previous distance that was never set': RegExp(
        r'an LZVN match at the distance 0,',
      ),
      'an FSE state that no symbol has': RegExp(r'a state that no symbol has'),
      'more literals than the block holds': RegExp(
        r'more literal bytes than it holds',
      ),
    };

    test(
      'are refused, or give the same bytes, as Apple\'s decoder does',
      () {
        final text = _large()['200 KB of text']!;
        final seeds = <String, ({Uint8List stream, int rounds})>{
          'an LZVN block': (
            stream: _referenceEncode(_compressible(4095)[28]),
            rounds: 800,
          ),
          'a raw block': (
            stream: lzfseEncodeUncompressed(_bytes(100, seed: 2)),
            rounds: 300,
          ),
          'one FSE block': (
            stream: _referenceEncode(Uint8List.sublistView(text, 0, 6000)),
            rounds: 800,
          ),
          'several FSE blocks': (stream: _referenceEncode(text), rounds: 400),
          'the same, as bvx1 blocks': (
            stream: _toV1(
              _referenceEncode(Uint8List.sublistView(text, 0, 60000)),
            ),
            rounds: 400,
          ),
        };
        final rng = _Rng(2026);
        final problems = <String>[];
        final counts = <String, int>{};
        for (final entry in seeds.entries) {
          for (var round = 0; round < entry.value.rounds; round++) {
            final damaged = _damage(entry.value.stream, rng);
            Uint8List? mine;
            String? refused;
            try {
              mine = lzfseDecode(damaged, maxOutputBytes: 64 << 20);
            } on FormatException catch (e) {
              refused = e.message;
            } catch (e) {
              problems.add('${entry.key}, round $round: ${e.runtimeType}: $e');
              continue;
            }
            final theirs = _referenceDecodeOnce(damaged);
            final String kind;
            if (mine != null && theirs != null) {
              kind = 'both decode';
              if (!_same(mine, theirs)) {
                problems.add('${entry.key}, round $round: different bytes');
              }
            } else if (mine != null) {
              // The reference's one failure code is also what an empty result looks like.
              kind = mine.isEmpty
                  ? 'both give nothing'
                  : 'mine decodes what the reference refuses';
              if (mine.isNotEmpty) {
                problems.add(
                  '${entry.key}, round $round: decodes what Apple refuses',
                );
              }
            } else if (theirs == null) {
              kind = 'both refuse';
            } else {
              final why = stricter.entries
                  .where((e) => e.value.hasMatch(refused!))
                  .map((e) => e.key);
              kind = why.isEmpty
                  ? 'mine refuses what the reference decodes (UNEXPECTED)'
                  : 'stricter: ${why.first}';
              if (why.isEmpty) {
                problems.add(
                  '${entry.key}, round $round: refused ($refused) what Apple decodes',
                );
              }
            }
            counts[kind] = (counts[kind] ?? 0) + 1;
          }
        }
        printOnFailure('outcomes: $counts');
        // ignore: avoid_print
        print('damaged streams, outcomes: $counts');
        expect(problems, isEmpty);
        expect(
          counts['both decode'] ?? 0,
          greaterThan(100),
          reason: 'damaged streams that still decode',
        );
        expect(
          counts['both refuse'] ?? 0,
          greaterThan(500),
          reason: 'damaged streams refused by both',
        );
      },
      skip: _referenceRequiredOrSkip(),
      timeout: const Timeout(Duration(minutes: 5)),
    );
  });
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Skip unless both the reference tool and the one-shot decoder are built.
Object _referenceRequiredOrSkip() =>
    _decodeOnce == null ? _skipWithoutDecodeOnce : _skipWithoutReference;

/// A deterministic generator that does not depend on the SDK's `Random`.
class _Rng {
  _Rng(this._x);
  int _x;
  int next(int bound) {
    _x = _x * 6364136223846793005 + 1442695040888963407;
    return (_x >>> 33) % bound;
  }
}

/// A copy of [stream] with one to three bytes changed (set, a bit flipped, or off by one), mostly in the first 120 bytes
/// where the headers are, or, one time in ten, cut short.
Uint8List _damage(Uint8List stream, _Rng rng) {
  if (rng.next(10) == 0) return stream.sublist(0, rng.next(stream.length));
  final damaged = Uint8List.fromList(stream);
  for (var i = 1 + rng.next(3); i > 0; i--) {
    final at = rng.next(2) == 0
        ? rng.next(damaged.length < 120 ? damaged.length : 120)
        : rng.next(damaged.length);
    switch (rng.next(3)) {
      case 0:
        damaged[at] = rng.next(256);
      case 1:
        damaged[at] ^= 1 << rng.next(8);
      default:
        damaged[at] = (damaged[at] + (rng.next(2) == 0 ? 1 : 255)) & 0xFF;
    }
  }
  return damaged;
}

/// The blocks of [stream], by their headers (what lzfse_internal.h says of them): where each starts, its magic and its
/// size. This reads nothing but the fields that give a block's length.
List<({int offset, int magic, int size})> _blocks(Uint8List stream) {
  final view = ByteData.sublistView(stream);
  final blocks = <({int offset, int magic, int size})>[];
  var pos = 0;
  while (true) {
    final magic = view.getUint32(pos, Endian.little);
    final int size;
    switch (magic) {
      case 0x24787662: // bvx$
        blocks.add((offset: pos, magic: magic, size: 4));
        return blocks;
      case 0x2d787662: // bvx-
        size = 8 + view.getUint32(pos + 4, Endian.little);
      case 0x6e787662: // bvxn
        size = 12 + view.getUint32(pos + 8, Endian.little);
      case 0x32787662: // bvx2: the header's size, and the two payloads' sizes, from its packed fields
        final v0 = view.getUint64(pos + 8, Endian.little);
        final v1 = view.getUint64(pos + 16, Endian.little);
        final v2 = view.getUint64(pos + 24, Endian.little);
        size =
            (v2 & 0xFFFFFFFF) +
            ((v0 >>> 20) & 0xFFFFF) +
            ((v1 >>> 40) & 0xFFFFF);
      default:
        throw StateError('block magic 0x${magic.toRadixString(16)} at $pos');
    }
    blocks.add((offset: pos, magic: magic, size: size));
    pos += size;
  }
}

/// [stream] with every bvx2 block rewritten as a bvx1 block: the 772-byte header of `lzfse_compressed_block_header_v1`
/// (written out field by field), then the same payloads.
Uint8List _toV1(Uint8List stream) {
  // How a bvx2 header stores a frequency: by the low five bits of what follows, a width and a value (-1: the two long
  // forms, of 8 and 14 bits).
  const widths = [
    2,
    3,
    2,
    5,
    2,
    3,
    2,
    8,
    2,
    3,
    2,
    5,
    2,
    3,
    2,
    14,
    2,
    3,
    2,
    5,
    2,
    3,
    2,
    8,
    2,
    3,
    2,
    5,
    2,
    3,
    2,
    14,
  ];
  const values = [
    0,
    2,
    1,
    4,
    0,
    3,
    1,
    -1,
    0,
    2,
    1,
    5,
    0,
    3,
    1,
    -1,
    0,
    2,
    1,
    6,
    0,
    3,
    1,
    -1,
    0,
    2,
    1,
    7,
    0,
    3,
    1,
    -1,
  ];
  final out = BytesBuilder();
  for (final block in _blocks(stream)) {
    final bytes = stream.sublist(block.offset, block.offset + block.size);
    if (block.magic != 0x32787662) {
      out.add(bytes);
      continue;
    }
    final v2 = ByteData.sublistView(bytes);
    final v0 = v2.getUint64(8, Endian.little);
    final v1 = v2.getUint64(16, Endian.little);
    final v2f = v2.getUint64(24, Endian.little);
    int field(int v, int offset, int bits) =>
        (v >>> offset) & ((1 << bits) - 1);
    final headerSize = v2f & 0xFFFFFFFF;

    // The 360 frequencies (20 L, 20 M, 64 D, 256 literals), from the bit stream between byte 32 and the header's end.
    final freq = <int>[];
    var at = 32;
    var accum = 0;
    var accumBits = 0;
    while (freq.length < 360) {
      while (at < headerSize && accumBits + 8 <= 32) {
        accum |= bytes[at++] << accumBits;
        accumBits += 8;
      }
      final index = accum & 31;
      var value = values[index];
      if (widths[index] == 8) value = 8 + ((accum >> 4) & 0xF);
      if (widths[index] == 14) value = 24 + ((accum >> 4) & 0x3FF);
      freq.add(value);
      accum >>= widths[index];
      accumBits -= widths[index];
    }

    final header = ByteData(772);
    final literalPayload = field(v0, 20, 20);
    final lmdPayload = field(v1, 40, 20);
    header.setUint32(0, 0x31787662, Endian.little); // bvx1
    header.setUint32(
      4,
      v2.getUint32(4, Endian.little),
      Endian.little,
    ); // n_raw_bytes
    header.setUint32(
      8,
      literalPayload + lmdPayload,
      Endian.little,
    ); // n_payload_bytes
    header.setUint32(12, field(v0, 0, 20), Endian.little); // n_literals
    header.setUint32(16, field(v0, 40, 20), Endian.little); // n_matches
    header.setUint32(20, literalPayload, Endian.little);
    header.setUint32(24, lmdPayload, Endian.little);
    header.setInt32(28, field(v0, 60, 3) - 7, Endian.little); // literal_bits
    for (var i = 0; i < 4; i++) {
      header.setUint16(
        32 + 2 * i,
        field(v1, 10 * i, 10),
        Endian.little,
      ); // literal_state
    }
    header.setInt32(40, field(v1, 60, 3) - 7, Endian.little); // lmd_bits
    header.setUint16(44, field(v2f, 32, 10), Endian.little); // l_state
    header.setUint16(46, field(v2f, 42, 10), Endian.little); // m_state
    header.setUint16(48, field(v2f, 52, 10), Endian.little); // d_state
    for (var i = 0; i < 360; i++) {
      header.setUint16(
        50 + 2 * i,
        freq[i],
        Endian.little,
      ); // l_freq, m_freq, d_freq, literal_freq, in that order
    }
    out.add(header.buffer.asUint8List());
    out.add(bytes.sublist(headerSize));
  }
  return out.toBytes();
}

/// Whether [stream] starts with a block of the kind whose magic ends in [kind] ("bvx" and then 0x31 for 1, 0x32 for 2).
bool _hasBlock(Uint8List stream, int kind) =>
    stream.length >= 4 &&
    stream[0] == 0x62 &&
    stream[1] == 0x76 &&
    stream[2] == 0x78 &&
    stream[3] == kind;

/// 70,000 six-byte words picked at random from 3,000 of them: after the first time each word is seen, almost every one is a
/// short match, so a block fills up with matches (10,000 of them) long before it fills up with literals.
Uint8List _manyMatches() {
  final vocabulary = [for (var i = 0; i < 3000; i++) _bytes(6, seed: 1000 + i)];
  final pick = _Rng(7);
  final out = BytesBuilder();
  for (var i = 0; i < 70000; i++) {
    out.add(vocabulary[pick.next(vocabulary.length)]);
  }
  return out.toBytes();
}

/// Bytes made so that Apple's encoder has to write every symbol of its three value streams: noise (so a match is never
/// found by chance), and then segments of fresh literals and a copy from an exact distance. Distances run through the
/// first and last value of each of the 63 distance symbols (the largest an encoder writes is 262,139), lengths and
/// literal runs through the edges of theirs (the symbols below 16 and the four with extra bits), and every seventh match
/// is repeated at the same distance, which is written as the distance 0.
Uint8List _sweep() {
  // The first and last value of each distance symbol: the bases of lzfse_internal.h, and the extra bits (4 symbols a bit).
  const bases = [
    4,
    6,
    8,
    10,
    12,
    16,
    20,
    24,
    28,
    36,
    44,
    52,
    60,
    76,
    92,
    108,
    124,
    156,
    188,
    220,
    252,
    316,
    380,
    444,
    508,
    636, //
    764,
    892,
    1020,
    1276,
    1532,
    1788,
    2044,
    2556,
    3068,
    3580,
    4092,
    5116,
    6140,
    7164,
    8188,
    10236,
    12284,
    14332, //
    16380,
    20476,
    24572,
    28668,
    32764,
    40956,
    49148,
    57340,
    65532,
    81916,
    98300,
    114684,
    131068,
    163836,
    196604,
    229372,
  ];
  final distances = <int>[1, 2, 3];
  for (var i = 0; i < bases.length; i++) {
    final symbol =
        i + 4; // the first four symbols (0 to 3) are the values 0 to 3
    final last = bases[i] + (1 << (symbol ~/ 4)) - 1;
    distances.addAll([bases[i], last]);
  }
  const lengths = [4, 5, 15, 16, 23, 24, 55, 56, 311, 312, 2359];
  const literals = [1, 2, 15, 16, 19, 20, 27, 28, 59, 60, 315];
  final out = BytesBuilder()..add(_bytes(262400, seed: 5));
  var fresh = 6;
  var length = out.length;
  for (var k = 0; k < distances.length * 2; k++) {
    final distance = distances[k % distances.length];
    final copy = lengths[(k * 3) % lengths.length];
    final literal = literals[(k * 5) % literals.length];
    out.add(_bytes(literal, seed: fresh++));
    length += literal;
    for (var repeat = 0; repeat < (k % 7 == 6 ? 2 : 1); repeat++) {
      final bytes = out.toBytes();
      final from = length - distance;
      final piece = [for (var i = 0; i < copy; i++) bytes[from + i % distance]];
      out.add(piece);
      length += copy;
      if (repeat == 0 && k % 7 == 6) {
        out.add(_bytes(1, seed: fresh++));
        length += 1;
      }
    }
  }
  return out.toBytes();
}

/// Inputs of 4096 bytes and more, of several shapes, by name.
Map<String, Uint8List> _large() {
  final text = StringBuffer();
  final words = [
    'catalog',
    'asset',
    'rendition',
    'icon',
    'scale',
    'idiom',
    'appearance',
    'identifier',
  ];
  for (var i = 0; text.length < 200000; i++) {
    text.write('${words[(i * 5 + i ~/ 7) % words.length]}${i % 13} ');
  }
  final noise = _bytes(300000, seed: 11);
  // Bitmap-like rows of 4-byte pixels, as the catalog's renditions have: smooth along a row, different on every row.
  final rows = BytesBuilder();
  for (var y = 0; y < 256; y++) {
    for (var x = 0; x < 256; x++) {
      rows.add([(x + y) & 0xFF, (x * 3) & 0xFF, (y * 2) & 0xFF, 0xFF]);
    }
  }
  return {
    'size 4096 of text': Uint8List.fromList(
      text.toString().codeUnits.sublist(0, 4096),
    ),
    'size 4097 of text': Uint8List.fromList(
      text.toString().codeUnits.sublist(0, 4097),
    ),
    'size 5000 of text': Uint8List.fromList(
      text.toString().codeUnits.sublist(0, 5000),
    ),
    '200 KB of text': Uint8List.fromList(text.toString().codeUnits),
    '1 MiB of zeros': Uint8List(1 << 20),
    'a 256 x 256 bitmap': rows.toBytes(),
    '64 KB of noise': noise.sublist(0, 65536),
    'noise, then a copy of it (far matches)': Uint8List.fromList([
      ...noise,
      ...noise.sublist(0, 200000),
    ]),
    'every distance, length and literal-run symbol': _sweep(),
    'many short matches (70,000 words from a vocabulary of 3,000)':
        _manyMatches(),
    'a repeating period of 37 bytes': Uint8List.fromList([
      for (var i = 0; i < 100000; i++) (i % 37) * 5,
    ]),
    'a mix of all of them, in several blocks (about 3 MB)': Uint8List.fromList([
      ...Uint8List.fromList(text.toString().codeUnits),
      ...Uint8List(300000),
      ...rows.toBytes(),
      ...noise,
      ...List.generate(500000, (i) => (i * i >> 7) & 0xFF),
      ...noise.sublist(1000, 120000),
      ...rows.toBytes(),
      ...Uint8List.fromList(text.toString().codeUnits),
    ]),
  };
}

/// Inputs of up to [limit] bytes that compress well, of several shapes: text with repeated words, runs, a gradient with
/// a repeating period, and a mix of short and far matches.
List<Uint8List> _compressible(int limit) {
  final words = [
    'alpha',
    'beta',
    'gamma',
    'delta',
    'epsilon',
    'catalog',
    'asset',
  ];
  final out = <Uint8List>[];
  for (final size in [8, 9, 16, 17, 100, 300, 1000, 2500, limit]) {
    final text = StringBuffer();
    var i = 0;
    while (text.length < size) {
      text.write('${words[(i * 7 + i ~/ 3) % words.length]} ');
      i++;
    }
    out.add(Uint8List.fromList(text.toString().codeUnits.sublist(0, size)));
    out.add(Uint8List(size)); // all zero: one long run
    out.add(Uint8List.fromList([for (var j = 0; j < size; j++) (j % 37) * 3]));
    final noisy = _bytes(size, seed: size);
    // Half noise, half a copy of the first half: far matches next to literals.
    out.add(
      Uint8List.fromList([
        ...noisy.sublist(0, size ~/ 2),
        ...noisy.sublist(0, size - size ~/ 2),
      ]),
    );
  }
  return out;
}

/// Deterministic bytes that no compressor can shrink: the top byte of a 64-bit linear congruential generator.
Uint8List _bytes(int n, {required int seed}) {
  final out = Uint8List(n);
  var x = seed * 0x9E3779B97F4A7C15 + 1;
  for (var i = 0; i < n; i++) {
    x = x * 6364136223846793005 + 1442695040888963407;
    out[i] = x >>> 56;
  }
  return out;
}
