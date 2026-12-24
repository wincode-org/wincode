// PNG for the catalog compiler (ADR-0018): reading the inputs, writing the loose icon PNGs, and shrinking them. The file
// format is the PNG specification (https://www.w3.org/TR/png-3/); which files are accepted and what is written is
// docs/formats/assets-car.md, sections 1 and 13.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'bytes.dart';
import 'zip.dart' show crc32;

/// 8-bit RGBA pixels with straight (not premultiplied) alpha, rows top down.
class RgbaImage {
  /// Throws an [ArgumentError] unless [rgba] holds [width] x [height] pixels, of at least 1 x 1.
  RgbaImage(this.width, this.height, this.rgba) {
    if (width < 1 || height < 1 || rgba.length != width * height * 4) {
      throw ArgumentError('${rgba.length} bytes of RGBA for $width x $height');
    }
  }

  final int width;
  final int height;
  final Uint8List rgba;

  /// Whether every pixel's alpha is 255.
  bool get opaque {
    for (var i = 3; i < rgba.length; i += 4) {
      if (rgba[i] != 255) return false;
    }
    return true;
  }

  /// Whether every pixel's red, green and blue are equal, those of clear pixels included.
  bool get onlyGrey => _isGrey(clearToo: true);

  /// Whether every pixel that is not fully clear has its red, green and blue equal.
  bool get visiblyGrey => _isGrey(clearToo: false);

  bool _isGrey({required bool clearToo}) {
    for (var i = 0; i < rgba.length; i += 4) {
      if (!clearToo && rgba[i + 3] == 0) continue;
      if (rgba[i] != rgba[i + 1] || rgba[i] != rgba[i + 2]) return false;
    }
    return true;
  }
}

/// What a PNG file holds.
class PngImage extends RgbaImage {
  PngImage(
    super.width,
    super.height,
    super.rgba, {
    required this.grey,
    required this.hasAlpha,
    this.knownAsGrey = true,
  });

  /// Whether the file is greyscale (colour type 0 or 4).
  final bool grey;

  /// Whether the file has an alpha channel (colour type 4 or 6) or a `tRNS` chunk. Its pixels can still all be opaque.
  final bool hasAlpha;

  /// Whether a colour file is in one of the forms that are stored as grey when every pixel that shows is grey (section 1,
  /// the table of "A colour PNG with only grey pixels"). How such a file is stored in another form is not known, or, at 16
  /// bits, not as winCode writes it. It says nothing of a file with a pixel in colour.
  final bool knownAsGrey;
}

/// A PNG that is sound but not on the closed list (docs/formats/assets-car.md, section 1), or a JPEG, so the cloud job
/// compiles its catalog. A damaged file is a [FormatException] instead.
class PngOutOfScopeException implements Exception {
  PngOutOfScopeException(this.reason);

  final String reason;

  @override
  String toString() => 'PNG out of scope: $reason';
}

const _signature = [137, 80, 78, 71, 13, 10, 26, 10];

/// The chunks that the closed list lets in with one value each (`sBIT` two), and only in the combinations of
/// [_checkScope]. An `sRGB` on its own can hold any intent.
const _listedChunks = {
  'sRGB': [
    [0],
  ],
  'gAMA': [
    [0x00, 0x00, 0xB1, 0x8F], // 45,455: 1/2.2
  ],
  // The white point, red, green and blue of sRGB: 31,270, 32,900, 64,000, 33,000, 30,000, 60,000, 15,000 and 6,000.
  'cHRM': [
    [
      0x00, 0x00, 0x7A, 0x26, 0x00, 0x00, 0x80, 0x84, //
      0x00, 0x00, 0xFA, 0x00, 0x00, 0x00, 0x80, 0xE8, //
      0x00, 0x00, 0x75, 0x30, 0x00, 0x00, 0xEA, 0x60, //
      0x00, 0x00, 0x3A, 0x98, 0x00, 0x00, 0x17, 0x70, //
    ],
  ],
  'sBIT': [
    [8, 8, 8],
    [5, 6, 5],
  ],
  // A big-endian TIFF block with one entry: the orientation (0x0112), 1.
  'eXIf': [
    [
      0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01, //
      0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, //
      0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
    ],
  ],
};

