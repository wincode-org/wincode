// Takes Assets.car files apart for the tests of the writer, and builds them for the tests of the reader, from
// docs/formats/assets-car.md alone. It shares no code with lib/src/assets_car_*.dart: every number that is here is
// written down from the spec a second time.
import 'dart:typed_data';

import 'package:wincode_core/wincode_core.dart' show lzfseDecode;

List<int> le16(int v) => [v & 255, v >> 8 & 255];
List<int> le32(int v) => [...le16(v), ...le16(v >> 16)];
List<int> be16(int v) => le16(v).reversed.toList();
List<int> be32(int v) => le32(v).reversed.toList();
List<int> le16s(List<int> values) => [for (final v in values) ...le16(v)];
List<int> le32s(List<int> values) => [for (final v in values) ...le32(v)];
List<int> be32s(List<int> values) => [for (final v in values) ...be32(v)];
List<int> f64(double v) =>
    (ByteData(8)..setFloat64(0, v, Endian.little)).buffer.asUint8List();
List<int> zeros(int count) => Uint8List(count);

/// [text] in ASCII, then NULs up to [length].
List<int> field(String text, int length) => [
  ...text.codeUnits,
  ...zeros(length - text.length),
];

/// A bitmap rendition taken apart by the offsets of section 10: what its header, its TLVs and its payload say.
class BitmapParts {
  BitmapParts(this.bytes);

  final List<int> bytes;
  late final _view = ByteData.sublistView(Uint8List.fromList(bytes));

  int _u32(int at) => _view.getUint32(at, Endian.little);

  /// The header's flags, width, height, scale, pixel format (its four stored bytes) and colour space.
  (int, int, int, int, String, int) get header => (
    _u32(8),
    _u32(12),
    _u32(16),
    _u32(20),
    String.fromCharCodes(bytes, 24, 28),
    _u32(28),
  );

  /// TLV 1007, the last of the 104 bytes of TLVs.
  int get rowLength => _u32(184 + 104 - 4);

  /// The payload's flags and compression, after `MLEC`.
  (int, int) get payload => (_u32(292), _u32(296));

  /// Every stored row.
  List<int> get rows => [for (final stream in streams) ...lzfseDecode(stream)];

  /// The lzfse streams: those of the chunks, or without chunks the one that is the whole body, whose length the payload's
  /// third number then gives.
  List<Uint8List> get streams {
    if (payload.$1 & 1 != 0) return [for (final (_, s) in _chunks) s];
    if (304 + _u32(300) != bytes.length) throw StateError('not one stream');
    return [Uint8List.fromList(bytes.sublist(304))];
  }

  /// The chunks: how many rows each says it has, and the bytes that its stream decodes to. None when the flag of value 1
  /// is not set.
  late final List<(int, List<int>)> chunks = [
    for (final (rows, stream) in _chunks) (rows, lzfseDecode(stream)),
  ];

  late final List<(int, Uint8List)> _chunks = () {
    final found = <(int, Uint8List)>[];
    if (payload.$1 & 1 == 0) return found;
    var at = 304;
    for (var i = 0; i < _u32(300); i++) {
      // KCBC, 0, 0, the rows, the stream's length; then the stream.
      final stream = at + 20;
      at = stream + _u32(at + 16);
      found.add((
        _u32(stream - 8),
        Uint8List.fromList(bytes.sublist(stream, at)),
      ));
    }
    if (at != bytes.length) throw StateError('the chunks end at $at');
    return found;
  }();
}

/// An `Assets.car` taken apart by the offsets of section 3. It checks nothing: the tests do.
class CarParts {
  CarParts(this.file);

  final Uint8List file;
  late final _view = ByteData.sublistView(file);

  int get blockCount => _view.getUint32(12);
  int get tableOffset => _view.getUint32(16);
  int get variablesOffset => _view.getUint32(24);

  /// The offset and the length of block [n].
  (int, int) pair(int n) => (
    _view.getUint32(tableOffset + 4 + 8 * n),
    _view.getUint32(tableOffset + 8 + 8 * n),
  );

  Uint8List block(int n) {
    final (offset, length) = pair(n);
    return Uint8List.sublistView(file, offset, offset + length);
  }

  /// The variables: their names and their block numbers, in order.
  late final List<(String, int)> variables = () {
    final found = <(String, int)>[];
    var at = variablesOffset + 4;
    for (var i = 0; i < _view.getUint32(variablesOffset); i++) {
      final length = file[at + 4];
      found.add((
        String.fromCharCodes(file, at + 5, at + 5 + length),
        _view.getUint32(at),
      ));
      at += 5 + length;
    }
    return found;
  }();

