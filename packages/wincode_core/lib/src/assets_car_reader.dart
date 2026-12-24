// The Assets.car reader (ADR-0018, work order step 4), from docs/formats/assets-car.md: the container, the catalog blocks
// and the renditions of image sets, colour sets and the app icon set.
import 'dart:typed_data';

import 'assets_car_format.dart';
import 'bytes.dart';
import 'lzfse.dart';
import 'png.dart' show maxImagePixels;

/// An `Assets.car` in a form that winCode does not read: a value or a structure that docs/formats/assets-car.md does not
/// know, or knows and leaves out of milestone 1. A file that contradicts itself is a [FormatException] instead.
class UnsupportedCarException implements Exception {
  UnsupportedCarException(this.reason);

  final String reason;

  @override
  String toString() => 'Assets.car not supported: $reason';
}

/// What an `Assets.car` holds.
class AssetsCar {
  AssetsCar._({
    required this.mainVersion,
    required this.assetStorageVersion,
    required this.authoringTool,
    required this.platformVersion,
    required this.assets,
  });

  /// The strings that name the tools that wrote the file, and its deployment target (section 4), each called here what
  /// `assetutil` calls it.
  final String mainVersion;
  final String assetStorageVersion;
  final String authoringTool;
  final String platformVersion;

  /// The names of the catalog, in the order of the file.
  final List<CarAsset> assets;
}

/// A name of the catalog, and what is stored for it.
class CarAsset {
  CarAsset._(this.name, this.kind, this.identifier, this.renditions);

  final String name;
  final CarKind kind;

  /// The `NameIdentifier` (section 7).
  final int identifier;

  /// In the order of the file. An app icon's size lists are read and checked, but not listed: they say nothing more.
  final List<CarRendition> renditions;
}

sealed class CarRendition {
  CarRendition._(this.idiom, this.scale);

  final CarIdiom idiom;
  final int scale;
}

/// An image file as it is stored.
class CarBitmap extends CarRendition {
  CarBitmap._(
    super.idiom,
    super.scale, {
    required this.fileName,
    required this.width,
    required this.height,
    required this.grey,
    required this.opaque,
    required this.pixels,
  }) : super._();

  /// Its first 127 bytes: the file holds no more of a longer name.
  final String fileName;
  final int width;
  final int height;
  final bool grey;
  final bool opaque;

  /// The pixels, rows top down, without the padding of the rows: blue, green, red and alpha, or grey and alpha. The
  /// colours are premultiplied by alpha.
  final Uint8List pixels;
}

/// An sRGB colour. Each number is a float32, or, but for the alpha, a whole number ÷ 255 as a float64 (section 10).
class CarColour extends CarRendition {
  CarColour._(
    super.idiom,
    super.scale,
    this.red,
    this.green,
    this.blue,
    this.alpha,
  ) : super._();

  final double red;
  final double green;
  final double blue;
  final double alpha;
}

