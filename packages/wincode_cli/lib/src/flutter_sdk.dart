import 'dart:convert';
import 'dart:io';

/// The Flutter SDK that a command of this PC works with: `FLUTTER_ROOT`, else the one whose `flutter` comes first on
/// `PATH`. Null when there is neither.
Directory? flutterSdk(Map<String, String> environment) {
  final root = environment['FLUTTER_ROOT']?.trim() ?? '';
  if (root.isNotEmpty) return Directory(root);
  final (separator, command) = Platform.isWindows
      ? (';', 'flutter.bat')
      : (':', 'flutter');
  for (final folder in (environment['PATH'] ?? '').split(separator)) {
    if (folder.isNotEmpty && File('$folder/$command').existsSync()) {
      return Directory(folder).parent;
    }
  }
  return null;
}

/// The release of the Flutter SDK in [root], such as `3.47.5`, or null for one that never ran.
String? flutterSdkVersion(Directory root) {
  try {
    if (jsonDecode(
          File('${root.path}/bin/cache/flutter.version.json')
              .readAsStringSync(),
        )
        case {'frameworkVersion': final String v}) {
      return v;
    }
  } on Object {
    // An SDK that never ran.
  }
  return null;
}