/// The chunks that decodePng reads, and those that it passes over because they change no pixel. A file with any other
/// chunk is out of scope.
final _handledChunks = {
  'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', ..._listedChunks.keys, //
};
const _ignoredChunks = {
  'pHYs', 'tEXt', 'zTXt', 'iTXt', 'tIME', 'bKGD', 'hIST', 'sPLT', //
};

/// The most pixels that are read, to bound memory.
const maxImagePixels = 64000000;

/// The samples a pixel has, by colour type: grey, RGB, palette index, grey and alpha, RGBA.
const _channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4};

/// The bit depths that the specification allows for each colour type.
const _bitDepths = {
  0: {1, 2, 4, 8, 16},
  2: {8, 16},
  3: {1, 2, 4, 8},
  4: {8, 16},
  6: {8, 16},
};

/// The seven passes of Adam7 as (x0, y0, dx, dy), and the one pass of an image that is not interlaced.
const _adam7 = [
  (0, 0, 8, 8),
  (4, 0, 8, 8),
  (0, 4, 4, 8),
  (2, 0, 4, 4),
  (0, 2, 2, 4),
  (1, 0, 2, 2),
  (0, 1, 1, 2),
];
const _wholeImage = [(0, 0, 1, 1)];

typedef _Chunk = ({String type, Uint8List body});
typedef _Header = ({
  int width,
  int height,
  int bitDepth,
  int colourType,
  int interlace,
});

/// The data of the first chunk of [type], if there is one.
Uint8List? _bodyOf(List<_Chunk> chunks, String type) =>
    chunks.where((c) => c.type == type).firstOrNull?.body;

/// Reads a PNG file that is on the closed list. Throws a [FormatException] for a damaged file, and a
/// [PngOutOfScopeException] for one that is not on the list. The image data of a file out of scope is not inflated, so
/// damage inside it is not found.
///
/// The rule for a colour image with only grey pixels is left to writeAssetsCar, because winCode's own loose icons can be
/// past it.
PngImage decodePng(Uint8List bytes) {
  final chunks = _chunks(bytes);
  final header = _checkStructure(chunks);
  // IEND ends the datastream: what follows is no part of the PNG, and no damage to it.
  if (chunks.fold(8, (end, c) => end + 12 + c.body.length) != bytes.length) {
    throw PngOutOfScopeException('bytes after IEND');
  }
  _checkScope(header, chunks);
  final (:width, :height, :bitDepth, :colourType, :interlace) = header;
  final palette = _bodyOf(chunks, 'PLTE');
  final trns = _bodyOf(chunks, 'tRNS');

  // A pass holds every dx-th pixel of every dy-th row from (x0, y0), filtered as an image of its own. The filters count
  // in whole bytes: a pixel of less than 8 bits is one byte to them.
  final pixelBits = _channels[colourType]! * bitDepth;
  final pixelBytes = max(1, pixelBits ~/ 8);
  int rowBytesOf(int width) => (width * pixelBits + 7) ~/ 8;
  final passes = [
    for (final (x0, y0, dx, dy) in interlace == 1 ? _adam7 : _wholeImage)
      if (width > x0 && height > y0)
        (
          x0: x0,
          y0: y0,
          dx: dx,
          dy: dy,
          width: (width - x0 + dx - 1) ~/ dx,
          height: (height - y0 + dy - 1) ~/ dy,
        ),
  ];
  final data = BytesBuilder(copy: false);
  for (final chunk in chunks.where((c) => c.type == 'IDAT')) {
    data.add(chunk.body);
  }
  final raw = _inflate(
    data.takeBytes(),
    passes.fold(0, (sum, p) => sum + p.height * (1 + rowBytesOf(p.width))),
  );

  var samples = Uint8List(width * height * pixelBytes);
  var offset = 0;
  for (final pass in passes) {
    final rowBytes = rowBytesOf(pass.width);
    var rows = _unfilter(raw, offset, rowBytes, pass.height, pixelBytes);
    offset += pass.height * (1 + rowBytes);
    if (bitDepth < 8) rows = _unpack(rows, rowBytes, pass.width, bitDepth);
    for (var y = 0; y < pass.height; y++) {
      for (var x = 0; x < pass.width; x++) {
        final to =
            ((pass.y0 + y * pass.dy) * width + pass.x0 + x * pass.dx) *
            pixelBytes;
        samples.setRange(
          to,
          to + pixelBytes,
          rows,
          (y * pass.width + x) * pixelBytes,
        );
      }
    }
  }
  if (bitDepth == 16) {
    // The high bytes move to the front of the same buffer: an image of this size is not copied to shrink it.
    for (var i = 0; i < samples.length; i += 2) {
      if (samples[i] != samples[i + 1]) {
        throw PngOutOfScopeException('16-bit samples whose two bytes differ');
      }
      samples[i ~/ 2] = samples[i];
    }
    samples = Uint8List.sublistView(samples, 0, samples.length ~/ 2);
  }
  if (bitDepth < 8 && colourType == 0) {
    // × 255, × 85 or × 17, so that the highest level is 255.
    final step = 255 ~/ ((1 << bitDepth) - 1);
    for (var i = 0; i < samples.length; i++) {
      samples[i] *= step;
    }
  }
  final rgba = _toRgba(samples, colourType, palette, trns);
  return PngImage(
    width,
    height,
    rgba,
    grey: colourType == 0 || colourType == 4,
    hasAlpha: colourType == 4 || colourType == 6 || trns != null,
    knownAsGrey:
        bitDepth == 8 &&
        const {'', 'sRGB', 'sRGB and gAMA'}.contains(_listedIn(chunks)) &&
        switch (colourType) {
          // A tRNS of a grey that some pixels have. The low bytes are what an 8-bit image uses of it.
          2 =>
            trns == null ||
                trns[1] == trns[3] &&
                    trns[1] == trns[5] &&
                    !RgbaImage(width, height, rgba).opaque,
          3 => trns == null && _isGreyPalette(palette!),
          _ => true,
        },
  );
}

