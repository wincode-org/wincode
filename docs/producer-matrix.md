# Producer matrix: who makes each file of a finished IPA

Status: 2026-12-13; the asset catalogs, 2026-12-25; builds 25 and 26, 2026-12-26. Measured on one real Flutter app with eleven native plugins, built through the hybrid lane (ADR-0008) and compared with an Xcode-built copy of the same app by `tools/ipa-diff`. The app is not named. The rows describe build 14, the last build that carried Xcode's storyboard, except rows 7 to 9, which describe build 18. Build 17, which has none, was uploaded and run on an iPhone on 2026-11-21 (section "Build 17"). Build 18 is build 17 with the files of rows 7 to 9 made by the cloud job of ADR-0016; it was uploaded on 2026-12-11 and run on an iPhone (section "Build 18"). Build 21 is another app, the public sample `samples/plugins_demo`: the first build whose own catalog and loose icon PNGs come from winCode's catalog compiler (section "Build 21"). Build 22 is the measured app again, made from scratch, with those files from the compiler too (section "Build 22"). Build 23 is the public sample again, with an app icon with an image for each size and nothing from the cloud job (section "Build 23"). Build 24 is the public sample again, and the first build that one `wincode ship` made, signed and uploaded (section "Build 24"); its device test is still open.

A finished IPA is a folder of files. This page puts every file into a group and says who makes that group today when winCode builds the app, and what still needs a tool that runs only on a Mac. It describes the files, not App Review: Apple's processing of these builds and a run on a device are the only acceptance tests so far (PLAN, "Where we stand").

## Words used

| Word | Meaning |
| --- | --- |
| **winCode** | Made on the PC by winCode: its Linux toolchain in WSL2, or Flutter's own tool on Windows. |
| **Copied** | Taken byte for byte from a source that is not the output of an Apple tool: the app's or a package's own files, Google's Flutter engine, or a file Apple's servers issue. |
| **Apple-made** | The output of an Apple tool that runs only on a Mac (`actool`, `ibtool`). For `actool`, winCode has a replacement for simple catalogs of the app itself only: the catalog compiler of [ADR-0018](adr/0018-clean-room-catalog-compiler.md). Builds up to 17 copied these files from an Xcode-built copy of the same app; build 18 took them from the cloud job of ADR-0016, which runs `actool` on a macOS runner. |
| **Proven** | A build with that file group was processed as valid by App Store Connect and ran on an iPhone. |

## The matrix

The measured IPA (build 14) has 910 files; the Xcode-built copy has 911. The one file only Xcode's copy has is the ad-hoc signature list of one framework, which signing replaces. Row 7 is part of row 6, so the file counts add up to 910.