  /// The number of the block of the variable [name].
  int number(String name) => variables.firstWhere((v) => v.$1 == name).$2;

  Uint8List named(String name) => block(number(name));

  /// The leaf of the tree [name], which has one node.
  Uint8List leaf(String name) =>
      block(ByteData.sublistView(named(name)).getUint32(8));

  /// The entries of the tree [name], in order, each as [key, value].
  List<List<List<int>>> entries(String name) => [
    for (final (key, value) in pairs(name)) [block(key), block(value)],
  ];

  /// The entries of a tree whose keys are numbers, held in the node, each as [number, value].
  List<List<Object>> numbered(String name) => [
    for (final (key, value) in pairs(name)) [key, block(value)],
  ];

  /// What the leaf of the tree [name] says of each entry: its key (a block, or the number itself) and its value's block.
  List<(int, int)> pairs(String name) {
    final node = ByteData.sublistView(leaf(name));
    return [
      for (var i = 0; i < node.getUint16(2); i++)
        (node.getUint32(16 + 8 * i), node.getUint32(12 + 8 * i)),
    ];
  }
}

/// An lzfse stream of one uncompressed block (section 12).
List<int> uncompressedStream(List<int> bytes) => [
  ...'bvx-'.codeUnits,
  ...le32(bytes.length),
  ...bytes,
  ...r'bvx$'.codeUnits,
];

/// A chunk of a payload (section 10): [rows] rows in [stream].
List<int> chunk(int rows, List<int> stream) => [
  ...'KCBC'.codeUnits,
  ...le32s([0, 0, rows, stream.length]),
  ...stream,
];

List<int> uncompressedChunk(int rows, List<int> bytes) =>
    chunk(rows, uncompressedStream(bytes));

List<int> tlv(int type, List<int> words) =>
    le32s([type, 4 * words.length, ...words]);

/// A rendition from the table of section 10.
List<int> rendition({
  required int layout,
  required String name,
  required List<int> tlvs,
  required List<int> payload,
  int flags = 0,
  int width = 0,
  int height = 0,
  int scale = 0,
  String pixelFormat = '\x00\x00\x00\x00',
  int colourSpace = 0,
}) => [
  ...'ISTC'.codeUnits,
  ...le32s([1, flags, width, height, scale]),
  ...pixelFormat.codeUnits,
  ...le32s([colourSpace, 0, layout]),
  ...field(name.length > 127 ? name.substring(0, 127) : name, 128),
  ...le32s([tlvs.length, 1, 0, payload.length]),
  ...tlvs,
  ...payload,
];

/// The float32 1.0 of TLV 1004, as a number of 32 bits.
const float1 = 0x3F800000;

/// A bitmap that is opaque ARGB at 1x unless said otherwise. [payload] is all of it, from `MLEC` on.
List<int> bitmap(
  String fileName, {
  required int width,
  required int height,
  required List<int> payload,
  int? rowLength,
  int flags = 0,
  int scale = 100,
  String pixelFormat = 'BGRA',
  int colourSpace = 1,
}) => rendition(
  layout: 12,
  name: fileName,
  flags: flags,
  width: width,
  height: height,
  scale: scale,
  pixelFormat: pixelFormat,
  colourSpace: colourSpace,
  tlvs: [
    ...tlv(1001, [1, 0, 0, width, height]),
    ...tlv(1003, [1, 0, 0, 0, 0, width, height]),
    ...tlv(1004, [0, float1]),
    ...tlv(1006, [1]),
    ...tlv(1007, [rowLength ?? 4 * width]),
  ],
  payload: payload,
);

/// The payload of a bitmap without chunks: its [body], and [flags], which are 2 for opaque.
List<int> mlecWhole(List<int> body, {int flags = 0, int compression = 4}) => [
  ...'MLEC'.codeUnits,
  ...le32s([flags, compression, body.length]),
  ...body,
];

/// The payload of a bitmap in chunks: [flags] is 1 for them, and 2 more for opaque.
List<int> mlec(List<List<int>> chunks, {int flags = 3, int compression = 4}) =>
    [
      ...'MLEC'.codeUnits,
      ...le32s([flags, compression, chunks.length]),
      for (final chunk in chunks) ...chunk,
    ];

