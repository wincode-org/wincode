// Writes the sample catalogs of tool/sample_catalogs.dart to a folder, to be checked with another reader than
// readAssetsCar before any macOS run (ADR-0018). Each gets a folder of its own, with its Assets.car, the Assets.xcassets
// it was made from, and a text that says what it should hold.
//
//   dart run tool/write_sample_catalogs.dart <folder>
import 'dart:convert';
import 'dart:io';

import 'sample_catalogs.dart';

void main(List<String> arguments) {
  if (arguments.length != 1) {
    stderr.writeln('usage: dart run tool/write_sample_catalogs.dart <folder>');
    exit(64);
  }
  for (final sample in sampleCatalogs) {
    void write(String path, List<int> bytes) =>
        File('${arguments.single}/${sample.name}/$path')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
    void writeContents(String folder, Map<String, Object> contents) => write(
      'Assets.xcassets/${folder}Contents.json',
      utf8.encode(
        '${const JsonEncoder.withIndent('  ').convert({
          ...contents,
          'info': {'author': 'wincode', 'version': 1},
        })}\n',
      ),
    );

    write('Assets.car', sample.assetsCar());
    write(
      'what-it-should-hold.txt',
      utf8.encode(
        '${sample.name}\n\n${sample.about}\n\n'
        'winCode\'s writer made Assets.car from Assets.xcassets, for iOS 15.0 '
        'and ${sample.ipad ? 'for iphone and ipad' : 'for iphone alone'}.\n'
        'The three texts that name its tools are "winCode sample". Every bitmap '
        'is lzfse, in uncompressed blocks.\n\n'
        '${sample.holds}',
      ),
    );
    writeContents('', const {});
    for (final (set: _, :folder, :contents, :images) in sample.sets) {
      writeContents('$folder/', contents);
      images.forEach(
        (name, png) => write('Assets.xcassets/$folder/$name', png),
      );
    }
  }
}
