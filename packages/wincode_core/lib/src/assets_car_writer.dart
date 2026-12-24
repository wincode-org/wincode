// The Assets.car writer (ADR-0018, work order step 4): what docs/formats/assets-car.md says of the container, the catalog
// blocks and the renditions, for image sets, colour sets and the app icon set.
import 'dart:math';
import 'dart:typed_data';

import 'assets_car_format.dart';
import 'lzfse.dart';
import 'png.dart';

/// A set of an asset catalog, with what the writer stores of it.
sealed class CatalogSet {
  CatalogSet(this.name);

  /// The name of the set's folder, without its suffix.
  final String name;
}

/// An image file of a set: its name, and its pixels as [decodePng] reads them.
typedef CatalogImage = ({String fileName, PngImage image});

/// An app icon set, of one of two kinds.
class AppIconSet extends CatalogSet {
  /// A set of a single size, with an image of 1,024 x 1,024 pixels for every device, or null when it names no file.
  AppIconSet(super.name, this.icon) : sizes = const {};

  /// A set with an image for each entry of one of the two lists of section 1. It is stored whole, whatever the devices are.
  AppIconSet.perSize(super.name, this.sizes) : icon = null;

  final CatalogImage? icon;
  final Map<CarIconEntry, CatalogImage> sizes;
}

/// An image set, with the image of each slot that has one, by its scale: 1, 2 or 3.
class ImageSet extends CatalogSet {
  ImageSet(super.name, this.images);

  final Map<int, CatalogImage> images;
}

/// A colour set of one sRGB colour, in the numbers that the file stores (section 10).
class ColourSet extends CatalogSet {
  ColourSet(
    super.name, {
    required this.red,
    required this.green,
    required this.blue,
    required this.alpha,
  });

  final double red;
  final double green;
  final double blue;
  final double alpha;
}

/// A catalog that is sound but holds something that docs/formats/assets-car.md does not settle, so the cloud job compiles
/// it.
class CatalogOutOfScopeException implements Exception {
  CatalogOutOfScopeException(this.reason);

  final String reason;

  @override
  String toString() => 'catalog out of scope: $reason';
}

/// The most bytes of pixels in one file. Its offsets have 32 bits, so it has to stay below 4 GiB with all else in it.
const _mostPixelBytes = 4000000000;

