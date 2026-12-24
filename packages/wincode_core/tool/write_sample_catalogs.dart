// Writes the sample catalogs of tool/sample_catalogs.dart to a folder, to be checked with another reader than
// readAssetsCar before any macOS run (ADR-0018). Each gets a folder of its own, with its Assets.xcassets, the files that
// compileCatalog makes from it, and a text that says what they should hold. It runs in this package's folder.
//
//   dart run tool/write_sample_catalogs.dart <folder>
import 'dart:io';

import 'sample_catalogs.dart';

void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln('usage: dart run tool/write_sample_catalogs.dart <folder>');
    exit(64);
  }
  for (final sample in sampleCatalogs) {
    final folder = Directory('${arguments.single}/${sample.name}')
      ..createSync(recursive: true);
    final files = sample.compileIn(folder);
    files.forEach(
      (name, bytes) => File('${folder.path}/$name').writeAsBytesSync(bytes),
    );
    final icon = sample.iconName;
    final icons = [
      if (files.containsKey('${icon}60x60@2x.png')) ...[
        '${icon}60x60@2x.png, 120 x 120 pixels',
        '${icon}76x76@2x~ipad.png, 152 x 152 pixels',
      ],
    ];
    File('${folder.path}/what-it-should-hold.txt').writeAsStringSync(
      '${sample.name}\n\n${sample.about}\n\n'
      'winCode\'s catalog compiler made the other files here from Assets.xcassets, for iOS ${sample.deploymentTarget} '
      'and for ${sample.devices.length == 1 ? '${sample.devices.single} alone' : sample.devices.join(' and ')}, as ${sample.isApp ? 'the app\'s catalog' : 'a package\'s catalog'}.\n'
      '${files.containsKey('Assets.car') ? 'The three texts in Assets.car that name its tools are "winCode sample". Every bitmap is lzfse, in uncompressed blocks.\n' : ''}'
      '${icons.isEmpty ? 'There is no loose PNG, and the partial Info.plist is an empty dictionary.' : 'The loose PNGs: ${icons.join('; ')}.'}\n\n'
      '${sample.holds}',
    );
  }
}