/// Whether every colour of [palette] is grey, those that no pixel uses included.
bool _isGreyPalette(Uint8List palette) {
  for (var i = 0; i < palette.length; i += 3) {
    if (palette[i] != palette[i + 1] || palette[i] != palette[i + 2]) {
      return false;
    }
  }
  return true;
}

/// Which of [_listedChunks] are in [chunks], in the order there, as in `sRGB and gAMA`.
String _listedIn(List<_Chunk> chunks) => [
  for (final type in _listedChunks.keys)
    if (_bodyOf(chunks, type) != null) type,
].join(' and ');

/// Writes [image] as the plain PNG of the loose icons (section 13): `IHDR` (8 bits, colour type 6, not interlaced),
/// `sRGB` (rendering intent 0), one zlib `IDAT` with no filter on any row, and `IEND`.
Uint8List encodePng(RgbaImage image) {
  final stride = image.width * 4;
  final rows = Uint8List(image.height * (1 + stride));
  for (var y = 0; y < image.height; y++) {
    final row = y * (1 + stride) + 1; // after the filter type, which stays 0
    rows.setRange(row, row + stride, image.rgba, y * stride);
  }
  final header = ByteData(13)
    ..setUint32(0, image.width)
    ..setUint32(4, image.height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  final out = BytesBuilder()..add(_signature);
  for (final (type, body) in [
    ('IHDR', header.buffer.asUint8List()),
    ('sRGB', Uint8List(1)),
    ('IDAT', ZLibCodec(level: 6).encode(rows)),
    ('IEND', const <int>[]),
  ]) {
    final typed =
        (BytesBuilder()
              ..add(type.codeUnits)
              ..add(body))
            .takeBytes();
    final length = ByteData(4)..setUint32(0, body.length);
    final crc = ByteData(4)..setUint32(0, crc32(typed));
    out
      ..add(length.buffer.asUint8List())
      ..add(typed)
      ..add(crc.buffer.asUint8List());
  }
  return out.takeBytes();
}

/// [image] shrunk to [width] x [height] by area: each new pixel is the average of the old ones it covers, each weighted
/// by the part of it that is covered and by its alpha, on the sRGB values as they are stored. It uses integers only and
/// rounds half up, so every platform gives the same bytes. A pixel whose alpha comes out as 0 is 0, 0, 0, 0. Throws an
/// [ArgumentError] for a side of 0, or longer than the image's.
RgbaImage downscalePng(RgbaImage image, int width, int height) {
  if (width < 1 || height < 1 || width > image.width || height > image.height) {
    throw ArgumentError(
      '${image.width} x ${image.height} cannot be shrunk to $width x $height',
    );
  }
  // Lengths are counted in units that make every edge a whole number: across, an old pixel is `width` long and a new
  // one `image.width`; down, `height` and `image.height`. So the parts that a new pixel covers add up to [area].
  final area = image.width * image.height;
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final top = y * image.height;
    final bottom = top + image.height;
    for (var x = 0; x < width; x++) {
      final left = x * image.width;
      final right = left + image.width;
      var alpha = 0;
      var red = 0;
      var green = 0;
      var blue = 0;
      for (var sy = top ~/ height; sy * height < bottom; sy++) {
        final tall =
            min(bottom, (sy + 1) * height) - max<int>(top, sy * height);
        for (var sx = left ~/ width; sx * width < right; sx++) {
          final wide =
              min(right, (sx + 1) * width) - max<int>(left, sx * width);
          final from = (sy * image.width + sx) * 4;
          final weight = wide * tall * image.rgba[from + 3];
          alpha += weight;
          red += weight * image.rgba[from];
          green += weight * image.rgba[from + 1];
          blue += weight * image.rgba[from + 2];
        }
      }
      // n / d rounded half up is (2n + d) ~/ 2d.
      final a = (2 * alpha + area) ~/ (2 * area);
      if (a == 0) continue;
      final to = (y * width + x) * 4;
      out[to] = (2 * red + alpha) ~/ (2 * alpha);
      out[to + 1] = (2 * green + alpha) ~/ (2 * alpha);
      out[to + 2] = (2 * blue + alpha) ~/ (2 * alpha);
      out[to + 3] = a;
    }
  }
  return RgbaImage(width, height, out);
}