/// Writes the `Assets.car` of a catalog that holds [sets], for [devices], which are the phone, the pad or both. The tool
/// strings name winCode and [version]. The bytes depend on nothing else, and not on the order of [sets].
///
/// Throws a [CatalogOutOfScopeException] for a catalog that the cloud job has to compile, and an [ArgumentError] when
/// there is nothing to store (such a catalog gets no `Assets.car`) or when [version] is not printable ASCII that fits.
Uint8List writeAssetsCar(
  List<CatalogSet> sets, {
  required String deploymentTarget,
  required Set<CarIdiom> devices,
  required String version,
}) {
  final tool = 'winCode $version';
  if (!RegExp(r'^[ -~]+$').hasMatch(version) || tool.length > 127) {
    throw ArgumentError.value(version, 'version');
  }
  if (sets.every(isEmptySet)) {
    throw ArgumentError('there is nothing to store in an Assets.car');
  }
  final sorted = [
    for (final set in checkLimits(sets, deploymentTarget: deploymentTarget))
      if (!isEmptySet(set)) set,
  ];
  final format = carKeyFormat(hasIcon: sorted.any((s) => s is AppIconSet));
  final renditions = <(Uint8List, Uint8List)>[];
  final facets = <(Uint8List, Uint8List)>[];
  final masks = <(int, Uint8List)>[];
  for (final (i, set) in sorted.indexed) {
    // winCode's own NameIdentifier (section 7): the place of the name among the catalog's names in byte order, from 1.
    // It is never 0, no two names share one, and nothing but the names decides it.
    final identifier = i + 1;
    final (:kind, renditions: ofSet) = _renditionsOf(set, devices);
    final keys = [
      for (final (key, _) in ofSet)
        {
          ...key,
          CarAttribute.identifier: identifier,
          CarAttribute.element: carElement,
        },
    ];
    for (final (j, key) in keys.indexed) {
      renditions.add((
        _u16s([for (final attribute in format) key[attribute] ?? 0]),
        ofSet[j].$2,
      ));
    }
    facets.add((
      _ascii(set.name),
      _u16s([
        ...[0, 0, 3],
        ...[CarAttribute.element.number, carElement],
        ...[CarAttribute.part.number, kind.part],
        ...[CarAttribute.identifier.number, identifier],
      ]),
    ));
    final n = format.length;
    masks.add((
      identifier,
      _u32s([1, 0, 4 + 4 * n, n, ...carMasks(format, keys)]),
    ));
  }
  renditions.sort((a, b) => compareCarKeys(a.$1, b.$1));

  final store = _Store();
  final blocks = {
    'CARHEADER': store.add(
      _join([
        'RATC'.codeUnits,
        _u32s([carCoreUiVersion, carStorageVersion, 0, renditions.length]),
        _text(tool, 128),
        _text(tool, 256),
        Uint8List(20),
        _u32s([2, 1, 2]),
      ]),
    ),
    'RENDITIONS': store.addTree(renditions),
    'FACETKEYS': store.addTree(facets),
    'APPEARANCEKEYS': store.addTree([
      (_ascii(carAnyAppearance), _u16s([0])),
    ]),
    'KEYFORMAT': store.add(
      _join([
        'tmfk'.codeUnits,
        _u32s([0, format.length, for (final a in format) a.number]),
      ]),
    ),
    'EXTENDED_METADATA': store.add(
      _join([
        'META'.codeUnits,
        _text('', 256),
        _text(deploymentTarget, 256),
        _text('ios', 256),
        _text(tool, 256),
      ]),
    ),
    'BITMAPKEYS': store.addNumberedTree(masks),
  };
  return store.finish([for (final name in carVariables) (name, blocks[name]!)]);
}

/// Whether [set] has nothing to store: none of its slots names a file.
bool isEmptySet(CatalogSet set) => switch (set) {
  AppIconSet(:final icon, :final sizes) => icon == null && sizes.isEmpty,
  ImageSet(:final images) => images.isEmpty,
  ColourSet() => false,
};

/// Why [name], that of a set or of an image file, cannot be stored, or null when it can.
String? nameProblem(String name) {
  if (name.isEmpty) return 'is empty';
  if (name.codeUnits.any((c) => c > 0x7F)) return 'is not ASCII';
  if (_control.hasMatch(name)) return 'has a control character';
  return null;
}