/// Reads an `Assets.car`, and stops at the first byte that docs/formats/assets-car.md does not account for.
///
/// Throws a [FormatException] for a damaged file, one that contradicts itself, and an [UnsupportedCarException] for a
/// sound one in a form that winCode does not read.
AssetsCar readAssetsCar(Uint8List bytes) {
  final store = _Container(bytes);

  final header = store.fields('CARHEADER')
    ..magic('RATC')
    ..fixed(carCoreUiVersion)
    ..fixed(carStorageVersion)
    ..fixed(0);
  final count = header.u32();
  final mainVersion = header.text(128);
  final assetStorageVersion = header.text(256);
  header
    ..zeros(20)
    ..fixed(2)
    ..fixed(1)
    ..fixed(2)
    ..end();

  final metadata = store.fields('EXTENDED_METADATA')..magic('META');
  if (metadata.text(256) case final text when text.isNotEmpty) {
    _unsupported('EXTENDED_METADATA: "$text" in its first field');
  }
  final platformVersion = metadata.text(256);
  if (metadata.text(256) case final platform when platform != 'ios') {
    _unsupported('EXTENDED_METADATA: the platform "$platform"');
  }
  final authoringTool = metadata.text(256);
  metadata.end();

  for (final (key, value) in store.tree('APPEARANCEKEYS')) {
    final name = _ascii(key, 'APPEARANCEKEYS: a name');
    final fields = _Fields(value, 'APPEARANCEKEYS');
    final number = fields.u16();
    fields.end();
    if (name != carAnyAppearance || number != 0) {
      _unsupported('APPEARANCEKEYS: $name = $number');
    }
  }

  final format = _keyFormat(store.fields('KEYFORMAT'));
  final renditions = [
    for (final (key, value) in store.tree('RENDITIONS'))
      (_key(key, format), value),
  ];
  if (count != renditions.length) {
    _damaged(
      'CARHEADER: $count renditions, and RENDITIONS has ${renditions.length}',
    );
  }
  final facets = _facets(store.tree('FACETKEYS'));
  final identifiers = {for (final (_, _, identifier) in facets) identifier};
  for (final (key, _) in renditions) {
    final identifier = key[CarAttribute.identifier];
    if (!identifiers.contains(identifier)) {
      _damaged('RENDITIONS: the identifier $identifier is no name\'s');
    }
  }
  final hasIcon = facets.any((facet) => facet.$2 == CarKind.appIcon);
  if (format.contains(CarAttribute.dimension2) != hasIcon) {
    _unsupported('KEYFORMAT: dimension2 without an app icon, or the reverse');
  }
  final masks = {
    for (final (key, value) in store.tree('BITMAPKEYS'))
      ByteData.sublistView(key).getUint32(0): value,
  };
  // Every name's keys and masks before any pixel.
  final stored = [
    for (final (_, _, identifier) in facets)
      [
        for (final (key, value) in renditions)
          if (key[CarAttribute.identifier] == identifier) (key, value),
      ],
  ];
  final forms = <_IconForm?>[];
  for (final (i, (name, kind, identifier)) in facets.indexed) {
    final keys = [for (final (key, _) in stored[i]) key];
    final form = kind == CarKind.appIcon ? _iconForm(keys) : null;
    forms.add(form);
    if (form == null) _checkKeys(name, kind, keys);
    final mask = _Fields(
      masks.remove(identifier) ?? _damaged('BITMAPKEYS: nothing for "$name"'),
      'the masks of "$name"',
    );
    mask
      ..fixed(1)
      ..fixed(0);
    for (final expected in [
      4 + 4 * format.length,
      format.length,
      ...carMasks(format, keys),
    ]) {
      final found = mask.u32().toSigned(32);
      if (found != expected) {
        _damaged('the masks of "$name": $found in the place of $expected');
      }
    }
    mask.end();
  }
  if (masks.isNotEmpty) {
    _damaged('BITMAPKEYS: ${masks.keys.first} is the identifier of no name');
  }
  store.end();
  return AssetsCar._(
    mainVersion: mainVersion,
    assetStorageVersion: assetStorageVersion,
    authoringTool: authoringTool,
    platformVersion: platformVersion,
    assets: [
      for (final (i, (name, kind, identifier)) in facets.indexed)
        CarAsset._(name, kind, identifier, [
          for (final (key, value) in stored[i])
            ?_rendition(name, key, value, forms[i]),
        ]),
    ],
  );
}

/// The attributes of the renditions' keys (section 5): with an app icon, or without one.
List<CarAttribute> _keyFormat(_Fields fields) {
  fields
    ..magic('tmfk')
    ..fixed(0);
  final numbers = [for (var i = fields.u32(); i > 0; i--) fields.u32()]
      .join(', ');
  fields.end();
  for (final hasIcon in [false, true]) {
    final format = carKeyFormat(hasIcon: hasIcon);
    if (format.map((a) => a.number).join(', ') == numbers) return format;
  }
  _unsupported('KEYFORMAT: the attributes $numbers');
}

