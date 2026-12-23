// The PNG code (ADR-0018) at its public functions. What goes in and what is accepted is docs/formats/assets-car.md,
// sections 1 and 13; how a file is laid out is the PNG specification.
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'png_builder.dart';

// The chunks of the nine cases, with the values that docs/formats/assets-car.md, section 1, gives for them.
final _srgb = chunk('sRGB', [0]);
final _gamma = chunk('gAMA', u32(45455));
const _srgbPrimaries = [
  31270, 32900, 64000, 33000, 30000, 60000, 15000, 6000, //
];
List<int> _chrm([List<int> values = _srgbPrimaries]) =>
    chunk('cHRM', [for (final v in values) ...u32(v)]);

/// The `eXIf` of case (i): a big-endian TIFF block with one entry, the orientation, 1.
const _upright = [
  0x4D,
  0x4D,
  0x00,
  0x2A,
  0x00,
  0x00,
  0x00,
  0x08,
  0x00,
  0x01,
  0x01,
  0x12,
  0x00, //
  0x03,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00, //
];

/// An `sBIT` that says 8 bits for each channel that [colourType] has; a palette has three.
List<int> _sbit(int colourType) => chunk(
  'sBIT',
  List.filled(const {0: 1, 2: 3, 3: 3, 4: 2, 6: 4}[colourType]!, 8),
);

