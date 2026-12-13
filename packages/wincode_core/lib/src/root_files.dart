import 'dart:convert';
import 'dart:typed_data';

import 'plist.dart';
import 'resources_phase.dart';

/// `PkgInfo`: the four-character package type, then the four-character signature, which are `APPL` and `????` in
/// every app measured against Xcode (ADR-0017, section 1). Another pair throws a [FormatException]: nothing says what
/// Xcode writes for it.
Uint8List pkgInfo(PlistMap infoPlist) {
  final type = infoPlist['CFBundlePackageType'];
  final signature = infoPlist['CFBundleSignature'];
  if (type != 'APPL' || signature != '????') {
    throw FormatException(
      'PkgInfo: only CFBundlePackageType APPL with CFBundleSignature ???? is measured against Xcode, '
      'this app has ${type ?? 'no package type'} and ${signature ?? 'no signature'}',
    );
  }
  return Uint8List.fromList('$type$signature'.codeUnits);
}

/// `AppFrameworkInfo.plist` as Xcode puts it in the app: the project's property list, [source], as a binary one. The
/// bytes of the same values do not depend on the file's line endings or its key order.
Uint8List appFrameworkInfoBinary(String source) {
  final value = parsePlist(source);
  if (value is! PlistMap) {
    throw const FormatException('AppFrameworkInfo.plist: not a dictionary');
  }
  return writePlistBinary(value);
}

/// The `Info.plist` of `App.framework`: the project's `AppFrameworkInfo.plist` ([source], the file that Flutter's template
/// puts in `ios/Flutter`) with `MinimumOSVersion` set to [minimumOsVersion], the app's deployment target. It is what
/// flutter_tools makes with `plutil -replace MinimumOSVersion -string <version>`: an XML property list, keys in order,
/// indented with tabs. Throws a [FormatException] for a source that is not a dictionary and for a version that is not one
/// to three numbers joined by dots.
String appFrameworkInfoPlist(
  String source, {
  required String minimumOsVersion,
}) {
  if (!RegExp(r'^\d+(\.\d+){0,2}$').hasMatch(minimumOsVersion)) {
    throw const FormatException(
      'App.framework Info.plist: the minimum OS version is not one to three numbers joined by dots',
    );
  }
  final value = parsePlist(source);
  if (value is! PlistMap) {
    throw const FormatException('AppFrameworkInfo.plist: not a dictionary');
  }
  return writePlist({...value, 'MinimumOSVersion': minimumOsVersion});
}

/// The files Xcode puts at the root of the app besides the executable and `Info.plist`, by their name in the app:
///
/// - `PkgInfo`, always ([pkgInfo] of [infoPlist]);
/// - `AppFrameworkInfo.plist`, when [resources] lists it ([appFrameworkInfoBinary]);
/// - `PrivacyInfo.xcprivacy`, when [resources] lists it: the app's own file, copied without a change. winCode never
///   writes one (ADR-0017): what it says is the owner's statement.
///
/// [read] gives the bytes of a file by its path from the project's folder, or null when there is none. A file listed
/// twice, or one that does not exist, throws a [FormatException].
Map<String, Uint8List> rootResourceFiles({
  required List<ResourceEntry> resources,
  required PlistMap infoPlist,
  required Uint8List? Function(String path) read,
}) {
  Uint8List bytesOf(ResourceEntry entry) =>
      read(entry.path) ??
      (throw FormatException(
        '${entry.path}, which the Resources phase lists, does not exist',
      ));

  ResourceEntry? only(ResourceKind kind) {
    final found = [
      for (final r in resources)
        if (r.kind == kind) r,
    ];
    if (found.length > 1) {
      throw FormatException(
        'the Resources phase lists ${found.first.name} ${found.length} times: '
        '${found.map((r) => r.path).join(', ')}',
      );
    }
    return found.firstOrNull;
  }

  final frameworkInfo = only(ResourceKind.appFrameworkInfo);
  final privacy = only(ResourceKind.privacyManifest);
  return {
    'PkgInfo': pkgInfo(infoPlist),
    if (frameworkInfo != null)
      'AppFrameworkInfo.plist': appFrameworkInfoBinary(
        utf8.decode(bytesOf(frameworkInfo)),
      ),
    if (privacy != null) 'PrivacyInfo.xcprivacy': bytesOf(privacy),
  };
}
