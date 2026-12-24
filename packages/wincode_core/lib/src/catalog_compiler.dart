// The catalog compiler (ADR-0018, work order step 5): reads a `.xcassets` folder, checks it against the closed list of
// docs/formats/assets-car.md, section 1, and makes the files of its section 2.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets_car_format.dart' show CarIdiom, carIconSide;
import 'assets_car_writer.dart';
import 'plist.dart';
import 'png.dart';

/// What [compileCatalog] answers.
sealed class CatalogResult {
  CatalogResult(this.warnings, this.notes);

  /// What the user should know, whatever the answer is.
  final List<String> warnings;

  /// What the log should say of how the catalog was read. Nothing is wrong with it.
  final List<String> notes;
}

/// The catalog is in scope, and these are its files.
final class CompiledCatalog extends CatalogResult {
  CompiledCatalog({
    required this.assetsCar,
    required this.iconPngs,
    required this.partialInfoPlist,
    required List<String> warnings,
    required List<String> notes,
  }) : super(warnings, notes);

  /// The `Assets.car`, or null when the catalog has nothing to store: no image and no colour.
  final Uint8List? assetsCar;

  /// The loose icon PNGs, by file name. There are none without an app icon.
  final Map<String, Uint8List> iconPngs;

  /// The partial `Info.plist`, in XML. It is an empty dictionary without an app icon.
  final Uint8List partialInfoPlist;
}

/// The catalog is not on the closed list, or cannot be read, so the cloud job compiles it.
final class CatalogOutOfScope extends CatalogResult {
  CatalogOutOfScope({
    required this.reason,
    required this.probableMistakes,
    required List<String> warnings,
    required List<String> notes,
  }) : super(warnings, notes);

  /// Why, naming the set, the file or the setting, where it is about one. It is one of [probableMistakes] only when nothing
  /// else was found. The limits of the sets with a mistake are then not checked, so the catalog can still be out of scope
  /// once the mistakes are gone.
  final String reason;

  /// Everything found that the user probably has to fix, whichever way the catalog is compiled: worth saying before the
  /// cloud job is used.
  final List<String> probableMistakes;
}

/// The catalog is one that `actool` was observed to refuse too, so the build stops (section 1, "When the compiler stops the
/// user"): the app's without the app icon set asked for, or with a single-size icon that is square and of another size than
/// 1024 x 1024 pixels, and any with a set whose `Contents.json` is cut off or has 0 bytes.
final class CatalogMistake extends CatalogResult {
  CatalogMistake({
    required this.problem,
    required this.fix,
    required List<String> warnings,
    required List<String> notes,
  }) : super(warnings, notes);

  final String problem;

  /// What to do about it, as a sentence without its capital and its point.
  final String fix;
}

/// Compiles the asset catalog in the folder [catalog] for the given settings, or says why it does not. [devices] holds
/// `iphone`, `ipad` or both. The project's development region is no setting here: it changes nothing in the files (section
/// 1). [appIcon] is the name of the app's icon set, or null for a package's catalog. The tool strings in the `Assets.car`
/// name winCode and [version].
///
/// For the same settings the answer depends on the folder's name and on the names and the bytes in it: not on the order in
/// which the system lists them, nor on whether it tells upper from lower case. Nothing outside the folder is read. A
/// [FileSystemException] is a folder or file that cannot be read, and an [ArgumentError] a [version] that is not printable
/// ASCII that fits, which is checked when there is an `Assets.car` to write.
CatalogResult compileCatalog(
  Directory catalog, {
  required String deploymentTarget,
  required Set<String> devices,
  required String? appIcon,
  required String version,
}) {
  final reader = _CatalogReader(appIcon)
    ..checkDevices(devices)
    ..readCatalog(catalog);
  final _CatalogReader(
    :sets,
    :outOfScope,
    :mistakes,
    :warnings,
    :notes,
    :iconMistake,
    :incomplete,
  ) = reader;
  // Whatever else is found, actool makes nothing of such a catalog.
  if (incomplete.isNotEmpty) {
    return CatalogMistake(
      problem: incomplete.join('; '),
      fix: 'restore each Contents.json that is named here, or write it in full',
      warnings: [...warnings, ...mistakes, ?iconMistake?.problem],
      notes: notes,
    );
  }
  if (outOfScope.isEmpty) {
    try {
      checkLimits(
        sets,
        deploymentTarget: deploymentTarget,
        // An icon at which actool stops is told of only when nothing else is out of scope.
        checkIconSize: iconMistake == null,
      );
    } on CatalogOutOfScopeException catch (e) {
      outOfScope.add(e.reason);
    }
  }
  if (outOfScope.isNotEmpty || mistakes.isNotEmpty) {
    return CatalogOutOfScope(
      reason: [...outOfScope, ...mistakes].first,
      probableMistakes: [...mistakes, ?iconMistake?.problem],
      warnings: warnings,
      notes: notes,
    );
  }
  if (iconMistake != null) {
    return CatalogMistake(
      problem: iconMistake.problem,
      fix: iconMistake.fix,
      warnings: warnings,
      notes: notes,
    );
  }
  final icon = sets.whereType<AppIconSet>().firstOrNull?.icon?.image;
  return CompiledCatalog(
    assetsCar: sets.every(isEmptySet)
        ? null
        : writeAssetsCar(
            sets,
            deploymentTarget: deploymentTarget,
            devices: {
              if (devices.contains('iphone')) CarIdiom.phone,
              if (devices.contains('ipad')) CarIdiom.pad,
            },
            version: version,
          ),
    iconPngs: {
      if (icon != null)
        for (final (suffix, side) in _looseIcons)
          '$appIcon$suffix.png': encodePng(downscalePng(icon, side, side)),
    },
    partialInfoPlist: utf8.encode(
      writePlist(icon == null ? _noKeys : _iconKeys(appIcon!, devices)),
    ),
    warnings: warnings,
    notes: notes,
  );
}

