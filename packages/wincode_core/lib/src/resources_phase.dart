import 'build_settings.dart';
import 'openstep.dart';

/// What a file of an app target's Resources phase is, for the pure lane's builder (ADR-0017, section 1).
enum ResourceKind {
  /// `*.xcassets`: an input of the cloud job (ADR-0016), or of the catalog compiler when the app has it on (ADR-0018).
  catalog,

  /// `*.storyboard`: checked (ADR-0011 rule 3) and never shipped.
  storyboard,

  /// `AppFrameworkInfo.plist`: written at the root of the app as a binary property list.
  appFrameworkInfo,

  /// `PrivacyInfo.xcprivacy`: copied to the root of the app, byte for byte.
  privacyManifest,

  /// Any other file. winCode has no rule for it, and the build stops (ADR-0017).
  unsupported,
}

/// One file of the Resources phase.
class ResourceEntry {
  const ResourceEntry({
    required this.name,
    required this.path,
    required this.kind,
  });

  /// The name Xcode shows, and the one the patterns of `EXCLUDED_SOURCE_FILE_NAMES` match: the name of a variant group
  /// (a localised storyboard), else the last part of the file's path.
  final String name;

  /// Where the file is, from the folder that holds the `.xcodeproj`, with `/` between the parts. For a variant group
  /// it is the path of its first variant, and each other variant that is a storyboard has an entry too.
  final String path;

  final ResourceKind kind;

  @override
  String toString() => '$path (${kind.name})';
}

/// The files of the Resources phase of [target] (the app, `Runner` for Flutter), in the order the project lists them,
/// read from [projectText], the text of its `project.pbxproj`.
///
/// A file whose name matches a pattern of `EXCLUDED_SOURCE_FILE_NAMES` in [settings] is left out, unless it also matches
/// one of `INCLUDED_SOURCE_FILE_NAMES`: that is how an app picks its catalog per flavor. A pattern is a file name with
/// `*` and `?`. A pattern with any other glob syntax, or a `/`, throws a [FormatException]: it is not measured against
/// Xcode, and a guess would put the wrong files in the app.
///
/// Throws a [FormatException] when [projectText] is not a project file, or [target] is not in it. A target with no
/// Resources phase gives an empty list.
List<ResourceEntry> readResourcesPhase(
  String projectText,
  BuildSettings settings, {
  String target = 'Runner',
}) => [
  for (final (name, path) in _phaseFiles(
    projectText,
    settings,
    target,
    'PBXResourcesBuildPhase',
  ))
    ResourceEntry(name: name, path: path, kind: _kindOf(name)),
];

/// The files of the Sources phase of [target], by their path from the folder that holds the `.xcodeproj`, in the
/// order the project lists them, with the same reading of the project and of `EXCLUDED_SOURCE_FILE_NAMES` as
/// [readResourcesPhase]. The pure lane builds the Swift files of the app target into the runner (ADR-0017, section 1).
List<String> readSourcesPhase(
  String projectText,
  BuildSettings settings, {
  String target = 'Runner',
}) => [
  for (final (_, path) in _phaseFiles(
    projectText,
    settings,
    target,
    'PBXSourcesBuildPhase',
  ))
    path,
];

