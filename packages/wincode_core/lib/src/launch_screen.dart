import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'pc_build_steps.dart' show PcBuildException;
import 'plist.dart';
import 'png.dart';
import 'resources_phase.dart';

/// The SHA-256 of the launch storyboard of Flutter's app template, with LF line ends: one centred `LaunchImage` on
/// white. Its text did not change between August 2017 (flutter/flutter #11505) and Flutter 3.47.5.
const _templateStoryboard =
    '857e61203b3deafb05766d8fcda898b86a7cb6f3d5e385ecc9926c4d698215e9';

/// The colour set that [addLaunchColour] writes. The name is winCode's own, so that no set of an app has it.
const _launchColour = 'PcLaneLaunchBackground';

/// The `UILaunchScreen` that the pc lane makes for an app whose launch screen is the untouched one of Flutter's template
/// (ADR-0022), or null when the app's `Info.plist` has its own. Any other launch screen throws a [PcBuildException] that
/// says what to add to the `Info.plist`, because the pc lane ships no storyboard (ADR-0011 rule 3).
///
/// [infoPlist] is the path of the `Info.plist` from [ios], and [resources] the Resources phase of the app's target. The
/// colour that the result names must be in the compiled catalog: [addLaunchColour] puts it into the build's copy, which
/// only the [catalogCompiler] reads.
PlistMap? templateLaunchScreen({
  required Directory ios,
  required String infoPlist,
  required List<ResourceEntry> resources,
  required bool catalogCompiler,
}) {
  final info =
      parsePlist(File('${ios.path}/$infoPlist').readAsStringSync()) as PlistMap;
  if (info['UILaunchScreen'] is PlistMap) return null;
  final name = info['UILaunchStoryboardName'];
  final storyboard = resources
      .where((e) => e.path.split('/').last == '$name.storyboard')
      .firstOrNull;
  final catalogs = [
    for (final e in resources)
      if (e.kind == ResourceKind.catalog) Directory('${ios.path}/${e.path}'),
  ];
  final problem = switch (storyboard) {
    _ when name == null => 'ios/$infoPlist names no launch screen',
    null =>
      'ios/$infoPlist names the launch storyboard $name, which is not in the Resources phase of the app',
    _ when !_isTemplate(File('${ios.path}/${storyboard.path}')) =>
      "ios/${storyboard.path} is not the launch screen of Flutter's template any more",
    _ when !catalogs.every(_hasClearLaunchImage) => "the pictures of LaunchImage are not those of Flutter's template any more",
    _ when !catalogCompiler || catalogs.isEmpty =>
      "the launch screen of Flutter's template needs a white background in the app's asset catalog, and winCode does "
          'not make that catalog',
    _ => null,
  };
  if (problem != null) throw launchScreenProblem(problem, infoPlist: infoPlist);
  return {'UIColorName': _launchColour};
}

/// The stop for a launch screen that the pc lane does not make itself: [problem], and what to add to [infoPlist].
PcBuildException launchScreenProblem(
  String problem, {
  required String infoPlist,
}) => PcBuildException(
  "$problem. The pc lane makes only that of Flutter's template, because it ships no storyboard (ADR-0011)",
  next:
      '''
describe the launch screen in ios/$infoPlist: add this inside the outer <dict>, and commit it.

    <key>UILaunchScreen</key>
    <dict>
      <key>UIColorName</key>
      <string>LaunchBackground</string>
      <key>UIImageName</key>
      <string>LaunchImage</string>
    </dict>

  LaunchBackground is a colour set and LaunchImage an image set of the app's asset catalog: write the names of yours.
  Without UIColorName the background is white, and black in dark mode. Without UIImageName there is no picture.
  packages/wincode_cli/README.md, "Launch screen", has a colour set to copy.''',
);

/// Writes the white background of Flutter's launch screen into [catalog], the build's own copy of the app's catalog. It
/// has no dark variant, as the literal white of the storyboard has none.
void addLaunchColour(Directory catalog) =>
    File('${catalog.path}/$_launchColour.colorset/Contents.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'colors': [
            {
              'color': {
                'color-space': 'srgb',
                'components': {
                  for (final c in ['alpha', 'blue', 'green', 'red']) c: '1.000',
                },
              },
              'idiom': 'universal',
            },
          ],
          'info': {'author': 'xcode', 'version': 1},
        }),
      );

bool _isTemplate(File storyboard) {
  final text = storyboard.readAsStringSync().replaceAll('\r\n', '\n');
  return '${sha256.convert(utf8.encode(text))}' == _templateStoryboard;
}

/// Whether [catalog] has no `LaunchImage`, or one that shows nothing, as Flutter's template has it. How iOS lays out a
/// picture that `UILaunchScreen` names is not measured, so an app's own picture is not taken over (ADR-0022).
bool _hasClearLaunchImage(Directory catalog) => catalog
    .listSync(recursive: true)
    .whereType<File>()
    .where(
      (f) =>
          f.parent.uri.pathSegments.reversed.skip(1).first ==
              'LaunchImage.imageset' &&
          !f.path.endsWith('Contents.json') &&
          !f.path.endsWith('.md'),
    )
    .every(_isClear);

bool _isClear(File picture) {
  try {
    final rgba = decodePng(picture.readAsBytesSync()).rgba;
    return [for (var i = 3; i < rgba.length; i += 4) rgba[i]]
        .every((alpha) => alpha == 0);
  } on Exception {
    return false;
  }
}
