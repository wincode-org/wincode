import 'dart:convert';

/// Where an iOS app keeps the versions of its Swift packages, from the folder that holds the `.xcodeproj`. Xcode writes
/// it, and the hybrid lane reads it too, so both lanes build the same versions (ADR-0017, section 1).
const packageResolvedPath =
    'Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved';

/// One Swift package pinned at one version: a line of `Package.resolved`.
class PackagePin {
  const PackagePin({
    required this.identity,
    required this.kind,
    required this.location,
    required this.revision,
    this.version,
    this.branch,
  });

  final String identity;
  final String kind;
  final String location;
  final String? revision;
  final String? version;
  final String? branch;

  /// What a person reads: the version, or the branch, or the revision.
  String get label => version ?? branch ?? revision ?? 'no revision';

  /// Two pins are the same when everything that decides what gets built is: where the package comes from, and which
  /// revision, version or branch it is at.
  String get _same =>
      [kind, location, revision, version, branch].join('\u0000');
}

/// The pins of a `Package.resolved`, in the file's order. SwiftPM's formats 2 and 3 are read: they differ only in the
/// hash of the manifests (`originHash`), which no pin depends on. Format 1, from Xcode 13 and older, is refused.
///
/// Throws a [FormatException] for anything else, and for a package listed twice.
List<PackagePin> readPackageResolved(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (e) {
    throw FormatException('Package.resolved: ${e.message}');
  }
  if (decoded case {
    'version': final int version,
    'pins': final List<Object?> list,
  }) {
    if (version != 2 && version != 3) {
      throw FormatException(
        'Package.resolved: format $version is not read (SwiftPM writes 2 and 3 today)',
      );
    }
    final pins = <PackagePin>[];
    for (final item in list) {
      if (item case {
        'identity': final String identity,
        'kind': final String kind,
        'location': final String location,
        'state': final Map<String, Object?> state,
      }) {
        if (pins.any((p) => p.identity == identity)) {
          throw FormatException('Package.resolved: $identity is pinned twice');
        }
        pins.add(
          PackagePin(
            identity: identity,
            kind: kind,
            location: location,
            revision: state['revision'] as String?,
            version: state['version'] as String?,
            branch: state['branch'] as String?,
          ),
        );
      } else {
        throw const FormatException(
          'Package.resolved: a pin has no identity, kind, location and state',
        );
      }
    }
    return pins;
  }
  throw const FormatException(
    'Package.resolved: expected an object with "version" and "pins"',
  );
}

/// What to do with the app's pins after SwiftPM resolved its packages.
enum PinsAction {
  /// The app's file stands, and is not touched.
  keep,

  /// The app has none: [PinsDecision.text] is what SwiftPM resolved, to be written to [packageResolvedPath] and then
  /// committed by the user.
  write,
}

class PinsDecision {
  const PinsDecision(this.action, this.text);

  final PinsAction action;

  /// The text the file holds afterwards: the app's own when [action] is [PinsAction.keep].
  final String text;
}

/// The pins rule (ADR-0017, section 1). [existing] is the app's `Package.resolved`, or null when it has none (an app
/// that Xcode never opened). [resolved] is the `Package.resolved` that SwiftPM wrote when it resolved the runner's
/// packages, started with [existing] in place.
///
/// - With no [existing], the first build writes [resolved] ([PinsAction.write]); the build says to commit it.
/// - With [existing] and the same pins in [resolved], the app's file stays as it is ([PinsAction.keep]).
/// - With [existing] and other pins in [resolved], a package was added, dropped or moved since the file was written. A
///   later build never changes an existing file silently: this throws a [FormatException] that lists each difference.
PinsDecision settlePins({String? existing, required String resolved}) {
  final fresh = readPackageResolved(resolved);
  if (existing == null) return PinsDecision(PinsAction.write, resolved);

  final own = {for (final p in readPackageResolved(existing)) p.identity: p};
  final now = {for (final p in fresh) p.identity: p};
  final differences = [
    for (final p in now.values)
      if (!own.containsKey(p.identity))
        'added ${p.identity} ${p.label}'
      else if (own[p.identity]!._same != p._same)
        'changed ${p.identity} ${own[p.identity]!.label} -> ${p.label}',
    for (final p in own.values)
      if (!now.containsKey(p.identity)) 'removed ${p.identity} ${p.label}',
  ];
  if (differences.isEmpty) return PinsDecision(PinsAction.keep, existing);
  throw FormatException(
    'the pins of the app ($packageResolvedPath) and the packages SwiftPM resolved from them differ: '
    '${differences.join('; ')}. winCode never changes the app\'s file by itself: update it and commit it',
  );
}
