import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'assemble_app.dart';
import 'asset_inputs.dart' show AssetInputsException;
import 'asset_resources.dart';
import 'assets_car_format.dart' show CarIdiom, CarKind;
import 'assets_car_reader.dart';
import 'build_settings.dart';
import 'code_signature.dart';
import 'macho_inspect.dart';
import 'path_leak.dart';
import 'plist.dart';
import 'signature_check.dart' show plistEquals;
import 'store_lists.dart';
import 'zip.dart';

/// What a store rule found. [skip] is a check that did not run, with the reason: it never counts as a pass.
enum StoreStatus { pass, warn, fail, skip }

/// One observation of one rule of `wincode doctor --store`.
class StoreFinding {
  const StoreFinding(this.rule, this.status, this.message);

  /// The rule's name, such as `sdk`.
  final String rule;
  final StoreStatus status;

  /// Says what was found, and where. It holds file names, keys and numbers, and never the text of a purpose string or
  /// of a path in a binary.
  final String message;

  @override
  String toString() => '${status.name.toUpperCase()} $rule: $message';
}

/// What the app's project says, for the rules that compare the build with it. Each part is null when it is not known,
/// and the rule that needs it then skips.
class StoreProject {
  const StoreProject({this.infoPlist, this.privacyManifest, this.declarations});

  /// The project's own `Info.plist`, before the build settings are put in.
  final PlistMap? infoPlist;

  /// The bytes of the `PrivacyInfo.xcprivacy` that the project's Resources phase lists, or null when it lists none.
  final Uint8List? privacyManifest;

  /// What the project declares to iOS, for the declarations rule.
  final ProjectDeclarations? declarations;
}

/// What an app declares to iOS, as its project says it (ADR-0017, section 2, "The declarations"): the four checks of
/// `tools/ipa-declarations`, with the project in place of an Xcode-built copy.
class ProjectDeclarations {
  const ProjectDeclarations({
    this.urlTypes = const [],
    this.queriedSchemes = const [],
    this.entitlements = const {},
  });

  /// `CFBundleURLTypes` of the project's `Info.plist`, with the build settings put in; empty when it has none.
  final List<Object?> urlTypes;

  /// `LSApplicationQueriesSchemes`, the same way.
  final List<Object?> queriedSchemes;

  /// The file that `CODE_SIGN_ENTITLEMENTS` names, the same way; empty when the configuration names none.
  final PlistMap entitlements;
}

/// The project's declarations: from [infoPlist], the project's `Info.plist` as it is, and [entitlements], the file that
/// `CODE_SIGN_ENTITLEMENTS` names as it is, with the build settings in [settings] put in as the pure lane puts them in
/// (`buildInfoPlist`, `buildEntitlements`). `$(AppIdentifierPrefix)` is [teamId] and a dot. A variable that no build
/// setting defines is a [FormatException], since its value in the build cannot be known.
ProjectDeclarations projectDeclarations({
  required PlistMap infoPlist,
  PlistMap entitlements = const {},
  required BuildSettings settings,
  required String teamId,
}) {
  List<Object?> list(String key) {
    final value = settings.expandValue(infoPlist[key], strict: true);
    return switch (value) {
      null => const [],
      final List<Object?> l => l,
      _ => throw FormatException("the project's $key is not an array"),
    };
  }

  return ProjectDeclarations(
    urlTypes: list('CFBundleURLTypes'),
    queriedSchemes: list('LSApplicationQueriesSchemes'),
    entitlements: settings.expandValue(
      entitlements,
      strict: true,
      extra: {
        'AppIdentifierPrefix': '$teamId.',
        'CFBundleIdentifier': ?settings['PRODUCT_BUNDLE_IDENTIFIER'],
      },
    ) as PlistMap,
  );
}

/// The rules of the zero-rejection table of `docs/PLAN.md` that can be checked from the IPA alone, and from the build
/// manifest and the project when they are given (ADR-0017, section 2). Each one answers for the IPA in [ipa], which an
/// Xcode-built copy of the app is not needed for.
///
/// - [manifest] is `build-manifest.json`, which describes the unsigned IPA: with it, every file must be listed, with its
///   producer, and a compiled catalog must be the cloud job's, or the catalog compiler's for the app's own. The compiler's
///   is read with winCode's reader (ADR-0018, section 2). What the cloud job made is checked in its own dump, not here.
/// - [catalogManifest] is `catalog-manifest.json`, the catalog compiler's own manifest, whose SHA-256 the build manifest
///   records for each file that the compiler made.
/// - [leakWords] are searched in every file beside the shapes of the path-leak check (`checkPathLeaks`).
/// - [requiredSdkMajor] is the iOS SDK that uploads need today (26, since April 28, 2026), and [nextSdkMajor] the one
///   that Apple says they need from April 2027: an app built with an older SDK than the second only gets a warning.
///
/// The result has at least one finding for each rule. The IPA is read, never changed.
List<StoreFinding> checkStore(
  ZipArchive ipa, {
  BuildManifest? manifest,
  Uint8List? catalogManifest,
  StoreProject? project,
  List<LeakWord> leakWords = const [],
  int requiredSdkMajor = 26,
  int nextSdkMajor = 27,
}) {
  final apps = {
    for (final n in ipa.names)
      if (RegExp(r'^Payload/[^/]+\.app/Info\.plist$').hasMatch(n))
        n.substring(0, n.length - 'Info.plist'.length),
  };
  if (apps.length != 1) {
    return [
      StoreFinding(
        'layout',
        StoreStatus.fail,
        apps.isEmpty
            ? 'the IPA holds no Payload/<name>.app with an Info.plist'
            : 'the IPA holds ${apps.length} apps in Payload/, and a store build has one',
      ),
    ];
  }
  final PlistMap info;
  try {
    info = parsePlistBytes(ipa.read('${apps.single}Info.plist')) as PlistMap;
  } on Object {
    return const [
      StoreFinding(
        'layout',
        StoreStatus.fail,
        "the app's Info.plist is not a property list that holds a dictionary",
      ),
    ];
  }
  final bundle = _Bundle(ipa, apps.single, info);
  final compiled = _readCompiled(bundle, manifest);
  return [
    ..._sdk(bundle, requiredSdkMajor, nextSdkMajor),
    ..._minimumOs(bundle),
    ..._appIcon(bundle, compiled),
    ..._privacyManifests(bundle, project),
    ..._requiredReasons(bundle),
    ..._purposeStrings(bundle, project),
    ..._deviceOnly(bundle),
    ..._signatures(bundle),
    ..._declarations(bundle, project),
    ..._launchScreen(bundle, compiled),
    const StoreFinding(
      'build-number',
      StoreStatus.skip,
      'a build number above the last upload is checked by wincode preflight, which asks App Store Connect',
    ),
    ..._encryption(bundle),
    ..._layout(bundle),
    ..._buildManifest(bundle, manifest, catalogManifest),
    ..._pathLeaks(bundle, leakWords),
  ];
}

