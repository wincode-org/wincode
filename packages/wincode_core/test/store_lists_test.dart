import 'package:test/test.dart';
import 'package:wincode_core/src/store_lists.dart';

/// Every key of Apple's "Protected resources" page (Information Property List), as the page's data listed them when it was
/// read on 2026-12-13. The page is the authority for the spelling of a key: `purposeStringClasses` is tested against it.
const protectedResourceKeys = {
  'NSBluetoothAlwaysUsageDescription',
  'NSBluetoothPeripheralUsageDescription',
  'NSCalendarsFullAccessUsageDescription',
  'NSCalendarsWriteOnlyAccessUsageDescription',
  'NSRemindersFullAccessUsageDescription',
  'NSAudioCaptureUsageDescription',
  'NSCameraUsageDescription',
  'NSMainCameraUsageDescription',
  'NSMicrophoneUsageDescription',
  'NSContactsUsageDescription',
  'NSFaceIDUsageDescription',
  'NSDesktopFolderUsageDescription',
  'NSDocumentsFolderUsageDescription',
  'NSDownloadsFolderUsageDescription',
  'NSNetworkVolumesUsageDescription',
  'NSRemovableVolumesUsageDescription',
  'NSFileProviderDomainUsageDescription',
  'NSFileProviderPresenceUsageDescription',
  'NSGKFriendListUsageDescription',
  'NSHealthClinicalHealthRecordsShareUsageDescription',
  'NSHealthShareUsageDescription',
  'NSHealthUpdateUsageDescription',
  'NSHealthRequiredReadAuthorizationTypeIdentifiers',
  'NSHomeKitUsageDescription',
  'NSLocationUsageDescription',
  'NSLocationWhenInUseUsageDescription',
  'NSLocationAlwaysAndWhenInUseUsageDescription',
  'NSLocationAlwaysUsageDescription',
  'NSLocationTemporaryUsageDescriptionDictionary',
  'NSWidgetWantsLocation',
  'NSLocationDefaultAccuracyReduced',
  'NSAppleMusicUsageDescription',
  'NSCriticalMessagingUsageDescription',
  'NSMotionUsageDescription',
  'NSFallDetectionUsageDescription',
  'NSLocalNetworkUsageDescription',
  'NSNearbyInteractionUsageDescription',
  'NSNearbyInteractionAllowOnceUsageDescription',
  'NFCReaderUsageDescription',
  'NSPhotoLibraryAddUsageDescription',
  'NSPhotoLibraryUsageDescription',
  'NSAppleScriptEnabled',
  'NSUpdateSecurityPolicy',
  'NSAppBundlesUsageDescription',
  'NSAppDataUsageDescription',
  'NSUserTrackingUsageDescription',
  'NSUserTrackingMarkdownUsageDescription',
  'NSAppleEventsUsageDescription',
  'NSSystemAdministrationUsageDescription',
  'ITSAppUsesNonExemptEncryption',
  'ITSEncryptionExportComplianceCode',
  'NSSensorKitUsageDescription',
  'NSSensorKitUsageDetail',
  'NSSensorKitPrivacyPolicyURL',
  'NSSiriUsageDescription',
  'NSSpeechRecognitionUsageDescription',
  'NSSystemExtensionUsageDescription',
  'OSBundleUsageDescription',
  'NSVideoSubscriberAccountUsageDescription',
  'NSWorldSensingUsageDescription',
  'NSHandsTrackingUsageDescription',
  'NSAccessoryTrackingUsageDescription',
  'NSFinancialDataUsageDescription',
  'NSIdentityUsageDescription',
  'NSIdentityUsageDescriptionDictionary',
  'UIRequiresPersistentWiFi',
  'NSCalendarsUsageDescription',
  'NSEnterpriseMCAMUsageDescription',
  'NSRemindersUsageDescription',
};

