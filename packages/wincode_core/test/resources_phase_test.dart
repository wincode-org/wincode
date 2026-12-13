import 'package:test/test.dart';
import 'package:wincode_core/wincode_core.dart';

/// A project file in the form Xcode writes it, with the objects of Flutter's template that matter here: a group
/// `Runner` with a nested `Brands` group and a localised storyboard (a variant group), a group `Flutter`, the app target
/// `Runner` with a Resources phase, and a test target whose Resources phase must not be read.
///
/// [extra] adds one file named so to the app's Resources phase.
String project({String? extra, bool appHasResources = true}) =>
    '''
// !\$*UTF8*\$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 54;
	objects = {

/* Begin PBXBuildFile section */
		B1 /* Assets.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = F1 /* Assets.xcassets */; };
		B2 /* Brand-one.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = F2 /* Brand-one.xcassets */; };
		B3 /* Brand-two.xcassets in Resources */ = {isa = PBXBuildFile; fileRef = F3 /* Brand-two.xcassets */; };
		B4 /* Main.storyboard in Resources */ = {isa = PBXBuildFile; fileRef = V1 /* Main.storyboard */; };
		B5 /* AppFrameworkInfo.plist in Resources */ = {isa = PBXBuildFile; fileRef = F5 /* AppFrameworkInfo.plist */; };
		B6 /* PrivacyInfo.xcprivacy in Resources */ = {isa = PBXBuildFile; fileRef = F6 /* PrivacyInfo.xcprivacy */; };
		B7 /* Extra in Resources */ = {isa = PBXBuildFile; fileRef = F7 /* Extra */; };
		B8 /* Fixture.json in Resources */ = {isa = PBXBuildFile; fileRef = F8 /* Fixture.json */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		F1 /* Assets.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; };
		F2 /* Brand-one.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "Brand-one.xcassets"; sourceTree = "<group>"; };
		F3 /* Brand-two.xcassets */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "Brand-two.xcassets"; sourceTree = "<group>"; };
		F4 /* Base */ = {isa = PBXFileReference; lastKnownFileType = file.storyboard; name = Base; path = Base.lproj/Main.storyboard; sourceTree = "<group>"; };
		F5 /* AppFrameworkInfo.plist */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = text.plist.xml; path = AppFrameworkInfo.plist; sourceTree = "<group>"; };
		F6 /* PrivacyInfo.xcprivacy */ = {isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>"; };
		F7 /* Extra */ = {isa = PBXFileReference; path = "${extra ?? 'Extra'}"; sourceTree = "<group>"; };
		F8 /* Fixture.json */ = {isa = PBXFileReference; path = Fixture.json; sourceTree = "<group>"; };
/* End PBXFileReference section */

/* Begin PBXGroup section */
		G0 = {
			isa = PBXGroup;
			children = (
				G1 /* Runner */,
				G2 /* Flutter */,
			);
			sourceTree = "<group>";
		};
		G1 /* Runner */ = {
			isa = PBXGroup;
			children = (
				F1 /* Assets.xcassets */,
				G3 /* Brands */,
				V1 /* Main.storyboard */,
				F6 /* PrivacyInfo.xcprivacy */,
				F7 /* Extra */,
			);
			path = Runner;
			sourceTree = "<group>";
		};
		G2 /* Flutter */ = {
			isa = PBXGroup;
			children = (
				F5 /* AppFrameworkInfo.plist */,
			);
			path = Flutter;
			sourceTree = "<group>";
		};
		G3 /* Brands */ = {
			isa = PBXGroup;
			children = (
				F2 /* Brand-one.xcassets */,
				F3 /* Brand-two.xcassets */,
			);
			path = Brands;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		T1 /* Runner */ = {
			isa = PBXNativeTarget;
			buildPhases = (
				P1 /* Sources */,
${appHasResources ? '\t\t\t\tP2 /* Resources */,' : ''}
			);
			name = Runner;
			productType = "com.apple.product-type.application";
		};
		T2 /* RunnerTests */ = {
			isa = PBXNativeTarget;
			buildPhases = (
				P3 /* Resources */,
			);
			name = RunnerTests;
			productType = "com.apple.product-type.bundle.unit-test";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		R0 /* Project object */ = {
			isa = PBXProject;
			mainGroup = G0;
			targets = (
				T1 /* Runner */,
				T2 /* RunnerTests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		P2 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				B1 /* Assets.xcassets in Resources */,
				B2 /* Brand-one.xcassets in Resources */,
				B3 /* Brand-two.xcassets in Resources */,
				B4 /* Main.storyboard in Resources */,
				B5 /* AppFrameworkInfo.plist in Resources */,
				B6 /* PrivacyInfo.xcprivacy in Resources */,
${extra == null ? '' : '\t\t\t\tB7 /* Extra in Resources */,'}
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
		P3 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			files = (
				B8 /* Fixture.json in Resources */,
			);
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		P1 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			files = (
			);
		};
/* End PBXSourcesBuildPhase section */

/* Begin PBXVariantGroup section */
		V1 /* Main.storyboard */ = {
			isa = PBXVariantGroup;
			children = (
				F4 /* Base */,
			);
			name = Main.storyboard;
			sourceTree = "<group>";
		};
/* End PBXVariantGroup section */
	};
	rootObject = R0 /* Project object */;
}
''';

BuildSettings settings([Map<String, String> values = const {}]) =>
    BuildSettings(values);

String summary(List<ResourceEntry> entries) =>
    entries.map((e) => '${e.path} ${e.kind.name}').join('\n');