| # | File group | Files | Made by | State | How it differs from Xcode's file |
| --- | --- | ---: | --- | --- | --- |
| 1 | Main executable (`Runner`: the app, the plugins and their SwiftPM packages) | 1 | winCode: `swift build` with the Darwin SDK and `lld` in WSL2, driven by `wincode_core` | Proven | Never byte-equal. Linker tag `lld` instead of `ld`; no `LC_SOURCE_VERSION`; `CoreServices` is not linked; `libswiftUniformTypeIdentifiers` is linked strongly where Xcode's link is weak (one weak load command fewer). Every other load command, the rpaths, the platform and the SDK version match. Details: ADR-0012. |
| 2 | `App.framework/App` (the Dart code, ahead of time) | 1 | winCode: `gen_snapshot` built on Linux (ADR-0004) | Proven | Same Flutter, same segment layout, same load commands and build version. The code section is 192 bytes smaller and the constants section 1,456 bytes smaller. The one path-like string that differs is the generated entry file's URI, which carries the build machine's folder (99 characters here, 115 there). That is consistent with the size difference but not shown to be all of it. The ad-hoc signature differs (`gen_snapshot`'s own, not `codesign`'s); signing replaces it. |
| 3 | `App.framework`: `Info.plist`, `flutter_assets` (fonts, images, shaders, manifests) and the framework's ad-hoc `CodeResources` | 425 | winCode: Flutter's tool on Windows, shaders through `impellerc`. `CodeResources` is replaced when signing | Proven | 424 of 425 equal. `NOTICES.Z` has the same text once unpacked; only the gzip header's operating-system byte differs (`0x0a` here, `0x13` there). |
| 4 | `Flutter.framework` (the engine) | 25 | Copied: Google's published engine artifact (`ios-release`, slice `ios-arm64`) | Proven | All 25 files equal the Xcode-built copy's: the builds so far inherited the folder from it. Google's artifact for the same engine was compared on 2026-12-13 with the folder inside four Xcode-built apps (engine `deb287481e`, Flutter 3.47.7: the template app and the hooks sample, each from two runs): 24 of 25 files are equal, and the `Flutter` executable is equal up to its code signature. The artifact carries Google's signature, and Xcode's build signs it again, ad hoc. The three bytes before the signature that differ are the two sizes that describe it. Store signing replaces both (ADR-0011 rule 4); what the pure lane puts in is in ADR-0017, section 1. |
| 5 | `objective_c.framework`, from a package's native build hook | 2 | winCode: the hook runs with an `xcrun` shim and clang for iOS in WSL2 (ADR-0010) | Proven | `lld` tag; chained fixups and an exports trie where `ld` writes the older dyld info; no `LC_SOURCE_VERSION`. The framework's `Info.plist` is equal. No signature until signing. |
| 6 | Resource bundles of the SwiftPM packages: 25 bundles | 446 (4 of them are row 7) | winCode: `swift build` copies the files; `wincode_core` writes each bundle's `Info.plist` in Xcode's form | Proven | 417 plain files (strings, PNG, JSON, font, privacy manifests) are byte-equal. Each `Info.plist` equals Xcode's minus four keys (row 14). The other 4 files are the catalogs of row 7. |
| 7 | `Assets.car` inside four third-party bundles (vector and packed images, 1,460,912 bytes) | 4 | **Apple-made** (`actool`), run by the cloud job of ADR-0016 on a macOS runner | Proven by build 18 | One is byte-equal to Xcode's (the 3-D Secure bundle's, 107,032 bytes). The other three (the payment sheet's, payments UI's and UI core's, 968,120, 340,968 and 44,792 bytes) have the same size and differ in 16 bytes each, with the same entries (`assetutil`: header and all entries equal); they are the three with dark-appearance variants. The difference was accepted, and the device test of build 18 passed with them (section "Build 18"). |
| 8 | `Assets.car` of the app itself (app icon, launch colour; 981,720 bytes) | 1 | **Apple-made** (`actool`), run by the cloud job of ADR-0016 | Proven by build 18 | Byte-equal to Xcode's. **A second producer exists,** winCode's catalog compiler (ADR-0018): proven for a single-size icon and a launch colour by build 21, in another app, and by build 22 in this one (981,688 bytes, never byte-equal; section "Build 22"). Build 23 proved it for a per-size icon set with Flutter's 19 entries, in the public sample. |
| 9 | Loose icon PNGs next to the app's `Assets.car` | 2 | **Apple-made** (`actool --compress-pngs`), run by the cloud job of ADR-0016. They are CgBI in the reference, and `actool` writes them so: for this app's full-colour icon it wrote CgBI PNGs with the reference's SHA-256 (the first compile on real inputs, ADR-0016 section 13). The plain PNGs of the earlier runs came from the template app's flat placeholder icon: [recipe note](formats/assets-car-recipe.md) | Proven by build 18 | Byte-equal to Xcode's. The home-screen icon looked right on the device. The catalog compiler writes plain PNGs instead, with other pixels: proven by build 21, by build 22 in this app, and by build 23 from a per-size icon set. |
| 10 | Compiled storyboard (`Main.storyboardc`: two nibs and a plist) and the two `Info.plist` keys that name it (`UIMainStoryboardFile`, and `UISceneStoryboardFile` in the scene configuration) | 3 in build 14; 0 in build 17 | Not needed. The runner makes its view controller in code, the way a storyboard makes it (ADR-0011 rule 3, spike F, `sceneDelegateBase`). Build 14 carried Xcode's copy (`ibtool`) | Proven by build 17, which has neither the files nor the keys | Build 14: equal, because the files are Xcode's. Build 17: three files and two keys fewer, nothing in their place. |
| 11 | The app's `Info.plist` | 1 | winCode: merges the app's file with the build settings (`wincode_core`) | Proven | Four keys fewer (row 14); in build 17 also the two storyboard keys (row 10). The identity keys (bundle ID, name, version, build number) are those of the test app. |
| 12 | `PkgInfo`, the binary `AppFrameworkInfo.plist` and the root `PrivacyInfo.xcprivacy` | 3 | Copied from the Xcode-built copy. Their formats are trivial; winCode has not yet written them itself | Proven | Equal. |
| 13 | Signatures: each Mach-O's code signature, each bundle's `_CodeSignature/CodeResources`, the entitlements | all signed | winCode: zsign in WSL2 or on Linux, with the team's own certificate (ADR-0009, `wincode sign`) | Proven | Not compared with the Xcode copy, which is unsigned at the top level. Checked by `wincode sign` and `wincode preflight` instead. |
| 14 | Four `Info.plist` keys that only Xcode writes: `DTXcode`, `DTXcodeBuild`, `DTCompiler`, `BuildMachineOSBuild` | 4 keys in each of 26 plists | Nobody: winCode never writes them (ADR-0011 rule 2) | Proven: App Store Connect processed builds without them | The only difference left in the 25 bundle plists. |
| 15 | `embedded.mobileprovision` | 1 | Copied: Apple's servers issue it, `wincode` asks for it through the App Store Connect API | Proven | Not in the unsigned Xcode copy. |

## What remains Apple-made

| What | Files | Why winCode cannot make it yet | Path |
| --- | ---: | --- | --- |
| Compiled asset catalogs | 5 in the measured app | `actool` is Apple's. winCode's catalog compiler covers only an app's own catalog, with PNG images, sRGB colours, and an icon of a single size or with an image for each size (ADR-0018). Vector images, dark variants and every package catalog are outside it. | A cloud job on a macOS runner makes all five (the packages' four and the app's own), cached by a hash of their inputs: [ADR-0016](adr/0016-asset-catalog-cloud-job.md), proven by build 18. The Mac is needed for about a minute, and only when an input changes. An in-scope app catalog can come from the catalog compiler instead, proven by builds 21 and 22 for a single-size icon and a launch colour, and by build 23 for a per-size icon set with Flutter's 19 entries; the job stays the oracle it is checked against. |
| Loose CgBI icon PNGs | 2 | `actool --compress-pngs` makes them: CgBI for this app's full-colour icon, plain palette PNGs for the template app's flat placeholder ([recipe note](formats/assets-car-recipe.md)). | The cloud job of ADR-0016 delivers `actool`'s own PNGs, whatever form `actool` writes (decision 4), proven by build 18. CgBI is not needed: App Store Connect accepted the catalog compiler's plain PNGs in builds 21 and 22. |
| Four `Info.plist` keys | 4 per plist | They describe the Xcode that built the app, so any value winCode wrote would be false. | None, by policy. |

Storyboards and xibs are no longer on this list. `ibtool` is not needed: none of the app's eleven plugins ships one (the SwiftPM test hosts that do are not linked), and build 17 shows that the app needs none when the runner makes its window in code (row 10). The two `Info.plist` keys that name a storyboard went with it.

Inputs are Apple's too, and stay so: the SDK headers and libraries (the user's own Xcode download, never shipped by winCode), the signing certificate and the provisioning profile, and App Review.

