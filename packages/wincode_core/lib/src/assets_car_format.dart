// What the Assets.car writer and reader share (ADR-0018): numbers and small rules of docs/formats/assets-car.md, each with
// its section. Nothing in these files comes from anywhere else, and what the spec leaves open is said where it matters.
import 'dart:math';
import 'dart:typed_data';

/// The variables of the container, in their order (section 3).
const carVariables = [
  'CARHEADER',
  'RENDITIONS',
  'FACETKEYS',
  'APPEARANCEKEYS',
  'KEYFORMAT',
  'EXTENDED_METADATA',
  'BITMAPKEYS',
];

/// The pairs that the block table of a file with [blocks] blocks holds, pair 0 included, which stays empty (section 3).
int carBlockPairs(int blocks) => max(256, (blocks + 1 + 7) ~/ 8 * 8);

/// The length of a block table with [pairs] pairs: its count, them and 20 bytes that are zero (section 3).
int carTableLength(int pairs) => 4 + 8 * pairs + 20;

/// The most names in one file: as many as keep every tree at one node (section 1).
const carMostNames = 126;

/// What a rendition's header holds of [name]: its first 127 bytes, in a field of 128 that ends with a NUL (section 10).
String carHeaderText(String name) =>
    name.length > 127 ? name.substring(0, 127) : name;

/// Where the first block starts, and what every block's offset is a multiple of (section 3).
const carFirstBlock = 512;
const carAlignment = 16;

/// The size of a tree's node without its second copy of the keys, and that of `BITMAPKEYS` (section 3).
const carNodeSize = 4096;
const carNumberedNodeSize = 1024;

/// `CoreUIVersion` and `StorageVersion` (section 4): those of the one Xcode build that the spec was written from.
const carCoreUiVersion = 975;
const carStorageVersion = 17;

/// The one appearance of milestone 1, whose number is 0 (section 6).
const carAnyAppearance = 'UIAppearanceAny';

/// The attributes of a rendition's key, by their number, in the order in which `KEYFORMAT` lists them (section 5).
enum CarAttribute {
  appearance(7),
  localization(13),
  scale(12),
  idiom(15),
  subtype(16),

  /// The icon's index. Only a catalog with an app icon has it.
  dimension2(9),
  identifier(17),
  element(1),
  part(2);

  const CarAttribute(this.number);

  final int number;
}

/// The idioms (section 5): an image or a colour is universal, and an app icon is stored for the phone and for the pad. The
/// one of 1,024 pixels of a per-size set is the marketing icon.
enum CarIdiom {
  universal(0),
  phone(1),
  pad(2),
  marketing(6);

  const CarIdiom(this.number);

  final int number;
}

/// The attributes that a catalog's keys have (section 5).
List<CarAttribute> carKeyFormat({required bool hasIcon}) => [
  for (final attribute in CarAttribute.values)
    if (hasIcon || attribute != CarAttribute.dimension2) attribute,
];

/// The element of every rendition here (section 5).
const carElement = 85;

/// What a name of a catalog is, with the part that its facet has (section 7).
enum CarKind {
  image(181),
  colour(217),
  appIcon(220);

  const CarKind(this.part);

  final int part;
}

/// The part of an app icon's size list, which is a rendition beside the icon's own (section 9).
const carSizeListPart = 218;

/// The side of the one icon of a single-size app icon set, in pixels (section 9).
const carIconSide = 1024;

/// An entry of a per-size app icon set: its idiom, its size in points and its scale.
typedef CarIconEntry = (CarIdiom idiom, num points, int scale);

/// The side in pixels of the image for an entry.
int carIconPixels(CarIconEntry entry) => (entry.$2 * entry.$3).toInt();

/// The 19 entries of Flutter's template (section 1).
const carFlutterIcons = <CarIconEntry>[
  (CarIdiom.phone, 20, 2),
  (CarIdiom.phone, 20, 3),
  (CarIdiom.phone, 29, 1),
  (CarIdiom.phone, 29, 2),
  (CarIdiom.phone, 29, 3),
  (CarIdiom.phone, 40, 2),
  (CarIdiom.phone, 40, 3),
  (CarIdiom.phone, 60, 2),
  (CarIdiom.phone, 60, 3),
  (CarIdiom.pad, 20, 1),
  (CarIdiom.pad, 20, 2),
  (CarIdiom.pad, 29, 1),
  (CarIdiom.pad, 29, 2),
  (CarIdiom.pad, 40, 1),
  (CarIdiom.pad, 40, 2),
  (CarIdiom.pad, 76, 1),
  (CarIdiom.pad, 76, 2),
  (CarIdiom.pad, 83.5, 2),
  (CarIdiom.marketing, 1024, 1),
];