/// The worst status among [findings], for one rule: a failure, else a warning, else a pass, and a skip only when nothing
/// else ran.
StoreStatus verdictOf(Iterable<StoreFinding> findings) {
  final all = findings.map((f) => f.status).toSet();
  for (final s in [StoreStatus.fail, StoreStatus.warn, StoreStatus.pass]) {
    if (all.contains(s)) return s;
  }
  return StoreStatus.skip;
}

StoreFinding _pass(String rule, String message) =>
    StoreFinding(rule, StoreStatus.pass, message);

StoreFinding _warn(String rule, String message) =>
    StoreFinding(rule, StoreStatus.warn, message);

StoreFinding _fail(String rule, String message) =>
    StoreFinding(rule, StoreStatus.fail, message);

StoreFinding _skip(String rule, String message) =>
    StoreFinding(rule, StoreStatus.skip, message);

// ---------------------------------------------------------------------------------------------------------------------

const _cpuArm64 = 0x0100000C;
const _platformIos = 2;

/// One architecture of a Mach-O file: what [readMachO] found, or why it could not read it.
class _Slice {
  _Slice(this.cpu, this.macho, this.error);

  final int cpu;
  final MachO? macho;
  final String? error;
}

class _MachOFile {
  _MachOFile(this.slices);

  final List<_Slice> slices;

  MachO? get arm64 => slices
      .where((s) => s.cpu == _cpuArm64 && s.macho != null)
      .map((s) => s.macho)
      .firstOrNull;
}

/// The IPA's app folder, read once.
class _Bundle {
  _Bundle(this.zip, this.root, this.info) {
    for (final n in zip.names) {
      if (n.startsWith(root) && !n.endsWith('/')) {
        files.add(n.substring(root.length));
      }
    }
  }

  final ZipArchive zip;

  /// `Payload/<name>.app/`.
  final String root;
  final PlistMap info;
  final files = <String>[];

  Uint8List read(String path) => zip.read('$root$path');

  /// Whether `wincode sign` has been run: it puts the profile in the app. A framework's own `_CodeSignature` folder is not
  /// a sign of it: Google's engine arrives with one.
  late final isSigned = files.contains('embedded.mobileprovision');

  String? get executableName => info['CFBundleExecutable'] as String?;

  /// The files that are Mach-O files, by their magic number, with their architectures read.
  late final machOs = () {
    final found = <String, _MachOFile>{};
    for (final f in files) {
      if (zip.sizeOf('$root$f') < 32) continue;
      final head = zip.readRange('$root$f', 0, 4);
      final magic =
          (head[0] << 24) | (head[1] << 16) | (head[2] << 8) | head[3];
      if (!_magics.contains(magic)) continue;
      found[f] = _readFile(read(f), magic);
    }
    return found;
  }();

  _MachOFile? get executable =>
      executableName == null ? null : machOs[executableName];

  /// The text of every `Info.plist` of the app, a framework or a resource bundle, with its path.
  Iterable<(String, PlistMap)> get infoPlists sync* {
    for (final f in files) {
      if (f == 'Info.plist' ||
          RegExp(r'^(Frameworks/[^/]+\.framework|[^/]+\.bundle)/Info\.plist$')
              .hasMatch(f)) {
        final Object? value;
        try {
          value = parsePlistBytes(read(f));
        } on Object {
          continue;
        }
        if (value is PlistMap) yield (f, value);
      }
    }
  }

  late final privacyManifests = {
    for (final f in files)
      if (f.endsWith('PrivacyInfo.xcprivacy')) f: _tryPlist(read(f)),
  };
}

Object? _tryPlist(Uint8List bytes) {
  try {
    return parsePlistBytes(bytes);
  } on Object {
    return null;
  }
}

/// `MH_MAGIC`, `MH_MAGIC_64` and their byte-swapped forms, and the fat headers.
const _magics = {
  0xFEEDFACE,
  0xFEEDFACF,
  0xCEFAEDFE,
  0xCFFAEDFE,
  0xCAFEBABE,
  0xCAFEBABF,
};

_MachOFile _readFile(Uint8List bytes, int magic) {
  final data = ByteData.sublistView(bytes);
  if (magic == 0xCAFEBABE) {
    final count = data.getUint32(4);
    if (count > 16 || 8 + count * 20 > bytes.length) {
      return _MachOFile([_Slice(0, null, 'the fat header is not valid')]);
    }
    return _MachOFile([
      for (var i = 0; i < count; i++)
        () {
          final at = 8 + i * 20;
          final cpu = data.getUint32(at);
          final offset = data.getUint32(at + 8);
          final size = data.getUint32(at + 12);
          if (offset + size > bytes.length) {
            return _Slice(cpu, null, 'a slice reaches beyond the file');
          }
          return _slice(
            Uint8List.sublistView(bytes, offset, offset + size),
            cpu: cpu,
          );
        }(),
    ]);
  }
  if (magic == 0xCAFEBABF) {
    return _MachOFile([_Slice(0, null, 'a 64-bit fat header is not read')]);
  }
  return _MachOFile([_slice(bytes)]);
}