## Build 17: no storyboard, all plugins

Build 17 is build 14 with these changes and no others: the `Runner` and `App` rebuilt in fixed neutral folders (`docs/spikes/spike-f-device-test.md`), the runner's scene delegate making the view controller the way a storyboard does (`sceneDelegateBase`), `Base.lproj/Main.storyboardc` removed, and `UIMainStoryboardFile` and `UISceneStoryboardFile` removed from `Info.plist`. All nine plugin classes are linked. It has 907 files, three fewer than build 14.

| Evidence | Result |
| --- | --- |
| `tools/ipa-diff` against build 14 | Only the build number, the two storyboard keys and the three storyboard files differ, besides the rebuilt `Runner` and `App`. Their load commands are equal, and so are the entitlements. |
| `tools/ipa-diff` against the Xcode-built copy | Only the differences named on this page, plus the storyboard keys and files. |
| `tools/ipa-declarations` on the signed build | 4 of 4: URL types, queried schemes, entitlements and universal-link hosts equal to the Xcode-built copy. |
| Compiler warnings | 23 in the log, 23 in [expected-warnings.tsv](expected-warnings.tsv), none new. |
| Build folders | A search of the finished `Runner` and `App` finds no user name, no project or client folder name, and no `/home/` or `/mnt/` path. |
| App Store Connect | Uploaded to the test app record, internal group only. Processed as valid about 4 minutes after the upload started (2026-11-21). No error. One warning, code 90725: Apple's notice that from April 2027 uploads must be built with the iOS 27 SDK (this build used 26.5). |
| Device | By the maintainer, on one iPhone, from TestFlight: two cold launches, Google sign-in, Apple sign-in, and the payment sheet opening all passed. Nothing was paid: the build carries the production key. The iOS version was not recorded. |

