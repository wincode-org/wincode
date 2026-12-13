// The names that the store rules of `wincode doctor --store` look for (ADR-0017, section 2). They are lists of names, not
// Apple software.
//
// **Provenance, and what is not checked.** The lists follow Apple's public pages on required reason APIs
// (`developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api`) and on the purpose strings
// of protected resources. The tools that wrote this file could not read those pages (they are rendered by JavaScript and
// came back empty on 2026-12-13), so the names are as the author knew them and are **not** checked against the pages:
// the maintainer is to read each list against its page and date it here. The rules that use them only warn, so a name
// that is wrong or missing costs a warning too many or too few, never a failed check.

/// The symbols that a Mach-O file imports when it calls an API of a required reason category, by the category's
/// `NSPrivacyAccessedAPIType` value. Only what an import table shows is here: the categories whose APIs are properties
/// or selectors (`systemUptime`, `activeInputModes`, the file and volume keys of `NSURL`) leave no import to look for.
const requiredReasonImports = <String, List<String>>{
  'NSPrivacyAccessedAPICategoryFileTimestamp': [
    '_stat',
    '_fstat',
    '_lstat',
    '_fstatat',
    '_getattrlist',
    '_getattrlistat',
    '_getattrlistbulk',
    '_fgetattrlist',
  ],
  'NSPrivacyAccessedAPICategorySystemBootTime': ['_mach_absolute_time'],
  'NSPrivacyAccessedAPICategoryDiskSpace': [
    '_statfs',
    '_statvfs',
    '_fstatfs',
    '_fstatvfs',
  ],
  'NSPrivacyAccessedAPICategoryUserDefaults': [r'_OBJC_CLASS_$_NSUserDefaults'],
};

/// The Objective-C classes whose reference in a binary means that the app may use a protected resource, with the
/// `Info.plist` keys that explain the use (any one will do), by the resource's name.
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
      'NSCalendarsUsageDescription',
      'NSCalendarsFullAccessUsageDescription',
      'NSCalendarsWriteOnlyAccessUsageDescription',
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