/// The catalog's names (section 7): what each one is, and its identifier.
List<(String, CarKind, int)> _facets(List<(Uint8List, Uint8List)> entries) {
  final facets = <(String, CarKind, int)>[];
  final identifiers = <int>{};
  for (final (key, value) in entries) {
    final name = _ascii(key, 'FACETKEYS: a name');
    final fields = _Fields(value, 'the facet of "$name"');
    final numbers = [for (var i = 0; i < 9; i++) fields.u16()];
    fields.end();
    // Two zeros, then three pairs of an attribute's number and its value.
    final (part, identifier) = switch (numbers) {
      [0, 0, 3, 1, carElement, 2, final p, 17, final id] => (p, id),
      _ => _unsupported('the facet of "$name": ${numbers.join(', ')}'),
    };
    final kind = CarKind.values.where((kind) => kind.part == part).firstOrNull;
    if (kind == null) _unsupported('"$name" has the part $part');
    if (identifier == 0) _unsupported('"$name" has the identifier 0');
    if (!identifiers.add(identifier)) {
      _unsupported('the identifier $identifier of "$name" is not its own');
    }
    facets.add((name, kind, identifier));
  }
  return facets;
}

/// The attributes of a rendition, by its key (sections 5 and 9).
Map<CarAttribute, int> _key(Uint8List bytes, List<CarAttribute> format) {
  final fields = _Fields(bytes, 'a key of RENDITIONS');
  final key = {for (final attribute in format) attribute: fields.u16()};
  fields.end();
  // Dark appearances and atlases are where these have another value.
  for (final (attribute, known) in [
    (CarAttribute.appearance, 0),
    (CarAttribute.localization, 0),
    (CarAttribute.element, carElement),
  ]) {
    if (key[attribute] != known) {
      _unsupported('a rendition of the ${attribute.name} ${key[attribute]}');
    }
  }
  return key;
}

/// What an app icon set stores, by the keys of its renditions.
typedef _IconForm = ({
  Map<CarIconKey, CarIcon> icons,
  Map<CarIconKey, List<int>> sizeLists,
});

CarIconKey _iconKey(Map<CarAttribute, int> key) => (
  scale: key[CarAttribute.scale]!,
  idiom: key[CarAttribute.idiom]!,
  subtype: key[CarAttribute.subtype]!,
  index: key[CarAttribute.dimension2]!,
);

/// What the app icon set whose renditions have [keys] stores (section 9), or null when it is none of those that are known:
/// one icon for the phone, for the pad or for both, or the icons of one of the two lists.
_IconForm? _iconForm(List<Map<CarAttribute, int>> keys) {
  final found = {
    for (final key in keys) (_iconKey(key), key[CarAttribute.part]),
  };
  for (final icons in <List<CarIcon>>[
    for (final devices in const [
      [CarIdiom.phone, CarIdiom.pad],
      [CarIdiom.phone],
      [CarIdiom.pad],
    ])
      [
        for (final idiom in devices)
          (idiom: idiom, subtype: 0, points: carIconSide, scale: 1),
      ],
    for (final list in [carFlutterIcons, carLauncherIcons])
      [
        for (final (idiom, points, scale) in list)
          (idiom: idiom, subtype: 0, points: points, scale: scale),
        carIconCopy,
      ],
  ]) {
    final form = carIconRenditions(icons);
    final known = {
      for (final key in form.icons.keys) (key, CarKind.appIcon.part),
      for (final key in form.sizeLists.keys) (key, carSizeListPart),
    };
    if (found.length == known.length && found.containsAll(known)) return form;
  }
  return null;
}