/// The chunks of a file, in order, each with its CRC checked: from the signature to `IEND`.
List<_Chunk> _chunks(Uint8List bytes) {
  if (bytes case [0xFF, 0xD8, 0xFF, ...]) {
    throw PngOutOfScopeException('it is a JPEG');
  }
  if (bytes.length < 8 ||
      !Iterable<int>.generate(8).every((i) => bytes[i] == _signature[i])) {
    throw const FormatException('not a PNG file');
  }
  final view = ByteData.sublistView(bytes);
  final chunks = <_Chunk>[];
  var at = 8;
  while (chunks.isEmpty || chunks.last.type != 'IEND') {
    // A chunk is its length, its type, that many bytes and their CRC.
    if (bytes.length - at < 12 || view.getUint32(at) > bytes.length - at - 12) {
      throw const FormatException('the file is cut short');
    }
    final end = at + 8 + view.getUint32(at);
    final type = String.fromCharCodes(bytes, at + 4, at + 8);
    if (!RegExp(r'^[A-Za-z]{4}$').hasMatch(type)) {
      throw const FormatException('a chunk type is not four letters');
    }
    if (crc32(Uint8List.sublistView(bytes, at + 4, end)) !=
        view.getUint32(end)) {
      throw FormatException('the CRC of the chunk $type is wrong');
    }
    chunks.add((type: type, body: Uint8List.sublistView(bytes, at + 8, end)));
    at = end + 4;
  }
  return chunks;
}