/// An app icon's size list, whose [sizes] are each a width, a height and an index: those of a single-size icon, or others.
List<int> sizeList(
  String name, [
  List<(int, int, int)> sizes = const [(1024, 1024, 1)],
]) => rendition(
  layout: 1010,
  name: name,
  tlvs: [
    ...tlv(1004, [0, 0]),
    ...tlv(1006, [1]),
  ],
  payload: [
    ...'SISM'.codeUnits,
    ...le32s([1, sizes.length]),
    for (final (width, height, index) in sizes)
      ...le32s([width, height, index]),
  ],
);

List<int> colour(String name, List<double> components) => rendition(
  layout: 1009,
  name: name,
  tlvs: [
    ...tlv(1004, [0, 0]),
    ...tlv(1006, [1]),
  ],
  payload: [
    ...'RLOC'.codeUnits,
    ...le32s([1, 1, 4]),
    for (final component in components) ...f64(component),
  ],
);

/// S1's `LaunchBackground`, as section 10 gives its four numbers.
final launchBackground = colour('LaunchBackground', const [
  0.20000000298023224, 0.4000000059604645, 0.6000000238418579, 1.0, //
]);

/// The facet of a name (section 7).
List<int> facet(int part, int identifier) =>
    le16s([0, 0, 3, 1, 85, 2, part, 17, identifier]);

/// The value of a name's `BITMAPKEYS` entry (section 8).
List<int> masks(List<int> numbers) =>
    le32s([1, 0, 4 + 4 * numbers.length, numbers.length, ...numbers]);

/// An entry of a tree: its key and its value.
typedef CarEntry = (List<int>, List<int>);

/// What a catalog holds, part by part, each as its bytes. A test changes any of it before [build].
class CarContent {
  CarContent({
    required this.keyFormat,
    required this.renditions,
    required this.facets,
    required this.bitmapKeys,
  });

  /// The app catalog of S1 (sections 7 to 10), but for the pixels of its icon: those are [icon], a payload.
  CarContent.app(List<int> icon)
    : this(
        keyFormat: [7, 13, 12, 15, 16, 9, 17, 1, 2],
        renditions: [
          (le16s([0, 0, 1, 0, 0, 0, 995, 85, 217]), launchBackground),
          for (final idiom in [1, 2]) ...[
            (le16s([0, 0, 1, idiom, 0, 0, 6849, 85, 218]), sizeList('AppIcon')),
            (
              le16s([0, 0, 1, idiom, 0, 1, 6849, 85, 220]),
              bitmap('icon-1024.png', width: 1024, height: 1024, payload: icon),
            ),
          ],
        ],
        facets: [
          ('AppIcon'.codeUnits, facet(220, 6849)),
          ('LaunchBackground'.codeUnits, facet(217, 995)),
        ],
        bitmapKeys: [
          (995, masks([-1, 1, 2, 1, 1, 1, -1, -1, -1])),
          (6849, masks([-1, 1, 2, 6, 1, 3, -1, -1, -1])),
        ],
      );

  List<int> keyFormat;
  List<CarEntry> renditions;
  List<CarEntry> facets;
  List<CarEntry> appearances = [
    ('UIAppearanceAny'.codeUnits, [0, 0]),
  ];
  List<(int, List<int>)> bitmapKeys;

  List<int> get _carHeader => [
    ...'RATC'.codeUnits,
    ...le32s([975, 17, 0, renditions.length]),
    ...field('@(#)PROGRAM:CoreUI  PROJECT:CoreUI-975', 128),
    ...field('Xcode 26.6 (17F113) via AssetCatalogSimulatorAgent', 256),
    ...zeros(20),
    ...le32s([2, 1, 2]),
  ];

  static final _extendedMetadata = [
    ...'META'.codeUnits,
    ...zeros(256),
    ...field('15.0', 256),
    ...field('ios', 256),
    ...field(
      '@(#)PROGRAM:CoreThemeDefinition  PROJECT:CoreThemeDefinition-653.4  '
      '[IIO-2784.5.4]',
      256,
    ),
  ];