/// Checks that [keys] are what section 9 has for the renditions of [name], a name of the kind [kind]. An app icon set comes
/// here only when it is none that is known, and leaves with an error that says where it differs from a single-size one.
void _checkKeys(
  String name,
  CarKind kind,
  Iterable<Map<CarAttribute, int>> keys,
) {
  if (keys.isEmpty) _damaged('nothing is stored for "$name"');
  final icons = <int>{};
  final sizeLists = <int>{};
  for (final key in keys) {
    final part = key[CarAttribute.part]!;
    final isSizeList = part == carSizeListPart;
    if (part != kind.part && !(isSizeList && kind == CarKind.appIcon)) {
      final problem = '"$name": the part $part of a rendition';
      final known = isSizeList || CarKind.values.any((k) => k.part == part);
      known ? _damaged(problem) : _unsupported(problem);
    }
    final isIcon = kind == CarKind.appIcon;
    for (final (attribute, known) in [
      (CarAttribute.scale, kind == CarKind.image ? const [1, 2, 3] : const [1]),
      (CarAttribute.idiom, isIcon ? const [1, 2] : const [0]),
      (CarAttribute.subtype, const [0]),
      (CarAttribute.dimension2, isIcon && !isSizeList ? const [1] : const [0]),
    ]) {
      final value = key[attribute] ?? 0;
      if (!known.contains(value)) {
        _unsupported('"$name": the ${attribute.name} $value of a rendition');
      }
    }
    if (isIcon) (isSizeList ? sizeLists : icons).add(key[CarAttribute.idiom]!);
  }
  for (final idiom in {...icons, ...sizeLists}) {
    if (!icons.contains(idiom) || !sizeLists.contains(idiom)) {
      _unsupported(
        '"$name": for the ${_idiom(idiom).name}, only one of its '
        'icon and its size list',
      );
    }
  }
}

CarIdiom _idiom(int number) =>
    CarIdiom.values.firstWhere((idiom) => idiom.number == number);

/// Reads [value], the rendition of "[name]" that has [key] (section 10). An app icon set has the form [icons], which says
/// what each of its renditions has to be: a size list is checked, and gives null.
CarRendition? _rendition(
  String name,
  Map<CarAttribute, int> key,
  Uint8List value,
  _IconForm? icons,
) {
  final part = key[CarAttribute.part]!;
  final idiom = _idiom(key[CarAttribute.idiom]!);
  final scale = key[CarAttribute.scale]!;
  final what = 'a rendition of "$name"';
  final header = _Fields(value, what)
    ..magic('ISTC')
    ..fixed(1)
    ..fixed(part == CarKind.image.part ? 16 : 0);
  final ({int width, int height, bool grey})? image;
  final int layout;
  if (part == CarKind.colour.part || part == carSizeListPart) {
    image = null;
    layout = part == carSizeListPart ? carSizeListLayout : carColourLayout;
    for (var i = 0; i < 5; i++) {
      header.fixed(0);
    }
  } else {
    layout = carBitmapLayout;
    final width = header.u32();
    final height = header.u32();
    final size = '$what: $width x $height pixels';
    if (width == 0 || height == 0) _damaged(size);
    if (width > maxImagePixels ~/ height) _unsupported(size);
    if (icons?.icons[_iconKey(key)] case final CarIcon icon) {
      final side = carIconPixels((icon.idiom, icon.points, icon.scale));
      if (width != side || height != side) {
        _damaged('$size, and its size list has $side x $side');
      }
    }
    if (header.u32() case final found when found != 100 * scale) {
      _damaged('$what: $found for the scale $scale');
    }
    final letters = String.fromCharCodes(header.take(4).reversed);
    final colourSpace = header.u32();
    final grey = switch ((letters, colourSpace)) {
      ('ARGB', 1) => false,
      ('GA8 ', 2) => true,
      _ => _unsupported(
        '$what: the pixel format "$letters" in the colour space $colourSpace',
      ),
    };
    image = (width: width, height: height, grey: grey);
  }
  header.fixed(0);
  if (header.u32() case final found when found != layout) {
    _unsupported('$what: the layout $found, not $layout');
  }
  final text = header.text(128);
  final tlvLength = header.u32();
  header
    ..fixed(1)
    ..fixed(0);
  final length = header.u32();
  if (tlvLength + length != header.left) {
    _damaged(
      '$what: $tlvLength bytes of TLVs and $length of payload, where '
      '${header.left} are left',
    );
  }
  final tlvs = _Fields(header.take(tlvLength), 'the TLVs of "$name"');
  final payload = _Fields(header.take(length), 'the payload of "$name"');
  if (image != null) {
    return _bitmap(idiom, scale, text, image, tlvs, payload);
  }

  if (text != carHeaderText(name)) _damaged('$what: the name "$text"');
  tlvs
    ..tlv(1004, 8)
    ..fixed(0)
    ..fixed(0)
    ..tlv(1006, 4)
    ..fixed(1)
    ..end();
  if (part == carSizeListPart) {
    // The width, the height and the index of each size.
    final numbers = icons!.sizeLists[_iconKey(key)]!;
    payload
      ..magic('SISM')
      ..fixed(1)
      ..fixed(numbers.length ~/ 3);
    numbers.forEach(payload.fixed);
    payload.end();
    return null;
  }
  payload
    ..magic('RLOC')
    ..fixed(1)
    ..fixed(1) // srgb
    ..fixed(4); // the components
  final [red, green, blue, alpha] = [
    for (var i = 0; i < 4; i++) payload.component(isAlpha: i == 3),
  ];
  payload.end();
  return CarColour._(idiom, scale, red, green, blue, alpha);
}

