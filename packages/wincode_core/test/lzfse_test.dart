// The lzfse port (ADR-0018, steps A and B), tested at its public functions: with what the format says, and against Apple's own
// C reference, built from source (the "lzfse" job of dart.yml, Linux only: it sets WINCODE_LZFSE_REFERENCE to the built
// `lzfse` tool and WINCODE_REQUIRE_LZFSE_REFERENCE to 1, so that a missing reference fails there instead of skipping).
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import '../tool/sample_catalogs.dart';
import 'car_builder.dart';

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

/// Another one (tool/lzfse_encode_once.c), that encodes into a buffer of the input's length plus 12 bytes, as the port
/// does. Apple's tool gives its encoder another buffer, and the size of the buffer can change the stream.
final String? _encodeOnce = Platform.environment['WINCODE_LZFSE_ENCODE_ONCE'];
final Object _skipWithoutEncodeOnce = _encodeOnce == null
    ? 'no built one-shot encoder: set WINCODE_LZFSE_ENCODE_ONCE'
    : false;

/// [_digest] over what Apple's library writes for [_encoderInputs].
const _referenceDigest =
    '236e8e8ae7f507f8d2bfe416fe4d11308abdb2828c97d2c8d3a265b37b3adb96';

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

/// Apple's encoder, with a buffer of [data].length + 12 bytes.
Uint8List _referenceEncodeOnce(Uint8List data) {
  final source = File('${_scratch.path}/raw')..writeAsBytesSync(data);
  final target = File('${_scratch.path}/stream');
  final done = Process.runSync(_encodeOnce!, [source.path, target.path]);
  if (done.exitCode != 0) {
    fail('the one-shot encoder failed (${done.exitCode}): ${done.stderr}');
  }
  return target.readAsBytesSync();
}

Uint8List _referenceEncode(Uint8List data) => _referenceRun('-encode', data)!;

Uint8List? _referenceDecode(Uint8List stream) =>
    _referenceRun('-decode', stream);

