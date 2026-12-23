// The catalog compiler (ADR-0018, work order step 5): reads a `.xcassets` folder, checks it against the closed list of
// docs/formats/assets-car.md, section 1, and makes the files of its section 2.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets_car_writer.dart';
import 'plist.dart';
import 'png.dart';

/// What [compileCatalog] answers.
sealed class CatalogResult {
  CatalogResult(this.warnings);

  /// What the user should know, whatever the answer is.
  final List<String> warnings;
}

/// The catalog is in scope, and these are its files.
final class CompiledCatalog extends CatalogResult {
  CompiledCatalog({
    required this.assetsCar,
    required this.iconPngs,
    required this.partialInfoPlist,
    required List<String> warnings,
  }) : super(warnings);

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
  }) : super(warnings);

  /// Why, naming the set, the file or the setting, where it is about one. It is one of [probableMistakes] only when nothing
  /// else was found. The limits of the sets with a mistake are then not checked, so the catalog can still be out of scope
  /// once the mistakes are gone.
  final String reason;

  /// Everything found that the user probably has to fix, whichever way the catalog is compiled: worth saying before the
  /// cloud job is used.
  final List<String> probableMistakes;
}

/// The catalog is one that `actool` was observed to refuse too: the app's, without the app icon set asked for.
final class CatalogMistake extends CatalogResult {
  CatalogMistake({required this.problem, required List<String> warnings})
    : super(warnings);

  final String problem;
}

/// Compiles the asset catalog in the folder [catalog] for the given settings, or says why it does not. [devices] holds
/// `iphone`, `ipad` or both. [developmentRegion] is the project's, or null when none is given: it changes nothing in the
/// files, and any other than `en` is out of scope. [appIcon] is the name of the app's icon set, or null for a package's
/// catalog, which has none. The tool strings in the `Assets.car` name winCode and [version].
///
/// For the same settings the answer depends on the folder's name and on the names and the bytes in it: not on the order in
/// which the system lists them, nor on whether it tells upper from lower case. Nothing outside the folder is read. A [FileSystemException] is a
/// folder or file that cannot be read, and an [ArgumentError] a [version] that is not printable ASCII that fits, which is
/// checked when there is an `Assets.car` to write.
CatalogResult compileCatalog(
  Directory catalog, {
  required String deploymentTarget,
  required Set<String> devices,
  required String? developmentRegion,
  required String? appIcon,
  required String version,
}) {
  final reader = _CatalogReader(appIcon)
    ..checkSettings(devices, developmentRegion)
    ..readCatalog(catalog);
  final _CatalogReader(:sets, :outOfScope, :mistakes, :warnings, :missingIcon) =
      reader;
  final ipad = devices.contains('ipad');
  if (outOfScope.isEmpty) {
    try {
      checkLimits(sets, deploymentTarget: deploymentTarget, ipad: ipad);
    } on CatalogOutOfScopeException catch (e) {
      outOfScope.add(e.reason);
    }
  }
  if (outOfScope.isNotEmpty || mistakes.isNotEmpty) {
    return CatalogOutOfScope(
      reason: [...outOfScope, ...mistakes].first,
      probableMistakes: [...mistakes, ?missingIcon],
      warnings: warnings,
    );
  }
  if (missingIcon != null) {
    return CatalogMistake(problem: missingIcon, warnings: warnings);
  }
  final icon = sets.whereType<AppIconSet>().firstOrNull?.icon?.image;
  return CompiledCatalog(
    assetsCar: sets.every(isEmptySet)
        ? null
        : writeAssetsCar(
            sets,
            deploymentTarget: deploymentTarget,
            ipad: ipad,
            version: version,
          ),
    iconPngs: {
      if (icon != null)
        for (final (suffix, side) in _looseIcons)
          '$appIcon$suffix.png': encodePng(downscalePng(icon, side, side)),
    },
    partialInfoPlist: utf8.encode(
      writePlist(icon == null ? _noKeys : _iconKeys(appIcon!, ipad: ipad)),
    ),
    warnings: warnings,
  );
}

/// The loose icon PNGs (section 2), which are written whatever the devices are: what follows the icon's name, and the side
/// in pixels.
const _looseIcons = [('60x60@2x', 120), ('76x76@2x~ipad', 152)];

const PlistMap _noKeys = {};

/// The partial `Info.plist` of an app icon (section 2). Without the iPad only one key goes: the iPad's icon name.
PlistMap _iconKeys(String name, {required bool ipad}) => {
  'CFBundleIcons': {
    'CFBundlePrimaryIcon': {
      'CFBundleIconFiles': ['${name}60x60'],
      'CFBundleIconName': name,
    },
  },
  'CFBundleIcons~ipad': {
    'CFBundlePrimaryIcon': {
      'CFBundleIconFiles': ['${name}60x60', '${name}76x76'],
      if (ipad) 'CFBundleIconName': name,
    },
  },
};