CarBitmap _bitmap(
  CarIdiom idiom,
  int scale,
  String fileName,
  ({int width, int height, bool grey}) image,
  _Fields tlvs,
  _Fields payload,
) {
  final (:width, :height, :grey) = image;
  final rowBytes = carRowBytes(width, grey: grey);
  tlvs
    ..tlv(1001, 20)
    ..fixed(1)
    ..fixed(0)
    ..fixed(0)
    ..same(width)
    ..same(height)
    ..tlv(1003, 28)
    ..fixed(1)
    ..fixed(0)
    ..fixed(0)
    ..fixed(0)
    ..fixed(0)
    ..same(width)
    ..same(height)
    ..tlv(1004, 8)
    ..fixed(0)
    ..fixed(carFloat1)
    ..tlv(1006, 4) // the orientation
    ..fixed(1)
    ..tlv(1007, 4)
    ..fixed(rowBytes)
    ..end();

  Never damaged(String problem) => _damaged('${payload.what}: $problem');
  payload.magic('MLEC');
  final flags = payload.u32();
  if (flags > 3) _unsupported('${payload.what}: the flags $flags');
  final chunked = flags & 1 != 0;
  final opaque = flags & 2 != 0;
  final compression = payload.u32();
  // Without compression, one form was observed.
  final bare = compression == 0 && grey && !opaque && !chunked;
  if (compression != 4 && !bare) {
    _unsupported('${payload.what}: the compression $compression, not lzfse');
  }

  final pixelBytes = grey ? 2 : 4;
  final used = pixelBytes * width;
  final pixels = Uint8List(used * height);
  var y = 0;

  /// Takes the next [count] rows from [body].
  void store(Uint8List body, int count) {
    final rows = bare
        ? body
        : lzfseDecode(body, maxOutputBytes: count * rowBytes);
    if (rows.length != count * rowBytes) {
      damaged('${rows.length} bytes for $count rows of $rowBytes');
    }
    for (var from = 0; from < rows.length; from += rowBytes, y++) {
      pixels.setRange(y * used, (y + 1) * used, rows, from);
      for (var at = from + used; at < from + rowBytes; at++) {
        if (rows[at] != 0) damaged('the padding of row $y is not zero');
      }
    }
  }

  // The number of the chunks, or the length of the one body.
  final number = payload.u32();
  if (chunked) {
    for (var chunks = number; chunks > 0; chunks--) {
      payload
        ..magic('KCBC')
        ..fixed(0)
        ..fixed(0);
      final count = payload.u32();
      if (count == 0 || count > height - y) {
        damaged('a chunk of $count rows, where ${height - y} are left');
      }
      store(payload.take(payload.u32()), count);
    }
  } else {
    if (number != payload.left) {
      damaged('a body of $number bytes, where ${payload.left} are left');
    }
    store(payload.take(number), height);
  }
  if (y != height) damaged('$y of $height rows');
  payload.end();

  var solid = true;
  for (var at = 0; at < pixels.length; at += pixelBytes) {
    final alpha = pixels[at + pixelBytes - 1];
    if (alpha != 255) solid = false;
    for (var colour = at; colour < at + pixelBytes - 1; colour++) {
      if (pixels[colour] > alpha) damaged('a colour above its alpha');
    }
  }
  if (solid != opaque) {
    damaged('it is ${opaque ? '' : 'not '}called opaque, against its pixels');
  }
  return CarBitmap._(
    idiom,
    scale,
    fileName: fileName,
    width: width,
    height: height,
    grey: grey,
    opaque: opaque,
    pixels: pixels,
  );
}