/// One slice, thin or out of a fat file. [cpu] is the fat header's word for it, which decides which slice the system
/// loads; a thin file says its own.
_Slice _slice(Uint8List bytes, {int? cpu}) {
  final type =
      cpu ??
      (bytes.length >= 8
          ? ByteData.sublistView(bytes).getUint32(4, Endian.little)
          : 0);
  try {
    return _Slice(type, readMachO(bytes), null);
  } on FormatException catch (e) {
    return _Slice(type, null, e.message);
  }
}

// ---------------------------------------------------------------------------------------------------------------------

List<int> _version(String text) => [
  for (final p in text.split('.')) int.tryParse(p) ?? 0,
];

int _compare(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

String _majorMinor(String v) {
  final p = _version(v);
  return '${p[0]}.${p.length > 1 ? p[1] : 0}';
}

List<StoreFinding> _sdk(_Bundle b, int required, int next) {
  const rule = 'sdk';
  final executable = b.executable?.arm64;
  final version = executable?.buildVersion;
  if (version == null) {
    return [
      _fail(
        rule,
        'the executable has no iOS build version (LC_BUILD_VERSION), so the SDK it was built with is not known',
      ),
    ];
  }
  final out = <StoreFinding>[];
  if (version.platform != _platformIos) {
    out.add(
      _fail(
        rule,
        'the executable is built for platform ${version.platform}, not iOS (2)',
      ),
    );
  }
  final major = _version(version.sdk).first;
  if (major < required) {
    out.add(
      _fail(
        rule,
        'built with the iOS ${version.sdk} SDK; App Store Connect refuses uploads built with an SDK older than iOS '
        '$required (Xcode $required), since 2026-04-28',
      ),
    );
  } else if (major < next) {
    out.add(
      _warn(
        rule,
        'built with the iOS ${version.sdk} SDK. Apple says that from April 2027 uploads need the iOS $next SDK or '
        'later (Xcode $next); until then App Store Connect only warns (code 90725)',
      ),
    );
  } else {
    out.add(_pass(rule, 'built with the iOS ${version.sdk} SDK'));
  }
  final missing = [
    for (final k in const [
      'DTSDKName',
      'DTPlatformName',
      'DTPlatformVersion',
      'DTSDKBuild',
    ])
      if ((b.info[k] is! String) || (b.info[k]! as String).isEmpty) k,
  ];
  if (missing.isNotEmpty) {
    out.add(_fail(rule, 'the Info.plist lacks ${missing.join(', ')}'));
  } else {
    final sdk = _majorMinor(version.sdk);
    final name = (b.info['DTSDKName']! as String).replaceFirst('iphoneos', '');
    final platform = _majorMinor(b.info['DTPlatformVersion']! as String);
    if (!(b.info['DTSDKName']! as String).startsWith('iphoneos') ||
        _majorMinor(name) != sdk ||
        platform != sdk) {
      out.add(
        _fail(
          rule,
          'DTSDKName and DTPlatformVersion do not name the SDK the executable was built with ($sdk)',
        ),
      );
    } else {
      out.add(
        _pass(
          rule,
          'DTSDKName, DTPlatformVersion and the executable all say iOS $sdk',
        ),
      );
    }
  }
  return out;
}

List<StoreFinding> _minimumOs(_Bundle b) {
  const rule = 'minimum-os';
  final text = b.info['MinimumOSVersion'];
  if (text is! String) {
    return [_fail(rule, 'the Info.plist has no MinimumOSVersion')];
  }
  final minimum = _version(text);
  final out = <StoreFinding>[];
  if (_compare(minimum, [13]) < 0) {
    out.add(
      _fail(
        rule,
        'MinimumOSVersion $text is below iOS 13, which uploads need to target or exceed since 2026-09-09',
      ),
    );
  }
  final executable = b.executable?.arm64?.buildVersion;
  if (executable != null &&
      _compare(_version(executable.minOS), minimum) != 0) {
    out.add(
      _fail(
        rule,
        'MinimumOSVersion is $text and the executable says ${executable.minOS}',
      ),
    );
  }
  for (final e in b.machOs.entries) {
    final v = e.value.arm64?.buildVersion;
    if (v != null && _compare(_version(v.minOS), minimum) > 0) {
      out.add(
        _fail(
          rule,
          '${e.key} needs iOS ${v.minOS}, above the app\'s minimum $text',
        ),
      );
    }
  }
  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        'MinimumOSVersion $text, the same as the executable, and no binary needs more',
      ),
    );
  }
  out.add(
    _skip(
      rule,
      'bindings newer than the minimum are checked by wincode doctor --binary --sdk, which needs the SDK',
    ),
  );
  return out;
}

/// The app's `Assets.car` when the catalog compiler made it, as winCode's reader reads it; or, with no [car], the status of
/// a check that needs it and why.
typedef _ReadCatalog = ({AssetsCar? car, StoreStatus status, String why});

/// Null unless [manifest] says that the catalog compiler made the app's catalog: the cloud job's is checked in its dump.
_ReadCatalog? _readCompiled(_Bundle b, BuildManifest? manifest) {
  final recorded = manifest?.files
      .where(
        (f) => f.path == 'Assets.car' && f.producer == Producer.catalogCompiler,
      )
      .firstOrNull;
  if (recorded == null || !b.files.contains('Assets.car')) return null;
  final bytes = b.read('Assets.car');
  if ('${sha256.convert(bytes)}' != recorded.sha256) {
    return (
      car: null,
      status: StoreStatus.skip,
      why: 'the Assets.car is not the one that build-manifest.json records, so who made it is not known',
    );
  }
  try {
    return (car: readAssetsCar(bytes), status: StoreStatus.pass, why: '');
  } on FormatException catch (e) {
    return _unreadable(e.message);
  } on UnsupportedCarException catch (e) {
    return _unreadable(e.reason);
  }
}

_ReadCatalog _unreadable(String reason) => (
  car: null,
  status: StoreStatus.fail,
  why:
      "winCode's reader cannot read the catalog compiler's Assets.car: $reason",
);

