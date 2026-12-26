// The storyboards of the app, which the pc lane never ships (ADR-0011, rule 3): the one of the view controller, and the
// launch screen (ADR-0022). Only Flutter's own, untouched, pass.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import 'pc_build_steps.dart' show PcBuildException;
import 'plist.dart';
import 'png.dart';
import 'resources_phase.dart';

/// The SHA-256 of the launch storyboard of Flutter's app template, with LF line ends: one centred `LaunchImage` on
/// white. Its text did not change between August 2017 (flutter/flutter #11505) and Flutter 3.47.5.
const _launchTemplate =
    '857e61203b3deafb05766d8fcda898b86a7cb6f3d5e385ecc9926c4d698215e9';

/// The SHA-256 of `Main.storyboard` of Flutter's app template, with LF line ends: one `FlutterViewController` and nothing
/// else. Its text is the same in every release from July 2016 (flutter/flutter #4841) to Flutter 3.47.7.
const _mainTemplate =
    'fd367b6c43006d61b730f674970dd48b9f662c8f2264e52ffc1558102a2c9f2d';

/// The colour set that [addLaunchColour] writes. The name is winCode's own, so that no set of an app has it.
const _launchColour = 'PcLaneLaunchBackground';

/// Stops on a storyboard in [resources], the Resources phase of the app's target, that holds more than Flutter's own: the
/// pc lane makes only Flutter's view controller, in code, so the app would lose the rest without a word. [info] is the
/// app's `Info.plist`, at the path [infoPlist] from [ios]. The launch storyboard that it names is for
/// [templateLaunchScreen], and a nib file that it names is not shipped either.
void requireTemplateStoryboards({
  required Directory ios,
  required PlistMap info,
  required String infoPlist,
  required List<ResourceEntry> resources,
}) {
  if (info.containsKey('NSMainNibFile')) {
    throw PcBuildException(
      'ios/$infoPlist names a nib file (NSMainNibFile). The pc lane ships none (ADR-0011) and makes the window in code, '
      'so the app would lose what the nib file holds',
      next:
          "take the key out of ios/$infoPlist: Flutter's template has none. If the app needs the nib file, build it with "
          'the cloud Mac lane (--lane mac).',
    );
  }
  for (final entry in resources) {
    if (entry.kind != ResourceKind.storyboard ||
        entry.name == '${info['UILaunchStoryboardName']}.storyboard') {
      continue;
    }
    final file = File('${ios.path}/${entry.path}');
    // An app with its own UILaunchScreen can still have the template's launch storyboard, which nothing uses any more.
    if (_isTemplate(file, _mainTemplate) ||
        _isTemplate(file, _launchTemplate)) {
      continue;
    }
    // Flutter makes it in no language but `Base`.
    final isMain =
        entry.name == 'Main.storyboard' &&
        !RegExp(r'/(?!Base\.)[^/]+\.lproj/').hasMatch(entry.path);
    throw PcBuildException(
      "ios/${entry.path} is not ${isMain ? 'the one of' : 'in'} Flutter's template. The pc lane ships no storyboard (ADR-0011) and makes "
      "Flutter's own view controller in code, so the app would lose ${_whatIsIn(file.readAsStringSync())}",
      next:
          '${isMain ? "if the app does not need the change, put Flutter's file back: delete ios/${entry.path}, run "
                    "flutter create --platforms ios . in the app's folder, and commit" : 'if the app does not need it, '
                    'take ios/${entry.path} out of the Runner target, and commit'}. If it does, build the app with the '
          'cloud Mac lane (--lane mac), which keeps the storyboard.',
    );
  }
}

/// What [storyboard], the text of a storyboard file, has that Flutter's template has not, for a message.
String _whatIsIn(String storyboard) {
  const nothing =
      'what was changed in it. winCode sees no other view controller, view or connection there, so perhaps Xcode only '
      'saved the file again';
  final Iterable<XmlElement> all;
  try {
    all = XmlDocument.parse(storyboard).descendantElements.toList();
  } on XmlException {
    return nothing;
  }
  final views = {
    for (final e in all)
      if (e.parentElement?.localName == 'subviews') e.localName,
  };
  final found = [
    for (final e in all)
      if (e.getAttribute('sceneMemberID') == 'viewController' &&
          e.getAttribute('customClass') != 'FlutterViewController')
        'the ${switch (e.getAttribute('customClass')) {
          final name? => 'view controller $name',
          null => e.localName,
        }}',
    if (views.isNotEmpty) 'the views in it (${views.join(', ')})',
    if (all.any((e) => e.localName == 'connections'))
      'its outlets, actions and segues',
  ];
  return found.isEmpty ? nothing : found.join(', and ');
}

/// The `UILaunchScreen` that the pc lane makes for an app whose launch screen is the untouched one of Flutter's template
/// (ADR-0022), or null when the app's `Info.plist` has its own. Any other launch screen throws a [PcBuildException] that
/// says what to add to the `Info.plist`, because the pc lane ships no storyboard (ADR-0011 rule 3).
///
/// [info] is the `Info.plist` at the path [infoPlist] from [ios], and [resources] the Resources phase of the app's target. The
/// colour that the result names must be in the compiled catalog: [addLaunchColour] puts it into the build's copy, which
/// only the [catalogCompiler] reads.
PlistMap? templateLaunchScreen({
  required Directory ios,
  required PlistMap info,
  required String infoPlist,
  required List<ResourceEntry> resources,
  required bool catalogCompiler,
}) {
  if (info['UILaunchScreen'] is PlistMap) return null;
  final name = info['UILaunchStoryboardName'];
  final storyboards = [
    for (final e in resources)
      if (e.path.split('/').last == '$name.storyboard') e.path,
  ];
  final changed = storyboards
      .where((path) => !_isTemplate(File('${ios.path}/$path'), _launchTemplate))
      .firstOrNull;
  final catalogs = [
    for (final e in resources)
      if (e.kind == ResourceKind.catalog) Directory('${ios.path}/${e.path}'),
  ];
  final problem = switch (changed) {
    _ when name == null => 'ios/$infoPlist names no launch screen',
    _ when storyboards.isEmpty =>
      'ios/$infoPlist names the launch storyboard $name, which is not in the Resources phase of the app',
    final path? =>
      "ios/$path is not the launch screen of Flutter's template any more",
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

/// Whether [storyboard] is the file of Flutter's template with the SHA-256 [template].
bool _isTemplate(File storyboard, String template) {
  final text = storyboard.readAsStringSync().replaceAll('\r\n', '\n');
  return '${sha256.convert(utf8.encode(text))}' == template;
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