/// The loose icon PNGs (section 2), which are written whatever the devices are: what follows the icon's name, and the side
/// in pixels.
const _looseIcons = [('60x60@2x', 120), ('76x76@2x~ipad', 152)];

const PlistMap _noKeys = {};

/// The partial `Info.plist` of an app icon (section 2). Without one of the devices only one key goes: its icon name.
PlistMap _iconKeys(String name, Set<String> devices) => {
  'CFBundleIcons': {
    'CFBundlePrimaryIcon': {
      'CFBundleIconFiles': ['${name}60x60'],
      if (devices.contains('iphone')) 'CFBundleIconName': name,
    },
  },
  'CFBundleIcons~ipad': {
    'CFBundlePrimaryIcon': {
      'CFBundleIconFiles': ['${name}60x60', '${name}76x76'],
      if (devices.contains('ipad')) 'CFBundleIconName': name,
    },
  },
};

const _contentsName = 'Contents.json';

/// A file that macOS leaves in a folder. It changes nothing in the catalog's folder and in an image set's (section 1).
const _finderFile = '.DS_Store';

/// The set folders of the closed list: a name and one of three suffixes.
final _setFolder = RegExp(
  r'^(.*)\.(appiconset|imageset|colorset)$',
  dotAll: true,
);

/// A colour component with a decimal point, as in `0.200`, `0.2` or `-0.100`. A minus zero is not read.
final _decimal = RegExp(r'^(?!-0\.0+$)-?\d\.\d{1,3}$');

/// An alpha, from `0.000` to `1.000`. No other number of digits was observed.
final _alpha = RegExp(r'^(0\.\d{3}|1\.000)$');

/// A colour component as a whole number, or as one in hexadecimal, of which only the first can be past 255.
final _whole = RegExp(r'^(0|[1-9]\d{0,2}|0x[0-9A-F]{2})$');

/// The number that a colour stores for [value], a component of its `Contents.json`, or null for a form that is not read
/// (section 10, "The colour payload").
double? _component(String name, Object? value) {
  if (value is! String) return null;
  if ((name == 'alpha' ? _alpha : _decimal).hasMatch(value)) {
    return Float32List.fromList([double.parse(value)]).single;
  }
  if (name == 'alpha' || !_whole.hasMatch(value)) return null;
  final number = int.parse(value);
  // One division, which is not rounded to float32. A multiplication by 1 / 255 gives other numbers.
  return number > 255 ? null : number / 255;
}

/// The forms that [_component] reads, for a message.
String _componentForms(String name) => name == 'alpha'
    ? '"0.000" to "1.000", with three digits after the point'
    : 'a number such as "0.200", with one to three digits after the point, '
          '"0" to "255", and "0x00" to "0xFF"';

/// A file name that can lead out of its set folder, on Windows or elsewhere. No such name is ever looked up.
final _outside = RegExp(r'[/\\:]|^\.\.?$');