/// The specification's rules for the chunks that are read: which must be there, how often, in what order, and how long.
/// Returns what `IHDR` says.
_Header _checkStructure(List<_Chunk> chunks) {
  Never damaged(String what) => throw FormatException(what);
  // A chunk that is not known here is left to the scope check, wherever it is: a CgBI file has one before IHDR.
  final known = [
    for (final c in chunks)
      if (_handledChunks.contains(c.type) || _ignoredChunks.contains(c.type))
        c.type,
  ];
  if (known.first != 'IHDR') damaged('the first chunk is not IHDR');
  for (final type in ['IHDR', 'PLTE', 'tRNS', ..._listedChunks.keys]) {
    if (known.indexOf(type) != known.lastIndexOf(type)) {
      damaged('there are two $type chunks');
    }
  }
  final types = [for (final c in chunks) c.type];
  final first = types.indexOf('IDAT');
  if (first < 0) damaged('there is no IDAT');
  final last = types.lastIndexOf('IDAT');
  if (types.sublist(first, last).any((t) => t != 'IDAT')) {
    damaged('the IDAT chunks are not together');
  }
  if (chunks.last.body.isNotEmpty) damaged('IEND is not empty');

  final header = _bodyOf(chunks, 'IHDR')!;
  if (header.length != 13) damaged('IHDR is not 13 bytes');
  final view = ByteData.sublistView(header);
  final width = view.getUint32(0);
  final height = view.getUint32(4);
  for (final side in [width, height]) {
    if (side == 0 || side > 0x7FFFFFFF) damaged('a side of $side pixels');
  }
  final bitDepth = header[8];
  final colourType = header[9];
  if (!(_bitDepths[colourType]?.contains(bitDepth) ?? false)) {
    damaged('$bitDepth bits with colour type $colourType');
  }
  if (header[10] != 0 || header[11] != 0 || header[12] > 1) {
    damaged('an unknown compression, filter or interlace method');
  }

  /// Whether [type] is after the chunk [other], both being there.
  bool after(String type, String other) {
    final at = types.indexOf(type);
    final before = types.indexOf(other);
    return at >= 0 && before >= 0 && at > before;
  }

  final palette = _bodyOf(chunks, 'PLTE');
  if (palette == null) {
    if (colourType == 3) damaged('a palette image has no PLTE');
  } else {
    if (colourType == 0 || colourType == 4) damaged('a grey image has a PLTE');
    final most = colourType == 3 ? 1 << bitDepth : 256;
    if (palette.isEmpty ||
        palette.length % 3 != 0 ||
        palette.length > most * 3) {
      damaged('a PLTE of ${palette.length} bytes');
    }
    if (after('PLTE', 'IDAT')) damaged('PLTE is after IDAT');
  }
  final trns = _bodyOf(chunks, 'tRNS');
  if (trns != null) {
    final fits = switch (colourType) {
      0 => trns.length == 2,
      2 => trns.length == 6,
      3 => trns.length * 3 <= palette!.length,
      _ => false,
    };
    if (!fits) damaged('a tRNS of ${trns.length} bytes');
    if (after('tRNS', 'IDAT') || after('PLTE', 'tRNS') && colourType == 3) {
      damaged('tRNS is out of place');
    }
  }
  final srgb = _bodyOf(chunks, 'sRGB');
  if (srgb != null && (srgb.length != 1 || srgb[0] > 3)) {
    damaged('a bad sRGB chunk');
  }
  final gamma = _bodyOf(chunks, 'gAMA');
  if (gamma != null && gamma.length != 4) damaged('a bad gAMA chunk');
  final primaries = _bodyOf(chunks, 'cHRM');
  if (primaries != null && primaries.length != 32) damaged('a bad cHRM chunk');
  final bits = _bodyOf(chunks, 'sBIT');
  if (bits != null &&
      bits.length != (colourType == 3 ? 3 : _channels[colourType])) {
    damaged('an sBIT of ${bits.length} bytes with colour type $colourType');
  }
  for (final type in _listedChunks.keys) {
    // All of them are before PLTE and IDAT, but for eXIf, which is only before IDAT.
    if (after(type, 'IDAT') || type != 'eXIf' && after(type, 'PLTE')) {
      damaged('$type is out of place');
    }
  }
  return (
    width: width,
    height: height,
    bitDepth: bitDepth,
    colourType: colourType,
    interlace: header[12],
  );
}

