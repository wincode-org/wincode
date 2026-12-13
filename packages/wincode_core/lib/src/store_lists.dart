// The names that the store rules of `wincode doctor --store` look for (ADR-0017, section 2). They are lists of names, not
// Apple software.
//
// **Where each list comes from, and when it was checked.**
//
// - `requiredReasonApis` is Apple's page for the `NSPrivacyAccessedAPIType` key of a privacy manifest (Bundle Resources,
//   "NSPrivacyAccessedAPIType"; the page that "Describing use of required reason API" points to). The maintainer's
//   assistant checked the lists against the page on 2026-12-13, and the coding agent read the page's documentation data
//   (the JSON that developer.apple.com serves for it) on 2026-12-13: the two agree except for three entries, which the
//   page lists under `DiskSpace` as well as under `FileTimestamp`: `getattrlist`, `fgetattrlist` and `getattrlistat`. The
//   list here is the page's, with those three under both.
// - The keys of `purposeStringClasses` were checked, name by name, against Apple's "Protected resources" page (Information
//   Property List) on 2026-12-13, through the same data. Every one is on the page. `NSCalendarsUsageDescription` is
//   marked deprecated there, and is kept for apps that still target an iOS before 17.
// - **The classes in `purposeStringClasses` are winCode's own reading.** Apple publishes no list of the classes that
//   reach a protected resource, so this table is a guess at which reference in a binary means a use, and the rule that
//   uses it only warns. Build 18, which App Store Connect processed as valid, refers to two of these classes without
//   their keys.

/// The APIs of each required reason category, as Apple's `NSPrivacyAccessedAPIType` page spells them. An app that uses
/// one needs a privacy manifest that declares its category, and App Store Connect has refused an upload that uses one
/// without it since 2024-05-01.
const requiredReasonApis = <String, List<String>>{
  'NSPrivacyAccessedAPICategoryFileTimestamp': [
    'FileAttributeKey.creationDate',
    'FileAttributeKey.modificationDate',
    'UIDocument.fileModificationDate',
    'URLResourceKey.contentModificationDateKey',
    'URLResourceKey.creationDateKey',
    'getattrlist(_:_:_:_:_:)',
    'getattrlistbulk(_:_:_:_:_:)',
    'fgetattrlist(_:_:_:_:_:)',
    'stat',
    'fstat(_:_:)',
    'fstatat(_:_:_:_:)',
    'lstat(_:_:)',
    'getattrlistat(_:_:_:_:_:_:)',
  ],
  'NSPrivacyAccessedAPICategorySystemBootTime': [
    'ProcessInfo.systemUptime',
    'mach_absolute_time()',
  ],
  'NSPrivacyAccessedAPICategoryDiskSpace': [
    'URLResourceKey.volumeAvailableCapacityKey',
    'URLResourceKey.volumeAvailableCapacityForImportantUsageKey',
    'URLResourceKey.volumeAvailableCapacityForOpportunisticUsageKey',
    'URLResourceKey.volumeTotalCapacityKey',
    'FileAttributeKey.systemFreeSize',
    'FileAttributeKey.systemSize',
    'statfs(_:_:)',
    'statvfs(_:_:)',
    'fstatfs(_:_:)',
    'fstatvfs(_:_:)',
    'getattrlist(_:_:_:_:_:)',
    'fgetattrlist(_:_:_:_:_:)',
    'getattrlistat(_:_:_:_:_:_:)',
  ],
  'NSPrivacyAccessedAPICategoryActiveKeyboards': [
    'UITextInputMode.activeInputModes',
  ],
  'NSPrivacyAccessedAPICategoryUserDefaults': ['UserDefaults'],
};

/// What a Mach-O file's import table shows of [requiredReasonApis]: the symbol it imports, and the categories that
/// declare an API behind it (any one will do, since `getattrlist` is in two). They are the C functions of the list, named
/// with the underscore that Mach-O gives them, and `UserDefaults`, which is the class `NSUserDefaults`. The members of
/// Swift and Objective-C types (`systemUptime`, `activeInputModes`, the keys of `URL` and `FileAttributeKey`) are called
/// through a selector, which leaves no import to find.
final Map<String, List<String>> requiredReasonImports = () {
  final out = <String, List<String>>{};
  for (final MapEntry(key: category, value: apis)
      in requiredReasonApis.entries) {
    for (final api in apis) {
      final name = api.split('(').first;
      if (name.contains('.')) continue;
      final symbol = name == 'UserDefaults'
          ? r'_OBJC_CLASS_$_NSUserDefaults'
          : '_$name';
      (out[symbol] ??= []).add(category);
    }
  }
  return out;
}();

/// The Objective-C classes whose reference in a binary means that the app may use a protected resource, with the
/// `Info.plist` keys that explain the use (any one will do; the first is the one a message names), by the resource's
/// name. The keys are Apple's; the choice of classes is winCode's own reading, and only warns.
const purposeStringClasses = <String, ({String resource, List<String> keys})>{
  'AVCaptureDevice': (
    resource: 'the camera',
    keys: ['NSCameraUsageDescription'],
  ),
  'AVAudioRecorder': (
    resource: 'the microphone',
    keys: ['NSMicrophoneUsageDescription'],
  ),
  'PHPhotoLibrary': (
    resource: 'the photo library',
    keys: ['NSPhotoLibraryUsageDescription'],
  ),
  'CLLocationManager': (
    resource: 'the location',
    keys: [
      'NSLocationWhenInUseUsageDescription',
      'NSLocationAlwaysAndWhenInUseUsageDescription',
    ],
  ),
  'CNContactStore': (
    resource: 'the contacts',
    keys: ['NSContactsUsageDescription'],
  ),
  'EKEventStore': (
    resource: 'the calendars',
    keys: [
      'NSCalendarsFullAccessUsageDescription',
      'NSCalendarsWriteOnlyAccessUsageDescription',
      'NSCalendarsUsageDescription',
    ],
  ),
  'CBCentralManager': (
    resource: 'Bluetooth',
    keys: ['NSBluetoothAlwaysUsageDescription'],
  ),
  'CBPeripheralManager': (
    resource: 'Bluetooth',
    keys: ['NSBluetoothAlwaysUsageDescription'],
  ),
  'CMMotionManager': (resource: 'motion', keys: ['NSMotionUsageDescription']),
  'SFSpeechRecognizer': (
    resource: 'speech recognition',
    keys: ['NSSpeechRecognitionUsageDescription'],
  ),
  'LAContext': (resource: 'Face ID', keys: ['NSFaceIDUsageDescription']),
  'ATTrackingManager': (
    resource: 'tracking',
    keys: ['NSUserTrackingUsageDescription'],
  ),
  'NFCNDEFReaderSession': (
    resource: 'NFC',
    keys: ['NFCReaderUsageDescription'],
  ),
};

/// The keys of a privacy manifest that Apple defines.
const privacyManifestKeys = [
  'NSPrivacyAccessedAPITypes',
  'NSPrivacyCollectedDataTypes',
  'NSPrivacyTracking',
  'NSPrivacyTrackingDomains',
];