What this shows: with no storyboard, the code-made view controller gave the plugins what these four steps need, including the return of Google sign-in to the app through a URL. What it does not show is under "Not proven".

## Build 18: the asset catalogs from the cloud job

Build 18 is build 17 with the seven files of rows 7 to 9 taken from the output of the cloud job of [ADR-0016](adr/0016-asset-catalog-cloud-job.md) (run 47348021237, Xcode 26.6 build 17F113) instead of from the Xcode-built copy, and placed by the assembler. It changes the build number and those seven files, and nothing else. Its files are those of build 17.

| Evidence | Result |
| --- | --- |
| The job | One run (2026-12-04), three jobs, all green. The compile took 28 seconds and was billed as one macOS minute. `assetutil` of each catalog against the reference's: the header and every entry equal, for all five (5, 28, 579, 198 and 23 entries). |
| Bytes against Xcode's files | Equal: the app's `Assets.car` (981,720 bytes), the 3-D Secure bundle's (107,032 bytes) and both icon PNGs (12,761 and 19,060 bytes, CgBI). The other three `Assets.car` have the size of Xcode's file and differ in 16 bytes each (below). |
| `tools/ipa-diff` against build 17 | Only the build number and those three `Assets.car` differ. Framework layout, load commands and entitlements: no differences. 870 resources identical. |
| `tools/ipa-diff` against the Xcode-built copy | The differences of build 17, plus those three `Assets.car`. |
| `tools/ipa-declarations` on the signed build | 4 of 4, as for build 17. |
| Sign, preflight, upload dry run | All passed. |
| App Store Connect | Uploaded to the test app record, internal group only (2026-12-11). Processed as valid about 4 minutes after the upload started. No error. One warning, code 90725, the same SDK notice as build 17's. |
| Device | By the maintainer, on one iPhone, from TestFlight (reported 2026-12-13): the home-screen icon, two cold launches, the payment sheet in light mode and in dark mode (its icons and images), Google sign-in and Apple sign-in all passed. Nothing was paid. The iOS version was not recorded. |

**The three catalogs that differ from Xcode's** are the Stripe payment sheet's (968,120 bytes), payments UI's (340,968) and UI core's (44,792): the three that have dark-appearance variants (31, 4 and 1 of their `Contents.json` files declare appearances). The app's catalog and the 3-D Secure catalog have none, and are byte-equal. In all three files the 16 bytes are the same values in another order, at the same places: the names `Any` and `Dark` of the two appearances (two runs of 5 bytes) are swapped, and so are six single bytes around them. `assetutil` shows no difference. The maintainer accepted it, and the device test passed with these files. The job's determinism check compiled each catalog twice: the payment sheet's and the UI core's catalogs gave different bytes the second time, so `actool` is not byte-stable for them. The payments UI catalog gave equal bytes twice and still differs from Xcode's, so run-to-run variation is not the whole of the difference. Why Xcode's order is not the job's is not known.

## Build 21: the app's own catalog from winCode's catalog compiler