void main() {
  group('requiredReasonApis', () {
    test('is the page of NSPrivacyAccessedAPIType, category by category', () {
      expect(requiredReasonApis.keys, [
        'NSPrivacyAccessedAPICategoryFileTimestamp',
        'NSPrivacyAccessedAPICategorySystemBootTime',
        'NSPrivacyAccessedAPICategoryDiskSpace',
        'NSPrivacyAccessedAPICategoryActiveKeyboards',
        'NSPrivacyAccessedAPICategoryUserDefaults',
      ]);
      expect(requiredReasonApis['NSPrivacyAccessedAPICategoryFileTimestamp'], [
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
      ]);
      expect(requiredReasonApis['NSPrivacyAccessedAPICategorySystemBootTime'], [
        'ProcessInfo.systemUptime',
        'mach_absolute_time()',
      ]);
      expect(requiredReasonApis['NSPrivacyAccessedAPICategoryDiskSpace'], [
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
      ]);
      expect(
        requiredReasonApis['NSPrivacyAccessedAPICategoryActiveKeyboards'],
        ['UITextInputMode.activeInputModes'],
      );
      expect(requiredReasonApis['NSPrivacyAccessedAPICategoryUserDefaults'], [
        'UserDefaults',
      ]);
    });
  });

  group('requiredReasonImports', () {
    test('are the C functions and the class of the list, by their symbols', () {
      expect(requiredReasonImports, {
        '_getattrlist': [
          'NSPrivacyAccessedAPICategoryFileTimestamp',
          'NSPrivacyAccessedAPICategoryDiskSpace',
        ],
        '_getattrlistbulk': ['NSPrivacyAccessedAPICategoryFileTimestamp'],
        '_fgetattrlist': [
          'NSPrivacyAccessedAPICategoryFileTimestamp',
          'NSPrivacyAccessedAPICategoryDiskSpace',
        ],
        '_stat': ['NSPrivacyAccessedAPICategoryFileTimestamp'],
        '_fstat': ['NSPrivacyAccessedAPICategoryFileTimestamp'],
        '_fstatat': ['NSPrivacyAccessedAPICategoryFileTimestamp'],
        '_lstat': ['NSPrivacyAccessedAPICategoryFileTimestamp'],
        '_getattrlistat': [
          'NSPrivacyAccessedAPICategoryFileTimestamp',
          'NSPrivacyAccessedAPICategoryDiskSpace',
        ],
        '_mach_absolute_time': ['NSPrivacyAccessedAPICategorySystemBootTime'],
        '_statfs': ['NSPrivacyAccessedAPICategoryDiskSpace'],
        '_statvfs': ['NSPrivacyAccessedAPICategoryDiskSpace'],
        '_fstatfs': ['NSPrivacyAccessedAPICategoryDiskSpace'],
        '_fstatvfs': ['NSPrivacyAccessedAPICategoryDiskSpace'],
        r'_OBJC_CLASS_$_NSUserDefaults': [
          'NSPrivacyAccessedAPICategoryUserDefaults',
        ],
      });
    });

    test('leave out the members of Swift and Objective-C types', () {
      expect(requiredReasonImports.keys.where((s) => s.contains('.')), isEmpty);
      expect(
        requiredReasonImports.keys.any((s) => s.contains('systemUptime')),
        isFalse,
      );
    });
  });

  group('purposeStringClasses', () {
    test('names only keys that Apple\'s Protected resources page lists', () {
      final keys = {for (final use in purposeStringClasses.values) ...use.keys};
      expect(keys.difference(protectedResourceKeys), isEmpty);
    });

    test(
      'names the current calendar keys first, and the deprecated one last',
      () {
        final calendars = purposeStringClasses['EKEventStore']!.keys;
        expect(calendars.first, 'NSCalendarsFullAccessUsageDescription');
        expect(calendars.last, 'NSCalendarsUsageDescription');
      },
    );

    test('has a key for each resource of the ADR', () {
      final resources = {
        for (final u in purposeStringClasses.values) u.resource,
      };
      expect(
        resources,
        containsAll([
          'the camera',
          'the microphone',
          'the photo library',
          'the location',
          'the contacts',
          'the calendars',
          'Bluetooth',
          'motion',
          'speech recognition',
          'Face ID',
          'tracking',
          'NFC',
        ]),
      );
    });
  });
}