/// The 1,024 pixel icon in [car], for each device of the app and each name that its icon keys give.
List<StoreFinding> _compiledIcon(_Bundle b, AssetsCar car) {
  const rule = 'app-icon';
  final families = (b.info['UIDeviceFamily'] as List<Object?>?) ?? const [];
  final problems = <String>{};
  final names = <String>{};
  for (final (key, idiom, device, needed) in [
    ('CFBundleIcons', CarIdiom.phone, 'iPhone', families.contains(1)),
    ('CFBundleIcons~ipad', CarIdiom.pad, 'iPad', families.contains(2)),
  ]) {
    final icons = b.info[key];
    final primary = icons is Map ? icons['CFBundlePrimaryIcon'] : null;
    final name = primary is Map ? primary['CFBundleIconName'] : null;
    if (!needed) continue;
    if (name is! String) {
      // The rule above says it of CFBundleIcons.
      if (idiom == CarIdiom.pad) {
        problems.add(
          '$key has no CFBundleIconName, so the $device has no icon from the Assets.car',
        );
      }
      continue;
    }
    names.add(name);
    final icon = car.assets
        .where((a) => a.kind == CarKind.appIcon && a.name == name)
        .firstOrNull;
    if (icon == null) {
      problems.add(
        "the catalog compiler's Assets.car has no app icon named $name, which $key names",
      );
      continue;
    }
    // A set with an icon for each size has it once, as the marketing icon.
    final large = icon.renditions.whereType<CarBitmap>().where(
      (r) =>
          (r.idiom == idiom || r.idiom == CarIdiom.marketing) &&
          r.width == 1024 &&
          r.height == 1024,
    );
    if (large.isEmpty) {
      problems.add(
        "the catalog compiler's Assets.car has no 1,024 pixel icon $name for the $device",
      );
    } else if (large.any((r) => !r.opaque)) {
      problems.add(
        'the 1,024 pixel icon $name is not opaque, and App Store Connect takes no icon with transparency',
      );
    }
  }
  return [
    for (final problem in problems) _fail(rule, problem),
    if (problems.isEmpty && names.isNotEmpty)
      _pass(
        rule,
        "the catalog compiler's Assets.car has the 1,024 pixel icon ${names.join(', ')} for each device, and it is opaque",
      ),
  ];
}

/// Whether the colours and images that `UILaunchScreen` names are in [car]. A name that is not there gives a launch screen
/// without it, and no refusal by App Store Connect, so it is a warning.
List<StoreFinding> _compiledLaunch(_Bundle b, AssetsCar car) {
  const rule = 'launch-screen';
  final launch = b.info['UILaunchScreen'];
  if (launch is! Map) return const [];
  final named = [
    ('colour', CarKind.colour, launch['UIColorName']),
    ('image', CarKind.image, launch['UIImageName']),
    for (final bar in ['UINavigationBar', 'UITabBar', 'UIToolbar'])
      if (launch[bar] case final Map<Object?, Object?> m)
        ('image', CarKind.image, m['UIImageName']),
  ].where((n) => n.$3 is String);
  final missing = named.where(
    (n) => !car.assets.any((a) => a.kind == n.$2 && a.name == n.$3),
  );
  return [
    for (final (what, _, name) in missing)
      _warn(
        rule,
        "UILaunchScreen names the $what $name, and the catalog compiler's Assets.car has none of that name",
      ),
    if (missing.isEmpty && named.isNotEmpty)
      _pass(
        rule,
        "the catalog compiler's Assets.car has the ${named.map((n) => '${n.$1} ${n.$3}').join(' and the ')} that "
        'UILaunchScreen names',
      ),
  ];
}

List<StoreFinding> _appIcon(_Bundle b, _ReadCatalog? compiled) {
  const rule = 'app-icon';
  final out = <StoreFinding>[];
  String? iconName;
  final families = (b.info['UIDeviceFamily'] as List<Object?>?) ?? const [];
  final sets = [
    ('CFBundleIcons', true),
    ('CFBundleIcons~ipad', families.contains(2)),
  ];
  // For the iPad alone, actool and the catalog compiler give the name in the iPad's key only.
  final padOnly = families.contains(2) && !families.contains(1);
  for (final (key, needed) in sets) {
    if (!needed) continue;
    final icons = b.info[key];
    final primary = icons is Map ? icons['CFBundlePrimaryIcon'] : null;
    if (primary is! Map) {
      out.add(_fail(rule, '$key has no CFBundlePrimaryIcon'));
      continue;
    }
    if (primary['CFBundleIconName'] case final String name
        when key == 'CFBundleIcons' || padOnly) {
      iconName = name;
    }
    final names = (primary['CFBundleIconFiles'] as List<Object?>?) ?? const [];
    for (final name in names.whereType<String>()) {
      if (!b.files.any(
        (f) => !f.contains('/') && f.startsWith(name) && f.endsWith('.png'),
      )) {
        out.add(
          _fail(
            rule,
            '$key names the icon file $name, and the bundle has no $name*.png',
          ),
        );
      }
    }
  }
  iconName ??= b.info['CFBundleIconName'] as String?;
  if (iconName == null || iconName.isEmpty) {
    out.add(
      _fail(
        rule,
        'no CFBundleIconName: the app icon comes from the asset catalog, by its name',
      ),
    );
  }
  if (!b.files.contains('Assets.car')) {
    out.add(_fail(rule, 'the app has no Assets.car, so no app icon'));
  }
  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        'CFBundleIconName $iconName, its icon files and Assets.car are in the bundle',
      ),
    );
  }
  out.addAll(switch (compiled) {
    null => [
      _skip(
        rule,
        'the 1,024 pixel icon is checked in the cloud job\'s assetutil dump (ADR-0016), which is not in the IPA',
      ),
    ],
    (:final car?, status: _, why: _) => _compiledIcon(b, car),
    (car: null, :final status, :final why) => [StoreFinding(rule, status, why)],
  });
  return out;
}