Build 21 is the public sample `samples/plugins_demo`, made from scratch by `wincode build --lane pc` with `catalog_compiler: true`. Its own `Assets.car` and its two loose icon PNGs (rows 8 and 9) come from winCode's catalog compiler, version 2. Its plugin's catalog (row 7) comes from the cloud job, as in build 19. The full record is in [ADR-0018](adr/0018-clean-room-catalog-compiler.md), section 4.

| Evidence | Result |
| --- | --- |
| Against the same build with the key off | Only the three files of rows 8 and 9 differ. |
| A second build | The same bytes. |
| Sign, preflight, upload dry run, `doctor --store` | All passed. |
| App Store Connect | Uploaded to the test record, internal group only (2026-12-24). Processed as valid about two minutes after the upload started. No error. One warning, code 90725, the same SDK notice as build 17's. It accepted plain loose icon PNGs. |
| Device | By the maintainer, on an iPhone 15 with iOS 27.2.1, from TestFlight (2026-12-24): the icon in TestFlight, on the home screen, in Spotlight and in Settings, the launch colour at two launches, and the app itself, with its plugin image in light and in dark mode, were all right. |

**Proven by it,** by the definition above, is this form of rows 8 and 9 and no more: a single-size icon, a launch colour, uncompressed lzfse, plain loose icon PNGs, version 2 of the compiler, on one iPhone. ADR-0018 asks for two builds before the compiler counts as Proven. The second is build 22, below.

## Build 22: the measured app's own catalog from winCode's catalog compiler

Build 22 is build 20, the measured app made from scratch by `wincode build --lane pc` ([ADR-0017](adr/0017-ipa-from-scratch.md), section 5), with `catalog_compiler: true`. Its own `Assets.car` and its two loose icon PNGs (rows 8 and 9) come from winCode's catalog compiler, version 5, which compresses the icon. The four package catalogs (row 7) come from the cloud job, as in build 20. The full record is in [ADR-0018](adr/0018-clean-room-catalog-compiler.md), section 4.

| Evidence | Result |
| --- | --- |
| Against the same build with the key off | Only the three files of rows 8 and 9 differ. |
| Against build 20 | Only those three files and the build number differ. |
| A second build | The same bytes. |
| Size of row 8 | 981,688 bytes. `actool`'s file for the same catalog has 981,720. |
| Sign, preflight, upload dry run, `doctor --store` | All passed. |
| App Store Connect | Uploaded to the test record (2026-12-25). Processed as valid about four minutes after the upload started. No error. One warning, code 90725, the same SDK notice as build 17's. |
| Device | By the maintainer, on an iPhone 15 with iOS 27.3.1, from TestFlight (2026-12-25): everything was fine. The list was build 21's: the icon in TestFlight, on the home screen, in Spotlight and in Settings, the launch colour at two launches, and the app itself. |

**With it, the catalog compiler is Proven, within what builds 21 and 22 cover:** an app catalog with a single-size icon and a launch colour, and plain loose icon PNGs, in the compressed form that ships (version 5). **Per-size icon sets are not Proven by these two:** neither app has one. Build 23 carried one (next section). The rest of what the two builds leave open is under "Not proven".

## Build 23: an icon with an image for each size, and nothing from the cloud job

Build 23 is the public sample `samples/plugins_demo`, made from scratch by `wincode build --lane pc`, with the per-size icon set of Flutter's template (19 entries) in place of its single 1,024-pixel image, and without its local plugin that has a catalog. So its only catalog is its own, and winCode's catalog compiler, version 5, made it with `catalog_compiler: true`. There is no row 7 in it, and no file of it came from the cloud job. [ADR-0018](adr/0018-clean-room-catalog-compiler.md), section 4, has the full record and every difference from the sample on `main`.

| Evidence | Result |
| --- | --- |
| Against a build of the unchanged sample, same commit | 44 files are equal. 2 are gone, those of the plugin's bundle. 6 differ: the three files of rows 8 and 9, `App`, `Runner`, and the bundle ID and build number in `Info.plist`. |
| A second build | The same bytes. |
| Row 8 | 64,728 bytes. winCode's reader gives back the source's pixels for each of the 20 icons. |
| Sign, preflight, upload dry run, `doctor --store` | All passed. |
| App Store Connect | Uploaded to the test record (2026-12-25). Processed as valid about four minutes after the upload started. No error. One warning, code 90725, the same SDK notice as build 17's. |
| Device | By the maintainer, on an iPhone 15 with iOS 27.3.1, from TestFlight (2026-12-25): "it works perfect". An iPad was not reported. |