/// The closed list (docs/formats/assets-car.md, section 1), but for what only the samples can say, which is checked when
/// they are read. The letters are those of the section's table.
void _checkScope(_Header header, List<_Chunk> chunks) {
  Never outOfScope(String reason) => throw PngOutOfScopeException(reason);
  for (final chunk in chunks) {
    if (!_handledChunks.contains(chunk.type) &&
        !_ignoredChunks.contains(chunk.type)) {
      outOfScope('the chunk ${chunk.type}');
    }
  }
  final (:width, :height, :bitDepth, :colourType, :interlace) = header;
  if (width * height > maxImagePixels) {
    outOfScope('$width x $height is more than 64 megapixels');
  }
  if (_bodyOf(chunks, 'PLTE') != null && colourType != 3) {
    outOfScope('the chunk PLTE in an RGB image');
  }
  final listed = _listedIn(chunks);
  if (bitDepth == 8 && (listed.isEmpty || listed == 'sRGB')) return;

  // What is left is accepted only as it was observed: never interlaced, and never with a tRNS.
  final what = bitDepth == 8 ? listed : '$bitDepth bits';
  if (interlace == 1) outOfScope('$what, interlaced');
  if (_bodyOf(chunks, 'tRNS') != null) outOfScope('$what with a tRNS chunk');
  if (bitDepth != 8) {
    if (listed.isNotEmpty) outOfScope('$what with $listed');
    // (b), (f) and (g). Below 8 bits there is no colour type but grey and palette.
    if (bitDepth == 16 && colourType != 2) {
      outOfScope('$what with colour type $colourType');
    }
    return;
  }
  if (colourType != 2) outOfScope('$what with colour type $colourType');
  const combinations = {
    'gAMA', // (a)
    'sRGB and gAMA', // (c)
    'sRGB and gAMA and cHRM', // (d)
    'gAMA and cHRM', // (e)
    'sBIT', // (h)
    'eXIf', // (i)
  };
  if (!combinations.contains(listed)) outOfScope('the chunks $listed');
  for (final MapEntry(key: type, value: accepted) in _listedChunks.entries) {
    final body = _bodyOf(chunks, type);
    if (body == null || accepted.any((a) => sameBytes(a, body))) continue;
    outOfScope(switch (type) {
      'gAMA' =>
        'gAMA with the value ${ByteData.sublistView(body).getUint32(0)}',
      'cHRM' => 'cHRM with other values than those of sRGB',
      // What it holds is not repeated: a camera writes a place and a date there.
      'eXIf' => 'eXIf that holds anything but orientation 1',
      _ => '$type with the value ${body.join(', ')}',
    });
  }
}

/// Inflates the zlib stream [data] to the [size] bytes that the header says, and no more is kept. Bytes after the stream
/// are ignored, as the specification asks. Dart does not say whether the stream ended, so one that is cut after its last
/// pixel byte is read, as libpng reads one without its check value; a wrong check value is refused.
Uint8List _inflate(Uint8List data, int size) {
  // Dart's decoder also takes gzip, which PNG does not: the first byte of a zlib stream names method 8, deflate.
  if (data.isEmpty || data[0] & 0x0F != 8) {
    throw const FormatException('the image data is not a zlib stream');
  }
  final out = BytesBuilder(copy: false);
  final input = ZLibDecoder().startChunkedConversion(_Bounded(out, size));
  input.add(data);
  input.close();
  if (out.length != size) {
    throw const FormatException('less image data than the header says');
  }
  return out.takeBytes();
}

class _Bounded implements Sink<List<int>> {
  _Bounded(this._out, this._size);

  final BytesBuilder _out;
  final int _size;

  @override
  void add(List<int> data) {
    if (_out.length + data.length > _size) {
      throw const FormatException('more image data than the header says');
    }
    _out.add(data);
  }

