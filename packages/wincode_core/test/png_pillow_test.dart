// The PNG code against Pillow (libpng), an independent reader, as a black box (tool/png_read_with_pillow.py). The
// Linux run of wincode_core's tests in dart.yml sets WINCODE_PILLOW_PYTHON to a Python that has Pillow, and
// WINCODE_REQUIRE_PILLOW to 1, so that a missing Pillow fails there instead of skipping.
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import 'png_builder.dart';

final String? _python = Platform.environment['WINCODE_PILLOW_PYTHON'];
final Object _skip = _python == null
    ? 'no Pillow: set WINCODE_PILLOW_PYTHON to a Python that has it'
    : false;

/// What Pillow reads from each of [files], written to a folder under their names.
Map<String, Uint8List> _pillow(Map<String, Uint8List> files) {
  final dir = Directory.systemTemp.createTempSync('png_pillow');
  try {
    for (final entry in files.entries) {
      File('${dir.path}/${entry.key}.png').writeAsBytesSync(entry.value);
    }
    final done = Process.runSync(_python!, [
      'tool/png_read_with_pillow.py',
      dir.path,
    ]);
    if (done.exitCode != 0) fail('Pillow did not read them: ${done.stderr}');
    return {
      for (final name in files.keys)
        name: File('${dir.path}/$name.png.rgba').readAsBytesSync(),
    };
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Deterministic bytes, so that a failure names a file that can be made again.
Uint8List _generated(int count, int seed) {
  var x = seed * 0x9E3779B97F4A7C15 + 1;
  return Uint8List.fromList([
    for (var i = 0; i < count; i++)
      (x = x * 6364136223846793005 + 1442695040888963407) >>> 56,
  ]);
}

/// Files of every accepted colour type, bit depth, filter and interlacing, with and without `tRNS`.
Map<String, Uint8List> _generatedFiles() {
  const sizes = [(1, 1), (5, 3), (13, 11), (33, 9)];
  const filterSets = [
    [0],
    [1],
    [2],
    [3],
    [4],
    [0, 1, 2, 3, 4],
  ];
  // 200 colours, so that not every index is in the palette's tRNS.
  final palette = chunk('PLTE', _generated(600, 1));
  final files = <String, Uint8List>{};
  for (final (width, height) in sizes) {
    final pixels = width * height;
    final kinds = <String, (int, List<int>, List<List<int>>)>{
      'grey': (0, _generated(pixels, 2), []),
      'rgb': (2, _generated(pixels * 3, 3), []),
      'palette': (
        3,
        [for (final v in _generated(pixels, 4)) v % 200],
        [palette],
      ),
      'greyalpha': (4, _generated(pixels * 2, 5), []),
      'rgba': (6, _generated(pixels * 4, 6), []),
      // The transparent colour is one that every third pixel or so has.
      'grey-trns': (
        0,
        [for (final v in _generated(pixels, 7)) v % 3],
        [
          chunk('tRNS', [0, 1]),
        ],
      ),
      'rgb-trns': (
        2,
        [
          for (final v in _generated(pixels, 8)) ...[v % 3, 2, 3],
        ],
        [
          chunk('tRNS', [0, 1, 0, 2, 0, 3]),
        ],
      ),
      'palette-trns': (
        3,
        [for (final v in _generated(pixels, 9)) v % 200],
        [palette, chunk('tRNS', _generated(100, 10))],
      ),
    };
    // Below 8 bits: palettes of every index, and grey that is black or white. They are not accepted interlaced.
    for (final bitDepth in [1, 2, 4]) {
      final levels = 1 << bitDepth;
      final values = _generated(pixels, 10 + bitDepth);
      for (final filters in filterSets) {
        final name = '${width}x${height}_b${bitDepth}_f${filters.join()}';
        files['palette_$name'] = buildPng(
          width,
          height,
          3,
          [for (final v in values) v % levels],
          bitDepth: bitDepth,
          filters: filters,
          before: [chunk('PLTE', _generated(levels * 3, 1))],
        );
        files['grey_$name'] = buildPng(
          width,
          height,
          0,
          [for (final v in values) v.isOdd ? levels - 1 : 0],
          bitDepth: bitDepth,
          filters: filters,
        );
      }
    }
    for (final entry in kinds.entries) {
      final (colourType, samples, before) = entry.value;
      for (final filters in filterSets) {
        for (final interlaced in [false, true]) {
          final name =
              '${entry.key}_${width}x${height}_f${filters.join()}_'
              '${interlaced ? 'adam7' : 'plain'}';
          files[name] = buildPng(
            width,
            height,
            colourType,
            samples,
            filters: filters,
            interlaced: interlaced,
            before: before,
          );
        }
      }
    }
  }
  return files;
}

void main() {
  test('a missing Pillow fails where CI asks for it', () {
    if (Platform.environment['WINCODE_REQUIRE_PILLOW'] == '1' &&
        _python == null) {
      fail('WINCODE_REQUIRE_PILLOW is 1 and WINCODE_PILLOW_PYTHON is not set');
    }
  });

  test('decodePng reads what Pillow reads, for every colour type, bit depth, filter and interlacing', () {
    final files = _generatedFiles();
    final theirs = _pillow(files);
    for (final entry in files.entries) {
      expect(decodePng(entry.value).rgba, theirs[entry.key], reason: entry.key);
    }
  }, skip: _skip);

  test('Pillow reads what encodePng writes, to the same pixels', () {
    final images = {
      for (final (width, height) in [(1, 1), (17, 5), (120, 120), (152, 152)])
        '${width}x$height': RgbaImage(
          width,
          height,
          _generated(width * height * 4, width),
        ),
    };
    final theirs = _pillow({
      for (final entry in images.entries) entry.key: encodePng(entry.value),
    });
    for (final entry in images.entries) {
      expect(theirs[entry.key], entry.value.rgba, reason: entry.key);
    }
  }, skip: _skip);
}
