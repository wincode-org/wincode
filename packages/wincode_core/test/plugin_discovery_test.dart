import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

/// A pub cache with made-up plugins, in a folder of its own for each test.
class Cache {
  Cache() : root = Directory.systemTemp.createTempSync('plugins_');

  final Directory root;

  String get path => root.path.replaceAll(r'\', '/');

  /// Makes `<name>-<version>` with a `pubspec.yaml` and, when [swiftPackage] is given (`darwin` or `ios`), its
  /// `Package.swift`. Returns the folder.
  String plugin(
    String name, {
    String version = '1.0.0',
    String? iosClass,
    String pubspec = '',
    String? swiftPackage,
  }) {
    final dir = Directory('$path/$name-$version')..createSync();
    File('${dir.path}/pubspec.yaml').writeAsStringSync(
      pubspec.isNotEmpty
          ? pubspec
          : '''
name: $name
version: $version
flutter:
  plugin:
    platforms:
      macos:
        pluginClass: MacPluginFor$name
${iosClass == null ? '' : '      ios:\n        pluginClass: $iosClass\n'}
''',
    );
    if (swiftPackage != null) {
      final package = Directory('${dir.path}/$swiftPackage/$name')
        ..createSync(recursive: true);
      File('${package.path}/Package.swift').writeAsStringSync('// swift');
    }
    return dir.path;
  }

  void delete() => root.deleteSync(recursive: true);
}

String listing(List<Map<String, Object?>> ios) => jsonEncode({
  'info':
      'This is a generated file; do not edit or check into version control.',
  'plugins': {'ios': ios, 'android': <Object?>[]},
  'dependencyGraph': <Object?>[],
  'version': '3.47.5',
});

Map<String, Object?> entry(
  String name,
  String path, {
  bool nativeBuild = true,
  bool? shared,
  bool? dev,
}) => {
  'name': name,
  'path': path,
  'native_build': nativeBuild,
  'shared_darwin_source': ?shared,
  'dependencies': <Object?>[],
  'dev_dependency': ?dev,
};

void main() {
  late Cache cache;
  setUp(() => cache = Cache());
  tearDown(() => cache.delete());

  List<DiscoveredPlugin> discover(List<Map<String, Object?>> entries) =>
      discoverSwiftPlugins(listing(entries), packagesRoot: '/build/pub');

  test('a shared Darwin plugin has its package in darwin/<name>', () {
    final path = cache.plugin(
      'alpha_ios',
      iosClass: 'AlphaPlugin',
      swiftPackage: 'darwin',
    );
    final found = discover([entry('alpha_ios', path, shared: true)]).single;
    expect(found.plugin.name, 'alpha_ios');
    expect(found.plugin.basename, 'alpha_ios-1.0.0');
    expect(found.plugin.pluginClass, 'AlphaPlugin');
    expect(
      found.plugin.packagePath,
      '/build/pub/alpha_ios-1.0.0/darwin/alpha_ios',
    );
    expect(found.source, path);
  });

  test('another plugin has its package in ios/<name>', () {
    final path = cache.plugin(
      'beta',
      version: '2.5.1',
      iosClass: 'BetaPlugin',
      swiftPackage: 'ios',
    );
    final found = discover([entry('beta', path)]).single;
    expect(found.plugin.packagePath, '/build/pub/beta-2.5.1/ios/beta');
    expect(found.plugin.basename, 'beta-2.5.1');
  });

  test('the class is the iOS one when other platforms name their own', () {
    final path = cache.plugin(
      'gamma',
      iosClass: 'GammaIOS',
      swiftPackage: 'darwin',
    );
    expect(
      discover([entry('gamma', path, shared: true)]).single.plugin.pluginClass,
      'GammaIOS',
    );
  });

  test('plugins come in the order the file lists them', () {
    final names = ['zeta', 'alpha', 'mid'];
    final entries = [
      for (final n in names)
        entry(n, cache.plugin(n, iosClass: '${n}Plugin', swiftPackage: 'ios')),
    ];
    expect(discover(entries).map((d) => d.plugin.name), names);
  });

  test('a plugin that is only Dart has no package and is left out', () {
    final dart = cache.plugin('dart_only', iosClass: null);
    final native = cache.plugin(
      'native',
      iosClass: 'NativePlugin',
      swiftPackage: 'ios',
    );
    final found = discover([
      entry('dart_only', dart, nativeBuild: false),
      entry('native', native),
    ]);
    expect(found.map((d) => d.plugin.name), ['native']);
  });

  test('a plugin that is only a dev dependency is left out', () {
    final path = cache.plugin(
      'tooling',
      iosClass: 'ToolingPlugin',
      swiftPackage: 'ios',
    );
    expect(discover([entry('tooling', path, dev: true)]), isEmpty);
    expect(discover([entry('tooling', path, dev: false)]), hasLength(1));
  });

  test(
    'a path that ends in a separator, of either kind, gives the folder name',
    () {
      final path = cache.plugin('delta', iosClass: 'D', swiftPackage: 'ios');
      for (final listed in ['$path/', '$path\\', path.replaceAll('/', r'\')]) {
        final found = discover([entry('delta', listed)]).single;
        expect(found.plugin.basename, 'delta-1.0.0', reason: listed);
      }
    },
    skip: Platform.isWindows ? false : 'a backslash is a file name on this OS',
  );

  test(
    'a plugin with native code and no Package.swift is a CocoaPods plugin',
    () {
      final path = cache.plugin('pods_only', iosClass: 'PodsPlugin');
      expect(
        () => discover([entry('pods_only', path)]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              startsWith(
                'pods_only has native code but no ios/pods_only/Package.swift',
              ),
              contains('CocoaPods'),
              contains('ADR-0003'),
            ),
          ),
        ),
      );
    },
  );

  test('a package in the wrong folder is not found there', () {
    final path = cache.plugin('misplaced', iosClass: 'M', swiftPackage: 'ios');
    expect(
      () => discover([entry('misplaced', path, shared: true)]),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('darwin/misplaced/Package.swift'),
        ),
      ),
    );
  });

  test('native code with no iOS pluginClass is refused', () {
    final path = cache.plugin('ffi_only', swiftPackage: 'ios');
    expect(
      () => discover([entry('ffi_only', path)]),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(startsWith('ffi_only '), contains('pluginClass')),
        ),
      ),
    );
  });

  test(
    'a pubspec that is missing or is not YAML is refused with the plugin',
    () {
      final missing = cache.plugin(
        'nofile',
        iosClass: 'N',
        swiftPackage: 'ios',
      );
      File('$missing/pubspec.yaml').deleteSync();
      expect(
        () => discover([entry('nofile', missing)]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('nofile: '),
          ),
        ),
      );
      final broken = cache.plugin(
        'broken',
        pubspec: 'flutter: [unclosed',
        swiftPackage: 'ios',
      );
      expect(
        () => discover([entry('broken', broken)]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('broken: pubspec.yaml: '),
          ),
        ),
      );
    },
  );

  test('a plugin listed twice, and a file that is not the one flutter pub get writes', () {
    final path = cache.plugin('twice', iosClass: 'T', swiftPackage: 'ios');
    expect(
      () => discover([entry('twice', path), entry('twice', path)]),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('twice is listed twice'),
        ),
      ),
    );
    for (final text in [
      'not json',
      '{}',
      '{"plugins": {"android": []}}',
      '{"plugins": {"ios": [{"name": "x"}]}}',
    ]) {
      expect(
        () => discoverSwiftPlugins(text, packagesRoot: '/b'),
        throwsFormatException,
        reason: text,
      );
    }
  });

  test('no plugins is an empty list', () {
    expect(discover([]), isEmpty);
  });

  test('the result feeds the generated plugin package and the registrant', () {
    final path = cache.plugin(
      'epsilon',
      iosClass: 'EpsilonPlugin',
      swiftPackage: 'ios',
    );
    final plugins = [
      for (final d in discover([entry('epsilon', path)])) d.plugin,
    ];
    expect(
      generatedPluginPackageManifest(plugins, deploymentTarget: '15.0'),
      contains('.package(name: "epsilon", path: "../.packages/epsilon-1.0.0")'),
    );
    expect(generatedPluginRegistrant(plugins), contains('EpsilonPlugin'));
  });
}