Never _damaged(String problem) => throw FormatException('Assets.car: $problem');

Never _unsupported(String form) => throw UnsupportedCarException(form);

/// [bytes] as a text. A file with any other text than printable ASCII was not observed.
String _ascii(Uint8List bytes, String what) {
  if (bytes.any((byte) => byte < 0x20 || byte > 0x7E)) {
    _unsupported('$what that is not printable ASCII');
  }
  return String.fromCharCodes(bytes);
}

/// The container (section 3), whose integers are big-endian. It accounts for every byte of the file: each belongs to the
/// header, the variables, the block table or one block, or lies between them and is zero.
class _Container {
  _Container(Uint8List file) {
    final header = _Fields(file, 'the header', Endian.big)
      ..magic('BOMStore')
      ..fixed(1);
    final count = header.u32();
    final tableAt = header.u32();
    final tableLength = header.u32();
    final variablesAt = header.u32();
    final variablesLength = header.u32();
    header.zeros(carFirstBlock - 32);

    if (tableAt + tableLength != file.length) {
      _damaged('the block table does not end with the file');
    }
    final pairs = carBlockPairs(count);
    if (tableLength != carTableLength(pairs)) {
      _unsupported('a block table of $tableLength bytes for $count blocks');
    }
    final table = _Fields(
      Uint8List.sublistView(file, tableAt),
      'the block table',
      Endian.big,
    );
    if (table.u32() case final found when found != pairs) {
      _damaged('the block table: $found pairs in $tableLength bytes');
    }
    final regions = [
      (0, carFirstBlock, 'the header'),
      (variablesAt, variablesLength, 'the variables'),
      (tableAt, tableLength, 'the block table'),
    ];
    for (var number = 0; number < pairs; number++) {
      final (offset, length) = (table.u32(), table.u32());
      if (number == 0 || number > count) {
        if (offset != 0 || length != 0) {
          _damaged('block $number is not empty, and there are $count blocks');
        }
      } else {
        if (length == 0) {
          _damaged('block $number is empty, and there are $count blocks');
        }
        regions.add((offset, length, 'block $number'));
      }
    }
    table
      ..zeros(20)
      ..end();
    for (final (offset, length, what) in regions) {
      if (offset + length > file.length) {
        _damaged('$what reaches past the end of the file');
      }
    }
    _blocks = [
      for (final (offset, length, _) in regions.skip(3))
        Uint8List.sublistView(file, offset, offset + length),
    ];
    _unused = {for (var number = 1; number <= count; number++) number};

    final byOffset = [...regions]..sort((a, b) => a.$1.compareTo(b.$1));
    var (_, end, before) = byOffset.first;
    for (final (offset, length, what) in byOffset.skip(1)) {
      if (offset < end) _damaged('$before and $what overlap');
      for (var at = end; at < offset; at++) {
        if (file[at] != 0) {
          _damaged('the byte at $at, between $before and $what, is not zero');
        }
      }
      (end, before) = (offset + length, what);
    }
    for (final (offset, _, what) in regions.skip(3)) {
      if (offset % carAlignment != 0) {
        _unsupported('$what does not start at a multiple of $carAlignment');
      }
    }

    final variables = _Fields(
      Uint8List.sublistView(file, variablesAt, variablesAt + variablesLength),
      'the variables',
      Endian.big,
    );
    if (variables.u32() case final number when number != carVariables.length) {
      _unsupported('$number variables, not the ${carVariables.length} known');
    }
    for (final known in carVariables) {
      final number = variables.u32();
      final name = String.fromCharCodes(variables.take(variables.u8()));
      if (name != known) _unsupported('the variable "$name", not $known');
      _variables[name] = _use(number, name);
    }
    variables.end();
  }