List<StoreFinding> _privacyManifests(_Bundle b, StoreProject? project) {
  const rule = 'privacy-manifests';
  final out = <StoreFinding>[];
  var types = 0;
  for (final MapEntry(key: path, value: manifest)
      in b.privacyManifests.entries) {
    if (manifest is! Map) {
      out.add(
        _fail(rule, '$path is not a property list that holds a dictionary'),
      );
      continue;
    }
    final unknown = manifest.keys.where(
      (k) => !privacyManifestKeys.contains(k),
    );
    if (unknown.isNotEmpty) {
      out.add(
        _warn(
          rule,
          '$path has ${unknown.length} key(s) that Apple does not define for a privacy manifest',
        ),
      );
    }
    final tracking = manifest['NSPrivacyTracking'];
    if (tracking != null && tracking is! bool) {
      out.add(_fail(rule, '$path: NSPrivacyTracking is not a boolean'));
    }
    final api = manifest['NSPrivacyAccessedAPITypes'];
    if (api != null && api is! List) {
      out.add(_fail(rule, '$path: NSPrivacyAccessedAPITypes is not an array'));
    }
    for (final entry in (api is List ? api : const [])) {
      types++;
      final reasons = entry is Map
          ? entry['NSPrivacyAccessedAPITypeReasons']
          : null;
      if (entry is! Map ||
          entry['NSPrivacyAccessedAPIType'] is! String ||
          reasons is! List ||
          reasons.isEmpty) {
        out.add(_fail(rule, '$path: an API type has no category or no reason'));
      }
    }
  }
  final declared = project?.privacyManifest;
  final own = b.files.contains('PrivacyInfo.xcprivacy')
      ? b.read('PrivacyInfo.xcprivacy')
      : null;
  if (project == null) {
    out.add(
      _skip(
        rule,
        "the app's own manifest is compared with the project's when the project is known",
      ),
    );
  } else if (declared != null && own == null) {
    out.add(
      _fail(
        rule,
        "the project lists a PrivacyInfo.xcprivacy and the app's root has none",
      ),
    );
  } else if (declared != null &&
      own != null &&
      sha256.convert(declared) != sha256.convert(own)) {
    out.add(
      _fail(rule, "the app's PrivacyInfo.xcprivacy is not the project's file"),
    );
  } else if (declared == null && own != null) {
    out.add(
      _warn(
        rule,
        "the app's root has a PrivacyInfo.xcprivacy that the project does not list",
      ),
    );
  }
  if (!out.any(
        (f) => f.status == StoreStatus.fail || f.status == StoreStatus.warn,
      ) &&
      project != null) {
    out.add(_pass(rule, "the app's own manifest is the project's"));
  }
  if (!out.any((f) => f.status == StoreStatus.fail)) {
    out.add(
      _pass(
        rule,
        '${b.privacyManifests.length} privacy manifest(s), $types declared API type(s), each with its reasons',
      ),
    );
  }
  return out;
}

List<StoreFinding> _requiredReasons(_Bundle b) {
  const rule = 'required-reason-apis';
  final declared = <String>{
    for (final m in b.privacyManifests.values)
      if (m is Map && m['NSPrivacyAccessedAPITypes'] is List)
        for (final e in m['NSPrivacyAccessedAPITypes'] as List)
          if (e is Map && e['NSPrivacyAccessedAPIType'] is String)
            e['NSPrivacyAccessedAPIType'] as String,
  };
  final out = <StoreFinding>[];
  var files = 0;
  for (final MapEntry(key: path, value: file) in b.machOs.entries) {
    final imports = file.arm64?.imports;
    if (imports == null) continue;
    files++;
    final used = <String>{};
    for (final i in imports) {
      final categories = requiredReasonImports[i.symbol];
      if (categories != null && !categories.any(declared.contains)) {
        // One finding for each place an undeclared category is used, whatever symbols reach it.
        if (used.add(categories.join(' or '))) {
          out.add(
            _fail(
              rule,
              '$path uses an API of ${categories.join(' or ')}, and no privacy manifest in the app declares '
              '${categories.length > 1 ? 'either' : 'it'}: App Store Connect refuses that since 2024-05-01',
            ),
          );
        }
      }
    }
  }
  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        'every required reason category that the $files binaries import is declared by a manifest',
      ),
    );
  }
  out.add(
    _skip(
      rule,
      'only the APIs that leave an import are found (the C functions and NSUserDefaults); the properties and keys of the rest of Apple\'s list are called through selectors (store_lists.dart)',
    ),
  );
  return out;
}

List<StoreFinding> _purposeStrings(_Bundle b, StoreProject? project) {
  const rule = 'purpose-strings';
  final out = <StoreFinding>[];
  for (final MapEntry(key: key, value: value) in b.info.entries) {
    if (key.endsWith('UsageDescription') &&
        (value is! String || value.trim().isEmpty)) {
      out.add(_fail(rule, '$key is empty'));
    }
  }
  final seen = <String>{};
  for (final MapEntry(key: path, value: file) in b.machOs.entries) {
    final symbols = {
      for (final i in file.arm64?.imports ?? const <Import>[]) i.symbol,
    };
    for (final MapEntry(key: name, value: use)
        in purposeStringClasses.entries) {
      if (!symbols.contains('_OBJC_CLASS_\$_$name')) continue;
      final has = use.keys.any(
        (k) => b.info[k] is String && (b.info[k]! as String).trim().isNotEmpty,
      );
      if (!has && seen.add('$path\u0000$name')) {
        out.add(
          _warn(
            rule,
            '$path refers to $name, which reaches ${use.resource}, and the Info.plist has no ${use.keys.first}. App Store '
            'Connect refuses an upload that uses the API without it (ITMS-90683), and a reference alone has passed',
          ),
        );
      }
    }
  }
  final template = project?.infoPlist;
  if (template == null) {
    out.add(
      _skip(
        rule,
        "the project's purpose strings are compared with the build's when the project is known",
      ),
    );
  } else {
    for (final MapEntry(key: key, value: value) in template.entries) {
      if (!key.endsWith('UsageDescription') ||
          value is! String ||
          value.contains(r'$(')) {
        continue;
      }
      if (b.info[key] != value) {
        out.add(_fail(rule, '$key is not the project\'s text'));
      }
    }
  }
  if (!out.any((f) => f.status != StoreStatus.skip)) {
    out.add(
      _pass(
        rule,
        'every purpose string that the binaries need is in the Info.plist, with text',
      ),
    );
  }
  return out;
}