/// The one list of icon sizes that is read (section 1), that of Flutter's template, in its order: the idiom, the size and
/// the scale of each image, and the side in pixels that they make.
const _iconSizes = [
  ('iphone', '20x20', '2x', 40),
  ('iphone', '20x20', '3x', 60),
  ('iphone', '29x29', '1x', 29),
  ('iphone', '29x29', '2x', 58),
  ('iphone', '29x29', '3x', 87),
  ('iphone', '40x40', '2x', 80),
  ('iphone', '40x40', '3x', 120),
  ('iphone', '60x60', '2x', 120),
  ('iphone', '60x60', '3x', 180),
  ('ipad', '20x20', '1x', 20),
  ('ipad', '20x20', '2x', 40),
  ('ipad', '29x29', '1x', 29),
  ('ipad', '29x29', '2x', 58),
  ('ipad', '40x40', '1x', 40),
  ('ipad', '40x40', '2x', 80),
  ('ipad', '76x76', '1x', 76),
  ('ipad', '76x76', '2x', 152),
  ('ipad', '83.5x83.5', '2x', 167),
  ('ios-marketing', '1024x1024', '1x', 1024),
];

/// The side at which `actool` only warns of the single-size icon of a set that was not asked for (section 2).
const _warnedIconSide = 512;

/// The values that the closed list has for keys that are in more than one kind of set.
const _universal = {
  'idiom': {'universal'},
};

/// Reads a catalog's folder against the closed list (section 1), and goes on after what it finds, so that every probable
/// mistake is found.
class _CatalogReader {
  _CatalogReader(this.appIcon);

  final String? appIcon;

  /// The sets, without those that a mistake was found in. They are complete only when nothing was found.
  final sets = <CatalogSet>[];
  final outOfScope = <String>[];
  final mistakes = <String>[];
  final warnings = <String>[];
  final notes = <String>[];

  /// What is wrong with each set's `Contents.json` that is cut off or has 0 bytes.
  final incomplete = <String>[];

  /// What `actool` refuses of the app icon set asked for: that it is not there, or the size of its icon, which is in [sets]
  /// all the same.
  ({String problem, String fix})? iconMistake;

  /// The names of the app icon sets that were not asked for.
  final _otherIcons = <String>[];

  /// How many set folders there are.
  var _setFolders = 0;

  /// The devices have to be the iPhone, the iPad or both (section 1). The deployment target's limit is in [checkLimits].
  void checkDevices(Set<String> devices) {
    if (devices.isNotEmpty && const {'iphone', 'ipad'}.containsAll(devices)) {
      return;
    }
    final shown = devices.map(_shown).toList()..sort();
    _refuse(
      'the target devices',
      '${shown.isEmpty ? 'none' : shown.join(', ')}, and only "iphone", '
          '"ipad" and both were observed',
    );
  }

  void readCatalog(Directory catalog) {
    final folder = catalog.absolute.uri.normalizePath().pathSegments.lastWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
    if (!folder.endsWith('.xcassets')) {
      _refuse(_shown(folder), 'the folder is not named .xcassets');
    }
    _readFolder(catalog, '');
    if (appIcon case final name? when !hasAppIconSet(catalog, name)) {
      iconMistake = (
        problem: 'the catalog has no app icon set named ${_shown(name)}',
        fix:
            'add $name.appiconset to the catalog, or name the app icon set '
            'that it has in ASSETCATALOG_COMPILER_APPICON_NAME',
      );
    }
    _leaveOutIcons();
  }

  /// Reads [folder], which is the catalog's folder, or a group folder, whose path in the catalog is [group] with a slash at
  /// its end. The sets in a group folder are stored as if they lay in the catalog's folder (section 1).
  void _readFolder(Directory folder, String group) {
    final isGroup = group.isNotEmpty;
    final entries = _entriesOf(folder);
    if (entries[_contentsName] case final File file) {
      entries.remove(_contentsName);
      final place = _shown('$group$_contentsName');
      final json = _readJson(file, place, isSet: false);
      if (json != null) _object(place, json, const {});
      if (isGroup && json is Map && !json.containsKey('info')) {
        _refuse(place, 'a group folder\'s Contents.json without an "info"');
      }
    }
    if (!isGroup && entries[_finderFile] is File) entries.remove(_finderFile);
    for (final MapEntry(key: name, value: entry) in entries.entries) {
      final path = '$group$name';
      final match = _setFolder.firstMatch(name);
      if (entry is! Directory) {
        if (isGroup && entry is File && name.endsWith('.txt')) continue;
        _refuseEntry(path, entry);
      } else if (match != null) {
        if (isGroup && match[2] == 'appiconset') {
          _refuse(
            _shown(path),
            'an app icon set was not observed in a group folder',
          );
        }
        _readSet(entry, path, name: match[1]!, type: match[2]!);
      } else if (_isGroup(name)) {
        _readFolder(entry, '$path/');
      } else {
        _refuse(
          _shown(path),
          'only an .appiconset, an .imageset and a .colorset folder, and a '
          'group folder without a point in its name, are on the closed list',
        );
      }
    }
  }