/// The (name, path) of each file of the phases of kind [isa] of [target], with the excluded files left out.
List<(String, String)> _phaseFiles(
  String projectText,
  BuildSettings settings,
  String target,
  String isa,
) {
  final excluded = _patterns(settings, 'EXCLUDED_SOURCE_FILE_NAMES');
  final included = _patterns(settings, 'INCLUDED_SOURCE_FILE_NAMES');
  final phaseName = isa == 'PBXResourcesBuildPhase' ? 'Resources' : 'Sources';
  try {
    final root = parseOpenStep(projectText) as Map<String, Object?>;
    final objects = root['objects']! as Map<String, Object?>;
    Map<String, Object?> object(Object? id) =>
        objects[id]! as Map<String, Object?>;
    final parents = <Object?, Object?>{
      for (final entry in objects.entries)
        if (entry.value is Map && (entry.value! as Map)['children'] is List)
          for (final child
              in (entry.value! as Map)['children']! as List<Object?>)
            child: entry.key,
    };

    // The path of a file or group from the project's folder, as the groups above it build it.
    String pathOf(Object? id) {
      final segments = <String>[];
      for (Object? current = id; current != null;) {
        final o = object(current);
        final path = o['path'] as String?;
        if (path != null) segments.insert(0, path);
        final tree = o['sourceTree'];
        if (tree == '<absolute>') break;
        current = tree == '<group>' ? parents[current] : null;
      }
      return segments.join('/');
    }

    final project = object(root['rootObject']);
    final targetId = (project['targets']! as List<Object?>).firstWhere(
      (id) => object(id)['name'] == target,
      orElse: () =>
          throw FormatException('the project has no target named $target'),
    );
    final files = <(String, String)>[];
    for (final phaseId in object(targetId)['buildPhases']! as List<Object?>) {
      final phase = object(phaseId);
      if (phase['isa'] != isa) continue;
      for (final fileId in phase['files']! as List<Object?>) {
        final ref = object(fileId)['fileRef'];
        if (ref == null) {
          throw FormatException(
            'project file: a file of the $phaseName phase names no file',
          );
        }
        final file = object(ref);
        final variants = file['children'];
        final paths = variants is List && variants.isNotEmpty
            ? [for (final variant in variants) pathOf(variant)]
            : [pathOf(ref)];
        final name = (file['name'] as String?) ?? paths.first.split('/').last;
        if (_matches(excluded, name) && !_matches(included, name)) continue;
        files.add((name, paths.first));
        // Another language can have a storyboard of its own. The `.strings` of the others only translate the first.
        files.addAll([
          for (final path in paths.skip(1))
            if (path.endsWith('.storyboard')) (name, path),
        ]);
      }
    }
    return files;
  } on TypeError {
    throw FormatException(
      'project file: it holds no target with a $phaseName phase in the form Xcode writes',
    );
  }
}

/// Throws a [FormatException] that names every entry of [resources] that has no rule (ADR-0017, section 1: an input that
/// no rule covers stops the build, and is never left out without a word).
void requireSupportedResources(List<ResourceEntry> resources) {
  final unsupported = [
    for (final r in resources)
      if (r.kind == ResourceKind.unsupported) r.path,
  ];
  if (unsupported.isEmpty) return;
  throw FormatException(
    'the Resources phase lists ${unsupported.join(', ')}, for which winCode has no rule yet (ADR-0017). '
    'The pure lane stops here; the cloud Mac lane builds such an app (ADR-0008)',
  );
}

ResourceKind _kindOf(String name) {
  if (name.endsWith('.xcassets')) return ResourceKind.catalog;
  if (name.endsWith('.storyboard')) return ResourceKind.storyboard;
  return switch (name) {
    'AppFrameworkInfo.plist' => ResourceKind.appFrameworkInfo,
    'PrivacyInfo.xcprivacy' => ResourceKind.privacyManifest,
    _ => ResourceKind.unsupported,
  };
}

/// The patterns of [key] as expressions that match a whole file name.
List<RegExp> _patterns(BuildSettings settings, String key) {
  final value = settings[key];
  if (value == null) return const [];
  return [
    for (final pattern in value.split(RegExp(r'\s+')))
      if (pattern.isNotEmpty) _glob(key, pattern),
  ];
}

RegExp _glob(String key, String pattern) {
  if (RegExp(r'[/\\\[\]{}]').hasMatch(pattern)) {
    throw FormatException(
      '$key: the pattern "$pattern" uses glob syntax that winCode does not match yet (only * and ? in a file name)',
    );
  }
  final out = StringBuffer('^');
  for (final rune in pattern.runes) {
    final c = String.fromCharCode(rune);
    out.write(switch (c) {
      '*' => '.*',
      '?' => '.',
      _ => RegExp.escape(c),
    });
  }
  return RegExp('$out\$');
}

bool _matches(List<RegExp> patterns, String name) =>
    patterns.any((p) => p.hasMatch(name));