/// Checks the limits of section 1, and gives the sets of a catalog in the order of their names' bytes, as every tree is
/// sorted (section 3).
///
/// Throws a [CatalogOutOfScopeException] for the first thing in them that the spec does not settle, whether or not they
/// have something to store. With [checkIconSize] off, the app icon may have any size.
List<CatalogSet> checkLimits(
  List<CatalogSet> sets, {
  required String deploymentTarget,
  bool checkIconSize = true,
}) {
  final sorted = [...sets]..sort((a, b) => a.name.compareTo(b.name));
  if (!_isKnownTarget(deploymentTarget)) {
    throw CatalogOutOfScopeException(
      'the deployment target "$deploymentTarget" is not one from 13.0 to 26.5, written as one, two or three numbers with points between them',
    );
  }
  final names = sets.where((set) => !isEmptySet(set)).length;
  if (names > carMostNames) {
    throw CatalogOutOfScopeException(
      'the catalog has $names names, and a file of at most $carMostNames is written',
    );
  }
  var pixelBytes = 0;
  String? icon;
  String? before;
  for (final set in sorted) {
    Never refuse(String problem) => throw CatalogOutOfScopeException(
      'the set "${_shown(set.name)}": $problem',
    );
    void checkName(String what, String name) {
      final problem = nameProblem(name);
      if (problem != null) refuse('$what $problem');
    }

    void checkImage(CatalogImage file) {
      final name = '"${_shown(file.fileName)}"';
      checkName('the file name $name', file.fileName);
      final PngImage(:width, :height, :onlyGrey, :knownAsGrey) = file.image;
      final grey = _storedGrey(file.image);
      if (grey && !file.image.grey && !knownAsGrey) {
        refuse(
          '${onlyGrey ? '$name is a colour image with only grey pixels' : 'the only pixels of $name that are not grey are fully clear'}, in a form that is not on the closed list',
        );
      }
      pixelBytes += carRowBytes(width, grey: grey) * height;
      if (pixelBytes > _mostPixelBytes) {
        refuse(
          'its images and those before it take over $_mostPixelBytes bytes',
        );
      }
    }

    checkName('its name', set.name);
    if (set.name == before) refuse('another set has this name');
    before = set.name;
    if (set is AppIconSet) {
      if (icon != null) refuse('an app icon set beside "$icon"');
      icon = set.name;
    }
    if (isEmptySet(set)) continue; // it adds nothing (section 2)
    switch (set) {
      case AppIconSet(:final icon, :final sizes):
        if (icon == null &&
            ![carFlutterIcons, carLauncherIcons].any(
              (list) =>
                  list.length == sizes.length && list.every(sizes.containsKey),
            )) {
          refuse('its icon sizes are none of the two lists that are read');
        }
        for (final (side, file) in [
          if (icon != null) (carIconSide, icon),
          for (final MapEntry(key: entry, value: file) in sizes.entries)
            (carIconPixels(entry), file),
        ]) {
          checkImage(file);
          final PngImage(:width, :height) = file.image;
          if (checkIconSize && (width != side || height != side)) {
            refuse(
              '"${file.fileName}" is $width x $height pixels, not $side x $side',
            );
          }
        }
      case ImageSet(:final images):
        for (final MapEntry(key: scale, value: file) in images.entries) {
          if (scale < 1 || scale > 3) refuse('an image at ${scale}x');
          checkImage(file);
        }
      case ColourSet():
    }
  }
  return sorted;
}

/// One, two or three whole numbers with points between them, without leading zeros.
final _target = RegExp(r'^[1-9]\d*(\.(0|[1-9]\d*)){0,2}$');

/// Whether [target] is from 13.0 to 26.5 (section 1). A number that it does not have counts as 0.
bool _isKnownTarget(String target) {
  if (!_target.hasMatch(target)) return false;
  final [major, minor, patch, ...] = [
    ...target.split('.').map(int.tryParse),
    ...[0, 0],
  ];
  if (major == null || minor == null || patch == null) return false;
  return major >= 13 &&
      (major < 26 || major == 26 && (minor < 5 || minor == 5 && patch == 0));
}

/// Whether [image] is stored as grey (section 1): a grey file, and a colour one whose every pixel is grey or fully clear.
bool _storedGrey(PngImage image) => image.grey || image.visiblyGrey;

final _control = RegExp(r'[\x00-\x1F\x7F]');

/// [text] with its control characters written out, for a message.
String _shown(String text) => text.replaceAllMapped(
  _control,
  (match) => '\\x${match[0]!.codeUnitAt(0).toRadixString(16).padLeft(2, '0')}',
);

