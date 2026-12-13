import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'runner.dart';

/// A plugin of the app that has a Swift package, with where its files are on this PC.
class DiscoveredPlugin {
  const DiscoveredPlugin({required this.plugin, required this.source});

  /// The plugin as the generated plugin package and the registrant need it. Its `packagePath` is where the build host
  /// finds the plugin's copy, under the `packagesRoot` that [discoverSwiftPlugins] was given.
  final SwiftPlugin plugin;

  /// The plugin's folder on this PC, as `.flutter-plugins-dependencies` lists it: what a build copies to
  /// `<packagesRoot>/<basename>`.
  final String source;
}

/// The plugins of an iOS app that [SwiftPlugin] stands for, from the text of `.flutter-plugins-dependencies` (the file
/// `flutter pub get` writes next to `pubspec.yaml`) and each plugin's own `pubspec.yaml` (ADR-0017, section 1). They come
/// in the order the file lists them. Each plugin's copy is expected at `<packagesRoot>/<folder name>`, and its package at
/// `darwin/<name>` or `ios/<name>` below that, as flutter_tools places a plugin's Swift package.
///
/// - A plugin with no native code on iOS (`native_build` false: a plugin that is only Dart) has no package and is left
///   out.
/// - A plugin that is only a dev dependency is left out, as flutter_tools leaves it out of a release build.
/// - A plugin with native code and no `Package.swift` is a CocoaPods plugin, which winCode does not build (ADR-0003): it
///   throws a [FormatException] that names the plugin.
/// - A plugin with native code and no `pluginClass` for iOS throws too: an FFI-only plugin is not measured.
///
/// Throws a [FormatException] when the text is not what `flutter pub get` writes, or a plugin's `pubspec.yaml` cannot be
/// read.
List<DiscoveredPlugin> discoverSwiftPlugins(
  String pluginsDependencies, {
  required String packagesRoot,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(pluginsDependencies);
  } on FormatException catch (e) {
    throw FormatException('.flutter-plugins-dependencies: ${e.message}');
  }
  final entries = switch (decoded) {
    {'plugins': {'ios': final List<Object?> list}} => list,
    _ => throw const FormatException(
      '.flutter-plugins-dependencies: it lists no iOS plugins (expected "plugins" with an "ios" list)',
    ),
  };

  final found = <DiscoveredPlugin>[];
  final names = <String>{};
  for (final entry in entries) {
    if (entry case {
      'name': final String name,
      'path': final String path,
      'native_build': final bool nativeBuild,
    }) {
      if (!names.add(name)) {
        throw FormatException(
          '.flutter-plugins-dependencies: the iOS plugin $name is listed twice',
        );
      }
      final map = entry as Map<String, Object?>;
      if (!nativeBuild || map['dev_dependency'] == true) continue;
      final root = path.replaceFirst(RegExp(r'[\\/]+$'), '');
      final basename = root.split(RegExp(r'[\\/]')).last;
      final folder = map['shared_darwin_source'] == true ? 'darwin' : 'ios';
      if (!File('$root/$folder/$name/Package.swift').existsSync()) {
        throw FormatException(
          '$name has native code but no $folder/$name/Package.swift: it is a CocoaPods plugin, and winCode builds only '
          'Swift Package Manager plugins (ADR-0003). The cloud Mac lane builds such an app',
        );
      }
      found.add(
        DiscoveredPlugin(
          source: root,
          plugin: SwiftPlugin(
            name: name,
            basename: basename,
            packagePath: '$packagesRoot/$basename/$folder/$name',
            pluginClass: _pluginClass(name, root),
          ),
        ),
      );
    } else {
      throw const FormatException(
        '.flutter-plugins-dependencies: an iOS plugin has no name, path and native_build',
      );
    }
  }
  return found;
}

/// The iOS `pluginClass` of the plugin at [root], from its `pubspec.yaml`. The file may list other platforms with their
/// own classes, so only `flutter.plugin.platforms.ios` counts.
String _pluginClass(String name, String root) {
  final file = File('$root/pubspec.yaml');
  if (!file.existsSync()) {
    throw FormatException('$name: ${file.path} does not exist');
  }
  final Object? pubspec;
  try {
    pubspec = loadYaml(file.readAsStringSync());
  } on YamlException catch (e) {
    throw FormatException('$name: pubspec.yaml: ${e.message}');
  }
  if (pubspec case {
    'flutter': {
      'plugin': {
        'platforms': {'ios': {'pluginClass': final String pluginClass}},
      },
    },
  }) {
    return pluginClass;
  }
  throw FormatException(
    '$name has native code but its pubspec.yaml names no pluginClass for iOS (a plugin that is only an FFI package '
    'is not supported yet)',
  );
}
