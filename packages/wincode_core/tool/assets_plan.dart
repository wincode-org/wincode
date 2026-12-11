/// The `plan` step of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md, sections 2 and 4).
///
///     dart run tool/assets_plan.dart --input wincode-assets.json --recipe recipe.json --repo . --out plan-out
///
/// Reads the input file, fetches each source, checks that it got the commit it asked for, copies the catalog folders to
/// `<out>/inputs/`, writes `<out>/plan.json`, and prints `inputs_sha256`. Under GitHub Actions it also appends
/// `inputs_sha256` and `short` (its first 12 characters) to `$GITHUB_OUTPUT`. Exit status: 0 done, 64 usage, 78 an
/// input that is refused (the reason is printed as an error). It needs git and tar, and no Mac.
library;

import 'dart:convert';
import 'dart:io';

import 'package:wincode_core/src/asset_inputs.dart';

Future<void> main(List<String> arguments) async {
  final options = <String, String>{};
  for (var i = 0; i + 1 < arguments.length; i += 2) {
    options[arguments[i]] = arguments[i + 1];
  }
  final input = options['--input'];
  final recipe = options['--recipe'];
  final out = options['--out'];
  if (arguments.length.isOdd ||
      input == null ||
      recipe == null ||
      out == null) {
    stderr.writeln(
      'usage: dart run tool/assets_plan.dart --input FILE --recipe FILE --out DIR [--repo DIR]',
    );
    exit(64);
  }
  try {
    final plan = await planAssetInputs(
      inputs: AssetInputs.parse(await File(input).readAsString()),
      recipeJson: await File(recipe).readAsString(),
      repoDir: Directory(options['--repo'] ?? '.').absolute,
      out: Directory(out).absolute,
    );
    await File('$out/plan.json').writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(plan.toJson())}\n',
    );
    final sha = plan.inputsSha256;
    stdout.writeln('inputs_sha256 $sha');
    final github = Platform.environment['GITHUB_OUTPUT'];
    if (github != null) {
      await File(github).writeAsString(
        'inputs_sha256=$sha\nshort=${sha.substring(0, 12)}\n',
        mode: FileMode.append,
      );
    }
  } on AssetInputsException catch (error) {
    stderr.writeln('::error::$error');
    exit(78);
  }
}
