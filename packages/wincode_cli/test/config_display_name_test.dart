import 'dart:io';

import 'package:test/test.dart';
import 'package:wincode_cli/wincode_cli.dart';

/// ADR-0017, section 1: `display_name` and `bundle_id` give the app the identity of the app record it is signed for.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('config_display'));
  tearDown(() => dir.deleteSync(recursive: true));

  WincodeSettings load(String yaml) {
    final file = File('${dir.path}${Platform.pathSeparator}wincode.yaml')
      ..writeAsStringSync(yaml);
    return loadSettings(file.path);
  }

  String flat(String extra) =>
      'bundle_id: com.example.alpha\nteam_id: TEAM000001\n$extra';

  WincodeException failure(String yaml) {
    try {
      load(yaml);
    } on WincodeException catch (e) {
      expect(e.exitCode, ExitCode.config, reason: e.what);
      expect([e.why, e.next], everyElement(isNotEmpty));
      return e;
    }
    fail('no failure for:\n$yaml');
  }

  test('is read, with spaces and punctuation', () {
    expect(
      load(flat('display_name: "Demo App 2"\n')).apps.single.displayName,
      'Demo App 2',
    );
    expect(
      load(flat("display_name: 'Demo: the app'\n")).apps.single.displayName,
      'Demo: the app',
    );
  });

  test('is null when the file does not say', () {
    expect(load(flat('')).apps.single.displayName, isNull);
  });

  test('is a key of each app of a file of apps', () {
    final settings = load(
      'apps:\n'
      '  one:\n    bundle_id: com.example.one\n    team_id: TEAM000001\n    credentials: team-one\n    display_name: One\n'
      '  two:\n    bundle_id: com.example.two\n    team_id: TEAM000001\n    credentials: team-one\n',
    );
    expect(settings.app('one')!.displayName, 'One');
    expect(settings.app('two')!.displayName, isNull);
  });

  test('is per app by nature, so defaults does not take it', () {
    final e = failure(
      'defaults:\n  display_name: Shared\n'
      'apps:\n  one:\n    bundle_id: com.example.one\n    team_id: TEAM000001\n    credentials: team-one\n',
    );
    expect(e.what, contains('display_name'));
  });

  for (final (label, yaml, reason) in [
    ('empty', 'display_name: ""\n', 'display_name is not a name'),
    ('blank', 'display_name: "   "\n', 'display_name is not a name'),
    ('too long', 'display_name: "${'x' * 65}"\n', 'display_name is not a name'),
    (
      'a control character',
      'display_name: "a\\tb"\n',
      'display_name is not a name',
    ),
    (
      'a variable',
      'display_name: \'\$(PRODUCT_NAME)\'\n',
      'display_name is not a name',
    ),
    ('a number', 'display_name: 123\n', 'display_name must be text'),
  ]) {
    test('refuses $label', () {
      expect(failure(flat(yaml)).what, contains(reason));
    });
  }

  test('64 characters are allowed', () {
    expect(
      load(flat('display_name: "${'x' * 64}"\n')).apps.single.displayName,
      hasLength(64),
    );
  });
}