/// The 25 entries of flutter_launcher_icons (section 1): Flutter's, and six for old versions of iOS.
const carLauncherIcons = <CarIconEntry>[
  ...carFlutterIcons,
  (CarIdiom.phone, 57, 1),
  (CarIdiom.phone, 57, 2),
  (CarIdiom.pad, 50, 1),
  (CarIdiom.pad, 50, 2),
  (CarIdiom.pad, 72, 1),
  (CarIdiom.pad, 72, 2),
];

/// An icon that an app icon set stores (section 9).
typedef CarIcon = ({CarIdiom idiom, int subtype, num points, int scale});

/// The entry of 180 pixels, whose image a per-size set stores a second time, and what it stores it as.
const CarIconEntry carCopiedIcon = (CarIdiom.phone, 60, 3);
const CarIcon carIconCopy = (
  idiom: CarIdiom.phone,
  subtype: _copySubtype,
  points: 90,
  scale: 2,
);
const _copySubtype = 1792;

/// The key of a rendition of an app icon set, without what is the same in all of them. The [index] of a size list is 0.
typedef CarIconKey = ({int scale, int idiom, int subtype, int index});

/// What an app icon set that stores [icons] has as its renditions (section 9): the icons themselves, and a size list for
/// each idiom and subtype, as the numbers of its payload. An icon's index is the place of its size among all the sizes,
/// from 1.
({Map<CarIconKey, CarIcon> icons, Map<CarIconKey, List<int>> sizeLists})
carIconRenditions(Iterable<CarIcon> icons) {
  final sizes = {for (final icon in icons) icon.points}.toList()..sort();
  return (
    icons: {
      for (final icon in icons)
        (
          scale: icon.scale,
          idiom: icon.idiom.number,
          subtype: icon.subtype,
          index: sizes.indexOf(icon.points) + 1,
        ): icon,
    },
    sizeLists: {
      for (final (idiom, subtype) in {
        for (final icon in icons) (icon.idiom, icon.subtype),
      })
        (scale: 1, idiom: idiom.number, subtype: subtype, index: 0): [
          for (final (i, points) in sizes.indexed)
            if (icons.any(
              (icon) =>
                  icon.idiom == idiom &&
                  icon.subtype == subtype &&
                  icon.points == points,
            )) ...[
              points.toInt(),
              points.toInt(),
              i + 1,
            ], // 83.5 is 83 here
        ],
    },
  );
}

/// The float32 1.0, as the number of 32 bits that its bytes make.
const carFloat1 = 0x3F800000;

/// The layouts (section 10).
const carBitmapLayout = 12;
const carColourLayout = 1009;
const carSizeListLayout = 1010;

/// The length of a stored row (TLV 1007, section 10): 4 bytes a pixel, or 2 in a grey image, rounded up to a multiple of
/// 32. This does not hold for deepmap2 and rle.
int carRowBytes(int width, {required bool grey}) =>
    ((grey ? 2 : 4) * width + 31) ~/ 32 * 32;

/// The value of a name's `BITMAPKEYS` entry for each attribute of [format] (section 8): a bit for each value that the
/// name's renditions, whose keys are [keys], use for it, and -1 for four of the attributes. The rule is known for values
/// below 32, and every value here is, but for the one subtype of a per-size icon, whose bit is 16.
List<int> carMasks(
  List<CarAttribute> format,
  Iterable<Map<CarAttribute, int>> keys,
) => [
  for (final attribute in format)
    switch (attribute) {
      CarAttribute.appearance ||
      CarAttribute.identifier ||
      CarAttribute.element ||
      CarAttribute.part => -1,
      _ => keys.fold(0, (mask, key) {
        final value = key[attribute] ?? 0;
        return mask | 1 << (value == _copySubtype ? 16 : value);
      }),
    },
];

/// The order of a tree's entries: their keys compared byte by byte, as they are stored, and the shorter one first when it
/// starts the other (section 3).
int compareCarKeys(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}