/// What [set] is, and each of its renditions: the attributes of its key, and its bytes (section 9).
({CarKind kind, List<(Map<CarAttribute, int>, Uint8List)> renditions})
_renditionsOf(CatalogSet set, Set<CarIdiom> devices) {
  switch (set) {
    case AppIconSet(:final icon, :final sizes):
      final files = {
        if (icon != null)
          for (final idiom in devices)
            (idiom: idiom, subtype: 0, points: carIconSide, scale: 1): icon,
        for (final MapEntry(key: (idiom, points, scale), value: file)
            in sizes.entries)
          (idiom: idiom, subtype: 0, points: points, scale: scale): file,
        carIconCopy: ?sizes[carCopiedIcon],
      };
      final (:icons, :sizeLists) = carIconRenditions(files.keys);
      Map<CarAttribute, int> attributes(CarIconKey key, int part) => {
        CarAttribute.scale: key.scale,
        CarAttribute.idiom: key.idiom,
        CarAttribute.subtype: key.subtype,
        CarAttribute.dimension2: key.index,
        CarAttribute.part: part,
      };
      // One file at one scale is the same bytes for the phone and for the pad.
      final bitmaps = <(CatalogImage, int), Uint8List>{};
      return (
        kind: CarKind.appIcon,
        renditions: [
          for (final MapEntry(:key, value: numbers) in sizeLists.entries)
            (attributes(key, carSizeListPart), _sizeList(set.name, numbers)),
          for (final MapEntry(:key, value: icon) in icons.entries)
            (
              attributes(key, CarKind.appIcon.part),
              bitmaps[(files[icon]!, icon.scale)] ??= _bitmap(
                files[icon]!,
                scale: icon.scale,
                flags: 0,
              ),
            ),
        ],
      );
    case ImageSet(:final images):
      return (
        kind: CarKind.image,
        renditions: [
          for (final MapEntry(key: scale, value: file) in images.entries)
            (
              {
                CarAttribute.scale: scale,
                CarAttribute.part: CarKind.image.part,
              },
              _bitmap(file, scale: scale, flags: 16),
            ),
        ],
      );
    case ColourSet():
      return (
        kind: CarKind.colour,
        renditions: [
          (
            {CarAttribute.scale: 1, CarAttribute.part: CarKind.colour.part},
            _colour(set),
          ),
        ],
      );
  }
}

/// An app icon's size list (section 10), `assetutil`'s MultiSized Image: [numbers] are the width, the height and the index
/// of each size.
Uint8List _sizeList(String name, List<int> numbers) => _rendition(
  layout: carSizeListLayout,
  name: name,
  tlvs: _tlvsWithoutPixels(),
  payload: _join([
    'SISM'.codeUnits,
    _u32s([1, numbers.length ~/ 3, ...numbers]),
  ]),
);

/// The TLVs of a rendition that is no bitmap (section 10).
Uint8List _tlvsWithoutPixels() => _join([
  _tlv(1004, [0, 0]),
  _tlv(1006, [1]),
]);