  /// Leaves out the app icon sets that were not asked for (section 2). In a package's catalog one was observed alone only. No
  /// writer sees them, so their names are checked here.
  void _leaveOutIcons() {
    for (final name in _otherIcons) {
      final shown = _shown('$name.appiconset');
      if (nameProblem(name) case final problem?) {
        _refuse(shown, 'its name $problem');
      } else if (sets.any((set) => set is ColourSet && set.name == name)) {
        _refuse(shown, 'a colour set has this name too');
      } else if (appIcon == null && _setFolders > 1) {
        _refuse(
          shown,
          'an app icon set in a catalog that is not the app\'s, where it was '
          'observed alone only',
        );
      } else {
        notes.add(
          '$shown is left out: ${appIcon == null ? 'the catalog is not the app\'s' : 'the app icon is ${_shown(appIcon)}'}',
        );
      }
    }
  }

  /// Puts the catalog out of scope for [entry], which is at [path] in it and which nothing names.
  void _refuseEntry(String path, FileSystemEntity entry) =>
      _refuse(_shown(path), switch (entry) {
        Link() => 'it is a symbolic link',
        Directory() => 'it is a folder in a set folder',
        _ => 'no Contents.json names this file',
      });

  /// Reads the set folder [folder], which is at [path] in the catalog.
  void _readSet(
    Directory folder,
    String path, {
    required String name,
    required String type,
  }) {
    final entries = _entriesOf(folder);
    final contents = entries.remove(_contentsName);
    if (entries['README.md'] is File) entries.remove('README.md');
    _setFolders++;
    if (type == 'appiconset' && name != appIcon) _otherIcons.add(name);
    if (contents is! File) {
      contents == null
          ? _refuse(_shown(path), 'the folder has no Contents.json')
          : _refuseEntry('$path/$_contentsName', contents);
      return;
    }
    final place = _shown('$path/$_contentsName');
    final json = _readJson(contents, place, isSet: true);
    if (json == null) return;
    if (type == 'colorset') {
      _readColour(name, place, json);
    } else {
      _readImages(
        name,
        path,
        place,
        json,
        entries,
        isIcon: type == 'appiconset',
      );
    }
    entries.forEach((file, entry) {
      if (type == 'imageset' && entry is File) {
        // actool warns about a .png, and not about the others (section 1).
        if (file == _finderFile || file.endsWith('.PNG')) return;
        if (file.endsWith('.png')) {
          warnings.add(
            '${_shown('$path/$file')} is left out: no Contents.json names it',
          );
          return;
        }
      }
      _refuseEntry('$path/$file', entry);
    });
  }

  /// Reads the image files that [json], the `Contents.json` of the set folder [path], names, and takes them out of
  /// [entries], which is what the folder holds.
  void _readImages(
    String name,
    String path,
    String place,
    Object? json,
    Map<String, FileSystemEntity> entries, {
    required bool isIcon,
  }) {
    final listed = _object(place, json, const {'images': null})?['images'];
    final images = listed is List<Object?> ? listed : const <Object?>[];
    if (images.isEmpty) {
      _refuse(place, '"images" is not a list of at least one image');
    }
    final isPerSize = isIcon && images.length > 1;
    if (isPerSize && name == appIcon) {
      _refuse(
        place,
        'it has ${images.length} images, and only an app icon set of one image '
        'for every size is compiled yet',
      );
    } else if (isPerSize && images.length != _iconSizes.length) {
      _refuse(
        place,
        'it has ${images.length} images, and the one list of icon sizes that '
        'is read, that of Flutter\'s template, has ${_iconSizes.length}',
      );
    }
    final mistakesBefore = mistakes.length;
    // The first slot that names each file, the file of each scale, that of the one icon, and those of a list of sizes.
    final slots = <String, String>{};
    final scales = <String, String?>{};
    String? iconFile;
    final sized = <({String at, String file, int side})>[];
    for (final (i, image) in images.indexed) {
      final at = '$place, image ${i + 1}';
      final refusedBefore = outOfScope.length;
      final iconSize = isPerSize ? _iconSizes.elementAtOrNull(i) : null;
      final slot = _object(
        at,
        image,
        switch (iconSize) {
          (final idiom, final size, final scale, _) => {
            'idiom': {idiom},
            'size': {size},
            'scale': {scale},
            'filename': null,
          },
          _ when isIcon => const {
            ..._universal,
            'platform': {'ios'},
            'size': {'1024x1024'},
          },
          _ => const {
            ..._universal,
            'scale': {'1x', '2x', '3x'},
          },
        },
        optional: 'filename',
        info: false,
      );
      if (slot == null) continue;
      var file = slot['filename'];
      if (file is! String) {
        if (slot.containsKey('filename')) {
          _refuse(at, '"filename" is ${_shown(file)}, which is no text');
        }
        file = null;
      } else {
        slots.putIfAbsent(file, () => at);
      }
      // An image of another kind, such as a dark one or an icon for one size, is not held against these.
      if (outOfScope.length > refusedBefore) continue;
      if (isIcon) {
        if (!isPerSize) iconFile = file as String?;
        if ((iconSize, file) case ((_, _, _, final side), final String file)) {
          sized.add((at: at, file: file, side: side));
        }
        continue;
      }
      final scale = slot['scale']! as String;
      final other = scales[scale];
      if (file is String && other != null) {
        mistakes.add(
          '$at: the file ${_shown(file)} is for the scale $scale, and so is '
          '${_shown(other)}',
        );
      } else if (scales.containsKey(scale)) {
        final only = other ?? file;
        const twice = 'another image has the scale';
        only == null
            ? _refuse(at, '$twice $scale too')
            : mistakes.add(
                '$at: $twice $scale too, and only one of the two names a file, '
                '${_shown(only)}',
              );
      }
      scales[scale] = other ?? file as String?;
    }

    // `.PNG` was not observed in a list of icon sizes.
    bool isPng(String file) =>
        file.endsWith('.png') || !isPerSize && file.endsWith('.PNG');
    final named = {
      for (final MapEntry(key: file, value: at) in slots.entries)
        if (_isFileName(at, file)) file: at,
    };
    final isThere = named.keys.any(entries.containsKey);
    final read = <String, CatalogImage?>{};
    final otherCase = <String>{};
    named.forEach((file, at) {
      if (!isPng(file)) {
        _refuse(at, 'the file name ${_shown(file)} does not end in .png');
      }
      if (entries[file] case final entry?) {
        // Anything but a file is refused with what else is in the folder.
        if (entry is File && isPng(file)) {
          read[file] = _readImage('$path/$file', file, entry);
        }
        return;
      }
      // actool compares the names letter for letter too (section 1).
      final others = [
        for (final name in entries.keys)
          if (name.toLowerCase() == file.toLowerCase()) name,
      ];
      final hint = others.isEmpty
          ? ''
          : ', which has ${others.map(_shown).join(' and ')}: upper and lower '
                'case have to be the same';
      final missing =
          '$at: the file ${_shown(file)} is not in the set folder$hint';
      // With another image there, such a slot counts as an empty one. A PNG that only differs in case is then one that
      // nothing names.
      final isEmptySlot = isThere && !isIcon;
      isEmptySlot
          ? warnings.add('$missing. This image is left out')
          : mistakes.add(missing);
      otherCase.addAll(
        others.where((name) => !isEmptySlot || name.endsWith('.png')),
      );
    });
    entries.removeWhere(
      (name, entry) =>
          entry is File &&
          (slots.containsKey(name) || otherCase.contains(name)),
    );
    if (isIcon && name == appIcon && slots.isEmpty) {
      warnings.add(
        '${_shown(path)} names no image, so the app will have no icon',
      );
    }
    final icon = isIcon ? read[iconFile] : null;
    if (icon != null) _checkIconSize(path, icon, isAsked: name == appIcon);
    for (final (:at, :file, :side) in sized) {
      if (read[file]?.image case PngImage(:final width, :final height)
          when width != side || height != side) {
        _refuse(
          at,
          'the file ${_shown(file)} has $width x $height pixels, and this image '
          'needs $side x $side',
        );
      }
    }
    // The limits are checked for the sets without a mistake (CatalogOutOfScope.reason).
    if (mistakes.length > mistakesBefore) return;
    if (isIcon && name != appIcon) return;
    sets.add(
      isIcon
          ? AppIconSet(name, icon)
          : ImageSet(name, {
              for (final (i, scale) in const ['1x', '2x', '3x'].indexed)
                i + 1: ?read[scales[scale]],
            }),
    );
  }

  /// Checks that [icon], the one of the set folder [path], has the size that a single-size icon needs. In the set asked for,
  /// `actool` was seen to stop at three other sizes, all square, and the compiler stops at every square one (section 1). In
  /// another set it was seen to warn at one of them (section 2).
  void _checkIconSize(String path, CatalogImage icon, {required bool isAsked}) {
    final PngImage(:width, :height) = icon.image;
    if (width == carIconSide && height == carIconSide) return;
    const size = '$carIconSide x $carIconSide';
    final problem =
        '${_shown('$path/${icon.fileName}')} has $width x $height pixels, and a '
        'single-size app icon has $size';
    if (isAsked && width == height) {
      iconMistake = (
        problem: problem,
        fix: 'put an icon of $size pixels in its place',
      );
    } else if (!isAsked &&
        width == _warnedIconSide &&
        height == _warnedIconSide) {
      warnings.add('$problem. This icon is not used');
    } else {
      mistakes.add(problem);
    }
  }

  /// Whether [file], which the slot [at] names, is a name to look up in the set's folder.
  bool _isFileName(String at, String file) {
    final shown = 'the file name ${_shown(file)}';
    if (_outside.hasMatch(file)) {
      _refuse(at, '$shown points outside the set folder');
      return false;
    }
    if (nameProblem(file) case final problem?) {
      _refuse(at, '$shown $problem');
      return false;
    }
    return true;
  }

  /// The image in [entry], the file [name] at [path] in the catalog, or null when it cannot be read.
  CatalogImage? _readImage(String path, String name, File entry) {
    if (name.endsWith('.PNG')) {
      warnings.add(
        '${_shown(path)} ends in .PNG, and actool warns that this is no valid '
        'suffix: rename it to .png',
      );
    }
    try {
      return (fileName: name, image: decodePng(entry.readAsBytesSync()));
    } on FormatException catch (e) {
      mistakes.add('${_shown(path)} is not a sound PNG: ${e.message}');
      return null;
    } on PngOutOfScopeException catch (e) {
      return _refuse(_shown(path), e.reason);
    }
  }

  void _readColour(String name, String place, Object? json) {
    final colours = _object(place, json, const {'colors': null})?['colors'];
    if (colours is! List || colours.length != 1) {
      _refuse(place, '"colors" is not a list of one colour');
      return;
    }
    final colour = _object(place, colours.single, const {
      ..._universal,
      'color': null,
    }, info: false)?['color'];
    final components = _object('$place, "color"', colour, const {
      'color-space': {'srgb'},
      'components': null,
    }, info: false)?['components'];
    const names = {'red': null, 'green': null, 'blue': null, 'alpha': null};
    final values = _object(
      '$place, "components"',
      components,
      names,
      info: false,
    );
    if (values == null) return;
    final numbers = [
      for (final name in names.keys)
        _component(name, values[name]) ??
            _refuse(
              place,
              'the component "$name" is ${_shown(values[name])}, and the forms '
              'that are read are ${_componentForms(name)}',
            ),
    ];
    if (numbers case [
      final double red,
      final double green,
      final double blue,
      final double alpha,
    ]) {
      sets.add(
        ColourSet(name, red: red, green: green, blue: blue, alpha: alpha),
      );
    }
  }

  /// Puts the catalog out of scope for [problem] at [place].
  Null _refuse(String place, String problem) {
    outOfScope.add('$place: $problem');
  }

  /// [json] as an object, or null when it is none. Each of its keys has to be one of [listed], with one of the values
  /// there (null there: the caller looks at the value), and each of those has to be there, but for [optional]. With [info]
  /// it can also have an `info`, which has an author and the version 1.
  Map<String, Object?>? _object(
    String place,
    Object? json,
    Map<String, Set<Object>?> listed, {
    String? optional,
    bool info = true,
  }) {
    if (json is! Map<String, Object?>) {
      _refuse(place, '${_shown(json)} is where an object should be');
      return null;
    }
    for (final MapEntry(:key, :value) in json.entries) {
      if (key == optional || info && key == 'info') continue;
      if (!listed.containsKey(key)) {
        _refuse(place, 'the key ${_shown(key)} is not on the closed list');
      } else if (listed[key] case final values?
          when !values.any((v) => _shown(v) == _shown(value))) {
        _refuse(
          place,
          '${_shown(key)} is ${_shown(value)}, and the closed list has only '
          '${values.map(_shown).join(', ')}',
        );
      }
    }
    for (final key in listed.keys) {
      if (!json.containsKey(key)) _refuse(place, 'the key "$key" is missing');
    }
    if (info && json.containsKey('info')) {
      final read = _object('$place, "info"', json['info'], const {
        'author': null,
        'version': {1},
      }, info: false);
      if (read case {'author': final author} when author is! String) {
        _refuse(place, '"author" is ${_shown(author)}, which is no text');
      }
    }
    return json;
  }

  /// What the JSON file [file] holds, or null when it cannot be read. What is refused here can still be read further, for
  /// the mistakes in it. `actool` was seen to stop at broken JSON for a set only, and only at a file that is cut off or that
  /// has 0 bytes.
  Object? _readJson(File file, String place, {required bool isSet}) {
    final bytes = file.readAsBytesSync();
    if (isSet && bytes.isEmpty) {
      incomplete.add('$place is empty');
      return null;
    }
    // Dart's decoder drops the byte order mark of UTF-8, and its parser all but the last of a key's values. Neither is
    // passed over here.
    if (bytes
        case [0xEF, 0xBB, 0xBF, ...] ||
            [0xFE, 0xFF, ...] ||
            [0xFF, 0xFE, ...]) {
      _refuse(place, 'it starts with a byte order mark');
      if (bytes[0] != 0xEF) return null; // UTF-16
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      return _refuse(place, 'it is not UTF-8');
    }
    var keys = 0;
    var kept = 0;
    final Object? json;
    try {
      json = jsonDecode(
        text,
        reviver: (key, value) {
          if (key is String) keys++;
          if (value is Map) kept += value.length;
          return value;
        },
      );
    } on FormatException catch (e) {
      // The parser stops at the end of a text that is cut off, and before it at any other error.
      final offset = e.offset ?? 0;
      if (isSet && offset == text.length && text.trim().isNotEmpty) {
        incomplete.add('$place ends before its JSON is complete');
        return null;
      }
      final line = '\n'.allMatches(text.substring(0, offset)).length + 1;
      final problem = '$place is not JSON: ${e.message}, line $line';
      (isSet ? mistakes : outOfScope).add(problem);
      return null;
    }
    if (json == null) _refuse(place, 'null is where an object should be');
    if (keys != kept) _refuse(place, 'an object has the same key twice');
    return json;
  }
}