  late final List<Uint8List> _blocks;
  late final Set<int> _unused;
  final _variables = <String, Uint8List>{};

  /// The block of the variable [name].
  _Fields fields(String name, [Endian endian = Endian.little]) =>
      _Fields(_variables[name]!, name, endian);

  /// The block [number], which is [what]. A block has one use only.
  Uint8List _use(int number, String what) {
    if (number < 1 || number > _blocks.length) {
      _damaged(
        '$what is block $number, and there are ${_blocks.length} blocks',
      );
    }
    if (!_unused.remove(number)) {
      _damaged('block $number is used twice, the second time as $what');
    }
    return _blocks[number - 1];
  }

  /// Ends the reading: every block has to have had its use.
  void end() {
    if (_unused.isNotEmpty) _damaged('block ${_unused.first} is not used');
  }

  /// The entries of the tree [name], each a key and its value. In `BITMAPKEYS` a key is a number, here in its 4 bytes.
  List<(Uint8List, Uint8List)> tree(String name) {
    final numbered = name == 'BITMAPKEYS';
    final nodeSize = numbered ? carNumberedNodeSize : carNodeSize;
    final head = fields(name, Endian.big)
      ..magic('tree')
      ..fixed(1);
    final root = head.u32();
    head.fixed(nodeSize);
    final count = head.u32();
    final form = head.u8();
    if (form != (numbered ? 1 : 0)) {
      _unsupported('$name: keys of the form $form');
    }
    final keyLength = head.u32();
    head
      ..fixed(0)
      ..end();
    if (count == 0) _unsupported('$name: no entries');

    final block = _use(root, 'the root of $name');
    final leaf = _Fields(block, 'the root of $name', Endian.big);
    switch (leaf.u16()) {
      case 0:
        _unsupported('$name: more than one node');
      case 1:
        break;
      case final kind:
        _damaged('$name: a node of kind $kind');
    }
    if (leaf.u16() case final found when found != count) {
      _damaged('$name: $count entries, and its leaf has $found');
    }
    if (leaf.u32() != 0 || leaf.u32() != 0) {
      _damaged('$name: a link from its only leaf to another');
    }
    final pairs = [for (var i = 0; i < count; i++) (leaf.u32(), leaf.take(4))];
    leaf.zeros(4);
    final entries = [
      for (final (value, key) in pairs)
        (
          numbered
              ? key
              : _use(ByteData.sublistView(key).getUint32(0), 'a key of $name'),
          _use(value, 'a value of $name'),
        ),
    ];

    // Keys of one length are in the leaf a second time, and make it longer.
    final lengths = {for (final (key, _) in entries) key.length};
    final copied = !numbered && lengths.length == 1;
    if (keyLength != (numbered ? 0 : (copied ? lengths.single : 0xFFFFFFFF))) {
      _damaged('$name: a key length of $keyLength, which its keys do not have');
    }
    final length = nodeSize + (copied ? count * lengths.single : 0);
    if (block.length != length) {
      _damaged('$name: a leaf of ${block.length} bytes, not $length');
    }
    if (copied) {
      for (final (key, _) in entries) {
        if (!sameBytes(leaf.take(key.length), key)) {
          _damaged('$name: the second copy of a key differs from it');
        }
      }
    }
    leaf.zeros(leaf.left);

    for (var i = 1; i < entries.length; i++) {
      if (compareCarKeys(entries[i - 1].$1, entries[i].$1) >= 0) {
        _damaged('$name: its keys are not in order, or one is there twice');
      }
    }
    return entries;
  }
}