/// An image as a bitmap of its own, in lzfse (sections 10 and 13).
Uint8List _bitmap(CatalogImage file, {required int scale, required int flags}) {
  final PngImage(:width, :height, :rgba, :opaque) = file.image;
  final grey = _storedGrey(file.image);
  // A pixel is blue, green, red and alpha, or in a grey image the grey level and alpha. The colours are premultiplied
  // by alpha, rounded. Each row ends with zeros up to a multiple of 32 bytes.
  final channels = grey ? const [0] : const [2, 1, 0];
  final rowBytes = carRowBytes(width, grey: grey);
  final rows = Uint8List(rowBytes * height);
  for (var y = 0; y < height; y++) {
    var to = y * rowBytes;
    for (var from = 4 * width * y; from < 4 * width * (y + 1); from += 4) {
      final alpha = rgba[from + 3];
      for (final channel in channels) {
        rows[to++] = (rgba[from + channel] * alpha + 127) ~/ 255;
      }
      rows[to++] = alpha;
    }
  }
  // The cut that fits every payload that was observed (section 10): a third of the rows to a chunk, or as many as hold
  // 2,048 pixels. An image that one chunk would hold is one stream, without chunks.
  final most = max(height ~/ 3, (2048 + width - 1) ~/ width);
  final chunked = most < height;
  final streams = [
    for (var y = 0; y < height; y += most)
      (
        rows: min(most, height - y),
        stream: lzfseEncodeUncompressed(
          Uint8List.sublistView(
            rows,
            y * rowBytes,
            min(y + most, height) * rowBytes,
          ),
        ),
      ),
  ];
  return _rendition(
    flags: flags,
    width: width,
    height: height,
    scale: scale,
    pixelFormat: grey ? 'GA8 ' : 'ARGB',
    colourSpace: grey ? 2 : 1, // gray gamma 22, or srgb
    layout: carBitmapLayout,
    name: file.fileName,
    tlvs: _join([
      _tlv(1001, [1, 0, 0, width, height]),
      _tlv(1003, [1, 0, 0, 0, 0, width, height]),
      _tlv(1004, [0, carFloat1]),
      _tlv(1006, [1]),
      _tlv(1007, [rowBytes]),
    ]),
    payload: _join([
      'MLEC'.codeUnits,
      // The flags: 1 for chunks, and 2 for an image whose every pixel is solid. Then the compression, which is 4 for lzfse,
      // and how many chunks there are, or how long the one stream is.
      _u32s([
        (chunked ? 1 : 0) + (opaque ? 2 : 0),
        4,
        chunked ? streams.length : streams.single.stream.length,
      ]),
      for (final (:rows, :stream) in streams) ...[
        if (chunked) ...[
          'KCBC'.codeUnits,
          _u32s([0, 0, rows, stream.length]),
        ],
        stream,
      ],
    ]),
  );
}

Uint8List _colour(ColourSet set) {
  final values = ByteData(32);
  for (final (i, value) in [set.red, set.green, set.blue, set.alpha].indexed) {
    values.setFloat64(8 * i, value, Endian.little);
  }
  return _rendition(
    layout: carColourLayout,
    name: set.name,
    tlvs: _tlvsWithoutPixels(),
    payload: _join([
      'RLOC'.codeUnits,
      _u32s([1, 1, 4]),
      values.buffer.asUint8List(),
    ]),
  );
}

/// A rendition (section 10): the header of 184 bytes, the TLVs and the payload.
Uint8List _rendition({
  required int layout,
  required String name,
  required Uint8List tlvs,
  required Uint8List payload,
  int flags = 0,
  int width = 0,
  int height = 0,
  int scale = 0,
  String pixelFormat = '\x00\x00\x00\x00',
  int colourSpace = 0,
}) => _join([
  'ISTC'.codeUnits,
  _u32s([1, flags, width, height, 100 * scale]),
  // Its four letters are read as one number, so they are stored from the last to the first.
  pixelFormat.codeUnits.reversed.toList(),
  _u32s([colourSpace, 0, layout]),
  _text(carHeaderText(name), 128),
  _u32s([tlvs.length, 1, 0, payload.length]),
  tlvs,
  payload,
]);

Uint8List _tlv(int type, List<int> values) =>
    _u32s([type, 4 * values.length, ...values]);

Uint8List _ascii(String text) => Uint8List.fromList(text.codeUnits);

/// [text] in ASCII, NUL-padded to [length].
Uint8List _text(String text, int length) =>
    Uint8List(length)..setAll(0, text.codeUnits);

Uint8List _u16s(List<int> values) {
  final out = ByteData(2 * values.length);
  for (final (i, value) in values.indexed) {
    out.setUint16(2 * i, value, Endian.little);
  }
  return out.buffer.asUint8List();
}

/// [values] of 32 bits each. A negative one is stored as an i32.
Uint8List _u32s(List<int> values, [Endian endian = Endian.little]) {
  final out = ByteData(4 * values.length);
  for (final (i, value) in values.indexed) {
    out.setUint32(4 * i, value & 0xFFFFFFFF, endian);
  }
  return out.buffer.asUint8List();
}

