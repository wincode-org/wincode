// The catalog compiler's version number and what that version makes from each sample catalog (ADR-0018, section 3). The
// build manifest names the version, so two outputs may never share one number. The inputs are generated, or the public
// sample's own, and the version's text in the files is "sample": only a change of the compiler changes a hash here.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

import '../tool/sample_catalogs.dart';

/// The version that made [_hashes]. When the output changes: raise `catalogCompilerVersion`, then write the new version
/// and the new hashes here, together.
const _version = '1';

/// For each sample catalog, the SHA-256 over the names and the SHA-256s of its files.
const _hashes = {
  'icon-opaque':
      'c15cf5923d409e2d05030770cadfd7e9f45f61e1612920dd969fab067d4f0175',
  'icon-transparent':
      '49209b8952b98d1909accad0e624a7f4d2876b8421d85f2efaead587dfc5bbd8',
  'icon-iphone-only':
      '7921a4b26a0433223778f638cf92a55fd154d1e39c7b18aa41e7b34062ab6ae7',
  'icon-grey':
      '4927d758628cd3a1b27f9f3586bcbb03d5973922a27c216a9e0788f8f06bd14c',
  'images-opaque':
      'e319ba30b2143825971775c8b337a44630382101785423101272c9f04735fbef',
  'images-transparent':
      'd65c4b14b64b95f1e69e616a4c9241e16da0deb8b7d92494343626d0de688b0b',
  'grey-with-alpha':
      'f75aa83a528ecaf45862fc6ae77e0765b6d78309b8f83ba6a0982044516edd5c',
  'flutter-launch-image':
      'abb06736955103ff2561213d2417514965fd29c87b33af8710ee3820dc861293',
  'two-colours':
      'e717a875dc2ed7ac4d4c29cc5e61f0abfd04b9392c3abc400536a6aff5272619',
  'one-name-starts-another':
      'f1304c6cd00c3b5ec2954c30f2a14888318eb1af4384e0f6cf43dcd89191908f',
  'all-together':
      'ae9ecf2c4a513b500da3dbdbc64f1702d017de0a8c2b1ae000e1bcb8d54e2808',
  'no-image-files':
      '5ede64cee936c2ba445a6550caa7e4e84a11abd2a4c4efcd914bece9d2aaa9cc',
  'public-sample':
      '212ec3c9553ff21646acaf9a9561fe105f709c071acd2f5a282f7f075bb561ed',
};

void main() {
  test('the output of the sample catalogs is that of the version number', () {
    final folder = Directory.systemTemp.createTempSync('wincode_version_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final now = {
      for (final sample in sampleCatalogs)
        sample.name: sha256
            .convert(
              utf8.encode(
                [
                  for (final MapEntry(key: name, value: bytes)
                      in sample
                          .compileIn(Directory('${folder.path}/${sample.name}'))
                          .entries)
                    '$name ${sha256.convert(bytes)}\n',
                ].join(),
              ),
            )
            .toString(),
    };
    expect(
      now,
      _hashes,
      reason:
          'the catalog compiler makes other files than version $_version did: raise the number '
          '(catalogCompilerVersion in lib/src/catalog_producer.dart), then pin the new hashes with it in this test',
    );
    expect(
      catalogCompilerVersion,
      _version,
      reason:
          'the number was raised: pin the output of version $catalogCompilerVersion in this test',
    );
  });
}