**Proven by it:** rows 8 and 9 from the catalog compiler for a per-size icon set with Flutter's 19 entries. The 25 entries of flutter_launcher_icons are not.

## Build 24: the first build from `wincode ship`

Build 24 is the public sample `samples/plugins_demo` at commit `632be87`, with the test record's identity, which is set only in a configuration outside the repository. One command, `wincode ship --lane pc`, built, signed, checked and uploaded it ([ADR-0019](adr/0019-wincode-ship.md), "The first real run").

| Evidence | Result |
| --- | --- |
| Producers | 52 files, each with its producer. Rows 8 and 9 come from the catalog compiler, version 5. Row 7, the local plugin's catalog, comes from the stored result of the cloud job. |
| Sign, `doctor --store`, the checks before the upload | All passed. |
| What was sent | Version 1.0.0 (24), 6,488,292 bytes, SHA-256 `4c39ac2261e69ec8f819ba0be8eedc2d130837efabc71d568cb1583bb72d4237`. |
| App Store Connect | Uploaded to the test record (2026-12-25). Processed as valid. No error. One warning, code 90725, the same SDK notice as build 17's. |
| Device | **It opens** on an iPhone (the maintainer, 2026-12-26). The model and the iOS version were not given, and nothing more was reported. |

So build 24 adds no row: each was proven before it. What it shows is that the steps, already proven one by one, work as one command in the PC lane.

## Build 25: a new app from `flutter create`

Build 25 is what `flutter create` of Flutter 3.47.5 writes, unchanged except for the bundle ID and the version, built, signed, checked and uploaded by `wincode ship --lane pc` with winCode at `c4bc690`. It is the first build whose launch screen winCode made from the template's storyboard ([ADR-0022](adr/0022-launch-screen-of-the-template.md)).

| Evidence | Result |
| --- | --- |
| Producers | 42 files, each with its producer, and nothing from a Mac. Rows 8 and 9 come from the catalog compiler, and `Assets.car` also holds the white launch colour. There is no row 7: the app has no plugins. |
| Sign, `doctor --store`, the checks before the upload | All passed. A first run had stopped at signing, on a relative profile path in WSL (ADR-0019, "The second real build"). |
| What was sent | Version 1.0.0 (25), 6,168,526 bytes. |
| App Store Connect | Uploaded to the test record. Processed as valid. No error. One warning, code 90725, the same SDK notice as build 17's. It was not in TestFlight before the export compliance question was answered. |
| Device | By the maintainer, on an iPhone 15 with iOS 27.3.1 (2026-12-26): it opens, shows Flutter's icon, the + button counts, and the launch screen is plain white in light and in dark mode. |

**Proven by it:** the launch screen that ADR-0022 makes, and that an unchanged new Flutter app needs nothing from a Mac.

## Build 26: a new app, from a PC that was new to winCode

Build 26 is again what `flutter create` writes, this time on a clean PC: a Windows 11 Pro laptop, x64, with 16 GB of memory and WSL 2.6.1, never used for winCode before. `tools/setup.ps1` set it up at the first try in 27 minutes ([ADR-0021](adr/0021-one-setup-script.md)), with winCode at `936356f`.

| Evidence | Result |
| --- | --- |
| The way | `flutter create`, `wincode init`, `wincode doctor --sign` and `wincode ship --lane pc`, with the default `wincode.yaml` and a relative path to the profile. |
| What was built | Version 1.0.0 (26), 42 files, in 148 seconds. |
| App Store Connect | Uploaded to the test record (2026-12-26). Processed as valid. No error. One warning, code 90725, the same SDK notice as build 17's. |
| Export compliance | `ship` reported the missing answer before the build and after the upload. |
| Device | **It opens** on an iPhone 15 with iOS 27.3.1 (the maintainer, 2026-12-26). Nothing more was reported. |

