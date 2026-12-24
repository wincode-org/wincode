import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'flutter_assets.dart';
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

/// The plugins of the iOS app in [app] that [SwiftPlugin] stands for, from its `.flutter-plugins-dependencies` (the file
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
/// Flutter writes the file only when one of the app's packages is a plugin. So an app without it has no plugins, unless
/// one of its resolved packages declares an iOS plugin: then the file is missing, and this throws a [FormatException]
/// that says to run `flutter pub get`.
///
/// Throws a [FormatException] when the file is not what `flutter pub get` writes, or a plugin's `pubspec.yaml` cannot be
/// read.
List<DiscoveredPlugin> discoverSwiftPlugins(
  Directory app, {
  required String packagesRoot,
}) {
  final file = File('${app.path}/.flutter-plugins-dependencies');
  if (!file.existsSync()) {
    final plugins = _resolvedIosPlugins(app);
    if (plugins.isEmpty) return const [];
    throw FormatException(
      '.flutter-plugins-dependencies is missing, and the app has iOS plugins (${plugins.join(', ')}): '
      'run flutter pub get in the app, which writes the file',
    );
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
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

/// The packages of the app in [app] whose `pubspec.yaml` declares an iOS plugin, from its
/// `.dart_tool/package_config.json`.
List<String> _resolvedIosPlugins(Directory app) {
  if (!File('${app.path}/.dart_tool/package_config.json').existsSync()) {
    throw const FormatException(
      'the app has no .dart_tool/package_config.json, so its plugins are not known: run flutter pub get in the app',
    );
  }
  final plugins = <String>[];
  for (final package in PackageRoots.read(app).roots.entries) {
    final pubspec = File('${package.value.path}/pubspec.yaml');
    // flutter_tools does not take such a package for a plugin either.
    if (!pubspec.existsSync()) continue;
    if (loadYaml(pubspec.readAsStringSync()) case {
      'flutter': {
        // The second form is the one from before a plugin named its platforms: it always has an iOS class.
        'plugin': {'platforms': {'ios': Map()}} || {'pluginClass': String()},
      },
    }) {
      plugins.add(package.key);
    }
  }
  return plugins;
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
