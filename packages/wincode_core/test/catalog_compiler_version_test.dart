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
const _version = '5';

/// For each sample catalog, the SHA-256 over the names and the SHA-256s of its files.
const _hashes = {
  'icon-opaque':
      'ab193db59ab11536fbfcfb2748e9c6e90ace64fc2f8260b5973a4f4c6f8b5cb8',
  'icon-transparent':
      'bc22b00a5b89de74f725883ee4c131b7557e609fdc1440215e9a8dbe70dc5fbc',
  'icon-iphone-only':
      'd80cd04717f61c8864d6b656319d08a305b9077c8ed30cf7518aa58de5f2c64a',
  'icon-grey':
      'a28080b314c91113a83fe6cffa1aa66024c8d192bb44469b0d49f8660f81cf91',
  'images-opaque':
      '379c078cc012565c9654f952fc9d2fe288d55fe2ba047d5e68b93abb7ba5382a',
  'images-transparent':
      '3dc8d2df987765c13b5ab328267734ed08eae61aea10d78fec63518aa63abaac',
  'grey-with-alpha':
      '1bdf98bf90c50b35010ea8647bd04c83b365ce77bb1084eca9d0be0ec16917f0',
  'flutter-launch-image':
      'c9046b4703a9e34e33e6d04104010478ee065756b418b451dd4a3fea06656b29',
  'two-colours':
      'e717a875dc2ed7ac4d4c29cc5e61f0abfd04b9392c3abc400536a6aff5272619',
  'one-name-starts-another':
      '8d384cb8c0214e6998f5e7331c7e166f6129e7687f6aa0eacddbc38db7f24ca5',
  'all-together':
      '4e08ad8bfd07dfe88ca175b197aa1ba61b46b33b3dd2603f65bc5aae5d0cab5c',
  'no-image-files':
      '5ede64cee936c2ba445a6550caa7e4e84a11abd2a4c4efcd914bece9d2aaa9cc',
  'public-sample':
      '8bb1c225ca1ce13864596d3c1aa84c83eb010547127891745bdd02b9939fb098',
  'small-images':
      'eafc8b41e034f47dde46e88f352f2bd330172c1e707ca10cd5414bd88fab6a08',
  'icon-opaque-grey':
      '195124e2ab62dc5bb84463502910cd19025f393bc43cc6dde817d3973379ff26',
  'icon-ipad-only':
      'dbc6ea895042aaf2aec7177a91a6aec4bca55da784b558424dd795b54bb55bfa',
  'icon-other-name':
      'a17c4a2b50d7c772594efeeb81fe170ce1d2ed7dce105368167541b547ee56ef',
  'icon-second-set':
      'ab193db59ab11536fbfcfb2748e9c6e90ace64fc2f8260b5973a4f4c6f8b5cb8',
  'icon-in-a-package':
      '5ede64cee936c2ba445a6550caa7e4e84a11abd2a4c4efcd914bece9d2aaa9cc',
  'icon-without-file':
      '4d859ff391419f5eec21dc0772af45037764c825b09cb5b0f5ee4358f37b89f9',
  'grey-opaque':
      'f04752697aee1dfe233347f6bc3c8477a9c7402f17ad67122182e89f3e4292c4',
  'grey-as-colour':
      'afec7a468dfc0462d31ff795195b5a44fe53f11eae33ba0a85f30b0b70b620dc',
  'colour-forms':
      '1679f0508ed9ea0bba6f170ae3fc652ddd56bb8a79b1afe4b4a032757c6ef765',
  'most-names':
      '6e8c2db833cf5aea57f03001a3b411e2dbbad5c4c2f1c21e6d23deaeae42bb94',
  'long-names':
      '91a4b79557fab8136e5e6a8c2d212a0dda9bfac484bbf4e6f86abc4cbc890598',
  'target-13-0':
      '2bc61c48a909da403e135279550dd38cb3715762f10ff1c9759ffcce5424fea5',
  'target-26-5':
      '00fae40296d743d901c2078d63b4c556259083dd86d28b95a314f252b2699508',
  'other-info':
      'e6ced0842178ac29f106e14503e1942c3a8528cde20be594f233bc3ebd04f248',
  'group-folder':
      '9f6f71948cd0c178698ff679639c1349d5f5c70434c7e88b8f976cad27f33133',
  'files-left-out':
      '379c078cc012565c9654f952fc9d2fe288d55fe2ba047d5e68b93abb7ba5382a',
  'image-slots':
      '3b3cf20d963caa410e3149a3b6dd962ffec75c4192db8b3ad2be9cae4bffaa3e',
  'colour-numbers':
      'd43ed5502636f5c6ad1596e6be06124f3e95b47c118219523de2a43a4765bc38',
  'grey-as-colour-forms':
      '37163d93ecd12d3e7012c89264cc1fbafc1890d9515543773b9792949d62e7a2',
  'target-15':
      '2842ef40751df0388150ccaff9bc30b7bbf18ff9defcf9ff2d084645ed14144a',
  'target-15-0-1':
      '9eae1ca269566cef10ea79d21e82c5d629ba14a685e29776d5c684eddbde8d55',
  'group-folders':
      '9f6f71948cd0c178698ff679639c1349d5f5c70434c7e88b8f976cad27f33133',
  'sets-without-file':
      '9f6f71948cd0c178698ff679639c1349d5f5c70434c7e88b8f976cad27f33133',
  'icon-upper-case':
      '6fc4c440dc261e315706af361acb1e68ed6bbf198212bd453a0f0f4ac1ccc587',
  'icon-more-sets':
      '4e08ad8bfd07dfe88ca175b197aa1ba61b46b33b3dd2603f65bc5aae5d0cab5c',
  'icon-each-size':
      'f8e22659554b3839c72837576e873d9d247051465af0f11d5f6e35c61992f7f3',
  'icon-each-size-iphone-only':
      'f8e22659554b3839c72837576e873d9d247051465af0f11d5f6e35c61992f7f3',
  'icon-launcher-icons':
      'ed7da53be003cdd67ced117248536ec2837bf12f80f46b5e90296c997f2bd234',
  'icon-launcher-icons-ipad-only':
      'ed7da53be003cdd67ced117248536ec2837bf12f80f46b5e90296c997f2bd234',
  'icon-each-size-transparent':
      '32592c2b358152de31757b925973c40a2aaca7f1ac7d3d8d0f3fea18991d7e69',
  'icon-each-size-grey':
      '516fd45907cdc6ebe62df71113277a2170129496eff7398268e20a4359fc9088',
  'icon-each-size-mixed':
      '3426c3678c56ec65350123fc0dca85abc2641563419c6f3a1be3604ac41a9823',
  'icon-flavors':
      '447c4654a585030b7fcc53d986203e6aafc0ec82b08600f75d7f1f27ff21a31d',
  'icon-in-a-group-folder':
      'ab193db59ab11536fbfcfb2748e9c6e90ace64fc2f8260b5973a4f4c6f8b5cb8',
  'alpha-forms':
      '28ef37e59b9d85e97d36205d92e9eef8fbab56381de229291d25472df71e75e2',
  'noise': 'fa6d567bd5be83f4e2b3b34ea92ab0acd18e262e4d30c07d4897407c19367279',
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