  @override
  void close() {}
}

/// Undoes the filters of [height] rows of [rowBytes] bytes each, read from [raw] at [offset], where each row is its
/// filter type and then its bytes. A pixel is [bpp] bytes.
Uint8List _unfilter(
  Uint8List raw,
  int offset,
  int rowBytes,
  int height,
  int bpp,
) {
  final out = Uint8List(rowBytes * height);
  var at = offset;
  for (var y = 0; y < height; y++) {
    final filter = raw[at++];
    if (filter > 4) throw FormatException('a row has the filter type $filter');
    final row = y * rowBytes;
    for (var i = row; i < row + rowBytes; i++) {
      // The byte one pixel to the left, the one above, and the one above that left one; zero outside the image.
      final a = i - row >= bpp ? out[i - bpp] : 0;
      final b = y > 0 ? out[i - rowBytes] : 0;
      final c = y > 0 && i - row >= bpp ? out[i - rowBytes - bpp] : 0;
      // A Uint8List keeps the low byte of the sum, which is the addition modulo 256 that the filters are defined with.
      out[i] =
          raw[at++] +
          switch (filter) {
            0 => 0,
            1 => a,
            2 => b,
            3 => (a + b) >> 1,
            _ => _paeth(a, b, c),
          };
    }
  }
  return out;
}

/// The samples of [rows], one to a byte, from rows of [rowBytes] bytes that hold [width] samples of [bitDepth] bits. The
/// leftmost sample is in the high bits of its byte, and the bits after a row's last sample mean nothing.
Uint8List _unpack(Uint8List rows, int rowBytes, int width, int bitDepth) {
  final out = Uint8List(rows.length ~/ rowBytes * width);
  final mask = (1 << bitDepth) - 1;
  for (var i = 0; i < out.length; i++) {
    final bit = i % width * bitDepth;
    final byte = rows[i ~/ width * rowBytes + bit ~/ 8];
    out[i] = byte >> (8 - bitDepth - bit % 8) & mask;
  }
  return out;
}

/// The Paeth predictor: whichever of [a], [b] and [c] is closest to a + b - c, in that order on a tie.
int _paeth(int a, int b, int c) {
  final pa = (b - c).abs();
  final pb = (a - c).abs();
  final pc = (a + b - 2 * c).abs();
  if (pa <= pb && pa <= pc) return a;
  return pb <= pc ? b : c;
}

/// The RGBA pixels of [samples], which are one byte each.
Uint8List _toRgba(
  Uint8List samples,
  int colourType,
  Uint8List? palette,
  Uint8List? trns,
) {
  final channels = _channels[colourType]!;
  final count = samples.length ~/ channels;
  final rgba = Uint8List(count * 4);
  // A tRNS of a grey or RGB image names one colour, in 16-bit values of which 8-bit images use the low byte.
  final key = trns != null && (colourType == 0 || colourType == 2)
      ? [for (var i = 1; i < trns.length; i += 2) trns[i]]
      : null;
  for (var p = 0; p < count; p++) {
    final s = p * channels;
    var r = samples[s];
    var g = r;
    var b = r;
    var a = 255;
    switch (colourType) {
      case 0:
        if (key != null && r == key[0]) a = 0;
      case 2:
        g = samples[s + 1];
        b = samples[s + 2];
        if (key != null && r == key[0] && g == key[1] && b == key[2]) a = 0;
      case 3:
        final index = r;
        if (index * 3 >= palette!.length) {
          throw const FormatException('a pixel is past the end of the palette');
        }
        r = palette[index * 3];
        g = palette[index * 3 + 1];
        b = palette[index * 3 + 2];
        if (trns != null && index < trns.length) a = trns[index];
      case 4:
        a = samples[s + 1];
      case 6:
        g = samples[s + 1];
        b = samples[s + 2];
        a = samples[s + 3];
    }
    rgba[p * 4] = r;
    rgba[p * 4 + 1] = g;
    rgba[p * 4 + 2] = b;
    rgba[p * 4 + 3] = a;
  }
  return rgba;
}