Uint8List _join(List<List<int>> parts) {
  final out = BytesBuilder(copy: false);
  parts.forEach(out.add);
  return out.takeBytes();
}

/// The container (section 3), whose integers are big-endian. Blocks are numbered from 1 as they are added, and lie in the
/// file in that order. A tree's own block comes after its entries and its leaf, so that no number is needed early.
class _Store {
  final _blocks = <Uint8List>[];

  /// Adds a block and returns its number.
  int add(Uint8List block) {
    _blocks.add(block);
    return _blocks.length;
  }

  /// Adds a tree of [entries], each a key and its value, in the order of their keys. Returns its number.
  int addTree(List<(Uint8List, Uint8List)> entries) {
    final lengths = {for (final (key, _) in entries) key.length};
    return _addLeaf(
      [for (final (key, value) in entries) (add(value), add(key))],
      nodeSize: carNodeSize,
      numbered: false,
      keyLength: lengths.length == 1 ? lengths.single : -1,
      // Keys of one length are in the leaf a second time.
      copies: [
        if (lengths.length == 1)
          for (final (key, _) in entries) key,
      ],
    );
  }

  /// Adds a tree whose keys are numbers, which the leaf holds itself. Returns its number.
  int addNumberedTree(List<(int, Uint8List)> entries) => _addLeaf(
    [for (final (key, value) in entries) (add(value), key)],
    nodeSize: carNumberedNodeSize,
    numbered: true,
    keyLength: 0,
    copies: const [],
  );

  int _addLeaf(
    List<(int, int)> entries, {
    required int nodeSize,
    required bool numbered,
    required int keyLength,
    required List<Uint8List> copies,
  }) {
    final used = _join([
      [0, 1, entries.length >> 8, entries.length & 255],
      _u32s([
        ...[0, 0], // no leaf after this one, and none before it
        for (final (value, key) in entries) ...[value, key],
        0,
      ], Endian.big),
      ...copies,
    ]);
    final copied = copies.fold(0, (sum, key) => sum + key.length);
    final leaf = add(Uint8List(nodeSize + copied)..setAll(0, used));
    return add(
      _join([
        'tree'.codeUnits,
        _u32s([1, leaf, nodeSize, entries.length], Endian.big),
        [numbered ? 1 : 0],
        _u32s([keyLength, 0], Endian.big),
      ]),
    );
  }

  /// The file: the header, the blocks, the [variables] and the block table.
  Uint8List finish(List<(String, int)> variables) {
    int aligned(int offset) =>
        (offset + carAlignment - 1) ~/ carAlignment * carAlignment;
    final offsets = <int>[];
    var at = carFirstBlock;
    for (final block in _blocks) {
      offsets.add(at);
      at = aligned(at + block.length);
    }
    final variablesAt = at;
    final names = _join([
      _u32s([variables.length], Endian.big),
      for (final (name, block) in variables) ...[
        _u32s([block], Endian.big),
        [name.length],
        name.codeUnits,
      ],
    ]);
    final tableAt = aligned(variablesAt + names.length);
    final pairs = carBlockPairs(_blocks.length);
    final out = Uint8List(tableAt + carTableLength(pairs))
      ..setAll(0, 'BOMStore'.codeUnits)
      ..setAll(
        8,
        _u32s([
          1,
          _blocks.length,
          tableAt,
          carTableLength(pairs),
          variablesAt,
          names.length,
        ], Endian.big),
      )
      ..setAll(variablesAt, names)
      ..setAll(
        tableAt,
        _u32s([
          pairs,
          ...[0, 0], // pair 0
          for (final (i, block) in _blocks.indexed) ...[
            offsets[i],
            block.length,
          ],
        ], Endian.big),
      );
    for (final (i, block) in _blocks.indexed) {
      out.setAll(offsets[i], block);
    }
    return out;
  }
}
