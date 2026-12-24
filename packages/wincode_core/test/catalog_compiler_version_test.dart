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
const _version = '4';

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
      '76cb05acd69db121da3e7b372ef7114d0914f0fa62ca0108fa0f049dceaaf148',
  'images-transparent':
      '96e9e44089530bfae806154a1662d4eaeeb83490fe0f9bf1a4f4118132d49bd0',
  'grey-with-alpha':
      '0e50346e05a67502ff0f7ac5765b7d0ac55f3d06164fa9cc873e6aa98649e3e9',
  'flutter-launch-image':
      '338c20e2c8ec63b31522e0b90f1ee4b573a7d6e3a33c9eb93f2b5592c96e0dbc',
  'two-colours':
      'e717a875dc2ed7ac4d4c29cc5e61f0abfd04b9392c3abc400536a6aff5272619',
  'one-name-starts-another':
      'e4f4ca291f186edc52c30385e08ab11d9d3bb9d13f315b6f993490a00b758e81',
  'all-together':
      'fcaa5a929c28cf9ea0ea7232dc5f0c750ec9cffb541af455b528ffde20dad113',
  'no-image-files':
      '5ede64cee936c2ba445a6550caa7e4e84a11abd2a4c4efcd914bece9d2aaa9cc',
  'public-sample':
      '212ec3c9553ff21646acaf9a9561fe105f709c071acd2f5a282f7f075bb561ed',
  'small-images':
      '9458ecaa5c53025c5ba6471cf519ab129e80cad50953ab0193d9d2b09ef90292',
  'icon-opaque-grey':
      'a51e065e75eef6053106e5263c8cda5157aa6a9e7b9ba5685b00dfcde26c8692',
  'icon-ipad-only':
      '042eb04408128f7a3622198742514618e786ae7e46457bef3c5b773eff242155',
  'icon-other-name':
      '5d3ce598b7d0d9fd7a9dae63c2099c228cd21a8cf6d4a69977275a9aa00515d6',
  'icon-second-set':
      'c15cf5923d409e2d05030770cadfd7e9f45f61e1612920dd969fab067d4f0175',
  'icon-in-a-package':
      '5ede64cee936c2ba445a6550caa7e4e84a11abd2a4c4efcd914bece9d2aaa9cc',
  'icon-without-file':
      '4d859ff391419f5eec21dc0772af45037764c825b09cb5b0f5ee4358f37b89f9',
  'grey-opaque':
      '13db6aa98e7936308e820b83ed3b8144e4ae04db37642d6b0caa6c2842424236',
  'grey-as-colour':
      '9ac1d267b0e2645b7d7868bb1ab54f1194aa598d6747fc396e091ffd42dd2519',
  'colour-forms':
      '1679f0508ed9ea0bba6f170ae3fc652ddd56bb8a79b1afe4b4a032757c6ef765',
  'most-names':
      '6e8c2db833cf5aea57f03001a3b411e2dbbad5c4c2f1c21e6d23deaeae42bb94',
  'long-names':
      '50fbc89e9f03dab66f5171db04a53fa7ecbd5d44681cfd9d0a08543555fa659c',
  'target-13-0':
      '28aab202c346f705daee433d06271ac47aba08d5fe9ae0af599e9bed717a2095',
  'target-26-5':
      '633dfbd3b3128a544f11195dbc40e8f117ee2b303fd45d53e95d5da664fa6829',
  'other-info':
      'e6ced0842178ac29f106e14503e1942c3a8528cde20be594f233bc3ebd04f248',
  'group-folder':
      'f40fd69bbca97d96db206acd8ef64629effc8411523f39d01bbe3c3afee1e6a7',
  'files-left-out':
      '76cb05acd69db121da3e7b372ef7114d0914f0fa62ca0108fa0f049dceaaf148',
  'image-slots':
      'cbb7e70f37274f9e0d227b3a565eda80d959d9b73553b78b1f93f67788908609',
  'colour-numbers':
      'd43ed5502636f5c6ad1596e6be06124f3e95b47c118219523de2a43a4765bc38',
  'grey-as-colour-forms':
      'ba10c46ea167c92be27dc4cac951e646d3badc9690958188b12adffbfa10afee',
  'target-15':
      '2842ef40751df0388150ccaff9bc30b7bbf18ff9defcf9ff2d084645ed14144a',
  'target-15-0-1':
      '9eae1ca269566cef10ea79d21e82c5d629ba14a685e29776d5c684eddbde8d55',
  'group-folders':
      'f40fd69bbca97d96db206acd8ef64629effc8411523f39d01bbe3c3afee1e6a7',
  'sets-without-file':
      'f40fd69bbca97d96db206acd8ef64629effc8411523f39d01bbe3c3afee1e6a7',
  'icon-upper-case':
      '4dc8d5cf4fb95d86b8b9c80ff65655410d1bb0fb0598134791fcd87ce0d78a7e',
  'icon-more-sets':
      'fcaa5a929c28cf9ea0ea7232dc5f0c750ec9cffb541af455b528ffde20dad113',
  'icon-each-size':
      'd01e2acb67eb18f9d1c3a201509dcc7cbfc70447c08f98563aad2113a525053d',
  'icon-each-size-iphone-only':
      'd01e2acb67eb18f9d1c3a201509dcc7cbfc70447c08f98563aad2113a525053d',
  'icon-launcher-icons':
      '734a8e1d8533d2a976064c836b3136583b19cea368d8b0879098257f2e8c6f08',
  'icon-launcher-icons-ipad-only':
      '734a8e1d8533d2a976064c836b3136583b19cea368d8b0879098257f2e8c6f08',
  'icon-each-size-transparent':
      'bf339fd056969adf55dfc259d1935d50662d8c6a6d8c2c1176aafee7040c6b55',
  'icon-each-size-grey':
      '2b391f4c8405f23642ee0462766353c5e94d9950e93208876d8a69600b46e328',
  'icon-each-size-mixed':
      'c27f2de46f031ad16caefcf4d9cbc9029c0e0d252d7d251f4e1da764b2e90879',
  'icon-flavors':
      'b00ec78e7e192781eb6b0cf4fc8e77fa3bb89dbf985059af4e8de0c7198f5a40',
  'icon-in-a-group-folder':
      'c15cf5923d409e2d05030770cadfd7e9f45f61e1612920dd969fab067d4f0175',
  'alpha-forms':
      '28ef37e59b9d85e97d36205d92e9eef8fbab56381de229291d25472df71e75e2',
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
