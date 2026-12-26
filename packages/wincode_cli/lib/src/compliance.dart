import 'dart:io';

import 'package:wincode_core/wincode_core.dart';

import 'config.dart';
import 'failure.dart';
import 'preflight.dart' show Finding;
import 'store.dart' show projectSettings;

/// Apple's page "Complying with Encryption Export Regulations".
const compliancePage =
    'https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations';

/// Why winCode only says that the export compliance answer is missing. It never says which answer is right either.
const complianceIsYours =
    'It is a legal declaration, so winCode never answers it for you.';

/// A warning when the `Info.plist` of the app's Xcode project does not answer Apple's export compliance question, so that
/// each build waits in App Store Connect for the answer. Null when it does, or when the project cannot be read, which
/// the build reports.
Finding? complianceWarning(WincodeConfig config) {
  const key = 'ITSAppUsesNonExemptEncryption';
  final String path;
  try {
    final ios = Directory('${config.file.parent.path}/ios');
    final file = projectSettings(config, ios)['INFOPLIST_FILE']!;
    path = 'ios/$file';
    final info = parsePlist(File('${ios.path}/$file').readAsStringSync());
    if (info is! PlistMap || info[key] is bool) return null;
  } on Object {
    return null;
  }
  return Finding.warn(
    'export-compliance',
    WincodeException(
      ExitCode.ok,
      'export-compliance-not-declared',
      '$path has no $key: after the upload, the build waits in App Store Connect for the export compliance answer, and '
          'is not in TestFlight before that',
      why: 'Apple asks which encryption an app uses. $complianceIsYours',
      next:
          'answer for each build in App Store Connect (TestFlight tab, Manage beside the build), or add the key $key '
          "with your answer to $path and commit it. Apple's page about the question: $compliancePage",
    ),
  );
}