List<StoreFinding> _deviceOnly(_Bundle b) {
  const rule = 'device-only';
  final out = <StoreFinding>[];
  for (final MapEntry(key: path, value: file) in b.machOs.entries) {
    for (final s in file.slices) {
      if (s.error != null) {
        out.add(
          _fail(rule, '$path has a slice that cannot be read: ${s.error}'),
        );
      } else if (s.cpu != _cpuArm64) {
        out.add(
          _fail(
            rule,
            '$path has a slice that is not arm64 (cpu type 0x${s.cpu.toRadixString(16)}): ITMS-90087',
          ),
        );
      } else if (s.macho!.buildVersion?.platform != _platformIos) {
        out.add(
          _fail(
            rule,
            '$path is not built for iOS devices (platform ${s.macho!.buildVersion?.platform}): ITMS-90087',
          ),
        );
      }
    }
  }
  for (final f in b.files) {
    if (f.endsWith('.a') || f.contains('.xcframework/')) {
      out.add(
        _fail(
          rule,
          '$f is a static library or an xcframework, which has no place in an app',
        ),
      );
    }
  }
  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        '${b.machOs.length} Mach-O files, each arm64 and built for iOS devices',
      ),
    );
  }
  return out;
}

List<StoreFinding> _signatures(_Bundle b) => [
  _skip(
    'signatures',
    b.isSigned
        ? 'this IPA is signed: wincode sign --verify-only checks the signatures and the entitlements'
        : 'this IPA is not signed: wincode sign --verify-only checks the signatures after wincode sign',
  ),
];

/// Entitlements that signing adds from the provisioning profile, so that the project's file need not hold them: the list
/// of `tools/ipa-declarations`.
const _profileEntitlements = {
  'application-identifier',
  'com.apple.developer.team-identifier',
  'keychain-access-groups',
  'get-task-allow',
  'beta-reports-active',
};

const _associatedDomains = 'com.apple.developer.associated-domains';

/// The four checks of `tools/ipa-declarations` against the project. The messages name keys and counts, never a value:
/// the values are the app's identifiers.
List<StoreFinding> _declarations(_Bundle b, StoreProject? project) {
  const rule = 'declarations';
  final want = project?.declarations;
  if (want == null) {
    return [
      _skip(
        rule,
        "the URL types, the queried schemes and the entitlements are compared with the project's when the project is "
        'known',
      ),
    ];
  }
  final out = <StoreFinding>[];
  for (final (key, wanted) in [
    ('CFBundleURLTypes', want.urlTypes),
    ('LSApplicationQueriesSchemes', want.queriedSchemes),
  ]) {
    final ours = b.info[key] ?? const <Object?>[];
    out.add(
      plistEquals(ours, wanted)
          ? _pass(rule, "$key is the project's (${wanted.length} declared)")
          : _fail(
              rule,
              "$key is not the project's: ${ours is List ? ours.length : 'not an array'} in the build, "
              '${wanted.length} in the project',
            ),
    );
  }
  if (!b.isSigned) {
    out.add(
      _skip(
        rule,
        "this IPA is not signed: its entitlements and universal-link hosts are compared with the project's after "
        'wincode sign',
      ),
    );
    return out;
  }
  final PlistMap? signed;
  try {
    final name = b.executableName;
    signed = name == null || !b.files.contains(name)
        ? null
        : readSignedEntitlements(b.read(name));
  } on FormatException catch (e) {
    return [
      ...out,
      _fail(rule, "the executable's entitlements cannot be read: ${e.message}"),
    ];
  }
  if (signed == null) {
    return [
      ...out,
      _fail(
        rule,
        'the IPA holds a profile, but its executable has no code signature to compare the entitlements with',
      ),
    ];
  }
  final expected = want.entitlements;
  final missing = [
    for (final k in expected.keys)
      if (!signed.containsKey(k)) k,
  ]..sort();
  final changed = [
    for (final k in expected.keys)
      if (signed.containsKey(k) && !plistEquals(signed[k], expected[k])) k,
  ]..sort();
  final added = [
    for (final k in signed.keys)
      if (!expected.containsKey(k) && !_profileEntitlements.contains(k)) k,
  ]..sort();
  out.add(
    missing.isEmpty && changed.isEmpty && added.isEmpty
        ? _pass(
            rule,
            "the executable carries the project's ${expected.length} entitlements, unchanged, and adds only those that "
            'signing takes from the profile',
          )
        : _fail(
            rule,
            [
              if (missing.isNotEmpty)
                'the executable lacks the entitlements ${missing.join(', ')} of the project',
              if (changed.isNotEmpty)
                'it carries ${changed.join(', ')} with another value than the project',
              if (added.isNotEmpty)
                'it adds ${added.join(', ')}, which neither the project nor the profile gives',
            ].join('; '),
          ),
  );
  List<String> hosts(PlistMap entitlements) => [
    if (entitlements[_associatedDomains] case final List<Object?> domains)
      for (final v in domains)
        if (v is String && v.startsWith('applinks:'))
          v.substring('applinks:'.length),
  ]..sort();
  final ours = hosts(signed);
  final theirs = hosts(expected);
  out.add(
    plistEquals(ours, theirs)
        ? _pass(
            rule,
            "the universal-link hosts are the project's (${theirs.length} declared)",
          )
        : _fail(
            rule,
            "the universal-link hosts are not the project's: ${ours.length} in the build, ${theirs.length} in the "
            'project',
          ),
  );
  return out;
}