It adds no row. What it shows is that the PC lane does not depend on the PC it was developed on.

## Patches in what winCode builds

The payments SDK in the measured app builds from source with the four `#Preview` blocks removed (the macro server of the Darwin SDK lacks the preview macros). The patch is recorded in `third_party/README.md`. Nothing else in the dependencies was edited.

## Compiler warnings

The Swift build of the measured app logs 23 distinct warnings. All of them are in the own sources of three plugins (2 in the barcode scanner, 20 in the payments plugin, 1 in the video player). None comes from the runner's sources or from the remote SwiftPM packages. [expected-warnings.tsv](expected-warnings.tsv) lists them by package, file and message, so that a later check can fail on a new warning only.

## Not proven

- Payment return URLs: a payment that comes back to the app through a URL (3-D Secure, a redirect method) was not exercised. The reference's payment sheet has no return URL, and build 17's device test only opened the sheet.
- Deep links and universal links: not exercised. The reference declares no URL scheme for deep links and no associated domain, so there is no behaviour to compare. `tools/ipa-declarations` shows only that what the reference declares is unchanged.
- Every row: App Review has not judged a build made this way.
- Other devices and iOS versions: builds 17 and 18 each ran on one iPhone, and the iOS version was not recorded for either. Builds 21, 22 and 23 each ran on an iPhone 15, the first with iOS 27.2.1 and the others with 27.3.1. Build 24 opens on an iPhone; the model and the iOS version were not given. Build 25 ran on an iPhone 15 with iOS 27.3.1, and build 26 opens on one. The minimum supported version (iOS 15) is not covered. Apple Pay is not configured in the reference.
- Row 1: what build 17 shows is for this app's two sign-in flows and its payment sheet. A plugin that needs another launch event or another URL callback is not covered.
- Row 2, byte for byte: on the pure lane's sample (ADR-0017, section 5), Xcode's `App` differs in the one file URI (the code 48 bytes, the constants 112) and in Xcode's ad-hoc signature (18,144 bytes), with the same sections and load commands. That the URI causes the whole 160 bytes is not shown byte for byte.
- Rows 8 and 9 from the catalog compiler: builds 21 to 23 show nothing about a per-size icon set with the 25 entries of flutter_launcher_icons, image sets in the app catalog, an iPad or other iOS versions. Compare mode alone covers those two kinds of set (ADR-0018, section 3). Row 7 always comes from `actool` in the cloud job.
- Rows 7 to 9, the three catalogs with dark variants: they differ from Xcode's in 16 bytes (the same bytes in another order, among them the names of the two appearances), and `actool` was not byte-stable for two of the three over two compiles. The payment sheet looked right on one iPhone in light and in dark mode; the images that only other screens show were not looked at, and a new compile of the same inputs may give another order.
- Rows 7 to 9, other inputs: one Xcode build (26.6, 17F113) and one runner image were used. A second app's catalogs are covered (the pure lane's sample: its icon, launch colour and a local plugin's catalog, ADR-0017 section 5); an accent colour and a package that declares another deployment target are not. A new Xcode build needs a new capture of the recipe (ADR-0016).

Closed on 2026-12-14 by ADR-0017's builds from scratch (its section 5), and taken off this list:
- **Row 4:** Flutter 3.47.5's engine (`af7e796e16`). Google's artifact was compared with the copy in build 18 and with Xcode's build of the pure lane's sample: equal before the signature but for the 3 bytes of its two length fields.
- **Row 12:** winCode writes the three files from the project, and they equal Xcode's, in the measured app and in the sample.
- **The neutral build folders:** `wincode build --lane pc` owns them (marker, lock, emptying) and runs the path-leak check on every file before it writes the IPA.

The rows themselves change when step 1's build has passed on a device.

## How to repeat the check

`tools/ipa-diff <our.ipa> <xcode-built.ipa>` lists Info.plist keys, framework layout, load commands, entitlements and the SHA-256 of every other file. It reads files only and runs no Apple tool. The counts above come from its output and from a file-by-file comparison of the same two IPAs. `tools/ipa-declarations <our.ipa> <xcode-built.ipa>` checks that URL types, queried schemes, entitlements and universal-link hosts are equal.