void main() {
  setUpAll(() => _scratch = Directory.systemTemp.createTempSync('lzfse_test'));
  tearDownAll(() => _scratch.deleteSync(recursive: true));

  test('a missing reference fails where CI asks for it', () {
    if (_referenceRequired && (_reference == null || _encodeOnce == null)) {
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

  // The streams that Apple's library writes for these inputs, into a buffer of the input's length plus 12 bytes
  // (tool/lzfse_encode_once.c). The other inputs are compared with the library itself, further down.
  group('the encoder writes what Apple\'s library does', () {
    for (final (what, input, stream) in [
      ('nothing', <int>[], '6276782d0000000062767824'),
      (
        '7 bytes, which it does not try to compress',
        'abcdefg'.codeUnits,
        '6276782d070000006162636465666762767824',
      ),
      (
        '8 bytes that LZVN does not make smaller',
        [0, 1, 2, 3, 4, 5, 6, 7],
        '6276782d08000000000102030405060762767824',
      ),
      (
        'a text with repeats, in LZVN',
        ('hello ' * 8).codeUnits,
        '6276786e3000000015000000e668656c6c6f203806f00fe120060000000000000062767824',
      ),
      (
        'a run of zeros, in LZVN',
        List.filled(32, 0),
        '6276786e2000000010000000680100f005e20000060000000000000062767824',
      ),
      (
        '4,096 zeros, in an lzfse block',
        List.filled(4096, 0),
        '6276783200100000040000000003007000000000000c0050830000002490000ce7d75c030000005c03000000c04ff0937c0f'
            '${'00' * 15}f0e803${'00' * 71}3456ff3f62767824',
      ),
    ]) {
      test('for $what', () {
        expect(_hex(lzfseEncode(Uint8List.fromList(input))), stream);
      });
    }

    group('for inputs on both sides of every limit of its source:', () {
      final inputs = _encoderInputs();
      late final streams = inputs.map(
        (what, input) => MapEntry(what, lzfseEncode(input)),
      );
      late final references = inputs.map(
        (what, input) => MapEntry(what, _referenceEncodeOnce(input)),
      );

      test('the same streams, byte for byte', () {
        for (final MapEntry(key: what, value: stream) in streams.entries) {
          expect(
            _firstDifference(stream, references[what]!),
            isNull,
            reason: what,
          );
        }
      }, skip: _skipWithoutEncodeOnce);

      // Without the library, the digest of what it writes stands in for it.
      test('streams with the digest of the library\'s', () {
        expect(_digest(streams.values), _referenceDigest);
      });

      test('that digest is of the library\'s streams', () {
        expect(_digest(references.values), _referenceDigest);
      }, skip: _skipWithoutEncodeOnce);

      test('streams that the decoder reads back to their inputs', () {
        for (final MapEntry(key: what, value: input) in inputs.entries) {
          expect(
            _firstDifference(lzfseDecode(streams[what]!), input),
            isNull,
            reason: what,
          );
        }
      });

      test('streams of bvx-, bvxn and bvx2 blocks, of which none is bvx1, and none longer than '
          'its input plus 12 bytes', () {
        final kinds = <String, int>{};
        for (final MapEntry(key: what, value: input) in inputs.entries) {
          final stream = streams[what]!;
          final kind = String.fromCharCodes(stream.take(4));
          kinds[kind] = (kinds[kind] ?? 0) + 1;
          expect(
            stream.length,
            lessThanOrEqualTo(input.length + 12),
            reason: what,
          );
        }
        expect(kinds.keys, unorderedEquals(['bvx-', 'bvxn', 'bvx2']));
      });
    });
  });

  group('the streams of the sample catalogs', () {
    // By what the file says of their image: grey or not, and opaque or not. One of each, since most icons are the same.
    late final Map<(bool, bool), List<List<Uint8List>>> images;

    setUpAll(() {
      final found = <(bool, bool), Map<String, List<Uint8List>>>{};
      for (final sample in sampleCatalogs) {
        final car = sample.compileIn(
          Directory('${_scratch.path}/${sample.name}'),
        )['Assets.car'];
        if (car == null) continue;
        for (final [_, bytes] in CarParts(car).entries('RENDITIONS')) {
          final parts = BitmapParts(bytes);
          final (_, width, _, _, format, _) = parts.header;
          if (width == 0) continue; // a colour, or the icon's list of sizes
          final streams = parts.streams;
          (found[(format == ' 8AG', parts.payload.$1 & 2 != 0)] ??= {})[_digest(
                streams,
              )] =
              streams;
        }
      }
      images = {
        for (final MapEntry(:key, :value) in found.entries)
          key: value.values.toList(),
      };
    });

    test('are those that Apple\'s library writes for the same rows', () {
      for (final image in images.values.expand((images) => images)) {
        for (final stream in image) {
          expect(
            _firstDifference(stream, _referenceEncodeOnce(lzfseDecode(stream))),
            isNull,
          );
        }
      }
    }, skip: _skipWithoutEncodeOnce);

    // What compare mode has to load before build 22 (docs/formats/assets-car.md, section 12).
    test('have every kind of block in every kind of image, a stream of several blocks, an image '
        'with several kinds, and one stream without chunks', () {
      String kind(Uint8List stream) => String.fromCharCodes(stream.take(4));
      expect(
        {
          for (final MapEntry(:key, :value) in images.entries)
            key: {for (final image in value) ...image.map(kind)},
        },
        {
          for (final grey in [false, true])
            for (final opaque in [false, true])
              (grey, opaque): unorderedEquals(['bvx-', 'bvxn', 'bvx2']),
        },
      );
      final all = images.values.expand((images) => images);
      expect(
        all.any((image) => image.any((stream) => _blocks(stream).length > 2)),
        isTrue,
      );
      expect(all.any((image) => {...image.map(kind)}.length > 1), isTrue);
      expect(all.any((image) => image.length == 1), isTrue);
    });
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

/// Inputs for the encoder. LZVN takes those under 4,096 bytes, and lzfse the others.
Map<String, Uint8List> _encoderInputs() {
  final out = <String, Uint8List>{};
  // Every short length, and those around the limit between the two compressors.
  for (final size in [
    for (var i = 0; i <= 40; i++) i,
    for (var i = 4088; i <= 4104; i++) i,
  ]) {
    out['$size zeros'] = Uint8List(size);
    out['$size counting bytes'] = Uint8List.fromList([
      for (var i = 0; i < size; i++) i & 0xFF,
    ]);
    out['$size bytes of noise'] = _bytes(size, seed: 70 + size);
    out['$size bytes of three values'] = Uint8List.fromList([
      for (final byte in _bytes(size, seed: 90 + size)) byte % 3,
    ]);
  }

  // Matches of each length at each distance, with none to four literals before them, then runs of literals of each
  // length. Of each list, some numbers are the last that one form holds, and some the first that it does not.
  for (final distance in [1, 2, 8, 9, 1535, 1536, 1537, 2047, 2048]) {
    for (final length in [
      3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 25, 26, 27, 33, 34, 35, 36, //
      39, 40, 41, 280, 281, 282, 297, 298,
    ]) {
      out['LZVN: $length bytes from $distance back'] = _pieces([
        (1, 1, 200), // a run, so that the whole gets smaller
        (distance, distance, length),
        for (var literals = 0; literals < 5; literals++)
          (literals, distance, length),
        (20, 7, 0),
      ]);
    }
  }
  for (final distance in [
    1, 2, 3, 4, 59, 60, 1019, 1020, 16379, 16380, //
    262138, 262139, 262140, 262141,
  ]) {
    for (final length in [3, 4, 5, 39, 40, 41, 2359, 2360, 4718, 4719]) {
      out['lzfse: $length bytes from $distance back'] = _pieces([
        (distance, distance, length),
        for (var literals = 0; literals < 5; literals++)
          (literals, distance, length),
        (4100, 7, 0),
      ]);
    }
  }
  for (final length in [235899, 235900, 235901, 235908, 235909, 471801]) {
    out['lzfse: a match of $length bytes'] = _pieces([
      (3, 3, length),
      (1, 2, 50),
    ]);
  }
  for (final count in [
    14, 15, 16, 17, 270, 271, 272, 273, 285, 286, 287, 288, //
    398, 399, 400, 401, 402, 542, 543, 671, 672, 673, 814,
  ]) {
    out['LZVN: $count literals'] = _pieces([
      (1, 1, 200),
      (40, 30, 12),
      (count, 50, 6),
      (count, 60, 9),
      (9, 1, 0),
    ]);
  }
  for (final count in [
    314, 315, 316, 629, 630, 631, 2518, 2519, 2520, 2521, 2522, 2835, //
    2836, 5000,
  ]) {
    out['lzfse: $count literals'] = _pieces([
      (4000, 3000, 12),
      (count, 50, 9),
      (count, 60, 41),
      (9, 1, 0),
    ]);
  }

  // Noise with an end that compresses, a little more each time: from where the output buffer is too short to where the
  // compressed stream fits. The noise has several lengths, because what is left over at the end goes by fours.
  for (final noise in [900, 901, 902, 903, 1003]) {
    for (var zeros = 15; zeros < 55; zeros++) {
      out['LZVN: $noise bytes of noise and $zeros zeros'] = Uint8List.fromList([
        ..._bytes(noise, seed: 3),
        ...Uint8List(zeros),
      ]);
    }
  }
  for (var zeros = 0; zeros < 1000; zeros += 10) {
    out['lzfse: noise and $zeros zeros'] = Uint8List.fromList([
      ..._bytes(8000, seed: 4),
      ...Uint8List(zeros),
    ]);
  }
  // The same in the second block, which a first one full of literals leaves little room.
  for (var zeros = 0; zeros < 1000; zeros += 50) {
    out['lzfse: a block of literals and $zeros zeros'] = Uint8List.fromList([
      for (final byte in _bytes(40300, seed: 5)) byte % 240,
      ...Uint8List(zeros),
    ]);
  }

  // A block holds 39,984 literals: 126 times 315 of them, and 294.
  for (final count in [39983, 39984, 39985, 39986]) {
    out['lzfse: $count literals before a match'] = Uint8List.fromList([
      ..._pieces([(count, 100, 50)]).map((byte) => byte % 240),
      ...Uint8List(3000),
    ]);
  }

  // Some rules decide only where rare matches meet. These seeds were searched for: without them a test run did not notice
  // when the rule was broken.
  for (final (seed, limit) in [
    (501, 1000),
    (5275, 1000),
    (655, 4096),
    (721, 4096),
    (905, 4096),
    (353, 40000),
  ]) {
    out['mix $seed of $limit'] = _mix(seed, limit);
  }
  for (final (seed, limit) in [
    (29, 1000),
    (61, 1000),
    (4, 4096),
    (396, 60000),
  ]) {
    out['tight mix $seed of $limit'] = _tight(seed, limit);
  }
  for (var seed = 1; seed <= 400; seed++) {
    out['LZVN: mix $seed'] = _mix(seed, 4096);
  }
  for (var seed = 1; seed <= 200; seed++) {
    out['lzfse: mix $seed'] = _mix(seed, 40000);
  }
  for (final (i, input) in _compressible(4095).indexed) {
    out['compressible input $i'] = input;
  }
  return out..addAll(_large());
}

/// Up to [limit] bytes that begin with a run, and go on with literals and matches in any order. Half of their numbers are
/// near a limit of the encoder's, and with few different bytes many matches overlap.
Uint8List _mix(int seed, int limit) {
  const counts = [3, 4, 10, 15, 16, 34, 40, 271, 315, 400, 542, 2359, 2520];
  const distances = [1, 2, 60, 1020, 1536, 2048, 16380];
  final rng = _Rng(seed);
  int near(List<int> limits) =>
      limits[rng.next(limits.length)] + rng.next(3) - 1;
  final size = limit ~/ 2 + rng.next(limit ~/ 2);
  final values = const [3, 16, 256, 256][rng.next(4)];
  final out = List.filled(limit ~/ 16, 0, growable: true);
  while (out.length < size) {
    final literals = rng.next(2) == 0 ? rng.next(5) : near(counts);
    for (var i = 0; i < literals; i++) {
      out.add(rng.next(values));
    }
    final distance = rng.next(2) == 0
        ? 1 + rng.next(out.length)
        : near(distances).clamp(1, out.length);
    final length = rng.next(2) == 0 ? 3 + rng.next(9) : near(counts);
    for (var i = 0; i < length; i++) {
      out.add(out[out.length - distance]);
    }
  }
  return Uint8List.fromList(out.sublist(0, size));
}

/// Up to [limit] bytes of noise with a few short matches, so that the stream just fits its buffer, or just does not.
Uint8List _tight(int seed, int limit) {
  final rng = _Rng(seed);
  final size = limit ~/ 4 + rng.next(limit * 3 ~/ 4);
  final out = List.filled(1, 0, growable: true);
  while (out.length < size) {
    for (
      var i = 20 + rng.next(rng.next(2) == 0 ? 300 : limit ~/ 4);
      i > 0;
      i--
    ) {
      out.add(rng.next(256));
    }
    final distance = 1 + rng.next(out.length);
    for (var i = 3 + rng.next(rng.next(2) == 0 ? 8 : 40); i > 0; i--) {
      out.add(out[out.length - distance]);
    }
  }
  return Uint8List.fromList(out.sublist(0, size));
}

/// For each (literals, distance, length): that many bytes of noise, and then as many as [length] says from [distance]
/// back.
Uint8List _pieces(List<(int, int, int)> pieces) {
  final out = <int>[];
  for (final (i, (literals, distance, length)) in pieces.indexed) {
    out.addAll(_bytes(literals, seed: 500 + i));
    for (var k = 0; k < length; k++) {
      out.add(out[out.length - distance]);
    }
  }
  return Uint8List.fromList(out);
}

/// Where two lists of bytes differ first, or null. A matcher would take minutes over the long ones.
String? _firstDifference(Uint8List actual, Uint8List expected) {
  if (actual.length != expected.length) {
    return '${actual.length} bytes, not ${expected.length}';
  }
  for (var i = 0; i < actual.length; i++) {
    if (actual[i] != expected[i]) return 'other bytes from $i on';
  }
  return null;
}

/// The SHA-256 over the SHA-256s of [streams].
String _digest(Iterable<Uint8List> streams) => sha256.convert([
  for (final stream in streams) ...sha256.convert(stream).bytes,
]).toString();

String _hex(Uint8List bytes) =>
    [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();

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