  /// The file, its blocks numbered as S1's two files number them where section 3 says so. The [unused] blocks come after
  /// all others, and nothing refers to them but [moreVariables]. For the rest, see [container].
  Uint8List build({
    List<List<int>> unused = const [],
    List<(String, int)> moreVariables = const [],
    int alignment = 16,
    bool backwards = false,
  }) {
    // The plain blocks and the trees, then the blocks of the entries, in the order of the numbers.
    final small = [...facets, ...appearances];
    final format = 8 + 2 * small.length;
    final metadata = format + 1 + 2 * renditions.length;
    List<(int, int)> pairs(int first, int count) => [
      for (var i = 0; i < count; i++) (first + 2 * i + 1, first + 2 * i),
    ];
    return container(
      [
        _carHeader,
        ..._tree(3, renditions, pairs(format + 1, renditions.length)),
        ..._tree(5, facets, pairs(8, facets.length)),
        ..._tree(
          7,
          appearances,
          pairs(8 + 2 * facets.length, appearances.length),
        ),
        for (final (key, value) in small) ...[key, value],
        [
          ...'tmfk'.codeUnits,
          ...le32s([0, keyFormat.length, ...keyFormat]),
        ],
        for (final (key, value) in renditions) ...[key, value],
        _extendedMetadata,
        tree(
          metadata + 2,
          1024,
          bitmapKeys.length,
          numbered: true,
          keyLength: 0,
        ),
        leaf(1024, [
          for (final (i, (number, _)) in bitmapKeys.indexed)
            (metadata + 3 + i, number),
        ]),
        for (final (_, value) in bitmapKeys) value,
        ...unused,
      ],
      alignment: alignment,
      backwards: backwards,
      variables: [
        ('CARHEADER', 1),
        ('RENDITIONS', 2),
        ('FACETKEYS', 4),
        ('APPEARANCEKEYS', 6),
        ('KEYFORMAT', format),
        ('EXTENDED_METADATA', metadata),
        ('BITMAPKEYS', metadata + 1),
        ...moreVariables,
      ],
    );
  }

  /// A tree's block and that of its one leaf, which is block [root]. [pairs] are the value and key blocks.
  static List<List<int>> _tree(
    int root,
    List<CarEntry> entries,
    List<(int, int)> pairs,
  ) {
    final lengths = {for (final (key, _) in entries) key.length};
    final oneLength = lengths.length == 1;
    return [
      tree(
        root,
        4096,
        entries.length,
        numbered: false,
        keyLength: oneLength ? lengths.single : 0xFFFFFFFF,
      ),
      leaf(
        4096,
        pairs,
        copies: [
          if (oneLength)
            for (final (key, _) in entries) key,
        ],
      ),
    ];
  }
}

/// A tree's own block of 29 bytes (section 3).
List<int> tree(
  int root,
  int nodeSize,
  int count, {
  required bool numbered,
  required int keyLength,
}) => [
  ...'tree'.codeUnits,
  ...be32s([1, root, nodeSize, count]),
  numbered ? 1 : 0,
  ...be32s([keyLength, 0]),
];

/// A leaf (section 3): [pairs] are each entry's value block, and its key block or the number itself.
List<int> leaf(
  int nodeSize,
  List<(int, int)> pairs, {
  List<List<int>> copies = const [],
}) {
  final used = [
    ...be16(1),
    ...be16(pairs.length),
    ...be32s([0, 0]),
    for (final (value, key) in pairs) ...be32s([value, key]),
    ...zeros(4),
    for (final key in copies) ...key,
  ];
  final length = copies.fold(nodeSize, (sum, key) => sum + key.length);
  return [...used, ...zeros(length - used.length)];
}

/// The container (section 3) of [blocks], numbered from 1. They lie in the file in that order, or [backwards], and each
/// starts at a multiple of [alignment].
Uint8List container(
  List<List<int>> blocks, {
  required List<(String, int)> variables,
  int alignment = 16,
  bool backwards = false,
}) {
  final out = BytesBuilder();
  void align() => out.add(zeros(-out.length % alignment));
  out.add(zeros(512));
  final pairs = List.filled(blocks.length, const <int>[]);
  for (var i = 0; i < blocks.length; i++) {
    final number = backwards ? blocks.length - 1 - i : i;
    align();
    pairs[number] = be32s([out.length, blocks[number].length]);
    out.add(blocks[number]);
  }
  // Pair 0 and one for each block, up to a multiple of 8, and at least 256 (section 3).
  var count = 256;
  while (count < blocks.length + 1) {
    count += 8;
  }
  final region = 4 + 8 * count + 20;
  final table = [
    ...be32s([count, 0, 0]),
    for (final pair in pairs) ...pair,
  ];
  align();
  final variablesAt = out.length;
  out.add(be32(variables.length));
  for (final (name, number) in variables) {
    out
      ..add(be32(number))
      ..addByte(name.length)
      ..add(name.codeUnits);
  }
  final variablesLength = out.length - variablesAt;
  align();
  final tableAt = out.length;
  out.add([...table, ...zeros(region - table.length)]);
  return out.takeBytes()..setAll(0, [
    ...'BOMStore'.codeUnits,
    ...be32s([
      1, blocks.length, tableAt, region, variablesAt, variablesLength, //
    ]),
  ]);
}

