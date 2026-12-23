// dart format width=120
//
// wincode_compile.dart: winCode's side of compare mode (docs/adr/0018-clean-room-catalog-compiler.md, section 3).
//
//   dart --packages=packages/wincode_core/.dart_tool/package_config.json tools/asset-recipe/wincode_compile.dart PREPARED
//
// It gives every catalog that PREPARED/catalogs.json lists to winCode's catalog compiler, and the changed copies that the
// controls use, and writes the answer to PREPARED/wincode/<id>/: result.json, and for a compiled catalog the files. Then
// `compare.py seal PREPARED` closes the folder and `compare.py run` compares it with actool on a Mac. It needs no Mac itself
// and it uses the compiler only through its public function.
import 'dart:convert';
import 'dart:io';

import 'package:wincode_core/wincode_core.dart';

const version = 'catalog compiler 1';

void compileAll(Directory prepared) {
  final plan = jsonDecode(File('${prepared.path}/catalogs.json').readAsStringSync()) as Map<String, Object?>;
  final catalogs = (plan['catalogs'] as List).cast<Map<String, Object?>>();
  final controls = plan['controls'] as Map<String, Object?>;
  final base = catalogs.firstWhere((catalog) => catalog['id'] == controls['base']);
  for (final catalog in [
    ...catalogs,
    // A control is the base catalog with one change, so it has the base's settings.
    for (final changed in (controls['changed'] as List).cast<Map<String, Object?>>())
      {...base, 'id': changed['id'], 'folder': changed['folder']},
  ]) {
    final out = Directory('${prepared.path}/wincode/${catalog['id']}')..createSync(recursive: true);
    Map<String, Object?> result;
    try {
      result = compileOne(prepared, catalog, out);
    } catch (error) {
      // One catalog on which the compiler fails never hides the others: the failure is its result.
      result = {'outcome': 'crashed', 'error': '$error'};
    }
    File('${out.path}/result.json').writeAsStringSync('${jsonEncode(result)}\n');
    stdout.writeln('${catalog['id']}: ${result['outcome']}');
  }
}

Map<String, Object?> compileOne(Directory prepared, Map<String, Object?> catalog, Directory out) {
  final result = compileCatalog(
    Directory('${prepared.path}/catalogs/${catalog['folder']}/Assets.xcassets'),
    deploymentTarget: catalog['minimum'] as String,
    devices: {...(catalog['devices'] as List).cast<String>()},
    developmentRegion: catalog['region'] as String?,
    appIcon: catalog['app_icon'] as String?,
    version: version,
  );
  switch (result) {
    case CompiledCatalog(:final assetsCar, :final iconPngs, :final partialInfoPlist):
      if (assetsCar != null) File('${out.path}/Assets.car').writeAsBytesSync(assetsCar);
      for (final MapEntry(:key, :value) in iconPngs.entries) {
        File('${out.path}/$key').writeAsBytesSync(value);
      }
      File('${out.path}/partial-Info.plist').writeAsBytesSync(partialInfoPlist);
      return {'outcome': 'compiled'};
    case CatalogOutOfScope(:final reason, :final probableMistakes):
      return {'outcome': 'out_of_scope', 'reason': reason, 'probable_mistakes': probableMistakes};
    case CatalogMistake(:final problem):
      return {'outcome': 'stop', 'problem': problem};
  }
}

// Self-test: the real compiler, on the public sample's app catalog and on small catalogs written here.