void main() {
  group('readResourcesPhase', () {
    test(
      "lists the app target's Resources phase, in order, with each kind",
      () {
        expect(
          summary(readResourcesPhase(project(), settings())),
          'Runner/Assets.xcassets catalog\n'
          'Runner/Brands/Brand-one.xcassets catalog\n'
          'Runner/Brands/Brand-two.xcassets catalog\n'
          'Runner/Base.lproj/Main.storyboard storyboard\n'
          'Flutter/AppFrameworkInfo.plist appFrameworkInfo\n'
          'Runner/PrivacyInfo.xcprivacy privacyManifest',
        );
      },
    );

    test(
      'a localised storyboard is one entry, named like its variant group',
      () {
        final storyboard = readResourcesPhase(
          project(),
          settings(),
        ).singleWhere((e) => e.kind == ResourceKind.storyboard);
        expect(storyboard.name, 'Main.storyboard');
      },
    );

    test('never reads the Resources phase of another target', () {
      final names = readResourcesPhase(
        project(),
        settings(),
      ).map((e) => e.name);
      expect(names, isNot(contains('Fixture.json')));
      expect(
        summary(
          readResourcesPhase(project(), settings(), target: 'RunnerTests'),
        ),
        'Fixture.json unsupported',
      );
    });

    test(
      'a flavor leaves out the catalogs its exclusion names, but its own',
      () {
        final entries = readResourcesPhase(
          project(),
          settings({
            'EXCLUDED_SOURCE_FILE_NAMES': 'Brand-*.xcassets',
            'INCLUDED_SOURCE_FILE_NAMES': 'Brand-one.xcassets',
          }),
        );
        expect(
          entries
              .where((e) => e.kind == ResourceKind.catalog)
              .map((e) => e.path),
          ['Runner/Assets.xcassets', 'Runner/Brands/Brand-one.xcassets'],
        );
      },
    );

    test('an exclusion with no inclusion leaves out every file it matches', () {
      final entries = readResourcesPhase(
        project(),
        settings({'EXCLUDED_SOURCE_FILE_NAMES': 'Brand-*.xcassets'}),
      );
      expect(entries.map((e) => e.name), isNot(contains('Brand-one.xcassets')));
      expect(entries.map((e) => e.name), isNot(contains('Brand-two.xcassets')));
      expect(entries, hasLength(4));
    });

    test('? matches one character, and several patterns may be listed', () {
      final entries = readResourcesPhase(
        project(),
        settings({
          'EXCLUDED_SOURCE_FILE_NAMES': 'Brand-???.xcassets PrivacyInfo.*',
        }),
      );
      expect(entries.map((e) => e.name), [
        'Assets.xcassets',
        'Main.storyboard',
        'AppFrameworkInfo.plist',
      ]);
    });

    test('a pattern is matched against the whole name, not a part of it', () {
      final entries = readResourcesPhase(
        project(),
        settings({'EXCLUDED_SOURCE_FILE_NAMES': 'Brand'}),
      );
      expect(entries, hasLength(6));
    });

    for (final pattern in [
      'Brands/*.xcassets',
      'Brand-[ot]*.xcassets',
      '{a,b}',
    ]) {
      test('the pattern "$pattern" is refused, not guessed', () {
        expect(
          () => readResourcesPhase(
            project(),
            settings({'EXCLUDED_SOURCE_FILE_NAMES': pattern}),
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(contains('EXCLUDED_SOURCE_FILE_NAMES'), contains(pattern)),
            ),
          ),
        );
      });
    }

    test('a target with no Resources phase has no entries', () {
      expect(
        readResourcesPhase(project(appHasResources: false), settings()),
        isEmpty,
      );
    });

    test('a target that is not in the project, and a text that is not one', () {
      expect(
        () => readResourcesPhase(project(), settings(), target: 'Nothing'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'the project has no target named Nothing',
          ),
        ),
      );
      expect(
        () => readResourcesPhase('{ objects = { }; }', settings()),
        throwsFormatException,
      );
      expect(
        () => readResourcesPhase('not a project', settings()),
        throwsFormatException,
      );
    });
  });

  group('kinds', () {
    test('a file with no rule is unsupported, and the build says which', () {
      final entries = readResourcesPhase(
        project(extra: 'Localizable.strings'),
        settings(),
      );
      expect(entries.last.kind, ResourceKind.unsupported);
      expect(entries.last.path, 'Runner/Localizable.strings');
      expect(
        () => requireSupportedResources(entries),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Runner/Localizable.strings'),
              contains('no rule'),
              contains('ADR-0017'),
            ),
          ),
        ),
      );
    });

    test('an xib is not a storyboard: it has no rule', () {
      final entries = readResourcesPhase(
        project(extra: 'Launch.xib'),
        settings(),
      );
      expect(entries.last.kind, ResourceKind.unsupported);
    });

    test('every name of the supported kinds passes', () {
      requireSupportedResources(readResourcesPhase(project(), settings()));
    });

    test('every unsupported file is named, not only the first', () {
      expect(
        () => requireSupportedResources(const [
          ResourceEntry(
            name: 'a.strings',
            path: 'Runner/a.strings',
            kind: ResourceKind.unsupported,
          ),
          ResourceEntry(
            name: 'b.json',
            path: 'Runner/b.json',
            kind: ResourceKind.unsupported,
          ),
        ]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Runner/a.strings, Runner/b.json'),
          ),
        ),
      );
    });
  });
}