const _contentsName = 'Contents.json';

/// The set folders of the closed list: a name and one of three suffixes.
final _setFolder = RegExp(
  r'^(.*)\.(appiconset|imageset|colorset)$',
  dotAll: true,
);

/// The one form of a colour component that is read: `0.200`.
final _component = RegExp(r'^\d\.\d{3}$');

/// A file name that can lead out of its set folder, on Windows or elsewhere. No such name is ever looked up.
final _outside = RegExp(r'[/\\:]|^\.\.?$');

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

  /// That the app icon set asked for is not there, if so.
  String? missingIcon;

  /// The limits of the settings (section 1), but for the deployment target's, which [checkLimits] has.
  void checkSettings(Set<String> devices, String? developmentRegion) {
    if (!devices.contains('iphone') ||
        !const {'iphone', 'ipad'}.containsAll(devices)) {
      final shown = devices.map(_shown).toList()..sort();
      _refuse(
        'the target devices',
        '${shown.isEmpty ? 'none' : shown.join(', ')}, and only "iphone" and '
            '"ipad", or "iphone" alone, were observed',
      );
    }
    if (developmentRegion != null && developmentRegion != 'en') {
      _refuse(
        'the development region',
        '${_shown(developmentRegion)}, and only "en", or none, was observed',
      );
    }
    if (appIcon != null && appIcon != appIconSetName) {
      _refuse(
        'the app icon name',
        '${_shown(appIcon)}, and only "$appIconSetName" was observed',
      );
    }
  }

  void readCatalog(Directory catalog) {
    final folder = catalog.absolute.uri.normalizePath().pathSegments.lastWhere(
      (segment) => segment.isNotEmpty,
      orElse: () => '',
    );
    if (!folder.endsWith('.xcassets')) {
      _refuse(_shown(folder), 'the folder is not named .xcassets');
    }
    final entries = _entriesOf(catalog);
    if (entries[_contentsName] case final File file) {
      entries.remove(_contentsName);
      final json = _readJson(file, _shown(_contentsName));
      if (json != null) _object(_shown(_contentsName), json, const {});
    }
    if (appIcon != null && !entries.containsKey('$appIcon.appiconset')) {
      missingIcon = 'the catalog has no app icon set named ${_shown(appIcon)}';
    }
    for (final MapEntry(key: name, value: entry) in entries.entries) {
      final match = _setFolder.firstMatch(name);
      if (entry is! Directory) {
        _refuseEntry(name, entry);
      } else if (match == null) {
        _refuse(
          _shown(name),
          'only an .appiconset, an .imageset and a .colorset folder are on the '
          'closed list',
        );
      } else {
        _readSet(entry, name: match[1]!, type: match[2]!);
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

  void _readSet(
    Directory folder, {
    required String name,
    required String type,
  }) {
    final path = '$name.$type';
    final entries = _entriesOf(folder);
    final contents = entries.remove(_contentsName);
    if (entries['README.md'] is File) entries.remove('README.md');
    if (type == 'appiconset' && appIcon == null) {
      _refuse(
        _shown(path),
        'an app icon set in a catalog that is not the app\'s',
      );
    }
    if (contents is! File) {
      contents == null
          ? _refuse(_shown(path), 'the folder has no Contents.json')
          : _refuseEntry('$path/$_contentsName', contents);
      return;
    }
    final place = _shown('$path/$_contentsName');
    final json = _readJson(contents, place);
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
    entries.forEach((file, entry) => _refuseEntry('$path/$file', entry));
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
    if (isIcon && images.length > 1) {
      _refuse(
        place,
        'it has ${images.length} images, and only an app icon set of one image '
        'for every size is compiled yet',
      );
    }
    final mistakesBefore = mistakes.length;
    final files = <String>{};
    final onDisk = <String>{};
    final scales = <String>{};
    final read = <String?, CatalogImage>{};
    for (final (i, image) in images.indexed) {
      final at = '$place, image ${i + 1}';
      final slot = _object(
        at,
        image,
        isIcon
            ? const {
                ..._universal,
                'platform': {'ios'},
                'size': {'1024x1024'},
              }
            : const {
                ..._universal,
                'scale': {'1x', '2x', '3x'},
              },
        optional: 'filename',
        info: false,
      );
      if (slot == null) continue;
      final scale = slot['scale'];
      if (scale is String && !scales.add(scale)) {
        _refuse(at, 'another image has the scale $scale too');
      }
      if (!slot.containsKey('filename')) continue;
      final file = slot['filename'];
      if (file is! String) {
        _refuse(at, '"filename" is ${_shown(file)}, which is no text');
      } else if (!files.add(file)) {
        _refuse(at, 'another image has the file ${_shown(file)} too');
      } else if (_readImage(at, path, file, entries, onDisk)
          case final image?) {
        read[scale is String ? scale : null] = image;
      }
    }
    onDisk.forEach(entries.remove);
    if (isIcon && name == appIcon && files.isEmpty) {
      warnings.add(
        '${_shown(path)} names no image, so the app will have no icon',
      );
    }
    // Without the image of a mistake the set could look empty, and be refused for that.
    if (mistakes.length > mistakesBefore) return;
    sets.add(
      isIcon
          ? AppIconSet(name, read.values.firstOrNull)
          : ImageSet(name, {
              for (final (i, scale) in const ['1x', '2x', '3x'].indexed)
                i + 1: ?read[scale],
            }),
    );
  }

  /// The image in [file], which the slot [at] of the set folder [path] names, or null when it cannot be read. The files of
  /// [entries] that the slot stands for are added to [onDisk].
  CatalogImage? _readImage(
    String at,
    String path,
    String file,
    Map<String, FileSystemEntity> entries,
    Set<String> onDisk,
  ) {
    final shown = 'the file name ${_shown(file)}';
    if (_outside.hasMatch(file)) {
      return _refuse(at, '$shown points outside the set folder');
    }
    if (nameProblem(file) case final problem?) {
      return _refuse(at, '$shown $problem');
    }
    final isPng = file.endsWith('.png');
    if (!isPng) _refuse(at, '$shown does not end in .png');
    final entry = entries[file];
    if (entry == null) {
      final others = [
        for (final name in entries.keys)
          if (name.toLowerCase() == file.toLowerCase()) name,
      ];
      onDisk.addAll(others);
      final hint = others.isEmpty
          ? ''
          : ', which has ${others.map(_shown).join(' and ')}: upper and lower '
                'case have to be the same';
      mistakes.add(
        '$at: the file ${_shown(file)} is not in the set folder$hint',
      );
      return null;
    }
    if (entry is! File) return null; // refused with what else is in the folder
    onDisk.add(file);
    if (!isPng) return null;
    try {
      return (fileName: file, image: decodePng(entry.readAsBytesSync()));
    } on FormatException catch (e) {
      mistakes.add('${_shown('$path/$file')} is not a sound PNG: ${e.message}');
      return null;
    } on PngOutOfScopeException catch (e) {
      return _refuse(_shown('$path/$file'), e.reason);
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
        switch (values[name]) {
          final String text when _component.hasMatch(text) => double.parse(
            text,
          ),
          final value => _refuse(
            place,
            'the component "$name" is ${_shown(value)}, and the form that is '
            'read is one digit, a point and three digits, as in "0.200"',
          ),
        },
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
  /// it also has the one `info` of the closed list.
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
    for (final key in [...listed.keys, if (info) 'info']) {
      if (!json.containsKey(key)) _refuse(place, 'the key "$key" is missing');
    }
    if (info && json.containsKey('info')) {
      _object('$place, "info"', json['info'], const {
        'author': {'xcode'},
        'version': {1},
      }, info: false);
    }
    return json;
  }

  /// What the JSON file [file] holds, or null when it cannot be read. What is refused here can still be read further, for
  /// the mistakes in it.
  Object? _readJson(File file, String place) {
    final bytes = file.readAsBytesSync();
    // Dart's decoder drops the byte order mark of UTF-8, and its parser all but the last of a key's values. Neither is
    // passed over here.
    if (bytes
        case [0xEF, 0xBB, 0xBF, ...] ||
            [0xFE, 0xFF, ...] ||
            [0xFF, 0xFE, ...]) {
      _refuse(place, 'it starts with a byte order mark');
      if (bytes[0] != 0xEF) return null; // UTF-16
    }
    var keys = 0;
    var kept = 0;
    final Object? json;
    try {
      json = jsonDecode(
        utf8.decode(bytes),
        reviver: (key, value) {
          if (key is String) keys++;
          if (value is Map) kept += value.length;
          return value;
        },
      );
    } on FormatException catch (e) {
      final line = switch (e) {
        FormatException(:final String source, :final offset?) =>
          ', line ${'\n'.allMatches(source.substring(0, offset)).length + 1}',
        _ => '',
      };
      mistakes.add('$place is not JSON: ${e.message}$line');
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

/// [value] of a JSON file for a message: a text in quotes, with its control characters written out, and a list or an object
/// without what it holds.
String _shown(Object? value) => switch (value) {
  String() => jsonEncode(value),
  List() => 'a list',
  Map() => 'an object',
  _ => '$value',
};