/// Reads the fields of a block one after the other, so that none is passed over.
class _Fields {
  _Fields(this._bytes, this.what, [this._endian = Endian.little]);

  final Uint8List _bytes;

  /// The block's name, for a message.
  final String what;
  final Endian _endian;
  int _at = 0;

  /// How many bytes are left.
  int get left => _bytes.length - _at;

  Uint8List take(int count) {
    if (count > left) _damaged('$what: cut short');
    final taken = Uint8List.sublistView(_bytes, _at, _at + count);
    _at += count;
    return taken;
  }

  int u8() => take(1)[0];
  int u16() => ByteData.sublistView(take(2)).getUint16(0, _endian);
  int u32() => ByteData.sublistView(take(4)).getUint32(0, _endian);

  /// The letters that every such block has here.
  void magic(String letters) {
    if (String.fromCharCodes(take(letters.length)) != letters) {
      _damaged('$what: no $letters');
    }
  }

  /// A number of 32 bits that the spec knows as [value] only.
  void fixed(int value) {
    final at = _at;
    final found = u32();
    if (found != value) {
      _unsupported('$what: $found at offset $at, where only $value is known');
    }
  }

  /// A number of 32 bits that the file has said before: [value].
  void same(int value) {
    final at = _at;
    final found = u32();
    if (found != value) _damaged('$what: $found at offset $at, not $value');
  }

  /// The type and the length of a TLV, whose bytes come next.
  void tlv(int type, int length) {
    if (u32() case final found when found != type) {
      _unsupported('$what: the TLV $found in the place of $type');
    }
    if (u32() case final found when found != length) {
      _unsupported('$what: the TLV $type of $found bytes, not $length');
    }
  }

  /// A component of a colour, stored as a float64: a float32, or a whole number from 0 to 255 divided by 255, which an
  /// alpha is not.
  double component({required bool isAlpha}) {
    final value = ByteData.sublistView(take(8)).getFloat64(0, _endian);
    final isFloat32 =
        value.isFinite && Float32List.fromList([value]).single == value;
    final isWhole =
        !isAlpha &&
        value >= 0 &&
        value <= 1 &&
        (value * 255).round() / 255 == value;
    if (!isFloat32 && !isWhole) {
      _damaged('$what: $value, which is no number that a colour stores');
    }
    return value;
  }

  void zeros(int count) {
    final at = _at;
    if (take(count).any((byte) => byte != 0)) {
      _damaged('$what: the $count bytes from offset $at are not all zero');
    }
  }

  /// A text in ASCII, NUL-padded to [length].
  String text(int length) {
    final field = take(length);
    final end = field.indexOf(0);
    if (end < 0) _unsupported('$what: a text without a NUL at its end');
    if (field.skip(end).any((byte) => byte != 0)) {
      _damaged('$what: a text goes on after its NUL');
    }
    return _ascii(Uint8List.sublistView(field, 0, end), '$what: a text');
  }

  void end() {
    if (left > 0) _damaged('$what: $left bytes too many');
  }
}