/// The payload of an opaque icon of 1,024 pixels, cut as section 10 cuts it. The pixel at (x, y) is stored as blue y,
/// green x + y, red x and alpha 255, each modulo 256.
List<int> iconPayload() {
  final rows = Uint8List(1024 * 4096);
  for (var i = 0; i < rows.length; i += 4) {
    final (x, y) = (i ~/ 4 % 1024, i ~/ 4096);
    rows[i] = y;
    rows[i + 1] = x + y;
    rows[i + 2] = x;
    rows[i + 3] = 255;
  }
  return mlec([
    for (final (from, count) in [(0, 341), (341, 341), (682, 341), (1023, 1)])
      uncompressedChunk(
        count,
        Uint8List.sublistView(rows, from * 4096, (from + count) * 4096),
      ),
  ]);
}

/// Three names in one small file: the colour `LaunchBackground` and the image `DemoImage` at 2x with S1's identifiers, and
/// `Mist`, an image in grey with alpha at 1x and 3x.
CarContent smallCatalog() => CarContent(
  keyFormat: [7, 13, 12, 15, 16, 17, 1, 2],
  renditions: [
    (
      le16s([0, 0, 1, 0, 0, 7, 85, 181]),
      bitmap(
        'mist.png',
        width: 3,
        height: 2,
        flags: 16,
        pixelFormat: ' 8AG',
        colourSpace: 2,
        rowLength: 32,
        payload: mlec(flags: 1, [
          uncompressedChunk(2, [
            ...[10, 20, 0, 0, 255, 255], ...zeros(26), //
            ...[1, 1, 2, 200, 3, 3], ...zeros(26), //
          ]),
        ]),
      ),
    ),
    (le16s([0, 0, 1, 0, 0, 995, 85, 217]), launchBackground),
    (
      le16s([0, 0, 2, 0, 0, 24344, 85, 181]),
      bitmap(
        'light@2x.png',
        width: 10,
        height: 2,
        flags: 16,
        scale: 200,
        rowLength: 64,
        payload: mlec(flags: 1, [
          uncompressedChunk(1, [
            for (var x = 0; x < 10; x++) ...[x, 2 * x, 3 * x, 100 + x],
            ...zeros(24),
          ]),
          uncompressedChunk(1, [
            for (var x = 0; x < 10; x++) ...[9 - x, 0, 100, 255],
            ...zeros(24),
          ]),
        ]),
      ),
    ),
    (
      le16s([0, 0, 3, 0, 0, 7, 85, 181]),
      bitmap(
        'mist@3x.png',
        width: 1,
        height: 1,
        flags: 16,
        scale: 300,
        pixelFormat: ' 8AG',
        colourSpace: 2,
        rowLength: 32,
        payload: mlec(flags: 1, [
          // One clear pixel, as a compressed block. In lzfse's source, 0xE1 is one literal byte, 0x00. Then 0x00 with
          // 0x01 is a match of 3 bytes, one byte back, and 0xF0 with 0x0C one of 28 more. 0x06 and seven zeros end it.
          chunk(1, [
            ...'bvxn'.codeUnits, ...le32s([32, 14]), //
            0xE1, 0x00, 0x00, 0x01, 0xF0, 0x0C, 0x06, ...zeros(7), //
            ...r'bvx$'.codeUnits,
          ]),
        ]),
      ),
    ),
  ],
  facets: [
    ('DemoImage'.codeUnits, facet(181, 24344)),
    ('LaunchBackground'.codeUnits, facet(217, 995)),
    ('Mist'.codeUnits, facet(181, 7)),
  ],
  bitmapKeys: [
    (7, masks([-1, 1, 10, 1, 1, -1, -1, -1])),
    (995, masks([-1, 1, 2, 1, 1, -1, -1, -1])),
    (24344, masks([-1, 1, 4, 1, 1, -1, -1, -1])),
  ],
);

/// S1's app catalog as it would be for the phone alone: `actool` leaves out the pad's renditions (section 2, catalog L).
CarContent phoneCatalog() => CarContent.app(iconPayload())
  ..renditions.removeRange(3, 5)
  ..bitmapKeys[1] = (6849, masks([-1, 1, 2, 2, 1, 3, -1, -1, -1]));