int selfTest() {
  var failures = 0;
  void expect(String name, bool condition, [Object? detail]) {
    stdout.writeln('${condition ? 'ok   ' : 'FAIL '}$name${condition || detail == null ? '' : '\n     $detail'}');
    if (!condition) failures++;
  }

  final tmp = Directory.systemTemp.createTempSync('wincode-compile-');
  try {
    void write(String path, String text) => File('${tmp.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    const info = '"info":{"author":"xcode","version":1}';
    void colour(String folder, String red) {
      write('catalogs/$folder/Assets.xcassets/Contents.json', '{$info}');
      write(
        'catalogs/$folder/Assets.xcassets/Tint.colorset/Contents.json',
        '{"colors":[{"color":{"color-space":"srgb","components":{"alpha":"1.000","blue":"0.600","green":"0.400",'
            '"red":"$red"}},"idiom":"universal"}],$info}',
      );
    }

    final sample = Directory.fromUri(Platform.script.resolve('../../samples/plugins_demo/ios/Runner/Assets.xcassets/'));
    for (final file in sample.listSync(recursive: true).whereType<File>()) {
      final relative = file.path.substring(sample.path.length).replaceAll(r'\', '/');
      File('${tmp.path}/catalogs/sample/Assets.xcassets/$relative')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(file.readAsBytesSync());
    }
    colour('tint', '0.200');
    colour('tint-changed', '0.204');
    colour('broken', '0.200');
    write('catalogs/broken/Assets.xcassets/Tint.colorset/Contents.json', '{"colors":[');
    Map<String, Object?> entry(String id, String folder, {String kind = 'bundle', List<String>? devices}) => {
      'id': id,
      'folder': folder,
      'kind': kind,
      'app_icon': kind == 'app' ? 'AppIcon' : null,
      'devices': devices ?? ['iphone', 'ipad'],
      'minimum': '15.0',
      'region': 'en',
    };
    write(
      'catalogs.json',
      jsonEncode({
        'format': 1,
        'controls': {
          'base': 'tint',
          'changed': [
            {'id': 'wrong-colour', 'folder': 'tint-changed'},
          ],
        },
        'catalogs': [
          entry('not-there', 'not-there'),
          entry('sample', 'sample', kind: 'app'),
          entry('tint', 'tint'),
          entry('ipad-only', 'tint', devices: ['ipad']),
          entry('no-icon-set', 'tint', kind: 'app'),
          entry('broken', 'broken'),
        ],
      }),
    );
    compileAll(tmp);

    Map<String, Object?> result(String id) {
      final file = File('${tmp.path}/wincode/$id/result.json');
      return file.existsSync()
          ? jsonDecode(file.readAsStringSync()) as Map<String, Object?>
          : {'outcome': 'no result.json'};
    }

    List<String> files(String id) {
      final folder = Directory('${tmp.path}/wincode/$id');
      return folder.existsSync() ? ([for (final f in folder.listSync()) f.uri.pathSegments.last]..sort()) : [];
    }

    expect('the public sample is compiled', result('sample')['outcome'] == 'compiled', result('sample'));
    expect(
      'its files are the four that actool makes, and result.json',
      files('sample').join(' ') ==
          'AppIcon60x60@2x.png AppIcon76x76@2x~ipad.png Assets.car partial-Info.plist result.json',
      files('sample'),
    );
    expect(
      'a colour set gives no loose PNG',
      files('tint').join(' ') == 'Assets.car partial-Info.plist result.json',
      files('tint'),
    );
    expect('a control is compiled from its own folder with the settings of the base catalog', () {
      if (result('wrong-colour')['outcome'] != 'compiled') return false;
      final base = File('${tmp.path}/wincode/tint/Assets.car').readAsBytesSync();
      return base.join(' ') != File('${tmp.path}/wincode/wrong-colour/Assets.car').readAsBytesSync().join(' ');
    }(), result('wrong-colour'));
    expect(
      'an iPad-only app is out of scope, with the reason and no file',
      result('ipad-only')['outcome'] == 'out_of_scope' &&
          (result('ipad-only')['reason'] as String).isNotEmpty &&
          files('ipad-only').join() == 'result.json',
      result('ipad-only'),
    );
    expect(
      'an app catalog without its icon set stops the user',
      result('no-icon-set')['outcome'] == 'stop',
      result('no-icon-set'),
    );
    expect(
      'broken JSON is out of scope, and a probable mistake that names the file',
      result('broken')['outcome'] == 'out_of_scope' &&
          '${result('broken')['probable_mistakes']}'.contains('Tint.colorset'),
      result('broken'),
    );
    expect(
      'a catalog that is not there gets a result, and the others are still compiled',
      files('not-there').join() == 'result.json',
    );
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('self-test: ${failures == 0 ? 'passed' : 'FAILED'}');
  return failures == 0 ? 0 : 1;
}

void main(List<String> args) {
  if (args.length == 1 && args[0] == '--self-test') {
    exitCode = selfTest();
  } else if (args.length == 1 && Directory(args[0]).existsSync()) {
    compileAll(Directory(args[0]));
  } else {
    stderr.writeln('usage: wincode_compile.dart PREPARED | --self-test');
    exitCode = 2;
  }
}