/// What is between the names of a path. Windows takes both, and lists a folder whose path ends in a slash with that slash
/// before each name. Elsewhere a backslash is a part of the name.
final _separator = RegExp(Platform.isWindows ? r'[/\\]' : '/');

/// What is in [folder], by name, in the order of the names. Every file is looked up here and never asked of the system,
/// which on Windows would find it by a name in another case too.
Map<String, FileSystemEntity> _entriesOf(Directory folder) {
  final entries = folder.listSync(followLinks: false)
    ..sort((a, b) => a.path.compareTo(b.path));
  return {
    for (final entry in entries) entry.path.split(_separator).last: entry,
  };
}

/// Whether a folder of this [name] that is no set folder is a group folder.
bool _isGroup(String name) => !name.contains('.');

/// Whether [catalog] has the app icon set [name], which can also be in a group folder. Upper and lower case count on every
/// system.
bool hasAppIconSet(Directory catalog, String name) =>
    _entriesOf(catalog).entries.any(
      (entry) =>
          entry.key == '$name.appiconset' ||
          entry.value is Directory &&
              _isGroup(entry.key) &&
              hasAppIconSet(entry.value as Directory, name),
    );

/// [value] of a JSON file for a message: a text in quotes, with its control characters written out, and a list or an object
/// without what it holds.
String _shown(Object? value) => switch (value) {
  String() => jsonEncode(value),
  List() => 'a list',
  Map() => 'an object',
  _ => '$value',
};