void main() {
  group('decodePng reads', () {
    test('an 8-bit RGBA image', () {
      final image = decodePng(
        pngFile([
          ihdr(2, 1, 6),
          idat([0, 10, 20, 30, 40, 50, 60, 70, 255]),
          chunk('IEND'),
        ]),
      );
      expect((image.width, image.height), (2, 1));
      expect(image.rgba, [10, 20, 30, 40, 50, 60, 70, 255]);
      expect(image.grey, false);
      expect(image.hasAlpha, true);
      expect(image.opaque, false);
    });

    // One 2 x 1 image per colour type: its chunks, and the pixels and flags that they mean.
    final cases =
        <
          String,
          ({
            int colourType,
            List<List<int>> before,
            List<int> row,
            List<int> rgba,
            bool grey,
            bool hasAlpha,
            bool opaque,
          })
        >{
          'RGB, as opaque': (
            colourType: 2,
            before: [],
            row: [10, 20, 30, 40, 50, 60],
            rgba: [10, 20, 30, 255, 40, 50, 60, 255],
            grey: false,
            hasAlpha: false,
            opaque: true,
          ),
          'grey': (
            colourType: 0,
            before: [],
            row: [7, 200],
            rgba: [7, 7, 7, 255, 200, 200, 200, 255],
            grey: true,
            hasAlpha: false,
            opaque: true,
          ),
          'grey with alpha': (
            colourType: 4,
            before: [],
            row: [7, 128, 200, 255],
            rgba: [7, 7, 7, 128, 200, 200, 200, 255],
            grey: true,
            hasAlpha: true,
            opaque: false,
          ),
          'RGBA with every alpha 255, which has a channel and is opaque': (
            colourType: 6,
            before: [],
            row: [1, 2, 3, 255, 4, 5, 6, 255],
            rgba: [1, 2, 3, 255, 4, 5, 6, 255],
            grey: false,
            hasAlpha: true,
            opaque: true,
          ),
          'a palette, which is not grey even when its colours are': (
            colourType: 3,
            before: [
              chunk('PLTE', [1, 1, 1, 9, 9, 9]),
            ],
            row: [1, 0],
            rgba: [9, 9, 9, 255, 1, 1, 1, 255],
            grey: false,
            hasAlpha: false,
            opaque: true,
          ),
          'a palette with a tRNS, whose entries past its end are opaque': (
            colourType: 3,
            before: [
              chunk('PLTE', [1, 2, 3, 4, 5, 6]),
              chunk('tRNS', [9]),
            ],
            row: [1, 0],
            rgba: [4, 5, 6, 255, 1, 2, 3, 9],
            grey: false,
            hasAlpha: true,
            opaque: false,
          ),
          'grey with a tRNS, one grey value fully transparent': (
            colourType: 0,
            before: [
              chunk('tRNS', [0, 7]),
            ],
            row: [7, 8],
            rgba: [7, 7, 7, 0, 8, 8, 8, 255],
            grey: true,
            hasAlpha: true,
            opaque: false,
          ),
          'RGB with a tRNS, that colour and no other transparent': (
            colourType: 2,
            before: [
              chunk('tRNS', [0, 10, 0, 20, 0, 30]),
            ],
            row: [10, 20, 30, 10, 20, 31],
            rgba: [10, 20, 30, 0, 10, 20, 31, 255],
            grey: false,
            hasAlpha: true,
            opaque: false,
          ),
        };

    for (final entry in cases.entries) {
      test(entry.key, () {
        final c = entry.value;
        final image = decodePng(
          pngFile([
            ihdr(2, 1, c.colourType),
            ...c.before,
            idat([0, ...c.row]),
            chunk('IEND'),
          ]),
        );
        expect(image.rgba, c.rgba);
        expect(image.grey, c.grey, reason: 'grey');
        expect(image.hasAlpha, c.hasAlpha, reason: 'hasAlpha');
        expect(image.opaque, c.opaque, reason: 'opaque');
      });
    }

    test('image data split over several IDAT chunks', () {
      final data = zlib.encode([0, 1, 2, 3, 4, 5, 6]);
      final image = decodePng(
        pngFile([
          ihdr(2, 1, 2),
          chunk('IDAT', data.sublist(0, 3)),
          chunk('IDAT', []),
          chunk('IDAT', data.sublist(3)),
          chunk('IEND'),
        ]),
      );
      expect(image.rgba, [1, 2, 3, 255, 4, 5, 6, 255]);
    });
  });

  group('decodePng, on the closed list\'s edges, reads', () {
    /// A 1 x 1 RGB image with [before] ahead of its data.
    PngImage rgb(List<List<int>> before) => decodePng(
      pngFile([
        ihdr(1, 1, 2),
        ...before,
        idat([0, 1, 2, 3]),
        chunk('IEND'),
      ]),
    );

    test('an sRGB chunk, of any intent', () {
      for (var intent = 0; intent < 4; intent++) {
        expect(
          rgb([
            chunk('sRGB', [intent]),
          ]).rgba,
          [1, 2, 3, 255],
        );
      }
    });

    test('a gAMA of 45455 alone, on 8-bit RGB, without converting', () {
      expect(rgb([chunk('gAMA', u32(45455))]).rgba, [1, 2, 3, 255]);
    });

    test('that gAMA beside sRGB, sRGB and cHRM, or cHRM, in any order', () {
      final cases = {
        '(c)': [_srgb, _gamma],
        '(d)': [_srgb, _gamma, _chrm()],
        '(e)': [_gamma, _chrm()],
      };
      for (final entry in cases.entries) {
        for (final chunks in [entry.value, entry.value.reversed.toList()]) {
          expect(rgb(chunks).rgba, [1, 2, 3, 255], reason: entry.key);
        }
      }
    });

    test('an sBIT of 8, 8, 8 or 5, 6, 5 on 8-bit RGB, changing nothing', () {
      for (final bits in [
        [8, 8, 8],
        [5, 6, 5],
      ]) {
        expect(rgb([chunk('sBIT', bits)]).rgba, [1, 2, 3, 255]);
      }
    });

    test('the eXIf that holds only orientation 1, on 8-bit RGB', () {
      expect(rgb([chunk('eXIf', _upright)]).rgba, [1, 2, 3, 255]);
    });

    test('16-bit RGB whose two bytes are equal, as that byte', () {
      final image = decodePng(
        pngFile([
          ihdr(2, 1, 2, bitDepth: 16),
          idat([0, 7, 7, 0, 0, 255, 255, 1, 1, 2, 2, 3, 3]),
          chunk('IEND'),
        ]),
      );
      expect(image.rgba, [7, 0, 255, 255, 1, 2, 3, 255]);
      expect(image.grey, false);
      expect(image.hasAlpha, false);
    });

    // The leftmost pixel is in the high bits of a byte. The bits after the last pixel of a row mean nothing: here they
    // are all set, and would be an index past the palette or another colour.
    final palettes = {
      1: (
        row: [0xB1, 0x7F], // 1 0 1 1 0 0 0 1, 0 1 and six unused bits
        indices: [1, 0, 1, 1, 0, 0, 0, 1, 0, 1],
      ),
      2: (
        row: [0xC9, 0x7F], // 3 0 2 1, 1 and six unused bits
        indices: [3, 0, 2, 1, 1],
      ),
      4: (
        row: [0xF4, 0x9F], // 15 4, 9 and four unused bits
        indices: [15, 4, 9],
      ),
    };
    for (final MapEntry(key: bitDepth, value: (:row, :indices))
        in palettes.entries) {
      test('a palette image of $bitDepth bits, with as many colours', () {
        final image = decodePng(
          pngFile([
            ihdr(indices.length, 1, 3, bitDepth: bitDepth),
            chunk('PLTE', [
              for (var i = 0; i < 1 << bitDepth; i++) ...[i, 100 + i, 200 + i],
            ]),
            idat([0, ...row]),
            chunk('IEND'),
          ]),
        );
        expect(image.rgba, [
          for (final i in indices) ...[i, 100 + i, 200 + i, 255],
        ]);
        expect(image.grey, false);
        expect(image.hasAlpha, false);
      });
    }

    // The unused bits of the last byte hold a level between black and white, which must not count.
    final greys = {
      1: (row: [0xB1, 0x7F], white: [1, 0, 1, 1, 0, 0, 0, 1, 0, 1]),
      2: (row: [0xC3, 0xEA], white: [1, 0, 0, 1, 1]),
      4: (row: [0xF0, 0xF7], white: [1, 0, 1]),
    };
    for (final MapEntry(key: bitDepth, value: (:row, :white))
        in greys.entries) {
      test('a black and white image of $bitDepth bits, as 0 and 255', () {
        final image = decodePng(
          pngFile([
            ihdr(white.length, 1, 0, bitDepth: bitDepth),
            idat([0, ...row]),
            chunk('IEND'),
          ]),
        );
        expect(image.rgba, [
          for (final w in white) ...[w * 255, w * 255, w * 255, 255],
        ]);
        expect(image.grey, true);
        expect(image.hasAlpha, false);
      });
    }

    // Case (g): a sample × 255, × 85 or × 17.
    for (final (bitDepth, row, levels) in [
      (2, [0x1B], [0, 85, 170, 255]),
      (
        4,
        [0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF],
        [
          0, 17, 34, 51, 68, 85, 102, 119, //
          136, 153, 170, 187, 204, 221, 238, 255,
        ],
      ),
    ]) {
      test('a grey image of $bitDepth bits, at every level', () {
        final image = decodePng(
          pngFile([
            ihdr(levels.length, 1, 0, bitDepth: bitDepth),
            idat([0, ...row]),
            chunk('IEND'),
          ]),
        );
        expect(image.rgba, [
          for (final level in levels) ...[level, level, level, 255],
        ]);
        expect(image.grey, true);
      });
    }

    test('rows of less than 8 bits that are filtered, byte by byte', () {
      // Two rows of three 4-bit pixels, 1 2 3 and 4 5 6: the bytes 12 30 and 45 60. The first is Sub, which counts from
      // the byte before, and the second Up.
      final image = decodePng(
        pngFile([
          ihdr(3, 2, 3, bitDepth: 4),
          chunk('PLTE', [
            for (var i = 0; i < 7; i++) ...[i, 0, 0],
          ]),
          idat([1, 0x12, 0x30 - 0x12, 2, 0x45 - 0x12, 0x60 - 0x30]),
          chunk('IEND'),
        ]),
      );
      expect(
        [for (var i = 0; i < 24; i += 4) image.rgba[i]],
        [1, 2, 3, 4, 5, 6],
      );
    });

    test('16-bit rows that are filtered: the filters work on bytes', () {
      // Sub over a 6-byte pixel: each byte counts from the same byte of the pixel to its left.
      final image = decodePng(
        pngFile([
          ihdr(2, 1, 2, bitDepth: 16),
          idat([1, 5, 5, 6, 6, 7, 7, 1, 1, 2, 2, 3, 3]),
          chunk('IEND'),
        ]),
      );
      expect(image.rgba, [5, 6, 7, 255, 6, 8, 10, 255]);
    });

    test('unused bytes after the zlib stream, which decoders ignore', () {
      final image = decodePng(
        pngFile([
          ihdr(1, 1, 2),
          chunk('IDAT', [
            ...zlib.encode([0, 1, 2, 3]),
            0, 0, 0, //
          ]),
          chunk('IEND'),
        ]),
      );
      expect(image.rgba, [1, 2, 3, 255]);
    });

    test('the chunks on the named list, whatever they hold', () {
      const named = [
        'pHYs', 'tEXt', 'zTXt', 'iTXt', 'tIME', 'bKGD', 'hIST', 'sPLT', //
      ];
      for (final type in named) {
        expect(
          rgb([
            chunk(type, [1, 2, 3]),
          ]).rgba,
          [1, 2, 3, 255],
          reason: type,
        );
      }
    });
  });

  group('decodePng answers out of scope, with the reason, for', () {
    Matcher outOfScope(String reason) => throwsA(
      isA<PngOutOfScopeException>().having(
        (e) => e.reason,
        'reason',
        contains(reason),
      ),
    );

    /// A 1 x 1 image with [before] ahead of its data. Its one row is long enough for any pixel.
    Uint8List one(
      List<List<int>> before, {
      int colourType = 2,
      int bitDepth = 8,
      int interlace = 0,
      List<int>? row,
    }) {
      final bytes = const {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colourType]!;
      return pngFile([
        ihdr(1, 1, colourType, bitDepth: bitDepth, interlace: interlace),
        ...before,
        if (colourType == 3) chunk('PLTE', [1, 2, 3]),
        idat([0, ...row ?? List.filled((bytes * bitDepth + 7) ~/ 8, 0)]),
        chunk('IEND'),
      ]);
    }

    test('a chunk that is neither handled nor on the named list', () {
      const chunks = [
        'iCCP', 'cICP', 'mDCV', 'cLLI', // colour
        'acTL', 'fcTL', 'fdAT', 'iDOT', 'gIFg', 'zzZz',
      ];
      for (final type in chunks) {
        expect(
          () => decodePng(
            one([
              chunk(type, [0]),
            ]),
          ),
          outOfScope('the chunk $type'),
          reason: type,
        );
      }
    });

    test('a CgBI file, whose first chunk is CgBI', () {
      final file = pngFile([
        chunk('CgBI', [0x50, 0, 0x20, 0x06]),
        ihdr(1, 1, 6),
        idat([0, 1, 2, 3, 4]),
        chunk('IEND'),
      ]);
      expect(() => decodePng(file), outOfScope('the chunk CgBI'));
    });

    test('a palette in an RGB or RGBA image', () {
      for (final colourType in [2, 6]) {
        expect(
          () => decodePng(
            one([
              chunk('PLTE', [1, 2, 3]),
            ], colourType: colourType),
          ),
          outOfScope('PLTE'),
        );
      }
    });

    // Cases (f) and (g) were observed with no chunk but PLTE, and not interlaced.
    for (final bitDepth in [1, 2, 4]) {
      for (final (colourType, name) in [(0, 'grey'), (3, 'a palette')]) {
        test('$bitDepth bits of $name, with anything more', () {
          Uint8List file(List<List<int>> before, {int interlace = 0}) =>
              pngFile([
                ihdr(
                  1,
                  1,
                  colourType,
                  bitDepth: bitDepth,
                  interlace: interlace,
                ),
                ...before,
                idat([0, 0]),
                chunk('IEND'),
              ]);
          final palette = [
            if (colourType == 3) chunk('PLTE', [1, 2, 3]),
          ];
          final files = {
            'with sRGB': file([_srgb, ...palette]),
            'with gAMA': file([_gamma, ...palette]),
            'with cHRM': file([_chrm(), ...palette]),
            'with sBIT': file([_sbit(colourType), ...palette]),
            'with eXIf': file([chunk('eXIf', _upright), ...palette]),
            // A tRNS that changes no pixel, and still counts.
            'with a tRNS': file([
              ...palette,
              chunk('tRNS', colourType == 3 ? [255] : [0, 1]),
            ]),
            'interlaced': file(palette, interlace: 1),
          };
          for (final entry in files.entries) {
            expect(
              () => decodePng(entry.value),
              outOfScope(entry.key),
              reason: entry.key,
            );
          }
        });
      }
    }

    // Section 1: a JPEG is read by nothing here, and it is no damaged PNG.
    test('a JPEG, whatever its name is', () {
      expect(
        () => decodePng(
          Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46]),
        ),
        outOfScope('a JPEG'),
      );
    });

    test('16 bits of a colour type other than RGB', () {
      for (final colourType in [0, 4, 6]) {
        expect(
          () => decodePng(one([], colourType: colourType, bitDepth: 16)),
          outOfScope('16 bits'),
          reason: 'colour type $colourType',
        );
      }
    });

    test('16-bit RGB with a colour chunk, a tRNS or interlacing', () {
      final files = {
        'sRGB': one([
          chunk('sRGB', [0]),
        ], bitDepth: 16),
        'gAMA': one([chunk('gAMA', u32(45455))], bitDepth: 16),
        'tRNS': one([chunk('tRNS', List.filled(6, 0))], bitDepth: 16),
        'interlaced': one([], bitDepth: 16, interlace: 1),
      };
      for (final entry in files.entries) {
        expect(
          () => decodePng(entry.value),
          outOfScope(entry.key),
          reason: entry.key,
        );
      }
    });

    test('16-bit RGB with a sample whose two bytes differ', () {
      for (var at = 0; at < 6; at++) {
        final row = List.filled(6, 9)..[at] = 8;
        expect(
          () => decodePng(one([], bitDepth: 16, row: row)),
          outOfScope('two bytes differ'),
          reason: 'byte $at',
        );
      }
    });

    test('a gAMA with another value', () {
      for (final value in [45454, 45456, 100000, 0]) {
        expect(
          () => decodePng(one([chunk('gAMA', u32(value))])),
          outOfScope('gAMA with the value $value'),
        );
      }
    });

    // Every case of the table that is 8-bit RGB with chunks: each is let in only as it was observed.
    final rgbCases = {
      '(a)': [_gamma],
      '(c)': [_srgb, _gamma],
      '(d)': [_srgb, _gamma, _chrm()],
      '(e)': [_gamma, _chrm()],
      '(h)': [_sbit(2)],
      '(i)': [chunk('eXIf', _upright)],
    };
    for (final MapEntry(key: name, value: chunks) in rgbCases.entries) {
      test('case $name on another colour type, interlaced or with a tRNS', () {
        final files = {
          for (final colourType in [0, 3, 4, 6])
            'colour type $colourType': one(
              name == '(h)' ? [_sbit(colourType)] : chunks,
              colourType: colourType,
            ),
          'interlaced': one(chunks, interlace: 1),
          'tRNS': one([...chunks, chunk('tRNS', List.filled(6, 0))]),
          '16 bits': one(chunks, bitDepth: 16),
        };
        for (final entry in files.entries) {
          expect(
            () => decodePng(entry.value),
            outOfScope(entry.key),
            reason: entry.key,
          );
        }
      });
    }

    test('chunks that are each on the table, in a combination that is not', () {
      final combinations = {
        'cHRM': [_chrm()],
        'sRGB and cHRM': [_srgb, _chrm()],
        'sRGB and sBIT': [_srgb, _sbit(2)],
        'gAMA and sBIT': [_gamma, _sbit(2)],
        'sRGB and eXIf': [_srgb, chunk('eXIf', _upright)],
        'gAMA and eXIf': [_gamma, chunk('eXIf', _upright)],
        'sBIT and eXIf': [_sbit(2), chunk('eXIf', _upright)],
        'sRGB and gAMA and cHRM and sBIT': [_srgb, _gamma, _chrm(), _sbit(2)],
      };
      for (final entry in combinations.entries) {
        expect(
          () => decodePng(one(entry.value)),
          outOfScope(entry.key),
          reason: entry.key,
        );
      }
    });

    test('an sRGB of another intent beside gAMA, though not on its own', () {
      for (final intent in [1, 2, 3]) {
        for (final more in [
          <List<int>>[],
          [_chrm()],
        ]) {
          expect(
            () => decodePng(
              one([
                chunk('sRGB', [intent]),
                _gamma,
                ...more,
              ]),
            ),
            outOfScope('sRGB with the value $intent'),
          );
        }
      }
    });

    test('a gAMA of another value beside sRGB or cHRM', () {
      for (final others in [
        [_srgb],
        [_chrm()],
        [_srgb, _chrm()],
      ]) {
        expect(
          () => decodePng(one([...others, chunk('gAMA', u32(45454))])),
          outOfScope('gAMA with the value 45454'),
        );
      }
    });

    test('a cHRM that differs from sRGB\'s in any one of its eight values', () {
      for (var at = 0; at < 8; at++) {
        for (final by in [-1, 1]) {
          final values = [..._srgbPrimaries]..[at] += by;
          expect(
            () => decodePng(one([_gamma, _chrm(values)])),
            outOfScope('cHRM'),
            reason: 'value $at',
          );
        }
      }
    });

    test('an sBIT of any other three values', () {
      for (final bits in [
        [8, 8, 7],
        [7, 8, 8],
        [8, 7, 8],
        [5, 5, 5],
        [5, 6, 6],
        [6, 5, 5],
        [1, 1, 1],
        [0, 0, 0], // the standard allows neither 0 nor 9
        [9, 9, 9],
      ]) {
        expect(
          () => decodePng(one([chunk('sBIT', bits)])),
          outOfScope('sBIT with the value ${bits.join(', ')}'),
        );
      }
    });

    test('an eXIf that differs in any one byte, or is shorter or longer', () {
      final others = [
        for (var at = 0; at < _upright.length; at++) [..._upright]..[at] ^= 1,
        [..._upright]..[19] = 6, // a quarter turn, which changes the output
        // The same entry, written little-endian.
        [
          0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00, 0x12, //
          0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, //
          0x00, 0x00, 0x00, 0x00,
        ],
        _upright.sublist(0, 25),
        [..._upright, 0],
        <int>[],
      ];
      for (final body in others) {
        expect(
          () => decodePng(one([chunk('eXIf', body)])),
          outOfScope('eXIf'),
          reason: '$body',
        );
      }
    });

    test('an eXIf, without repeating what it holds: it can be private', () {
      final body = [..._upright, ...'Jane Doe'.codeUnits];
      expect(
        () => decodePng(one([chunk('eXIf', body)])),
        throwsA(
          isA<PngOutOfScopeException>().having(
            (e) => e.reason,
            'reason',
            isNot(anyOf(contains('Jane'), contains('74'))), // 74 is J
          ),
        ),
      );
    });

    test('bytes after IEND, which are outside the PNG datastream', () {
      final good = one([]);
      final files = [
        Uint8List.fromList([...good, 0]),
        Uint8List.fromList([...good, ...chunk('IEND')]),
      ];
      for (final file in files) {
        expect(() => decodePng(file), outOfScope('bytes after IEND'));
      }
    });

    test('more than 64 megapixels, before the image data is read', () {
      final file = pngFile([
        ihdr(8001, 8000, 6),
        idat([0]),
        chunk('IEND'),
      ]);
      expect(() => decodePng(file), outOfScope('64 megapixels'));
    });
  });

  test('decodePng masks the unused high bits of a tRNS value', () {
    final image = decodePng(
      pngFile([
        ihdr(2, 1, 0),
        chunk('tRNS', [0xAB, 7]),
        idat([0, 7, 8]),
        chunk('IEND'),
      ]),
    );
    expect(image.rgba, [7, 7, 7, 0, 8, 8, 8, 255]);
  });

  group('decodePng refuses a damaged file with a FormatException', () {
    final header = ihdr(2, 1, 2);
    final data = idat([0, 1, 2, 3, 4, 5, 6]);
    final end = chunk('IEND');
    final good = pngFile([
      header,
      chunk('pHYs', [1]),
      data,
      end,
    ]);

    void refused(Uint8List file, [String? reason]) =>
        expect(() => decodePng(file), throwsFormatException, reason: reason);

    void refusedAll(Map<String, List<List<int>>> files) {
      for (final entry in files.entries) {
        refused(pngFile(entry.value), entry.key);
      }
    }

    test('that is not a PNG', () {
      refused(Uint8List(0));
      refused(Uint8List.fromList('GIF89a and more'.codeUnits));
      refused(Uint8List.fromList(pngSignature), 'no chunk');
      refused(Uint8List.fromList(good)..[0] = 0x88, 'a changed signature');
    });

    test('that is cut short, at any byte', () {
      for (var cut = 0; cut < good.length; cut++) {
        refused(good.sublist(0, cut), 'cut at $cut of ${good.length}');
      }
    });

    test('with a wrong CRC in any chunk, one it passes over included', () {
      var end = 8;
      while (end < good.length) {
        end += 12 + ByteData.sublistView(good).getUint32(end);
        refused(
          Uint8List.fromList(good)..[end - 1] ^= 1,
          'the chunk that ends at $end',
        );
      }
    });

    test('with a chunk missing, repeated or out of place', () {
      final palette = chunk('PLTE', [1, 2, 3]);
      final srgb = chunk('sRGB', [0]);
      final gamma = chunk('gAMA', u32(45455));
      final trns = chunk('tRNS', List.filled(6, 0));
      final exif = chunk('eXIf', _upright);
      refusedAll({
        'no IHDR': [data, end],
        'IHDR after another chunk': [chunk('tEXt'), header, data, end],
        'two IHDR': [header, header, data, end],
        'no IDAT': [header, end],
        'IDAT in two places': [header, data, chunk('tEXt'), data, end],
        'no IEND': [header, data],
        'an IEND with data': [
          header,
          data,
          chunk('IEND', [0]),
        ],
        'two sRGB': [header, srgb, srgb, data, end],
        'two gAMA': [header, gamma, gamma, data, end],
        'two tRNS': [header, trns, trns, data, end],
        'sRGB after IDAT': [header, data, srgb, end],
        'gAMA after IDAT': [header, data, gamma, end],
        'tRNS after IDAT': [header, data, trns, end],
        'PLTE after IDAT': [header, data, palette, end],
        'sRGB after PLTE': [
          ihdr(1, 1, 3),
          palette,
          srgb,
          idat([0, 0]),
          end,
        ],
        'two cHRM': [header, _chrm(), _chrm(), data, end],
        'two sBIT': [header, _sbit(2), _sbit(2), data, end],
        'two eXIf': [header, exif, exif, data, end],
        'cHRM after IDAT': [header, data, _chrm(), end],
        'sBIT after IDAT': [header, data, _sbit(2), end],
        'eXIf after IDAT': [header, data, exif, end],
        for (final (name, late) in [('cHRM', _chrm()), ('sBIT', _sbit(3))])
          '$name after PLTE': [
            ihdr(1, 1, 3),
            palette,
            late,
            idat([0, 0]),
            end,
          ],
        'a type that is not four letters': [header, chunk('ab1d'), data, end],
      });
    });

    test('with a bad IHDR', () {
      List<int> header0(List<int> body) => chunk('IHDR', body);
      final body = [...u32(2), ...u32(1), 8, 2, 0, 0, 0];
      List<int> changed(int at, int value) => header0([...body]..[at] = value);
      refusedAll({
        'too short': [header0(body.sublist(0, 12)), data, end],
        'too long': [
          header0([...body, 0]),
          data,
          end,
        ],
        'width 0': [changed(3, 0), data, end],
        'height 0': [changed(7, 0), data, end],
        'width over 2^31 - 1': [changed(0, 0x80), data, end],
        'colour type 1': [changed(9, 1), data, end],
        'colour type 7': [changed(9, 7), data, end],
        'RGB of 4 bits': [changed(8, 4), data, end],
        'grey of 3 bits': [ihdr(1, 1, 0, bitDepth: 3), data, end],
        'palette of 16 bits': [ihdr(1, 1, 3, bitDepth: 16), data, end],
        'compression method 1': [changed(10, 1), data, end],
        'filter method 1': [changed(11, 1), data, end],
        'interlace method 2': [changed(12, 2), data, end],
      });
    });

    test('with a bad PLTE, tRNS, sRGB or gAMA', () {
      final indexed = ihdr(2, 1, 3);
      final row = idat([0, 0, 1]);
      final two = chunk('PLTE', [1, 2, 3, 4, 5, 6]);
      refusedAll({
        'a palette image with no PLTE': [indexed, row, end],
        'an index past the palette': [
          indexed,
          chunk('PLTE', [1, 2, 3]),
          row,
          end,
        ],
        'an index past the palette, of 2 bits': [
          ihdr(4, 1, 3, bitDepth: 2),
          chunk('PLTE', List.filled(9, 0)),
          idat([0, 0x03]), // 0 0 0 3
          end,
        ],
        'a PLTE of more entries than 2 bits can name': [
          ihdr(4, 1, 3, bitDepth: 2),
          chunk('PLTE', List.filled(15, 0)),
          idat([0, 0]),
          end,
        ],
        'an empty PLTE': [indexed, chunk('PLTE'), row, end],
        'a PLTE of 4 bytes': [
          indexed,
          chunk('PLTE', [1, 2, 3, 4]),
          row,
          end,
        ],
        'a PLTE of 257 entries': [
          indexed,
          chunk('PLTE', List.filled(257 * 3, 0)),
          row,
          end,
        ],
        'a PLTE in a grey image': [ihdr(2, 1, 0), two, row, end],
        'a tRNS longer than the palette': [
          indexed,
          two,
          chunk('tRNS', [1, 2, 3]),
          row,
          end,
        ],
        'a tRNS before the PLTE': [
          indexed,
          chunk('tRNS', [1]),
          two,
          row,
          end,
        ],
        'a grey tRNS of 6 bytes': [
          ihdr(2, 1, 0),
          chunk('tRNS', List.filled(6, 0)),
          row,
          end,
        ],
        'an RGB tRNS of 2 bytes': [
          header,
          chunk('tRNS', [0, 0]),
          data,
          end,
        ],
        'a tRNS beside an alpha channel': [
          ihdr(1, 1, 6),
          chunk('tRNS', [0, 0]),
          idat([0, 1, 2, 3, 4]),
          end,
        ],
        'an sRGB of no byte': [header, chunk('sRGB'), data, end],
        'an sRGB of intent 4': [
          header,
          chunk('sRGB', [4]),
          data,
          end,
        ],
        'a gAMA of 2 bytes': [
          header,
          chunk('gAMA', [0, 0]),
          data,
          end,
        ],
        for (final length in [0, 28, 31, 33, 36])
          'a cHRM of $length bytes': [
            header,
            _gamma,
            chunk('cHRM', List.filled(length, 0)),
            data,
            end,
          ],
        // One byte for each channel, and three for a palette.
        for (final (colourType, right) in [
          (0, 1),
          (2, 3),
          (3, 3),
          (4, 2),
          (6, 4),
        ])
          for (final length in [0, right - 1, right + 1])
            'an sBIT of $length bytes with colour type $colourType': [
              ihdr(1, 1, colourType),
              chunk('sBIT', List.filled(length, 8)),
              if (colourType == 3) chunk('PLTE', [1, 2, 3]),
              idat([0, 0, 0, 0, 0].sublist(0, colourType == 3 ? 2 : right + 1)),
              end,
            ],
      });
    });

    test('with bad image data', () {
      final stream = zlib.encode([0, 1, 2, 3, 4, 5, 6]);
      List<List<int>> holding(List<int> bytes) => [
        header,
        chunk('IDAT', bytes),
        end,
      ];
      refusedAll({
        'no byte': holding([]),
        'not a zlib stream': holding([1, 2, 3, 4]),
        'raw deflate': holding(ZLibCodec(raw: true).encode([0, 1, 2, 3])),
        'a gzip stream': holding(gzip.encode([0, 1, 2, 3, 4, 5, 6])),
        'a zlib stream cut in half': holding(stream.sublist(0, 6)),
        'a wrong Adler-32': holding([...stream]..[stream.length - 1] ^= 1),
        'a row too few': [
          header,
          idat([0, 1, 2, 3]),
          end,
        ],
        'a row too many': [
          header,
          idat([0, 1, 2, 3, 4, 5, 6, 0]),
          end,
        ],
        'filter type 5': [
          header,
          idat([5, 1, 2, 3, 4, 5, 6]),
          end,
        ],
      });
    });

    test('that inflates to far more than its header says', () {
      final file = pngFile([header, idat(Uint8List(32 << 20)), end]);
      expect(
        () => decodePng(file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('more image data'),
          ),
        ),
      );
    });

    test('or answers in one of its three ways, whatever chunk is changed', () {
      final seeds = [
        [
          ihdr(9, 9, 6, interlace: 1),
          chunk('sRGB', [0]),
          idat(List.filled(9 * 9 * 4 + 20, 0)),
          end,
        ],
        [
          ihdr(3, 2, 3),
          chunk('PLTE', [1, 2, 3, 4, 5, 6]),
          chunk('tRNS', [7]),
          idat([0, 0, 1, 0, 2, 1, 0, 1]),
          end,
        ],
        [
          ihdr(2, 1, 2, bitDepth: 16),
          idat([0, 7, 7, 0, 0, 255, 255, 1, 1, 2, 2, 3, 3]),
          end,
        ],
        [header, chunk('gAMA', u32(45455)), data, end],
        [header, _srgb, _gamma, _chrm(), data, end],
        [header, _sbit(2), data, end],
        [header, chunk('eXIf', _upright), data, end],
        [
          ihdr(5, 2, 3, bitDepth: 2),
          chunk('PLTE', [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]),
          idat([1, 0xC9, 0x7F, 2, 0x11, 0x22]),
          end,
        ],
        [
          ihdr(3, 2, 0, bitDepth: 4),
          idat([0, 0xF0, 0xF0, 0, 0x0F, 0x00]),
          end,
        ],
      ];
      var x = 1;
      int next(int bound) {
        x = x * 6364136223846793005 + 1442695040888963407;
        return (x >>> 33) % bound;
      }

      final outcomes = <String, int>{};
      for (var round = 0; round < 9000; round++) {
        final chunks = [...seeds[round % seeds.length]];
        final at = next(chunks.length);
        final bytes = chunks[at];
        final type = String.fromCharCodes(bytes, 4, 8);
        final body = bytes.sublist(8, bytes.length - 4);
        switch (next(6)) {
          case 0:
            chunks.removeAt(at);
          case 1:
            chunks.insert(next(chunks.length), chunks[at]);
          case 2:
            chunks[at] = chunk(type, body.sublist(0, next(body.length + 1)));
          case 3:
            chunks[at] = chunk(type, [...body, next(256)]);
          default:
            if (body.isEmpty) continue;
            chunks[at] = chunk(
              type,
              [...body]..[next(body.length)] = next(256),
            );
        }
        var outcome = 'an image';
        try {
          decodePng(pngFile(chunks));
        } on FormatException {
          outcome = 'damaged';
        } on PngOutOfScopeException {
          outcome = 'out of scope';
        }
        outcomes[outcome] = (outcomes[outcome] ?? 0) + 1;
      }
      expect(outcomes.keys, hasLength(3), reason: '$outcomes');
    });
  });

  group('encodePng', () {
    final pixels = Uint8List.fromList([10, 20, 30, 40, 50, 60, 70, 255]);

    test('writes IHDR, sRGB, one zlib IDAT and IEND, and nothing else', () {
      final file = encodePng(RgbaImage(2, 1, pixels));
      final chunks = readChunks(file);
      expect(
        [for (final (type, _) in chunks) type],
        ['IHDR', 'sRGB', 'IDAT', 'IEND'],
      );
      // Width 2, height 1, 8 bits, colour type 6, compression 0, filter 0, not interlaced.
      expect(chunks[0].$2, [0, 0, 0, 2, 0, 0, 0, 1, 8, 6, 0, 0, 0]);
      expect(chunks[1].$2, [0], reason: 'the rendering intent');
      // Each row: the filter type 0, then R, G, B, A, not premultiplied.
      expect(zlib.decode(chunks[2].$2), [0, ...pixels]);
      expect(file.sublist(file.length - 12), [
        0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82, //
      ]);
    });

    test('writes what decodePng reads back', () {
      final source = Uint8List.fromList([
        for (var i = 0; i < 17 * 5 * 4; i++) (i * 37 + i ~/ 11) & 255,
      ]);
      final image = decodePng(encodePng(RgbaImage(17, 5, source)));
      expect((image.width, image.height), (17, 5));
      expect(image.rgba, source);
      expect(image.hasAlpha, true);
      expect(image.grey, false);
    });

    test('is never given pixels that do not fit the size', () {
      expect(() => RgbaImage(2, 1, Uint8List(7)), throwsArgumentError);
      expect(() => RgbaImage(2, 1, Uint8List(12)), throwsArgumentError);
      expect(() => RgbaImage(0, 1, Uint8List(0)), throwsArgumentError);
      expect(() => RgbaImage(1, 0, Uint8List(0)), throwsArgumentError);
    });
  });

  group('downscalePng', () {
    /// An image of opaque greys, one value per pixel.
    RgbaImage greys(int width, List<int> values) => RgbaImage(
      width,
      values.length ~/ width,
      Uint8List.fromList([
        for (final v in values) ...[v, v, v, 255],
      ]),
    );
    List<int> shrunk(int width, int height, List<List<int>> pixels) =>
        downscalePng(
          RgbaImage(
            pixels.length,
            1,
            Uint8List.fromList([for (final p in pixels) ...p]),
          ),
          width,
          height,
        ).rgba;

    test('averages each block, rounding half up', () {
      final small = downscalePng(
        greys(4, [
          0, 0, 0, 0, //
          0, 1, 1, 1, //
          0, 1, 10, 20, //
          1, 1, 30, 41, //
        ]),
        2,
        2,
      );
      expect((small.width, small.height), (2, 2));
      // 0.25, 0.5, 0.75 and 25.25.
      expect(small.rgba, greys(2, [0, 1, 1, 25]).rgba);
    });

    test('weights a pixel by the part of it that is covered', () {
      // From 3 to 2, each new pixel covers one old pixel and half of the middle one.
      expect(
        downscalePng(greys(3, [0, 90, 255]), 2, 1).rgba,
        greys(2, [30, 200]).rgba,
      );
      // From 3 x 3 to 2 x 2, the middle pixel is a ninth of each new pixel.
      expect(
        downscalePng(greys(3, [0, 0, 0, 0, 90, 0, 0, 0, 0]), 2, 2).rgba,
        greys(2, [10, 10, 10, 10]).rgba,
      );
    });

    test('weights colours by alpha, so that a transparent pixel adds none', () {
      expect(
        shrunk(1, 1, [
          [255, 0, 0, 255],
          [0, 255, 0, 0],
        ]),
        [255, 0, 0, 128], // alpha 127.5
      );
      expect(
        shrunk(1, 1, [
          [200, 200, 200, 100],
          [100, 100, 100, 200],
        ]),
        [133, 133, 133, 150], // the colour 133.33
      );
      expect(
        shrunk(1, 1, [
          [0, 1, 2, 1],
          [1, 2, 3, 1],
        ]),
        [1, 2, 3, 1], // 0.5, 1.5 and 2.5, each rounded up
      );
    });

    test('writes 0, 0, 0, 0 for a pixel whose alpha comes out as 0', () {
      expect(
        shrunk(1, 1, [
          [9, 9, 9, 1], // alpha 0.25 over the four
          [0, 0, 0, 0],
          [0, 0, 0, 0],
          [0, 0, 0, 0],
        ]),
        [0, 0, 0, 0],
      );
      expect(
        shrunk(2, 1, [
          [1, 2, 3, 4],
          [9, 9, 9, 0],
        ]),
        [1, 2, 3, 4, 0, 0, 0, 0],
        reason: 'at the same size too',
      );
    });

    test('keeps one colour one colour, at the sizes of the loose icons', () {
      const colour = [10, 200, 30, 77];
      final flat = RgbaImage(
        1024,
        1024,
        Uint8List.fromList([for (var i = 0; i < 1024 * 1024; i++) ...colour]),
      );
      for (final side in [120, 152]) {
        expect(downscalePng(flat, side, side).rgba, [
          for (var i = 0; i < side * side; i++) ...colour,
        ], reason: '$side');
      }
    });

    test('refuses to enlarge, or to shrink to nothing', () {
      final image = greys(2, [1, 2, 3, 4]);
      for (final (width, height) in [(3, 2), (2, 3), (0, 1), (1, 0)]) {
        expect(
          () => downscalePng(image, width, height),
          throwsArgumentError,
          reason: '$width x $height',
        );
      }
    });
  });

  group('decodePng reads an interlaced (Adam7) image', () {
    test('of 3 x 3, pass by pass', () {
      // The grey value of the pixel at (x, y) is 10 y + x. Passes 2 and 3 hold no pixel of an image this small.
      final image = decodePng(
        pngFile([
          ihdr(3, 3, 0, interlace: 1),
          idat([
            ...[0, 0], // pass 1: (0, 0)
            ...[0, 2], // pass 4: (2, 0)
            ...[0, 20, 22], // pass 5: (0, 2), (2, 2)
            ...[0, 1], ...[0, 21], // pass 6: (1, 0), then (1, 2)
            ...[0, 10, 11, 12], // pass 7: the row y = 1
          ]),
          chunk('IEND'),
        ]),
      );
      expect(
        [for (var i = 0; i < 9; i++) image.rgba[i * 4]],
        [0, 1, 2, 10, 11, 12, 20, 21, 22],
      );
    });

    test('of 1 x 1, where six passes are empty and take no byte', () {
      final image = decodePng(
        pngFile([
          ihdr(1, 1, 2, interlace: 1),
          idat([0, 1, 2, 3]),
          chunk('IEND'),
        ]),
      );
      expect(image.rgba, [1, 2, 3, 255]);
    });
  });

  // Filtered rows worked out by hand from the specification's definitions. a is the byte one pixel to the left, b the
  // one above, c the one above a.
  group('decodePng undoes the filter', () {
    /// The samples that [rows] (each a filter type, then the filtered bytes) mean, read back from the RGBA pixels.
    List<int> samples(int colourType, int width, List<List<int>> rows) {
      final image = decodePng(
        pngFile([
          ihdr(width, rows.length, colourType),
          idat([for (final row in rows) ...row]),
          chunk('IEND'),
        ]),
      );
      return [
        for (var i = 0; i < image.rgba.length; i += 4)
          ...image.rgba.sublist(i, i + (colourType == 2 ? 3 : 1)),
      ];
    }

    test('Sub, which counts in whole pixels and wraps', () {
      expect(
        samples(2, 3, [
          [1, 100, 150, 200, 10, 246, 10, 151, 110, 46],
        ]),
        [100, 150, 200, 110, 140, 210, 5, 250, 0],
      );
    });

    test('Up', () {
      expect(
        samples(0, 3, [
          [2, 10, 20, 30], // the row above the first is zero
          [2, 5, 241, 0],
        ]),
        [10, 20, 30, 15, 5, 30],
      );
    });

    test('Average, rounded down, of a sum that does not fit in a byte', () {
      expect(
        samples(0, 2, [
          [0, 200, 200],
          [3, 150, 25],
        ]),
        [200, 200, 250, 250],
      );
    });

    final paeth = {
      'a, to the left': ([50, 50], [150, 1], [200, 201]),
      'c, the corner': ([20, 30], [246, 5], [10, 25]),
      'b before c on a tie': ([20, 40], [246, 1], [10, 41]),
      'a before c on a tie': ([20, 30], [236, 7], [0, 7]),
    };
    for (final entry in paeth.entries) {
      final (above, filtered, expected) = entry.value;
      test('Paeth, choosing ${entry.key}', () {
        expect(
          samples(0, 2, [
            [0, ...above],
            [4, ...filtered],
          ]),
          [...above, ...expected],
        );
      });
    }
  });
}