List<StoreFinding> _launchScreen(_Bundle b, _ReadCatalog? compiled) {
  const rule = 'launch-screen';
  final out = <StoreFinding>[];
  if (b.info['UILaunchScreen'] is! Map) {
    out.add(
      _fail(
        rule,
        'the Info.plist has no UILaunchScreen, and a store build has no storyboard to launch with',
      ),
    );
  }
  final keys = <String>[
    for (final k in const ['UIMainStoryboardFile', 'UILaunchStoryboardName'])
      if (b.info.containsKey(k)) k,
  ];
  final scene = b.info['UIApplicationSceneManifest'];
  if (scene is Map && scene['UISceneConfigurations'] is Map) {
    for (final roles in (scene['UISceneConfigurations'] as Map).values) {
      for (final c in roles is List ? roles : const []) {
        if (c is Map && c.containsKey('UISceneStoryboardFile')) {
          keys.add('UISceneStoryboardFile');
        }
      }
    }
  }
  if (keys.isNotEmpty) {
    out.add(
      _fail(
        rule,
        'the Info.plist names a storyboard (${keys.join(', ')}), and a store build has none (ADR-0011 rule 3)',
      ),
    );
  }
  final families = (b.info['UIDeviceFamily'] as List<Object?>?) ?? const [];
  if (families.contains(2)) {
    final ipad =
        (b.info['UISupportedInterfaceOrientations~ipad'] as List<Object?>?) ??
        const [];
    const all = {
      'UIInterfaceOrientationPortrait',
      'UIInterfaceOrientationPortraitUpsideDown',
      'UIInterfaceOrientationLandscapeLeft',
      'UIInterfaceOrientationLandscapeRight',
    };
    if (b.info['UIRequiresFullScreen'] != true &&
        !ipad.toSet().containsAll(all)) {
      out.add(
        _fail(
          rule,
          'an iPad app supports all four orientations, or sets UIRequiresFullScreen: ITMS-90474',
        ),
      );
    }
  }
  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        'UILaunchScreen, no storyboard key, and the iPad orientations are complete',
      ),
    );
  }
  out.addAll(switch (compiled) {
    null => [
      _skip(
        rule,
        'that the colour and image UILaunchScreen names are in the catalog is checked in the cloud job\'s dump, not in the IPA',
      ),
    ],
    (:final car?, status: _, why: _) => _compiledLaunch(b, car),
    (car: null, status: _, :final why) => [
      _skip(
        rule,
        'whether the colour and image UILaunchScreen names are in the catalog was not checked: $why',
      ),
    ],
  });
  return out;
}

List<StoreFinding> _encryption(_Bundle b) {
  const rule = 'encryption';
  final value = b.info['ITSAppUsesNonExemptEncryption'];
  return [
    value is bool
        ? _pass(rule, 'ITSAppUsesNonExemptEncryption is declared ($value)')
        : _warn(
            rule,
            'ITSAppUsesNonExemptEncryption is not declared: App Store Connect then asks about export compliance for every build',
          ),
  ];
}

const _neverBelong = [
  '.swift',
  '.m',
  '.mm',
  '.c',
  '.cc',
  '.cpp',
  '.o',
  '.swiftmodule',
  '.swiftdoc',
  '.swiftinterface',
  '.ds_store',
  '.storyboard',
  '.xib',
  '.nib',
];

