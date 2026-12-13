import 'dart:convert';

import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

Map<String, Object?> pin(
  String identity, {
  String? version,
  String revision = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  String? branch,
  String kind = 'remoteSourceControl',
  String? location,
}) => {
  'identity': identity,
  'kind': kind,
  'location': location ?? 'https://example.com/org/$identity.git',
  'state': {'revision': revision, 'version': ?version, 'branch': ?branch},
};

/// A `Package.resolved` as SwiftPM writes it: [format] 2 has no hash of the manifests, 3 has.
String resolved(
  List<Map<String, Object?>> pins, {
  int format = 2,
  String? originHash,
}) => const JsonEncoder.withIndent('  ').convert({
  'originHash': ?(format == 3 ? (originHash ?? 'hash-one') : null),
  'pins': pins,
  'version': format,
});

void main() {
  group('readPackageResolved', () {
    test('reads the pins of format 2 and format 3, in the file order', () {
      for (final format in [2, 3]) {
        final pins = readPackageResolved(
          resolved([
            pin('zeta', version: '1.2.3'),
            pin('alpha', branch: 'main'),
          ], format: format),
        );
        expect(pins.map((p) => p.identity), ['zeta', 'alpha']);
        expect(pins.first.version, '1.2.3');
        expect(pins.first.label, '1.2.3');
        expect(pins.last.label, 'main');
        expect(pins.last.version, isNull);
      }
    });

    test('an app with no packages has no pins', () {
      expect(readPackageResolved(resolved([])), isEmpty);
    });

    test(
      'refuses format 1, a package pinned twice, and what is not a pin file',
      () {
        expect(
          () => readPackageResolved(
            '{"version": 1, "object": {"pins": []}, "pins": []}',
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('format 1 is not read'),
            ),
          ),
        );
        expect(
          () => readPackageResolved(resolved([pin('dup'), pin('dup')])),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('dup is pinned twice'),
            ),
          ),
        );
        for (final text in [
          'not json',
          '[]',
          '{"version": 2}',
          '{"version": 2, "pins": [{"identity": "x"}]}',
        ]) {
          expect(
            () => readPackageResolved(text),
            throwsFormatException,
            reason: text,
          );
        }
      },
    );
  });

  group('settlePins', () {
    final own = resolved([
      pin('one', version: '1.0.0'),
      pin('two', version: '2.0.0', revision: 'b' * 40),
    ]);

    test('an app with no pins gets what SwiftPM resolved, to be committed', () {
      final fresh = resolved([pin('one', version: '1.0.0')], format: 3);
      final decision = settlePins(resolved: fresh);
      expect(decision.action, PinsAction.write);
      expect(decision.text, fresh);
    });

    test("the app's file stays when SwiftPM resolved the same pins", () {
      // Another format, another order and another hash of the manifests are not a difference.
      final again = resolved([
        pin('two', version: '2.0.0', revision: 'b' * 40),
        pin('one', version: '1.0.0'),
      ], format: 3);
      final decision = settlePins(existing: own, resolved: again);
      expect(decision.action, PinsAction.keep);
      expect(decision.text, own);
    });

    test('an empty file stays when nothing is resolved', () {
      final empty = resolved([]);
      expect(
        settlePins(existing: empty, resolved: empty).action,
        PinsAction.keep,
      );
    });

    test('a package added since the file was written is named, and nothing is written', () {
      expect(
        () => settlePins(
          existing: own,
          resolved: resolved([
            pin('one', version: '1.0.0'),
            pin('two', version: '2.0.0', revision: 'b' * 40),
            pin('three', version: '3.1.0'),
          ]),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('added three 3.1.0'),
              contains(packageResolvedPath),
              contains('never changes'),
            ),
          ),
        ),
      );
    });

    test('a package that moved or went is named with both versions', () {
      expect(
        () => settlePins(
          existing: own,
          resolved: resolved([pin('one', version: '1.1.0')]),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('changed one 1.0.0 -> 1.1.0'),
              contains('removed two 2.0.0'),
            ),
          ),
        ),
      );
    });

    test('the same version at another revision is a difference', () {
      expect(
        () => settlePins(
          existing: own,
          resolved: resolved([
            pin('one', version: '1.0.0', revision: 'c' * 40),
            pin('two', version: '2.0.0', revision: 'b' * 40),
          ]),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('the same package from another place is a difference', () {
      expect(
        () => settlePins(
          existing: own,
          resolved: resolved([
            pin(
              'one',
              version: '1.0.0',
              location: 'https://example.net/fork/one.git',
            ),
            pin('two', version: '2.0.0', revision: 'b' * 40),
          ]),
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'a file that is not readable stops the build, whichever side it is',
      () {
        expect(
          () => settlePins(existing: 'garbage', resolved: own),
          throwsFormatException,
        );
        expect(() => settlePins(resolved: 'garbage'), throwsFormatException);
      },
    );
  });
}