List<StoreFinding> _layout(_Bundle b) {
  const rule = 'layout';
  final out = <StoreFinding>[];
  final executable = b.executableName;
  if (executable == null || !b.machOs.containsKey(executable)) {
    out.add(
      _fail(
        rule,
        'CFBundleExecutable does not name a Mach-O file at the root of the app',
      ),
    );
  }
  final id = b.info['CFBundleIdentifier'];
  if (id is! String ||
      !RegExp(r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$').hasMatch(id)) {
    out.add(
      _fail(rule, 'CFBundleIdentifier is missing or is not a reverse-DNS name'),
    );
  }
  for (final key in const ['CFBundleShortVersionString', 'CFBundleVersion']) {
    final v = b.info[key];
    if (v is! String || !RegExp(r'^\d+(\.\d+){0,2}$').hasMatch(v)) {
      out.add(
        _fail(
          rule,
          '$key is missing or is not one to three numbers separated by dots',
        ),
      );
    }
  }
  if (b.info['CFBundlePackageType'] != 'APPL') {
    out.add(_fail(rule, 'CFBundlePackageType is not APPL'));
  }

  // Frameworks.
  final frameworks = {
    for (final f in b.files)
      if (RegExp(r'^Frameworks/([^/]+)\.framework/').firstMatch(f)
          case final m?)
        m.group(1)!,
  };
  for (final name in frameworks) {
    final plistPath = 'Frameworks/$name.framework/Info.plist';
    final value = b.files.contains(plistPath)
        ? _tryPlist(b.read(plistPath))
        : null;
    final exe = value is Map ? value['CFBundleExecutable'] : null;
    final path = 'Frameworks/$name.framework/$exe';
    if (exe is! String || !b.machOs.containsKey(path)) {
      out.add(
        _fail(rule, '$name.framework has no Info.plist that names its library'),
      );
      continue;
    }
    final install = b.machOs[path]!.arm64?.installName;
    if (install != '@rpath/$name.framework/$exe') {
      out.add(
        _fail(
          rule,
          '$name.framework\'s library has an install name other than @rpath/$name.framework/$exe',
        ),
      );
    }
  }

  // The libraries each binary loads.
  for (final MapEntry(key: path, value: file) in b.machOs.entries) {
    final macho = file.arm64;
    if (macho == null) continue;
    var outside = 0;
    for (final d in macho.dylibs) {
      final n = d.installName;
      if (n.contains('SwiftUICore.framework')) {
        out.add(
          _fail(
            rule,
            '$path loads SwiftUICore, which exists only from iOS 18 (ADR-0012)',
          ),
        );
      } else if (n.startsWith('@rpath/')) {
        if (!b.files.contains('Frameworks/${n.substring(7)}')) {
          out.add(
            _fail(
              rule,
              '$path loads a library through @rpath that Frameworks/ does not hold',
            ),
          );
        }
      } else if (!n.startsWith('/usr/lib/') &&
          !n.startsWith('/System/Library/')) {
        outside++;
      }
    }
    if (outside > 0) {
      out.add(
        _fail(
          rule,
          '$path loads $outside library(ies) from a place other than the system or @rpath',
        ),
      );
    }
  }
  final rpaths = b.executable?.arm64?.rpaths;
  if (rpaths != null) {
    const wanted = {'/usr/lib/swift', '@executable_path/Frameworks'};
    if (rpaths.toSet().difference(wanted).isNotEmpty ||
        !rpaths.toSet().containsAll(wanted)) {
      out.add(
        _fail(
          rule,
          'the executable\'s rpaths are not exactly /usr/lib/swift and @executable_path/Frameworks (ADR-0011 rule 3)',
        ),
      );
    }
  }

  // Resource bundles.
  final bundles = {
    for (final f in b.files)
      if (RegExp(r'^([^/]+\.bundle)/').firstMatch(f) case final m?) m.group(1)!,
  };
  for (final name in bundles) {
    if (!b.files.contains('$name/Info.plist')) {
      out.add(_fail(rule, '$name has no Info.plist'));
    }
  }

  // What never belongs, outside the app's own data in flutter_assets.
  final stray = [
    for (final f in b.files)
      if (!f.contains('/flutter_assets/') &&
          (_neverBelong.any((e) => f.toLowerCase().endsWith(e)) ||
              f.contains('.storyboardc/') ||
              f.contains('.xcassets/') ||
              f.contains('.dSYM/') ||
              f.contains('__MACOSX/')))
        f,
  ];
  if (stray.isNotEmpty) {
    out.add(
      _fail(
        rule,
        '${stray.length} file(s) never belong in an app: ${stray.take(5).join(', ')}${stray.length > 5 ? ', ...' : ''}',
      ),
    );
  }

  // A build variable left in a property list.
  for (final (path, plist) in b.infoPlists) {
    if (_containsVariable(plist)) {
      out.add(_fail(rule, '$path still holds a build variable, \$(...)'));
    }
  }

  if (out.isEmpty) {
    out.add(
      _pass(
        rule,
        'one app, its executable, ${frameworks.length} framework(s) and ${bundles.length} bundle(s) are as a store build has them',
      ),
    );
  }
  return out;
}

bool _containsVariable(Object? value) => switch (value) {
  final String s => s.contains(r'$('),
  final List<Object?> l => l.any(_containsVariable),
  final Map<Object?, Object?> m => m.values.any(_containsVariable),
  _ => false,
};

List<StoreFinding> _buildManifest(
  _Bundle b,
  BuildManifest? manifest,
  Uint8List? catalogManifest,
) {
  const rule = 'build-manifest';
  if (manifest == null) {
    return [
      _skip(
        rule,
        'no build-manifest.json: a build made by wincode build --lane pc has one beside its IPA',
      ),
    ];
  }
  if (b.isSigned) {
    return [
      _skip(
        rule,
        'the manifest describes the unsigned IPA, and this one is signed: check it before signing',
      ),
    ];
  }
  final check = verifyIpaAgainstManifest(b.zip, manifest);
  final out = <StoreFinding>[];
  if (!check.ok) {
    final problems = check.problems;
    out.add(
      _fail(
        rule,
        '${problems.length} difference(s) from the build manifest: ${problems.take(5).join('; ')}${problems.length > 5 ? '; ...' : ''}',
      ),
    );
  }
  for (final f in manifest.files) {
    if (mayPlace(f.producer, f.path)) continue;
    out.add(
      _fail(
        rule,
        f.path.toLowerCase().endsWith('.car')
            ? '${f.path} is a compiled catalog that the cloud job did not make'
            : f.producer == Producer.catalogCompiler
            ? '${f.path} is not a file that the catalog compiler makes'
            : '${f.path} is a loose icon that neither the cloud job nor the catalog compiler made',
      ),
    );
  }
  final compiled = [
    for (final f in manifest.files)
      if (f.producer == Producer.catalogCompiler) f,
  ];
  if (compiled.isNotEmpty && catalogManifest != null) {
    out.addAll(_compilerManifest(rule, compiled, catalogManifest));
  }
  if (out.isEmpty) {
    final producers = {for (final f in manifest.files) f.producer.name};
    out.add(
      _pass(
        rule,
        'each of the ${manifest.files.length} files has a producer in the manifest (${producers.length} producers), and none changed',
      ),
    );
  }
  if (compiled.isNotEmpty && catalogManifest == null) {
    out.add(
      _skip(
        rule,
        'there is no catalog-manifest.json beside build-manifest.json, so the files of the catalog compiler are not '
        'compared with it',
      ),
    );
  }
  return out;
}

/// Whether [text], the bytes of `catalog-manifest.json`, is the manifest that the build manifest names for the files
/// [compiled], and records each of them.
List<StoreFinding> _compilerManifest(
  String rule,
  List<ManifestFile> compiled,
  Uint8List text,
) {
  final AssetManifest own;
  try {
    own = AssetManifest.parse(utf8.decode(text));
  } on AssetInputsException catch (e) {
    return [_fail(rule, 'catalog-manifest.json cannot be read: ${e.message}')];
  } on FormatException {
    return [
      _fail(rule, 'catalog-manifest.json cannot be read: it is not UTF-8'),
    ];
  }
  final origin = catalogCompilerOrigin('${own.compilerVersion}', text);
  final other = [
    for (final f in compiled)
      if (f.from != origin ||
          !own.files.any((o) => o.install == f.path && o.sha256 == f.sha256))
        f.path,
  ];
  return [
    if (other.isNotEmpty)
      _fail(
        rule,
        'catalog-manifest.json is not the record of the catalog compiler\'s run that made ${other.join(', ')}',
      ),
  ];
}

List<StoreFinding> _pathLeaks(_Bundle b, List<LeakWord> words) {
  const rule = 'path-leak';
  final report = checkPathLeaks(b.files, b.read, words: words);
  if (report.clean) {
    final inside = report.inBuildFolder.values.fold(0, (a, c) => a + c);
    return [
      _pass(
        rule,
        'no home folder, mounted drive or drive path outside the build folder${words.isEmpty ? '' : ', and none of ${words.length} name(s)'}; '
        '$inside path(s) under the neutral build folder',
      ),
    ];
  }
  return [
    for (final f in report.findings.take(25)) _fail(rule, '$f'),
    if (report.findings.length > 25)
      _fail(rule, 'and ${report.findings.length - 25} more'),
  ];
}
