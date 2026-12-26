# 0017. An IPA from scratch: the pure lane builds an app that has no Xcode-built copy (R7)

- Status: Accepted
- Date: 2026-12-13

**Amended on 2026-12-23** by ADR-0018, section 3: winCode's catalog compiler makes the app's own catalog (rows 8 and 9) when it is in scope. The places that change say so below. That was an opt-in until 2026-12-25. Since then the compiler is on, and `catalog_compiler: false` turns it off.

Written as a design. Section 5 records the runs of the proof since then. The measurements in section 1 were read, without changing anything, from Xcode-built copies and logs that earlier runs left on the maintainer's PC. Every macOS run of this design needs the maintainer's word `RUN`, and every upload the word `UPLOAD` (section 5).

R7 is the name of this step in the maintainer's track for real apps: an IPA built from scratch, for an app that has no Xcode-built copy.

## Context

The real-app track proved the file groups of an IPA one by one, by grafts on an Xcode-built copy of the same app (builds 4 to 18 of the test app record; `docs/producer-matrix.md`). After build 18 every file has a producer:

- **winCode on the PC:** the executable, the Dart code, Flutter's assets, the native-asset framework, the resource bundles, the app's `Info.plist`, the signatures (rows 1 to 3, 5, 6, 11, 13).
- **Copied as it is:** Google's engine (row 4), and three small files: `PkgInfo`, `AppFrameworkInfo.plist` and the app's privacy manifest (row 12).
- **The cloud job of ADR-0016:** the five compiled asset catalogs and the two loose icon PNGs (rows 7 to 9; build 18, recorded by pull request 52).

Three things are still missing for an app that has no Xcode-built copy.

1. **No build was ever assembled from nothing.** Every build started from the unpacked reference IPA or from a build made from it. The file list, the order of the entries, the three small files, the engine folder, the settings of the catalogs and the build number field all came with that base.
2. **The checks need the copy.** The zero-rejection gate of the plan names three checks: `wincode doctor --store`, an IPA diff against an Xcode-built copy, and Apple's validation. The first does not exist. The second needs the copy that a new app does not have. `tools/ipa-declarations` compares with the copy too.
3. **The drivers are private scripts.** Build 17 was made by six scripts outside this repository. They name one app, its plugins and their versions, and the folders of one PC. They were lost with their folder and recovered into a private repository of the maintainer's on 2026-12-11; a re-run gave build 17's kernel, `App` and `Runner` byte for byte. They show the order of the steps and which `wincode_core` functions carry them. They are not winCode.

## Decision

- **One command makes the unsigned IPA from the app's sources: `wincode build --lane pc`.** It takes no file from an Xcode-built IPA. `sign` and `upload` do not change: both lanes hand over `unsigned.ipa` in the app's output folder (ADR-0015).
- **Every file it places has a named producer,** recorded in a build manifest beside the IPA. A file without a producer fails the build, and so does an input that no rule covers.
- **The three small files are written from the app's own project** (section 1). The engine is Google's published artifact for the app's Flutter version, as published.
- **Rules replace the reference:** `wincode doctor --store` (section 2). Comparisons with an Xcode-built copy stay, for winCode's own sample apps and for an app that has a copy, as a cross-check and never as the gate of a new app.
- **The build runs in fixed neutral folders,** and a path-leak check fails the build when a finished file names a person, a home folder or the project's folder (section 4).
- **The private drivers become generic code** in `wincode_core` and the CLI. What is true of one app stays in `wincode.yaml` and in the app's own repository. What comes from a client never enters this repository (section 3).
- **The proof has two steps:** a generic sample app with plugins, then the reference app, each with its stops for `RUN` and `UPLOAD` (section 5).
- **The default lane does not change.** The cloud Mac lane, in its hybrid form, stays the default for store builds until one pure build has passed App Review and the legal review is done (ADR-0008, section 6).

## 1. Assembly from nothing

### Who makes each file

The rows are those of the producer matrix. "Exists" means the function is in `packages/wincode_core` on `main` today.

| Rows | Files | Made by | From | State |
| --- | --- | --- | --- | --- |
| 1 | `Runner` | `writeRunnerPackage`, `buildRunner` | The Swift files of the Runner target's Sources phase, the plugin list, the package pins, the Darwin SDK | Exists. The plugin list and the pins are hard-coded in the private driver (below) |
| 2 | `App.framework/App` | `buildKernel`, `buildAppBinary`, `finishAppBinary` | The Dart sources, the app's Flutter SDK, winCode's `gen_snapshot` for that engine | Exists |
| 3 | `App.framework/Info.plist`, `flutter_assets` | `buildFlutterAssets`, and a writer of the framework's plist | `ios/Flutter/AppFrameworkInfo.plist` with `MinimumOSVersion`; the app's assets and shaders | `buildFlutterAssets` exists. The plist is spike A's script today (`spikes/a-gen-snapshot/make_app.sh`); the writer is new |
| 4 | `Flutter.framework` | A new step: the engine slice | Google's `ios-release` artifact (below) | New |
| 5 | Native-asset frameworks | The hook run and `buildNativeAssetFramework` | The build hooks of the app's packages (ADR-0010) | The function exists; the hook run is spike E's scripts. The drivers of build 17 did not run it: the framework came with the base IPA |
| 6 | Resource bundles | `swift build`, `normalizeResourceBundle` | The packages' resources | Exists |
| 7 to 9 | Catalogs, loose icon PNGs | `assembleAssetResources` | The output of the cloud job, checked against its manifest (ADR-0016). Rows 8 and 9 from the catalog compiler, when the app's catalog is in scope (ADR-0018) | Exists |
| 10 | Storyboard | Nobody | ADR-0011 rule 3; the storyboard check | `buildInfoPlist` drops the keys. The check of the launch storyboard is ADR-0022; `Main.storyboard` passes only as Flutter's untouched one |
| 11 | `Info.plist` | `buildInfoPlist` | The app's plist, the build settings, the SDK's files (ADR-0011 rule 2) | Exists |
| 12 | `PkgInfo`, `AppFrameworkInfo.plist`, the app's privacy manifest | A new step: the Resources phase (below) | The app's project | New |
| 13, 15 | Signatures, `embedded.mobileprovision` | `wincode sign` | Not part of the unsigned IPA | Exists |
| 14 | The four Xcode keys | Nobody | ADR-0011 rule 2 | By policy |

New with them: the step that puts the files into one `Runner.app` folder and zips it (`assembleApp`), which the private assemble script did by editing an older IPA. It reads no other IPA. The entries are written in sorted order with fixed times and modes, so the same inputs give the same `unsigned.ipa` bytes, and "build twice, compare" is a check that costs nothing. `wincode_core` reads zip files today and writes none; the writer uses the Dart library's own deflate and adds no dependency.

**As built (pull request 4).** `assembleApp(parts, ipa)` takes parts, each with a producer from a closed list (`Producer`: the rows of the matrix, and the cloud job) and an origin (`from`). The `actool` stand-in is not on the list. It stops, leaving no IPA, when a path is in two parts, when a compiled catalog (`.car`) comes from any part but the cloud job's (since ADR-0018, the app's own `Assets.car` and its loose icon PNGs may also come from the catalog compiler, and from nothing else), when there is no file, and when the IPA it wrote, read back, differs from its manifest. Entries are sorted by name and dated 1980-01-01 with no extra fields; files are 0644, Mach-O files and folders 0755; a file is deflated at level 6 and stored when that does not shrink it. A part of the job's output is made by `AppPart.assetCatalogs`, which uses the checks of `assembleAssetResources` (the inputs hash, the recipe, every SHA-256).

Run on build 18's files on the maintainer's PC (read-only, into a scratch folder, nothing signed or sent): the IPA has the same 907 files as build 18's unsigned IPA, all equal by SHA-256, and the same 421 folder entries. 454 of the files come from a source of their own: `Runner`, `App`, the 25 files of the engine folder, 417 files of the 25 resource bundles as `swift build` wrote them, the three small files (written by `rootResourceFiles` from the project), and the job's seven files. 453 are taken from build 18's own IPA, because no separate copy exists on the PC: `flutter_assets` and `App.framework`'s `Info.plist` (425), the hook framework (2), the app's `Info.plist` (1), and the `Info.plist` of each of the 25 bundles (their rewriting takes per-package inputs that the lost build 13 driver held). The container differs where the design says it should: build 18's entries are in no order, dated 2026-10-24, with some files 0600 and folders 0700 (as Xcode's unpack left them), and all deflated; ours are sorted, dated 1980-01-01, 0644/0755, 141 files stored, and the file is 64 KB smaller. Python's `zipfile` and Info-ZIP's `unzip` read it without a complaint.

### The three small files

Measured on 2026-12-13, read-only, on five Xcode-built apps kept outside the repository: Flutter's template app and the hooks sample of two runs of `oracle-reference-builds` in October 2026 (Flutter 3.47.7, the artifacts that ADR-0011 names as kept outside the repository), and the reference app (Flutter 3.47.5).

| File | What Xcode wrote | Its input | The rule |
| --- | --- | --- | --- |
| `PkgInfo` | 8 bytes, `APPL????`, in all five | `CFBundlePackageType` and `CFBundleSignature` of the app's `Info.plist`, which are `APPL` and `????` in all five | The assembler writes the two values of the merged `Info.plist`, one after the other. Only this pair is measured: with another value the build stops |
| `AppFrameworkInfo.plist` | A binary property list of 347 bytes with one SHA-256 (`275c1f72…e317`) in all five | `ios/Flutter/AppFrameworkInfo.plist`, an XML file with the same nine keys and values (720 bytes in the reference app's sources). The Runner target's Resources phase lists it | The assembler writes that file as a binary property list (`writePlistBinary`, which exists). A plain binary writer gives the same 347 bytes from those values (checked with Python's `plistlib`), so equal bytes is the test: a golden test with that hash |
| `PrivacyInfo.xcprivacy` at the root | The reference app: 4,179 bytes, XML. The four template builds: no such file | The reference app's `ios/Runner/PrivacyInfo.xcprivacy`, byte for byte, listed in the Resources phase. The template has none | The assembler copies the app's file when the Resources phase lists one, without changing a byte. With none, the bundle has none |

winCode never writes a privacy manifest for an app. What it says (tracking, collected data, the reasons for the listed APIs) is the owner's statement. Spike C's C1 wrote an empty one for the stock runner; that was a spike and is not carried over. `doctor --store` says what a missing one means (section 2).

Not known: whether an app is accepted without `PkgInfo` and `AppFrameworkInfo.plist`. C1 had neither and was processed as valid (spike C). They are written anyway, because Xcode's bundle has them and they cost nothing.

### The rule behind them: the Resources phase

The builder reads the Runner target's Resources phase from `project.pbxproj`. `wincode_core` already reads the project for the flavors and the build settings (`parseOpenStep`, `resolveBuildSettings`); the phase reader is new. The flavor's `EXCLUDED_SOURCE_FILE_NAMES` and `INCLUDED_SOURCE_FILE_NAMES` are applied, because that is how the measured app chooses its catalog per flavor.

| Entry | What the builder does | Shown by |
| --- | --- | --- |
| `*.xcassets` | Nothing on the PC. The catalog is an input of the cloud job, and the assembler places the job's files (ADR-0016). With the catalog compiler on, a catalog in scope is compiled on the PC (ADR-0018) | Build 18, for the job. Build 21, for the compiler: a single-size icon and a launch colour (ADR-0018, section 4) |
| `Main.storyboard`, `LaunchScreen.storyboard` | The storyboard check of ADR-0011 rule 3. Nothing is shipped in their place | Build 17 |
| `AppFrameworkInfo.plist` | Written as a binary property list | The table above |
| `PrivacyInfo.xcprivacy` | Copied | The table above |
| Anything else: another property list, a `.strings` file, a `.lproj` folder, a settings bundle, a loose file | **The build stops** and names the entry | Not measured. Xcode converts some of these and copies others, and nothing here says which |

Flutter's template lists the first three kinds. The measured app lists those and the privacy manifest, so neither proof step meets the last row. An app that does builds in the hybrid lane until its kind is measured on a sample with the oracle workflow and gets a rule.

The same reading refuses what the lane cannot build, before anything compiles: a target that is not the app or its unit tests (an app extension), a script phase other than Flutter's two (reported and not run), an Objective-C source other than Flutter's generated registrant (winCode writes its own registrant, `generatedPluginRegistrant`), a synchronized folder group, and a plugin without a `Package.swift` (ADR-0003).

### The plugins and the pins

- **The plugin list** comes from `.flutter-plugins-dependencies`, which `flutter pub get` writes, and from each plugin's own `pubspec.yaml` (its plugin class and its Swift package folder). It replaces the nine hard-coded lines of the private driver. Flutter writes no such file for an app without any plugin. The lane takes a missing file for that only when no resolved package declares an iOS plugin; otherwise it stops, and says to run `flutter pub get`.
- **The pins** are the app's `Package.resolved` (`ios/Runner.xcworkspace/xcshareddata/swiftpm/`), as in build 17. An app that never met Xcode has none. winCode then resolves once on the PC, writes the file to that place, and tells the user to commit it. A later build never changes an existing file silently. The hybrid lane reads the same file, so both lanes build the same versions.
- **The Dart side** is pinned by the app's `pubspec.lock`: the copy in the build folder runs `flutter pub get --enforce-lockfile`.

### The app's `Info.plist` and the framework's, as built (pull request 6a)

Three pieces that builds 17 and 18 took from the base IPA are now code, and each was produced from the project on the maintainer's PC and compared with build 18 (read-only):

- **`appFrameworkInfoPlist`** writes `App.framework/Info.plist`: the project's `ios/Flutter/AppFrameworkInfo.plist` with `MinimumOSVersion` set to the deployment target, as `plutil -replace` leaves it. **Byte for byte equal** to build 18's file (754 bytes).
- **`mergeAssetPartialPlist`** puts the keys of the job's `partial-Info.plist` (`CFBundleIcons`, `CFBundleIcons~ipad`) into the app's `Info.plist`, as Xcode does with `actool`'s output. A key that the app has with another value is a conflict and stops the build: neither side is guessed to be right. `assetPartialInfoPlist` reads the partial plist from the job's output after checking its size and SHA-256 against the manifest.
- **`applyIdentity`** sets `CFBundleIdentifier` and `CFBundleDisplayName` from `wincode.yaml`: `bundle_id` (which already exists) and the new key **`display_name`** (at most 64 characters, a key of each app and not of `defaults`). They name the app record that the build is signed for, which may differ from the flavor's own, as the test record's does.

With the flavor reader of R3 (`readIosFlavor`) they give the app's whole `Info.plist`. For the one flavor of three that is the app's, the result is **equal to build 18's as a property list and equal byte for byte** when written (3,865 bytes); the other two flavors differ in the three keys that carry their sign-in client IDs. One input of that check was not independent: the display name, taken from build 18's own plist, since `display_name` did not exist when its config was written. `bundle_id` was read from the test record's own config.

### The engine

- **Where it comes from.** The app's own Flutter SDK fetches it: `flutter precache --ios` downloads Google's published `ios-release` artifact for the engine that the SDK names in `bin/internal/engine.version`, and the builder takes the folder `Flutter.xcframework/ios-arm64/Flutter.framework` whole. Spike A measured this on Linux (22 seconds; equal to `ios-release/artifacts.zip` apart from a licence file). On Windows it has not been run; step 0 of the proof does.
- **Checked at build time.** The engine version is the one whose `gen_snapshot` the build uses (`engine/README.md`), and the snapshot hash inside the engine binary equals the one inside the `gen_snapshot` (ADR-0004, check 1). A mismatch does not fail an upload; it fails the launch.
- **Compared once with an Xcode build's copy,** on 2026-12-13, for engine `deb287481e` (Flutter 3.47.7): the artifact that `flutter precache --ios` unpacked for spike A against the `Flutter.framework` inside the four Xcode-built template apps above.

| | Result |
| --- | --- |
| Files | 25 in both |
| Equal by SHA-256 | 24: `Info.plist`, `icudtl.dat`, the privacy manifest, the headers, the module map and `_CodeSignature/CodeResources` |
| The `Flutter` binary | Differs: 9,416,288 bytes in Google's artifact, 9,416,112 in Xcode's build |
| Before the code signature | The first 9,324,976 bytes are equal except three bytes: the two fields that hold the signature's length (the file size of `__LINKEDIT`, and the data size of `LC_CODE_SIGNATURE`) |
| The signature | Google's artifact carries Google's own: not ad hoc, with a team identifier and a CMS signature of 9,057 bytes. Xcode's build carries an ad-hoc one, with no team and an empty CMS blob, 176 bytes shorter |

So `flutter build ipa --no-codesign` signs the engine again, ad hoc, and changes nothing else in it. The reference app's copy (engine `af7e796e16`) has the same ad-hoc form and the same size. Google's artifact for that engine is not on the PC, so that pair is not compared yet (step 0).

- **Decision (maintainer, 2026-12-13): the artifact goes in as published, and its signer is checked after signing.** Store signing replaces every signature (ADR-0011 rule 4), so signing it ad hoc first would add a step and a signer that winCode does not have outside its tests, for bytes that do not survive. Not shown: that zsign gives the same signed file from both forms, since the space for the signature differs by 176 bytes. Step 0 signs both with a test certificate and compares. Either result is acceptable when the check below passes; it is recorded.
- **The engine's signer check.** After `sign`, `sign --verify-only` must show that `Flutter.framework/Flutter` carries the signature of the user's team, made by the user's certificate, and not Google's. `checkSignedIpa` already requires this of every Mach-O in the IPA: a code directory signed for the team, and a CMS signature that is the configured certificate's. Google's signature left in place therefore fails today, as "signed for team <other>, not <team>". Three things are added, so that the engine, the one binary that arrives already signed by someone else, is not covered only by a loop over all files:
  - the result names the engine on a line of its own: the framework, its team and its signer, redacted as `--redact` redacts the rest;
  - a test with an IPA whose engine binary keeps a signature of another team, which must fail, and one whose engine was signed by the test certificate, which must pass;
  - the same line is part of `doctor --store` on a signed IPA, and a condition of the stops S3 and S5 (section 5).
- **As built.** `checkSignedIpa` reads the engine's team, from its code directory, and the certificate of its CMS signer (`SignatureCheck.engine`), and judges them on their own (`engineFailure`): the user's team and the chosen certificate, or a failure that says what the engine carries. An app with no engine fails too. `sign`, `sign --verify-only` and the strict checks of `upload` print the result as the check `engine-signature` (failure `engine-signature-invalid`), besides the per-file failures that the same signature already gave.
  - The line names the framework and the team, which `--redact` hides. It names the signer by the certificate's team, not by its common name: that holds a person's or a company's name, which `--redact` does not know.
  - The tests: the engine signed by the test certificate passes. It fails when it keeps another team's signature, as Google's engine is published; when it is signed for the user's team by another certificate; when its code directory names another team under the chosen certificate; when it is unsigned; and when the app holds none. Six mutations of the rule (judged never, the team only, the certificate only, never read, a missing engine passing, the CLI dropping the line) each make a test fail.
  - `doctor --store` does not carry the line: the signatures of a signed IPA stay in `sign --verify-only` (section 2).

### The resource bundles' inputs, as built (pull request 6b)

The 25 resource bundles of the measured app were rewritten by `normalizeResourceBundle` with inputs that the lost build 13 driver held. They are now derived, and each of the 25 `Info.plist` files was produced and compared with build 18's (read-only):

- **`findResourceBundles`** selects the `*.bundle` folders of the products folder (84 entries: objects, module folders, a dSYM, the executable and more, and 25 bundles).
- **`dumpSwiftPackage`** runs `swift package dump-package` for a package (the plugins' copies, and SwiftPM's checkouts), which reads the manifest and resolves nothing.
- **`resourceBundleInputs`** matches each bundle to the package and the target it is named for, `<package name>_<target>.bundle`, where the package name is the `name` of its manifest. Reading the name apart at an underscore is ambiguous (`a_b_c`), so the match runs the other way, from the packages' own names; a bundle that no package explains, or that two could have made, stops the build, and so does a package with no iOS platform, for which what Xcode builds is not measured. The package's iOS version is `declaredIosTarget` of its dump (raised to 12.0 when lower).
- **The package directory** of a bundle's identifier is `<name>-<version>` for a plugin (`SwiftPackage(directoryName:)`) and the identity for a package fetched from git, which is the checkout folder's name in lower case (`SwiftPackage.checkout`): SwiftPM keeps the case of the URL in the folder (`GoogleSignIn-iOS`) and Xcode uses `googlesignin-ios`. The first version of the check took the folder's name as it is, and 7 of 25 bundles differed in `CFBundleIdentifier` and nothing else.
- **`ResourceBundleInput.infoPlist`** writes the plist with `resourceBundleInfo` as a binary property list.

On the maintainer's PC: 18 package manifests read (12 seconds in WSL2), all 25 bundles matched to exactly one package and target (7 bundles of plugins, 18 of SwiftPM's packages), and **25 of 25 `Info.plist` files equal build 18's byte for byte**. The device family came from the project's build settings, and the SDK keys from the SDK.

### The build hooks, as built (pull request 6c)

Spike E's hook run (`run_hooks.dart`, the `clang-ios` wrapper and the `xcrun` shim) is library code now: `runBuildHooks`, then `buildHookFrameworks`.

- **Which packages.** `findHookPackages` reads the app's resolved package graph (`.dart_tool/package_graph.json` and `package_config.json`) as hooks_runner does for a build: the packages that the app reaches through its dependencies, not its dev dependencies, whose folder has `hook/build.dart`. With none, nothing runs.
- **Where.** In a folder of the neutral build folder in WSL2 (`/var/tmp/build/hooks`). The packages that the hooks need are fetched again into it with `dart pub get` and `PUB_CACHE` inside the folder, fixed at the versions of the app's `pubspec.lock` (as dependency overrides), and each content hash must equal the lock's. Their sources then have a path that names nobody, and a package's files come in the order of its archive, as on any Linux (a hook that lists its sources links them in that order). A package the hooks need that is not hosted (a path, git or SDK package), and user defines for hooks, stop the build: they are not measured.
- **Which runner.** The runner program is written into the folder with a `pubspec.yaml` that pins `hooks_runner`, `hooks`, `code_assets`, `data_assets`, `file`, `logging` and `package_config` at the versions in the app's Flutter's `flutter_tools/pubspec.yaml`. The `dart` that runs it must be that Flutter's Dart (`bin/cache/dart-sdk/version`); for the check, the Linux Dart SDK of Flutter 3.47.5's engine (3.13.4). The hooks get what flutter_tools 3.47 gives them for an iOS release build: arm64, the iPhoneOS SDK, iOS 15 (`targetIOSVersion`), dynamic linking and linking enabled, and then the link hooks run. Spike E ran them with linking disabled.
- **The wrapper and the shim** are written into the folder only (`bin/clang`, `xcrun/xcrun`), with their paths written in rather than derived from `HOME`. The shim's folder is first on the hooks' own `PATH`, followed by `/usr/local/bin:/usr/bin:/bin`, so nothing of Windows' `PATH` reaches a hook.
- **Stops.** The shim answers `xcrun --show-sdk-path --sdk iphoneos` and nothing else. It logs any other call (another tool, or another SDK such as the simulator's) with the folder it came from, which is the package's, and the run then stops with the package and the call, even when the hook went on. A hook that fails stops the run with hooks_runner's report (the package, its exit code, its output). A library outside the folder, and a link mode other than a bundled dynamic library, stop it too.
- **Frameworks.** `buildHookFrameworks` makes each framework with `buildNativeAssetFramework` and returns the names for `nativeAssetsManifest`. `toWslPath` now also turns the `\\wsl.localhost\<distribution>\...` form, which is how Windows names a WSL2 folder, into the path inside it, and `buildNativeAssetFramework` gives `llvm-objcopy` that path.

Read-only check on the maintainer's PC, for build 17's commit (the copy in `C:\build\app`): one package with a hook (`objective_c` 9.5.0), 16 packages pinned for it, all with the lock's hashes; one code asset, bundled. The run took 13 seconds the first time, and 4 to 6 seconds in later runs from an empty folder. Against build 18's `objective_c.framework`:

| File | Result |
| --- | --- |
| `Info.plist` | 791 bytes, **equal byte for byte** |
| `objective_c` | 149,456 bytes, the same size. **103 bytes differ, all in the load commands:** `sizeofcmds`, the size of `LC_ID_DYLIB` (136 bytes against 128), the four commands after it, which sit 8 bytes later, and `LC_UUID` |

Why, measured:

- **Where build 18's framework came from.** Neither build 17's drivers nor the real app made it. It was made on 2026-10-26 by spike E's scripts, from a sample app with the same `objective_c` 9.5.0, in a folder under a home directory, with linking disabled. That run's files are still in WSL2.
- **`LC_ID_DYLIB`.** lld gives a library its output path as its install name, and sizes the command for that path. `setInstallName` writes `@rpath/objective_c.framework/objective_c` into the same command and keeps its size. The hook writes to `<packages>/.dart_tool/hooks_runner/shared/objective_c/build/<hash>/objective_c.dylib`, which is 5 characters longer from `/var/tmp/build/hooks/packages` than from the sample app's folder, so the command is 8 bytes longer. The header has room for it, so nothing after the load commands moves. A run in a folder whose path is as long as the sample app's gave a command of the same size, and then **only the 8 hash bytes of `LC_UUID` differed**.
- **`LC_UUID`.** lld's UUID is a hash of the linked file before it is stripped, and of the file's name. That file holds the install name and 24 debug-map entries with the paths of the object files and of the sources, so the UUID follows the folders. Linking the sample run's own object files again, where they are, with its command, gave its library byte for byte, UUID included, and `buildHookFrameworks` on that library gave **build 18's two files byte for byte**. Changing only the object files' modification times changed nothing.
- **Reproducible.** Two runs in `/var/tmp/build/hooks` gave the same bytes. The folder is the same on every PC and the packages are fetched into it, so the bytes do not depend on who builds.

### `wincode build --lane pc`, as built (pull request 6d)

`wincode build --lane pc` (or `lane: pc` in `wincode.yaml`; `mac` stays the default) runs `buildPcLane` of `wincode_core` on a Windows PC with WSL2, then `doctor --store` on its output, and states the licence risk each time it runs. In order, with its stops:

1. **The project, before anything is emptied.** The Resources phase (an entry with no rule stops the build). The Sources phase (`readSourcesPhase`, new): the Swift files of `Runner` are the runner's sources, and an Objective-C file other than Flutter's registrant stops the build. An app catalog without `wincode-assets.json` stops it, unless the catalog compiler is on (step 4). The `gen_snapshot` of the app's engine must be in WSL2 (`~/.wincode/engines/<engine>/gen_snapshot`), or the build stops with the engine and the two scripts that build it.
2. **The neutral folders** `C:\build` and `/var/tmp/build`, owned through their marker (`prepareBuildRoot`). The WSL2 side is checked, made or emptied inside WSL2, after the Windows side's lock is taken.
3. **The commit.** The tracked files of the checked-out commit go to `C:\build\app`; a changed tracked file stops the build.
4. **The catalogs.** `inputs_sha256` is computed on the PC: the tree IDs of the app's folders by Git for Windows, those of a package's folders by Git in WSL2 after a shallow fetch of the commit (ADR-0016, section 4). The job's result must be in the store, `%USERPROFILE%\.wincode\resources\<inputs_sha256>\`, and it is checked file by file. Without it, the build stops with the hash, and says that the job is a macOS run that needs `RUN`. With the catalog compiler on, the app's own catalog is compiled first, and the job's result is needed only for an out-of-scope catalog and for package catalogs (ADR-0018, section 3).
5. **The engine's published artifacts** (`flutter_infra_release/flutter/<engine>/`): the Linux Dart SDK, for the build hooks, and the iOS engine (`ios-release/artifacts.zip`, of which `ios-arm64/Flutter.framework`). The SHA-256 of each is recorded on first use in `%LOCALAPPDATA%\wincode\engine-artifacts.json`, and checked against it every time after.
6. **The Dart side:** `flutter pub get --enforce-lockfile`, the kernel, `App` (`gen_snapshot` in WSL2), `flutter_assets`.
7. **The build hooks** (pull request 6c) and their frameworks, and `NativeAssetsManifest.json` in `flutter_assets`.
8. **The runner:** the plugins of `.flutter-plugins-dependencies`, copied into `/var/tmp/build/pub`; the runner package; `swift package resolve`; the pins rule (the app's `Package.resolved` must equal the resolution, and a missing one is written into the project and said); the recorded patches, each checked by the SHA-256 of its diff (third_party/README.md); `swift build` with the recording `actool` stand-in.
9. **The catalogs that `swift build` asked for:** the job's manifest must deliver each one. A catalog with nothing but its `Contents.json` needs no file.
10. **The plists and the small files:** the 25 bundles' `Info.plist` (6b), the app's `Info.plist` (6a), the three small files (pull request 1).
11. **The output:** the path-leak check on every file, `assembleApp`, then `unsigned.ipa` and `build-manifest.json` in the output folder (and `catalog-manifest.json`, when the catalog compiler made the app's catalog), and `doctor --store` on them.

**What the first runs changed:**

- **winCode fetches the engine.** Flutter on Windows downloads no iOS artifact: `flutter precache --ios` leaves them out on any host but macOS, and `--all-platforms` downloads every platform's. The builder fetches the one file, the engine's `ios-release/artifacts.zip`, from where Flutter's own cache fetches it, as it does the Linux Dart SDK, and records its hash on first use. That replaces "the app's own Flutter SDK fetches it" (above), and the refused alternative "Downloading the engine from the storage URL ourselves" is now the design.
- **`wslRunner` gave its arguments to a shell.** It ran `wsl.exe -- command`, which joins the arguments into one line for the default shell, so `$` was expanded and quotes dropped. It now runs `wsl.exe --exec`, which passes them as given, as its documentation said. The earlier steps passed plain words, so their results do not change.
- **`swift build` runs `actool` from the runner package's folder,** so the stand-in is installed there too. It compiles a bundle's catalog into `<bundle>-b.build/assetcatalog_output/thinned`, and runs a second pass per target into the products folder for the asset symbols. The payments SDK's `StripeiOS.xcassets` holds only its `Contents.json`, and build 18's `Stripe_Stripe.bundle` has no `Assets.car`.
- **SwiftPM leaves its checkouts read-only.** The recorded patch makes the folder writable first. The patch is a rule: each `#Preview` block below an `@available` line is removed with it. Checked by the recorded hash, it gives the recorded diff exactly: 4 files, 74 lines, SHA-256 `5cfd56da…`.
- **Flutter's `dart.bat` sets `FLUTTER_ROOT`** to its own SDK. A `wincode` started through it builds with that SDK, whatever the variable said. The Dart VM itself (`dart.exe`) and a compiled `wincode` keep the variable. Since 2026-12-25 winCode is started with `wincode.exe`, which `packages/wincode_cli/tool/build_exe.dart` builds.
- **A CRLF checkout of the Flutter SDK changes the licence list,** and the app's snapshot (below). A store build is not made from it: the lane stops before anything is emptied and says how to check out the release with LF line ends for winCode, apart from the checkout that other builds use (the maintainer's decision after 6d; 6d itself only warned). Since 2026-12-25 the first step of `ship` says it too (ADR-0019, "What the first step checks in the pc lane").
- **The WSL2 distribution is a fact of the PC.** It is recorded once, in `%LOCALAPPDATA%\wincode\machine.json`, the first time winCode finds its toolchain in one: `doctor --sign` when zsign checks out, or a `--lane pc` build that succeeds. `WINCODE_WSL_DISTRO` overrides it for one run, and winCode never changes the record (decided after 6d; 6d read only the variable).

**Not built:** a Linux host (the lane runs on Windows with WSL2), `WINCODE_BUILD_ROOT`, `--events`, `--build-number auto`, the census's WARN for a new first folder (the counts are in the manifest), user defines for hooks and hook packages that are not hosted (6c). The first resolution for an app with no `Package.resolved` is written, and was not run.

**Proof, read-only on the maintainer's PC.** Nothing was signed, uploaded or run on macOS. The input was build 17's commit (`7cc6a69`) in a private clone, with the test record's identity and build number 19. Each run was `wincode build --lane pc` into the neutral folders; build 17's old folders were moved aside, and nothing was deleted.

- **The first run** used the default WSL2 distribution, which has no toolchain. It stopped before anything was emptied: "winCode has no gen_snapshot for engine af7e796e16 …". With `WINCODE_WSL_DISTRO` naming the toolchain's distribution, the build ran.
- **With the Flutter checkout that build 17's kernel came from** (`C:\src\flutter`, 3.47.5, line ends CRLF): 377 seconds; 906 files, 29,091,592 bytes, each with its producer (9 producers). `doctor --store` passed with build 18's three warnings: the iOS 26.5 SDK notice, and `CLLocationManager` and `LAContext` without their keys. A second run from an empty folder gave the same files.
- **Against build 18, by content:** 906 files in both, and **902 equal by SHA-256.** Among them are `Runner`, `App`, the 25 bundles with their `Info.plist`, the job's five catalogs and two icons, `App.framework/Info.plist`, `flutter_assets` except one file, the three small files, and the engine's other 24 files. The differences:

| File | Why |
| --- | --- |
| `Info.plist` | `CFBundleVersion` only: 19 against 18 |
| `Flutter.framework/Flutter` | Google's signature in place of Xcode's ad-hoc one. Before the signature, the 9,324,976 bytes are equal except the 3 bytes of the two length fields, as section 1 measured for 3.47.7. The signature is 176 bytes longer: requirements of 180 bytes against 12, and a CMS signature of 9,055 bytes against an empty one. `sign` replaces it (decision 5) |
| `objective_c.framework/objective_c` | The 103 load-command bytes of 6c, accepted by the maintainer: the hook ran in another folder |
| `flutter_assets/NOTICES.Z` | The Flutter SDK's `LICENSE` has 25 carriage returns in a CRLF checkout. They are in the list, and they change the sort order of its two `flutter` entries. Build 18's list was made with an LF checkout of the same release |
| `App.framework/_CodeSignature/CodeResources`, only in build 18 | Xcode's ad-hoc signature of `App.framework`, from build 18's base. An unsigned IPA has none, and `sign` writes one. The hook's framework has none in either |

- **With the LF checkout of the same Flutter release** (`FLUTTER_ROOT`): `NOTICES.Z` is equal to build 18's, and `App` differs from it in 500 bytes. The two runs differ in those two files and nothing else, and build 17's own `App`, kept from its run, equals the CRLF run's byte for byte. Build 18 was assembled from two checkouts of one release: its `App` from build 17's CRLF checkout, its `flutter_assets` from the base's LF checkout. A build from one checkout matches one of them. An LF checkout is what a Mac has, and it is what the warning asks for.

### The catalogs, for an app with no copy

- **The settings** that ADR-0016 read from the Xcode-built copy's `Info.plist` come from the project's build settings instead: `IPHONEOS_DEPLOYMENT_TARGET`, `TARGETED_DEVICE_FAMILY`, the development region and `ASSETCATALOG_COMPILER_APPICON_NAME`. A catalog setting that the recipe has no flag for (an accent colour name) stops the build: the recipe is Xcode's captured line, and nothing is added to it by guess. This stop was not built: a build that takes the catalog from the job does not look at such a setting. With the catalog compiler on, one makes the catalog out of scope (ADR-0018, section 3).
- **`wincode-assets.json`** is written by hand in the first version (ADR-0016). Writing it from the project is a later convenience: the app's catalogs from the Resources phase, each package's catalog from the resolved packages and their pinned commits.
- **`swift build` needs an executable named `actool`** as soon as a package has a catalog (ADR-0012, item 1). The private driver uses a stand-in that compiles nothing. ADR-0012 refused to ship one, because it would hide the missing catalogs behind a silent success. This record amends that (decided by the maintainer on 2026-12-13): the builder writes a stand-in into the build folder that only records each catalog it is asked for, and the build fails unless the job's manifest delivers a file for every one of them.
  - **The stand-in writes nothing that ships.** What it makes is the empty output folder and the partial property list that `swift build` asks for, and a log of its command lines, all in the build folder. It compiles nothing and writes no `Assets.car`.
  - **That is enforced, not assumed.** The build manifest gives every `Assets.car` in the bundle the producer "the cloud job", with the SHA-256 of the job's manifest. The stand-in is not a producer. A file in the bundle that the manifest does not list fails the build, and `doctor --store` compares each catalog with the job's manifest.
  - **Since ADR-0018** the app's own `Assets.car` and its loose icon PNGs may have a second producer, "the catalog compiler", with its version and the SHA-256 of its manifest. A bundle's catalog is still the job's alone, and the stand-in is still no producer.
- **A dependency that needs a recorded patch** (today one: the four `#Preview` blocks of the payments SDK, `third_party/README.md`) gets it from the builder, in the scratch checkout only, and the build stops when the checksum of the resulting diff is not the recorded one. The patch is named in the build manifest.

## 2. Checking without a reference

Three things replace the copy. None of them runs an Apple tool or sends anything.

### `wincode doctor --store`

It reads the app's IPA from its output folder (the signed one when there is one), the build manifest beside it, and the project. Each rule answers PASS, FAIL, WARN or SKIP with a reason. `build --lane pc` runs it on its own output, and `upload` refuses an IPA that fails it.

The rules follow the zero-rejection table of `docs/PLAN.md`, row by row:

| Row of the table | The rule, with no reference | Today |
| --- | --- | --- |
| Final Xcode and the iOS SDK | The executable's build version says platform iOS and an SDK of at least the required major version (26 today; section 6). `DTSDKName`, `DTPlatformVersion` and `DTSDKBuild` are present and name that SDK | The link flag and the keys are written (ADR-0011 rules 1 and 2); nothing checks them |
| Minimum iOS 13 | `MinimumOSVersion` is at least 13.0 and equals the executable's minimum; no embedded binary needs a higher one; no binding is newer than the minimum | The last part exists (`doctor --binary --sdk`) |
| App icon | `CFBundleIconName` is set; the root `Assets.car` is the job's file for a catalog whose app icon has that name; every file that `CFBundleIcons` names is in the bundle; the job's icon keys equal the plist's (`iconKeyDifferences`); the job's `assetutil` dump has the 1,024 pixel icon. For a catalog of the catalog compiler, winCode's reader finds that icon in the file, opaque, for each device family (ADR-0018) | The assembler checks part of it |
| Privacy manifests, required-reason APIs | Every `PrivacyInfo.xcprivacy` in the bundle is a property list with Apple's four keys. The app's own equals the project's file. FAIL: a binary imports a symbol of one of Apple's required reason categories and no manifest in the app declares that category (App Store Connect refuses that since 2024-05-01) | Nothing |
| Purpose strings | For each class in a fixed table (camera, microphone, photo library, location, contacts, calendars, Bluetooth, motion, speech, Face ID, tracking, NFC), a binary that refers to the class needs its key in `Info.plist`, with text. Every purpose string of the project's plist is in the built one, unchanged | Nothing; `readMachO` gives the imports |
| Device-only arm64 | Every Mach-O has one arm64 slice for platform iOS: no simulator platform, no other architecture, no static library, no `.xcframework` | `readMachO` reads it; no rule |
| Signatures and entitlements | `sign --verify-only` on the signed IPA, with the engine's own line: its team and signer are the user's, not Google's (section 1) | Exists, with the engine's own line (`engine-signature`) |
| Launch screen, iPad orientations | `UILaunchScreen` is present, and no key names a storyboard; its colour and image names are in the app's catalog (from the job's dump; for a catalog of the catalog compiler, from winCode's reader, and a missing name is a WARN); with iPad in `UIDeviceFamily`, all four orientations or `UIRequiresFullScreen` | Nothing |
| Build number | `preflight` | Exists |
| `ITSAppUsesNonExemptEncryption` | WARN when the key is absent | In pull request 36, as a `preflight` warning |
| Same structure as the Xcode reference | The layout rules and the build manifest, below | Nothing |
| Apple's validation | `upload` reads the state, the errors, the warnings and the infos. A message code that was never seen is reported as new | Exists, except the report of a new code |

The lists (the required reason APIs, the classes that reach a protected resource, and the keys that explain them) are lists of names, not Apple software, and `store_lists.dart` says where each comes from and when it was checked (2026-12-13):

- **The required reason APIs** are those of Apple's `NSPrivacyAccessedAPIType` page, category by category. The maintainer's assistant checked them against the page, and the coding agent read the page's data and found one difference from what it was given: the page lists `getattrlist`, `fgetattrlist` and `getattrlistat` under `DiskSpace` as well as `FileTimestamp`. The list is the page's. Since a symbol of those three can serve either category, a binary that imports one needs a manifest that declares **either**. Only the C functions and `NSUserDefaults` leave an import, so only those are found; this rule **fails**, because App Store Connect refuses an undeclared use.
- **The keys** of the class table were checked, name by name, against Apple's "Protected resources" page, and every one is on it. `NSCalendarsUsageDescription` is marked deprecated there and stays for apps that target an iOS before 17.
- **The classes are winCode's own reading.** Apple publishes no list of the classes that reach a protected resource, and build 18, valid at Apple, refers to two of them without their keys, so the rule only warns.

**As built (pull request 5).** `checkStore` in `wincode_core` and `wincode doctor --store` in the CLI. Each rule gives PASS, WARN, FAIL or SKIP findings (a skip says what did not run and why); the CLI turns them into the checks `store-<rule>` of the doctor report (INFO for a skip, exit 1 for a FAIL). It reads `signed.ipa` or else `unsigned.ipa` in the output folder, `build-manifest.json` beside it, and the `ios` folder beside `wincode.yaml`. Where the build 18 data differs from the table above, the data won:

- **Privacy manifests:** 5 of the 23 in build 18 lack `NSPrivacyTracking` and `NSPrivacyTrackingDomains`, and the build is valid. The rule checks the structure (a dictionary, the types of the keys, each declared API type with a category and reasons), warns about a key Apple does not define, and compares the app's own manifest with the project's byte for byte. It does not ask for all four keys.
- **Purpose strings:** build 18's `Runner` refers to `CLLocationManager` and `LAContext`, has neither key, and was processed as valid, so a reference to a class is a WARN, not a FAIL. An empty purpose string, and one that differs from the project's text, fail. A text is never printed.
- **The App binary is a fat file** (one arm64 slice), so the device-only rule reads fat headers and judges a slice by the fat header's CPU type.
- **A framework's `_CodeSignature` folder does not make an IPA signed** (Google's engine arrives with one): the profile in the app does.
- **Not built:** the 1,024 pixel icon and the launch colour and image in the catalog (they need the cloud job's `assetutil` dump; built since for a catalog of the catalog compiler, ADR-0018); bindings newer than the minimum (`doctor --binary --sdk`); symbolic links in the archive (`ZipArchive` does not expose entry modes); the signatures of a signed IPA, with the engine's own line of decision 5 (they stay in `sign --verify-only`); the word list of the path-leak check (the build command gives it a place).

**The layout rules** stand where "same structure as the reference" stood:

- one app in `Payload/`; `CFBundleExecutable` names a Mach-O executable at its root; the identity keys are present and well formed;
- each framework has an `Info.plist` and the library it names, with the install name `@rpath/<name>.framework/<name>`;
- every library that a binary loads through `@rpath` is in `Frameworks/`, and every other one is in the SDK;
- the executable's rpaths are exactly `/usr/lib/swift` and `@executable_path/Frameworks` (ADR-0011 rule 3), and it does not load `SwiftUICore` (ADR-0012);
- each resource bundle has an `Info.plist`;
- nothing that never belongs: sources, an uncompiled catalog or storyboard, a compiled storyboard or nib, a `.DS_Store`, an object file, a symbol bundle, a symbolic link;
- no `$(` is left in any property list value;
- no path leak (section 4).

### The build manifest

`build-manifest.json`, written by `build --lane pc` beside `unsigned.ipa`. For every file of the bundle: its path, size, SHA-256, its producer (the matrix row) and what it was made from (the app's commit, a plugin and its version, the engine version, the job's `inputs_sha256`, a recorded patch). It also holds the winCode commit, the toolchain versions and the resolved build settings.

`doctor --store` checks the IPA against it: every file is listed and equal, nothing listed is missing, and after signing only signatures and the profile were added. This is what the reference's file list did, with the build's own plan as the list.

As built, `build-manifest.json` is format 1: `app`, `info` (strings that the caller states: the winCode commit, the toolchain versions, the settings) and `files` sorted by path, each with `path`, `size`, `sha256`, `producer`, `row` and `from`. `BuildManifest.parse` refuses a file with no producer, one that is not on the list, or no origin, a path twice, or an unsafe path. `verifyIpaAgainstManifest` reports the files of an IPA that the manifest does not list (they have no producer), the files it lists that are missing, and those that changed; it does not yet allow what signing adds.

What it cannot see is a file that Xcode would have made and that no rule knows. That is why the builder stops on an input it has no rule for (section 1) and never leaves one out silently.

The manifest names the app's files. It stays beside the IPA, outside git, and is never public.

### The declarations, against the app's own sources

The four rules of `tools/ipa-declarations` (URL types, queried schemes, entitlements, universal-link hosts), with the expected side read from the project instead of from a reference bundle: `ios/Runner/Info.plist`, and the entitlements file that the configuration's `CODE_SIGN_ENTITLEMENTS` names. It is a group of `doctor --store`, in Dart, because a user's PC has no Python (ADR-0013). The Python tool keeps its two-bundle form.

Its limit, said plainly: a value such as `$(SOME_CLIENT_ID)` is filled from winCode's own reading of the xcconfig files, on both sides. A wrong reading there is not caught by this check. A device test of the flow that returns through that URL catches it.

**As built (before build 20).** The rule `declarations` of `checkStore`, which `doctor --store` reports as `store-declarations`:

- **The project's side.** `projectDeclarations` reads `CFBundleURLTypes` and `LSApplicationQueriesSchemes` from the project's `Info.plist`, and the file that `CODE_SIGN_ENTITLEMENTS` names for the app's configuration. It puts the build settings in, as the pure lane does (`buildInfoPlist`, `buildEntitlements`); `$(AppIdentifierPrefix)` is the team of `wincode.yaml`. A variable that no build setting defines leaves the rule out, with one line that says so: the build's value cannot be known.
- **The four checks** follow the rules of `tools/ipa-declarations`:
  - the URL types are equal, and so are the queried schemes;
  - every entitlement of the project's file is in the executable's signature, with the same value, and the signature adds none but the five that signing takes from the profile;
  - the `applinks:` hosts are equal.
  An unsigned IPA has the last two skipped until `wincode sign`.
- **The output names keys and counts, never a value:** the values are the app's identifiers.
- **Tests:** each of the tool's self-test cases has a test of its own, in `wincode_core` and through the command. Thirteen mutations of the rule each make a test fail: leaving out a comparison or one of the three entitlement checks, skipping nothing on an unsigned IPA, keeping or misreading the variables, taking an unknown variable as empty, and leaving the rule out of `checkStore`, the project out of `doctor --store`, or the entitlements file out of the project.
- **Not run yet against the two-bundle tool.** Step 2 runs both on the reference app (section 5): they must agree.

### What stays a reference-only check

| Check | Needs | Where it stays |
| --- | --- | --- |
| `tools/ipa-diff`, `tools/ipa-declarations` with two bundles | An Xcode-built copy | winCode's own sample apps, built by Xcode in the oracle workflow; and an app that has a copy, as a cross-check |
| `doctor --binary --reference` | Xcode's binary | The same |
| Rung 1 of ADR-0016: each catalog's `assetutil` entries against the reference's | The reference's catalogs | The same. For a new app the job checks its dump against the sources instead: every image set, colour set and icon set of the catalog's folders is an entry, and the header has the input file's platform and deployment target. That is a small addition to the job |
| Byte equality of `App` and `Runner` with an earlier build | An earlier build of the same commit | The reference app's cross-check (section 5) |

From its second release on, an app has a reference of its own: its last accepted winCode build. `tools/ipa-diff` against it shows what a release changed.

No rule replaces a run on a device, or App Review.

## 3. From the private drivers to generic code

### What moves where

| Private driver | What it hard-codes | Becomes |
| --- | --- | --- |
| The kernel driver | The app's folder, the Flutter SDK's folder, the flavor, the entry file | A step of `build --lane pc`: `buildKernel`, with `flavor` and `target` from `wincode.yaml` and the SDK that `flutter_version` names |
| The `App` driver | The engine version, the toolchain's paths under one user's home folder, the minimum iOS version, the WSL distribution | `buildAppBinary`, `finishAppBinary`; the engine version from the SDK; the tools found by a toolchain lookup, as `sign` finds zsign; the minimum from the build settings |
| The WSL prepare script | Nine plugin folders with their versions, private input folders; it deletes the build folder first | `prepareBuildRoot` in `wincode_core` (new): it owns the folder through a marker file (section 4), and copies the plugin packages and the engine slice in. SwiftPM's own cache replaces the private mirrors |
| The `Runner` driver | Nine plugin lines (name, version, folder, class), the two app sources, the deployment target, a `PATH` | Plugin discovery (new); `writeRunnerPackage`, `buildRunner` |
| The resolve-and-patch script | The patch's path and checksum | The pins rule and the recorded patches of section 1 |
| The assemble script | A base IPA, the three storyboard entries, the three replaced files, the build number | `assembleApp` (new), which reads no IPA |
| The `actool` stand-in | A log file under a home folder | Written by the builder into the build folder, with the manifest check (section 1) |
| The drivers' own package file | The path of one checkout of winCode | Nothing: the CLI depends on `wincode_core` |

The drivers are not copied and parameterised. The generic code is written against the same `wincode_core` functions. The private repository stays as it is, as the record of build 17, and its outputs are the oracle of the cross-check in section 5.

### What lives where

| Place | What |
| --- | --- |
| `wincode_core` | Reading the project (the Resources phase, the plugins, the pins); `prepareBuildRoot`; the engine slice; the writers of the small files; `assembleApp` and the zip writer; the build manifest; the path-leak check; the store rules |
| `wincode_cli` | `build --lane pc`, `doctor --store`, the lane key, the events, the exit codes, the redaction, the choice of the WSL runner |
| `wincode.yaml`, per app | The keys that exist: `bundle_id`, `team_id`, `profile`, `credentials`, `flavor`, `configuration`, `target`, `build_name`, `build_number`, `flutter_version`, `output`. Two new keys: `display_name` (pull request 6a) and `lane` |
| The app's own repository | `wincode-assets.json` (ADR-0016), `Package.resolved`, `pubspec.lock` |
| The PC, outside every repository | The keys (ADR-0014), the store of the job's results, the toolchain, the neutral build folder, an optional list of words for the path-leak check |
| **Never public** | An app's sources, names and identifiers. An Xcode-built IPA of a real app, or any file from one. The output of Apple's tools: the job's files stay in the user's private repository and on the PC. The build manifest and the logs of a real app. The list of words. Signing material. The private drivers |
| Public | The generic code, its tests with generated fixtures, and the sample app's sources |

Not added: Dart defines. Neither proof app needs them. An app that does is not covered yet.

### The lanes

| | Pure lane | Hybrid lane |
| --- | --- | --- |
| The plan's name | `wincode ship` | `wincode ship --lane mac` |
| The commands | `wincode build --lane pc`, then `sign`, then `upload` | `wincode build --lane mac` (what `wincode build` does today, ADR-0015), then `sign`, then `upload` |
| Who makes `unsigned.ipa` | The PC | Xcode, on a macOS runner in the user's repository |
| What the Mac does | The asset job: about one billed minute, and only when a catalog or the Xcode build changes | Every build: about 3 billed minutes for a small sample, about 7 minutes for a real app |
| The reference | None | The build is Xcode's own |
| Checks before signing | `doctor --store`, the build manifest, the path-leak check | The checks of ADR-0015 on the artifact |
| Checks after | The same: `sign --verify-only`, `preflight`, the strict checks of `upload`, Apple's validation | The same |
| Default for store builds | No, until the gates of section 6 | Yes |

`lane` in `wincode.yaml` is `mac` or `pc`, per app, and `mac` when absent. `--lane` on the command line wins. `build --lane pc` states the licence risk of the plan ("Licence and account risk") each time it runs.

There is still no `ship` command, for the reasons of ADR-0015 (section 1): a chain needs its own plan, one confirmation, a record to resume from, and one mapping of exit codes. When it is designed, `ship` is these three steps, and its `--lane` is `build`'s. (Designed since: ADR-0019.)

## 4. The neutral build folder, and the path-leak check

### The folder

Dart's snapshot holds the file URI of the generated entry file, and the Swift link keeps the paths of object files and package sources (`docs/spikes/spike-f-device-test.md`). A build in a person's own folders puts a user name and a project name into the binaries that go to TestFlight. Builds 17 and 18 were made in fixed neutral folders, by hand. The generic build makes that a rule.

| Where | Folder | Holds |
| --- | --- | --- |
| Windows | `C:\build\app` | The tracked files of the commit that is built. `flutter pub get --enforce-lockfile` and the kernel compile run here |
| Windows | `C:\build\out`, `snap`, `runner-layout`, `runner-work` | The kernel, `App`, `Runner`, the generated runner package, the logs |
| WSL2 | `/var/tmp/build/pub`, `layout`, `scratch`, `fw`, `stubs` | The plugin packages, the runner package, SwiftPM's scratch folder, the engine folder, the `actool` stand-in |

On a Linux host everything is under `/var/tmp/build`. These are the folders of builds 17 and 18, kept on purpose: the reference app's from-scratch build can then be compared with build 17's files byte for byte (section 5).

**Decided by the maintainer on 2026-12-13:** these names are for the proof. After step 2, once the byte comparison with build 17 is no longer needed, the folders move to a name that winCode owns, in a pull request of its own. The rules below do not depend on the name.

- **The same for every app and every PC.** There is no key for it in `wincode.yaml`: a folder per app would put the app's name into the binaries.
- **winCode owns the folder through a marker file.** It creates the folder when there is none. A folder of that name without the marker stops the build, even an empty one, and so does a file or a link in its place; winCode never empties a folder it did not make. With the marker it empties and refills it for each build, as the private script did. A user hands a folder to winCode by creating the marker, `.wincode-build-root`, in it.
- **One build at a time** on a PC: the operating system's lock on a file in the folder (`.wincode-build.lock`); a second build stops with a message. The lock is taken before anything is emptied, and goes with its process, so a build that was killed leaves nothing to clean up.
- **What is built is a commit.** The copy holds the tracked files of the checked-out commit, and the commit is in the build manifest. A changed tracked file stops the build.
- **One override for the whole PC,** `WINCODE_BUILD_ROOT` (and its WSL2 twin), for a PC where the name is taken. The bytes then differ from another PC's. The check below judges the result, whatever the folder.

### The check

`path-leak`, in `wincode_core`. It runs on `Runner` and `App` when they are built, and on every file of the assembled bundle before the IPA is written. `doctor --store` runs it on any IPA.

- **What it looks for.** The words are computed on the PC at build time and stored nowhere: the user names of Windows and of WSL2; the home folders, and the shapes of one (`C:\Users\`, `/home/`, `/Users/`, `/root/`, each followed by a name and a separator); a drive mount (`/mnt/` and a drive letter); the PC's name; the real path of the app's project, and its folder's name; the name of its git remote. Plus the lines of an optional file on the PC, outside every repository, for names that only the maintainer knows, such as a client's.
- **How.** Each word is searched in each file as UTF-8, UTF-16LE and UTF-16BE, names without regard to case (ASCII letters; other characters exactly). The shapes are searched in the same three encodings. ASCII text in UTF-16LE reads, one byte on, as UTF-16BE, so one string is found twice: matches that overlap count once.
- **A hit fails the build,** before signing, with the file and the kind of match. The matched text and the words of the list are never printed or logged, with `--redact` or without: a report holds a file, a kind and a count.
- **A census, reported and not enforced.** The manifest gets the count of path-like strings in `Runner` and `App` by their first folders. Build 17's `Runner` had 2,696, all under `/var/tmp/build`. A new first folder is a WARN.
- **As built (pull request 3), and what the first runs on real builds changed.** Run on the unsigned IPAs of builds 14, 17 and 18 (907 to 910 files each, 6 seconds), the first version of the shapes found things that are not leaks, and two rules were tightened:
  - A home shape (`/home/`, `/Users/`, `/root/`) must start a path: a package URI whose folder is called `home` (`.../modules/home/<next folder>/...`) is not one, and the first version took the app's own for one in `App`. A drive path needs two folders (`C:\a\b`): the bytes of images, fonts, catalogs and the engine's code look like `C:\` plus one character by chance, in 9 files of the IPA.
  - Paths under the neutral folder are counted, not failed: that is what the folder is for. Build 17's and build 18's `Runner` hold 2,696 of them (the number above), their `App` one (`C:/build/app/...`, the generated entry file's URI), and nothing else in the IPA is a finding. Build 14, made in the maintainer's own folders, gives its `Runner` 2,608 home folder paths and 88 mounted drive paths (2,696 again), and its `App` one drive path outside the build folder.
  - Not built yet: the census by first folder and its WARN, and the WSL2 side of the build folder (its marker and emptying run inside WSL2, with the build command).
- **What it does not see.** The inside of compressed files (`NOTICES.Z`, the renditions of an `Assets.car`). And what is the app's own: its Dart package name, its class names and its routes are part of the app, in Xcode's build too. A route such as `/home/` followed by nothing is not a hit; the shape needs a name after it.
- **The remote's name in the app's own names** (2026-12-24). A repository is often called like a part of its app's bundle ID, `myapp` with `com.company.myapp`, and the name of the git remote stopped such a build. That name is no leak in a name that the app declares, in the place where it declares it:
  - in the app's `Info.plist`: `CFBundleIdentifier`, `CFBundleDisplayName`, `CFBundleName`, and `CFBundleURLName` and `CFBundleURLSchemes` of `CFBundleURLTypes`, when the value is a name. A value with a slash, a backslash or an at sign, or with `.git` at its end, is a path or an address, and still stops the build;
  - in `App`: the Dart package's name where a library is named, `package:<name>/`.

  Anywhere else it stops the build as before, and for the `Info.plist` the message names the key. The project folder's name is treated so only when it equals the remote's, as a clone's does. The other words are looked for in every file as before. Two places cannot be told apart from a leak, so the name still stops the build there: a text on its own in `App` or `Runner`, such as a title, and a sentence in `Info.plist`, such as a purpose string.
- **`public_repository_name: true`** (2026-12-24) is for those two places. With it in `wincode.yaml`, the user says that the repository's name is public, and winCode guesses nothing. It is a key of the pure lane, off by default, and may be shared in `defaults`.
  - **What it allows:** the remote's name as a word, in any file. The project folder's name follows only when it equals the remote's.
  - **What still stops the build:** the name in a path or in an address. That is the name in a segment next to a slash or a backslash (`company/myapp`, `work/myapp/ios`), before `.git`, or in what follows `git@` or `user@host:`. Every other private word is looked for as before, even when it is the same word.
  - **What looks like a path and is none:** the host of an `http` or `https` address (`https://myapp.com/terms`), which is the app's own domain and not the repository's address; and a line break that a text file writes as `\n` right before the name.
  - **In doubt it stops.** `MyApp/1.0`, `packages/myapp_ui/…` and `package:myapp_ui/…` have the form of a path, so they stop the build with the key on too. The one exception is the app's own Dart package in `App`, above. A repository whose name is a word like `app` cannot pass at all, because winCode's own build folder, `C:\build\app`, is a path in `App`.
  - **What it can miss:** a segment is read up to a space or another character that a repository's name cannot hold. So a folder's name with such characters on both sides of the name, as in `/my myapp files/`, is taken for words. The project's own path and the home folders are found all the same, by their own rules.
  - **The message** suggests the key only when the build would pass with it: when a stopped build is checked again as if the key were on, nothing may be left. A build with the key on says so in its log.
- **Its test** is a fixture with a planted name in each encoding, which must fail, and one without, which must pass.

Paths as such are not what Apple refuses: the Xcode-built copy holds its runner's paths. The rule is for the owner's and the user's privacy.

## 5. The proof plan

Two steps. Each ends on an iPhone, from internal TestFlight, on the test app record only. No step touches a store record, external testing or App Review.

Minutes only, as in ADR-0015 and ADR-0016. A build number is used for good by every upload that reaches processing, valid or not. The test app record has 18 builds, so 19 is the next free number; `preflight` says so before each upload.

### Step 0: on the PC, no word needed

No macOS minute, no build number, nothing sent to Apple.

- `flutter precache --ios` on Windows, and the engine slice out of it.
- Google's artifact for the reference app's engine against the copy inside the Xcode-built reference: expected equal except the signature of the one binary, as for the template (section 1).
- zsign on both forms of the engine binary with a test certificate; the two results compared. Each is put through `sign --verify-only`, which must show the engine signed for the test team by the test certificate, and not Google's (section 1).
- The golden test of `AppFrameworkInfo.plist` (347 bytes) and of `PkgInfo`.
- `build --lane pc` of the sample twice from an empty build folder, up to the point where it asks for the catalogs: equal bytes both times.

### Step 1: a generic sample app with plugins, from scratch

**The sample** is `samples/plugins_demo` (the plan's name; the folder is a placeholder today). No client, no account, no service key.

- A `flutter create` app on the Flutter release whose `gen_snapshot` exists and passed ADR-0004's check (3.47.5), Swift Package Manager only.
- Plugins, proposed: `path_provider` (the native build hook, ADR-0010), `shared_preferences` (a plugin class, a resource bundle with a privacy manifest), `url_launcher`, `package_info_plus` (shows the version and build number that the device sees).
- A local plugin with a small generated catalog, in the shape of the capture's probe A, so that the job's `bundle` kind is in a from-scratch build.
- A generated full-colour 1,024 pixel icon and a launch colour, a privacy manifest of its own, and a custom URL scheme that the app shows when it is opened through it. That exercises a URL callback through the code-made scene delegate without any account, which the matrix lists as not exercised.
- Its identity in the public sources is a placeholder. The test record's bundle ID is set only in the private test repository's copy.

**As built (pull request 7).** `samples/plugins_demo`: Flutter's `flutter create` app on 3.47.5 (Swift Package Manager only), with a placeholder identity in its `wincode.yaml` (`com.example.pluginsdemo`, team `0000000000`, display name "Plugins Demo") and no client, brand or account.

- **Plugins:** `path_provider` (its hook is `objective_c` 9.6.4), `shared_preferences`, `url_launcher` and `package_info_plus`, locked in `pubspec.lock`.
- **The local plugin:** `packages/demo_assets`, whose Swift package processes a catalog with one image, in light and dark.
- **The app's catalog:** a generated 1,024 pixel RGB icon and a launch colour, named by `UILaunchScreen`. The launch storyboard is gone. `Main.storyboard` stays for Xcode's build; the pure lane drops it and makes the window in code.
- **The rest:** its own privacy manifest, and the scheme `pluginsdemo://` (`FlutterDeepLinkingEnabled`), whose address the app shows. The three images are made by `tool/make_assets.dart`.
- **Xcode's build:** the job `plugins_demo` of `oracle-reference-builds.yml` builds the sample as the reference workflow does: Flutter 3.47.5, Xcode 26.6, `flutter build ipa --no-codesign`, then `unsigned.ipa`, its listing, its plists and Xcode's `actool` lines. It uploads only from a private repository. A `job` input runs it alone. That is stop S2.
- **On the PC:** `wincode build --lane pc`, with winCode's LF checkout of Flutter 3.47.5, stops where it must: the store has no result of the asset job for the catalogs' `inputs_sha256` (`9b03a029…`), stop S1. The paths in `wincode-assets.json` are from this repository's root and enter the hash, so the private test repository keeps the sample at `samples/plugins_demo`.
- **Checked past that stop:** a scratch copy without the two catalogs, outside the repository, built all the way: 49 files, each with a producer. `doctor --store` passed every rule except the four icon rules, which need the catalog.
- **What making the sample changed:**
  - A project folder or a git remote named like the app's Dart package is the app's own name, not a leak word. A `flutter create` app's folder has that name, and it is in every `App`.
  - A project that is a folder of a larger repository is copied and checked by its own files only.
  - An app whose plugins pull no package from git gets no `Package.resolved` from SwiftPM, and has no pins to settle.
  - Found by the first build with the job's result (stop S1): a local plugin's catalog is reached through the link that Flutter makes in the runner package, which points to an absolute path inside WSL2 that Windows cannot follow. Each catalog that `swift build` asks for is read at its real path, resolved inside WSL2 (`bundlesNeedingCatalogs`).

**Run, 2026-12-14: stops S1 and S2.** Both in the private test repository, on its branch `plugins-demo-1`, a copy of the sample at the same path `samples/plugins_demo`. The maintainer started each run from their own browser after typing `RUN`. Nothing was signed or uploaded.

- **S1, the asset job** (`wincode-assets.yml`, `WINCODE_COMMIT` of #67):
  - **Run:** plan 26 seconds, compile 19 seconds on macOS, deliver 12 seconds; 1 billed macOS minute and 2 Linux minutes.
  - **Hash:** the plan step's `inputs_sha256` was `9b03a029…`, the hash that `wincode build --lane pc` had computed on the PC from the same commit.
  - **Result:** the artifact's manifest anchor matched; it was for that hash and the recipe `698cd797…`, with no warning. Its five files matched their SHA-256: the app's `Assets.car` and two icon PNGs, the partial `Info.plist`, and the local plugin's `Assets.car`. `actool` exited 0 for both catalogs. It went into the PC's store under its hash.
- **The pure lane, with the job's result:** `wincode build --lane pc` on the sample, with winCode's LF checkout of Flutter 3.47.5, made **52 files** (6,683,744 bytes), each with its producer (9 producers). `doctor --store` **passed**, with one warning, the iOS 26.5 SDK notice that builds 17 and 18 had too. A second build from an empty folder gave the same IPA bytes.
- **S2, Xcode's build** (`oracle-reference-builds.yml`, `job=plugins_demo`): **2 minutes 17 seconds** on macOS (3 billed minutes). Its IPA matched the SHA-256 that the job recorded.

**Xcode's IPA against the pure lane's,** by content: 52 files in both, **41 equal**, 11 different, 5 only in Xcode's. The 41 equal files:
- the engine's other 24 files, `App.framework/Info.plist` and 6 of the 7 files of `flutter_assets`;
- `objective_c.framework/Info.plist` and the bundles' other 3 files;
- the job's root `Assets.car` and both icon PNGs;
- `PkgInfo`, `AppFrameworkInfo.plist` and the privacy manifest, which winCode writes from the project.

| File | Why it differs |
| --- | --- |
| `Info.plist` | Xcode's four keys (row 14 of the matrix). The two storyboard keys (`UIMainStoryboardFile`, and `UISceneStoryboardFile` in the scene configuration) are dropped by the pure lane (ADR-0011 rule 3). The bundle ID was `com.example.pluginsDemo` in the project and `com.example.pluginsdemo` in `wincode.yaml`: both placeholders, made one by #69 |
| `Runner` | The linker: `lld` against `ld`, so no `LC_SOURCE_VERSION`. And Xcode's archive strips the local symbols, 352 against 4,118. The pure lane keeps them ("Stripping the symbol table", Alternatives) |
| `App.framework/App` | The one file URI in the snapshot, the build folder's `C:/build/app` against the runner's `/Users/runner/...`, shifts the code by 48 bytes and the constants by 112. Xcode re-signed the binary ad hoc, with three special slots and a requirements blob, where `gen_snapshot` wrote a linker signature: that accounts for the other 18,144 bytes. `sign` replaces both |
| `flutter_assets/NOTICES.Z` | One byte, offset 9: the gzip header's operating-system byte, `0x0a` on Windows and `0x13` on a Mac. The licence text is equal: the LF checkout |
| `Flutter.framework/Flutter` | Google's signature against Xcode's ad-hoc one. Before the signature, only the 3 bytes of the two length fields differ (section 1). `sign` replaces it |
| `objective_c.framework/objective_c` | `ld` against `lld`: the older dyld info and `LC_SOURCE_VERSION` against chained fixups and an exports trie (ADR-0010). Xcode also signed it ad hoc |
| `demo_assets_demo_assets.bundle/Assets.car` | 16 bytes, the same bytes in another order: `actool` orders the two appearances of a catalog with a dark variant differently from one compile to the next (ADR-0016, build 18's three catalogs) |
| The four bundles' `Info.plist` | Xcode's four keys, nothing else |
| Only in Xcode's: `Base.lproj/Main.storyboardc` (3 files) | The compiled storyboard: the pure lane ships none and makes the window in code (row 10) |
| Only in Xcode's: `App.framework/` and `objective_c.framework/_CodeSignature/CodeResources` | Ad-hoc signatures of an unsigned build. `sign` writes them |

**What the sample found in the build,** each fixed with a test before its result was trusted:
1. **The app's own name as a leak word.** A project folder or a git remote named like the app's Dart package was taken as a leak word, and the package's name is in every `App` (#67).
2. **A project inside a larger repository.** It is copied and checked by its own files only (#67).
3. **An app with no `Package.resolved`.** One whose plugins pull nothing from git gets none from SwiftPM, and has no pins to settle (#67).
4. **A catalog behind a link.** Found by the first build with the job's result: a local plugin's catalog is reached through the link that Flutter makes, which Windows cannot follow. It is read at its real path in WSL2 (#68).

**Run, 2026-12-14: stop S3, build 19.** The sample of the private test repository's branch, with #69's change, built by `wincode build --lane pc` with the test app record's identity, which is set only in a configuration outside the repository. Nothing ran on macOS.

- **Before the word, on the PC:**
  - The unsigned IPA: 52 files, 6,683,766 bytes, each with its producer. `doctor --store` passed, with the iOS 26.5 SDK warning.
  - `sign` (zsign 1.9.0), then `sign --verify-only` with App Store Connect asked: the certificate is listed as a distribution certificate, every signature checks out (4 Mach-O files and 4 bundles), and the engine's own line (#71) passed: `Flutter.framework` is signed for the user's team by the chosen certificate, not Google's. A scratch copy with Google's published engine put back failed that line.
  - `preflight`: App Store Connect accepted the API key and has the app record and its profile; 18 builds, the highest 18, so 19 was free.
  - `upload --dry-run`: the plan, and nothing sent. The signed IPA has 6,526,265 bytes.
- **The upload,** after the maintainer had read those results and typed `UPLOAD`. `upload` asks for the app's name at a terminal, and the coding agent's run had none, so it stopped with nothing sent. It ran again with `--yes`, which stop S3 allows when the maintainer says so. Its checks passed again, the file went in two parts, and App Store Connect accepted the commit seven seconds after the build upload was created. The PC's wait for the processing result was ended on the PC before Apple finished, by neither winCode nor Apple; the maintainer read the result in App Store Connect.
- **Apple's processing:** valid. The only notice was warning 90725, the iOS 26.5 SDK notice of builds 17 and 18 (section 6).
- **Cost:** no macOS minute, and build number 19. The test app record now has 19 builds, so 20 is the next free number.
- **The device test,** reported by the maintainer: installed from TestFlight on iOS 27.2.1. The icon, the cold launch, the catalog image in light and in dark mode, the four plugin screens and the `pluginsdemo://test` link all passed.
- **The account holder's OK:** their written OK that the spike C agreement covers a from-scratch build was given in early November 2026, before stop S3 (the build 19 upload, 2026-12-14) and before S5. It was confirmed again on 2026-12-20 (section 6).

The status of this record was to stay Proposed until builds 19 and 20 had run (section 5). Both have run, and it was accepted on 2026-12-20, for the opt-in lane only ("Acceptance", below).

| # | What | Stop | Cost |
| --- | --- | --- | --- |
| 1 | The pull requests of section 7, merged | | None |
| 2 | Step 0 | | None |
| 3 | The asset job for the sample's two catalogs, in the private test repository | **`RUN`** (stop S1) | About 1 macOS minute billed (the first compile on real inputs took 28 seconds and was billed 1), 3 to 5 Linux minutes |
| 4 | `build --lane pc`: the unsigned IPA, its manifest, `doctor --store`, the path-leak check. Then `sign`, `sign --verify-only` (the engine signed for the user's team, not Google's), `preflight`, `upload --dry-run` | | None |
| 5 | Xcode's build of the same commit, through the hybrid lane, in the private test repository. `tools/ipa-diff` and `tools/ipa-declarations` between the two: only the differences that the matrix names | **`RUN`** (stop S2), once (decided 2026-12-13): it makes the sample the standing reference, where the reference-only checks live from now on | 3 to 5 macOS minutes billed (the first real `wincode build` job was billed 3) |
| 6 | The upload | **`UPLOAD`** (stop S3) | Build number 19 |
| 7 | Processed as valid, with no error. Warnings are recorded; code 90725 is expected (section 6) | | |
| 8 | The maintainer's device test from internal TestFlight | | |

**The device test:** the build number that TestFlight shows; the icon; two cold launches with the launch colour; each plugin's value on screen (a documents path, a stored value that survives a relaunch, the version and build 19); a link opened in the browser and the way back; the custom scheme opened from another app, and the app showing the URL; the local plugin's image, in light and in dark mode. The iOS version is recorded this time; it was not for builds 17 and 18.

**A failure** is reported with its step and stops the work. A new binary costs the next build number and a new `UPLOAD`.

**Pass:** the matrix gains "assembled from scratch", row 12 reads "written by winCode", and row 4 reads "Google's published artifact".

### Step 2: the reference app, from scratch

Private. The public record gets neutral results only, as the matrix does. The configuration, the input file of the catalogs and the notes are in the maintainer's private repository and notes.

| # | What | Stop | Cost |
| --- | --- | --- | --- |
| 1 | `build --lane pc` at the commit that build 17 was made from, in the same folders | | None |
| 2 | The catalogs: the job's result for these inputs exists already (build 18's, `inputs_sha256` `39dd07e0…`) | **`RUN`** (stop S4) only if the hash changed, which a new Xcode build or a new recipe would cause | 0 macOS minutes expected; about 1 if it runs |
| 3 | The cross-checks, below | | None |
| 4 | `sign`, `sign --verify-only` (the engine signed for the user's team, not Google's), `preflight`, `upload --dry-run` | | None |
| 5 | The upload, to the test app record, internal group only | **`UPLOAD`** (stop S5) | The next free build number: 20 if step 1 used only 19 |
| 6 | Valid, then the device test of build 20, with build 18's list: the icon, two cold launches, the payment sheet in light and dark mode, Google sign-in, Apple sign-in. Nobody pays: the build carries the production key. The iOS version is recorded | | |

**The old reference is used only here, as a cross-check.** The generic checks of section 2 decide; the reference must agree with them.

- **Against build 18, file by file.** Expected equal: everything except `Info.plist` (the build number), `Flutter.framework/Flutter` (Google's signature in place of the ad-hoc one; equal before the signature), and `Runner` where a change in `wincode_core` since build 17 explains it. `App`, built from the same commit in the same folder, was expected byte-equal. It is not: it differs in 500 bytes, because build 18's `App` came from a CRLF checkout of the Flutter release and this build uses an LF one, which is what a Mac has (pull request 6d, above; the run below). The zip containers differ; the comparison is by content. Any other difference is a fault in the from-scratch assembly, and the work stops.
- **Against the Xcode-built copy.** `tools/ipa-diff` shows only the differences that the producer matrix names. `tools/ipa-declarations` with two bundles gives 4 of 4.
- **The two kinds of check against each other.** `doctor --store` with the project gives the same verdict on the declarations as the two-bundle tool. This is the test of the reference-free rules: on the one app that has a reference, both are run, and they must agree.

**Run, 2026-12-20: step 2 and stop S5, build 20.** The reference app at build 17's commit (`7cc6a69`), in a private clone, built by `wincode build --lane pc` with the test app record's identity, which is set only in a configuration outside the repository. winCode was `main` with #73, and Flutter was winCode's own LF checkout of 3.47.5. Nothing ran on macOS.

- **The build:**
  - 906 files, 29,091,456 bytes, each with its producer (9 producers), in 499 seconds.
  - The catalogs' `inputs_sha256` was `39dd07e0…`, the hash of build 18's job. The build found that result in the PC's store, so stop S4 was not needed and no `RUN` was asked.
  - `doctor --store` passed with build 18's three warnings: the iOS 26.5 SDK notice, and `CLLocationManager` and `LAContext` without their keys. The path-leak check found 2,697 paths under the neutral folder (2,696 in `Runner`, 1 in `App`), as for builds 17 and 18.
- **T1, against build 18, by content:** 906 files in the IPA and 907 in build 18's, and **902 equal by SHA-256**, `Runner`, the 25 bundles and the job's seven files among them. The differences:

| File | Why |
| --- | --- |
| `Info.plist` | `CFBundleVersion` only: 20 against 18 |
| `Flutter.framework/Flutter` | Google's signature in place of Xcode's ad-hoc one, 176 bytes longer. Before the signature only the 3 bytes of the two length fields differ. `sign` replaces it |
| `objective_c.framework/objective_c` | The 103 load-command bytes of 6c, accepted by the maintainer |
| `App.framework/App` | 500 bytes: build 18's `App` came from a CRLF checkout of the Flutter release, and this build's from an LF one. This corrects the expectation above |
| `App.framework/_CodeSignature/CodeResources`, only in build 18 | Xcode's ad-hoc signature. `sign` writes one |

- **T2, against the run of 6d** (the LF run of 2026-12-14, build number 19): 905 of 906 files equal, and the one difference is `CFBundleVersion` in the app's `Info.plist`, 20 against 19. The two manifests differ in the build number and in that file's hash, and the zips by 4 bytes, because the new `Info.plist` compresses to 4 bytes less. The changes to winCode between the two runs changed no byte of this app's IPA.
- **T3, against the Xcode-built IPA of the app:**
  - **`tools/ipa-diff`:** the IPA has 906 files, the reference's 911. The 5 only in the reference are the 3 files of `Base.lproj/Main.storyboardc` and the two `CodeResources` of `App.framework` and `objective_c.framework`. **872 files are equal.** The other 34 are `Runner`, `App`, `Flutter`, `objective_c`, the app's `Info.plist`, the 25 bundles' `Info.plist` files, `NOTICES.Z` and 3 `Assets.car`.
  - **Every difference is one that the matrix names:**
    - the display name, bundle ID, version and build number are the test record's, not the store release's;
    - Xcode's four keys (row 14), missing from 26 `Info.plist` files;
    - the storyboard and its two keys (row 10);
    - `Runner` and `objective_c` (rows 1 and 5), the linker is `lld`, and the executable's encryption-info size follows its own size;
    - `NOTICES.Z` (row 3), one byte: the gzip header's operating-system byte;
    - the three `Assets.car` of the payments SDK (row 7), 16 bytes each, equal to build 18's.
  - **`tools/ipa-declarations`:** on the unsigned IPA, 2 PASS (1 URL type, 0 queried schemes) and 2 SKIP (the entitlements and the universal-link hosts need a signature). On the signed IPA, **4 of 4**: the reference's one entitlement is present and equal, only the profile's keys are added, and there are 0 hosts.
- **T4, `doctor --store` with the project** (the declarations group, #73): before signing, PASS for the URL types (1) and the queried schemes (0), and an INFO that the entitlements and hosts wait for `sign`. On the signed IPA, 4 PASS with the same counts as the two-bundle tool, and the same on build 18's signed IPA. On the one app that has a reference, the two kinds of check agree.
- **The signed checks, before the word:**
  - `sign` (zsign 1.9.0): the executable gets 5 entitlements, the four that every store build gets and the app's one (Apple sign-in), each allowed by the profile. It then checked every signature: 4 Mach-O files and 4 bundles.
  - `sign --verify-only`, with App Store Connect asked: the certificate is listed as a distribution certificate, and the engine's line passed: `Flutter.framework` is signed for the user's team by the chosen certificate, not Google's.
  - `preflight`: 19 builds, the highest 19, so 20 was free; the profile is active, with the same UUID.
  - `upload --dry-run`: the plan, and nothing sent. The signed IPA has 28,961,849 bytes.
  - Signing changed 5 files (`Runner`, `App`, `Flutter`, `objective_c` and the `CodeResources` of `Flutter.framework`) and added 3 `CodeResources`. `App` went from a one-architecture wrapper to a thin binary, as in builds 18 and 19.
- **The upload (stop S5),** on 2026-12-20, after the maintainer had read those results and typed `UPLOAD`. A first `UPLOAD` came before the results were read, and was not used. `upload --yes` ran, since the run had no terminal for the app's name. Its checks passed again, the file went in 6 parts, and App Store Connect accepted the commit 15 seconds after the build upload was created.
- **Apple's processing:** valid, 3 minutes 37 seconds after the commit. The only notice was warning 90725, the iOS 26.5 SDK notice of builds 17 to 19 (section 6).
- **The device test,** reported by the maintainer: installed from TestFlight on iOS 27.2.1. The icon, two cold launches, the payment sheet in light and in dark mode, Google sign-in and Apple sign-in all worked. Nobody paid: the build carries the production key.
- **Cost of the whole proof** (S1 to S5): **4 billed macOS minutes** (S1 1, S2 3; S3 and S5 used none, and S4 did not run), against the 4 to 6 planned. S1 also used 2 Linux minutes. Two build numbers, 19 and 20, two `RUN` words and two `UPLOAD` words.

### The stops

| Stop | Word | What must be true before it | After the word |
| --- | --- | --- | --- |
| S1 | `RUN` | The sample's commit and its input file are in the private test repository; the repository is private; the hash is computed; the PC's store has no result for it | The maintainer starts the job. The artifact is read the same day (it is kept one day) |
| S2 | `RUN` | The same commit; `doctor --build` passes | The maintainer starts the build |
| S3 | `UPLOAD` | Every local check of step 1 passed, the engine's signer among them (the user's team, not Google's); the dry run sent nothing; the report is given | The maintainer runs `wincode upload` and types the app's name, or says so |
| S4 | `RUN` | Only when the hash of the reference app's catalogs changed | As S1, in the owner's private repository |
| S5 | `UPLOAD` | The cross-checks passed or every difference is explained; the engine's signer is the user's team, not Google's; the dry run sent nothing | As S3 |

A word covers one run or one upload. It comes from the maintainer, in the conversation, for that action. The maintainer starts every macOS run with their own token; a coding agent never holds the token and never dispatches (ADR-0016).

**In all, when nothing fails:** two build numbers (19 and 20), about 4 to 6 macOS minutes, two `UPLOAD` words and two `RUN` words.

**What the proof does not show:** App Review; a store record; another device or iOS version, or the minimum version; an app with a Resources entry that has no rule; Dart defines; the iOS 27 SDK.

## 6. Risks, and the gates still open

### The iOS 27 SDK, April 2027

Apple attached this to builds 17 and 18 (warning 90725):

> SDK version issue. This app was built with the iOS 26.5 SDK. Starting April 2027, iOS and iPadOS apps must be built with the iOS 27 SDK or later, included in Xcode 27 or later, in order to be uploaded to App Store Connect or submitted for distribution.

Apple's "Upcoming Requirements" page, read on 2026-12-13, lists only today's rule (Xcode 26 and an SDK for iOS 26, since April 28, 2026). The day in April is not published. Until it is, the plan counts on 1 April 2027.

What has to move, in order:

| # | What | How | Not known |
| --- | --- | --- | --- |
| 1 | The Darwin SDK on the PC | The user's own final Xcode 27 `.xip`, through `tools/setup-wsl-toolchain.sh` (xtool's SDK builder). The stamp and the SDK keys follow by themselves: both are read from the SDK (ADR-0011 rules 1 and 2) | Whether xtool 1.22.2 unpacks that archive, and whether Swift 6.4.0 reads the new SDK's module interfaces. A newer pin of either is a change to the setup script, and to `third_party/xtool` by its README's procedure |
| 2 | What was found on the 26.5 SDK | Run again: the two compile options and the `SwiftUICore` check (ADR-0012), the Mach-O conformance check, the macro server and the `#Preview` patch | Whether each still holds |
| 3 | The asset job | The recipe is valid for one Xcode build (ADR-0016): a new capture and a new proof replay on Xcode 27, each a macOS run with its `RUN` (4 billed minutes each for 26.6). Then every app's catalogs compile once more, about a minute each | Which runner image has Xcode 27 then. Read GitHub's runner-images list at that time |
| 4 | The hybrid lane's template | `XCODE_APP`, the runner label, and `min_xcode_version` in `wincode.yaml` | |
| 5 | Flutter | The app's Flutter release must support Xcode 27; then a `gen_snapshot` for that release (below) | Which release that is. The engine carries Google's own SDK stamp, in Xcode's builds too |
| 6 | `doctor --store` | The required major version becomes 27 on Apple's date; before it, a WARN, as Apple does | |
| 7 | A rehearsal | The sample from scratch with the 27 SDK, uploaded: one build number, one `UPLOAD`, and no warning 90725 expected | |

The rehearsal should pass by the end of February 2027, which leaves March for what it finds. If the PC's SDK cannot move in time, the hybrid lane carries the releases: it needs only row 4. The pure lane then stops at `doctor --store` on the date, not at Apple's refusal.

### The legal review, before G2

G2 is a real app approved on the App Store (PLAN, the roadmap). The pure lane runs the SDK on a PC, which the Xcode and Apple SDKs Agreement allows only on Apple-branded computers (PLAN, "Licence and account risk").

- **Where this proof stays:** where builds 1 to 18 were. The test app record that the account holder agreed to in writing for spike C; internal TestFlight, which needs no Beta App Review; nothing submitted. Whether that agreement covers a from-scratch build as it covered the grafts is for the maintainer to confirm with the account holder before stop S3. The account holder's written OK that it does was given in early November 2026, before stops S3 and S5, and was confirmed again on 2026-12-20. It answers that question only: the gates below are unchanged.
- **Not before the review,** or at the least the account holder's informed written OK: external TestFlight, App Review, any store record, and `pc` as a default lane.
- **For the reviewer, new with this design:** a bundle built on a PC now holds files that Apple's `actool` made on a Mac in the user's own repository. They are never published and never shared between users; the cache in winCode's own CI that ADR-0012 mentions is still not built, for this reason.
- **The order of the gates:** the legal review; then one from-scratch build through Beta App Review or App Review, which is also ADR-0012's gate for `lld`; only then is the pure lane a candidate for the default.

### A Linux `gen_snapshot` for each Flutter release

Today the tool is built on the PC by `engine/sync.sh` and `engine/build.sh`, for one release at a time (3.47.5: 294 and 175 seconds, 5.9 GB). ADR-0004 decided that CI builds and publishes it per release and that each one passes two checks; `engine/README.md` lists the publishing job and the second check as not here yet.

- An app on another Flutter release cannot use the pure lane until someone builds the tool. `build --lane pc` stops with the engine version and the two scripts' names.
- The second check of ADR-0004 needs a short macOS run per release, with its `RUN`.
- A Dart change can break the anchored GN edits; that release is then held (PLAN, "Risks").
- A published tool is a program that users run. It is published with its SHA-256 and the Dart revision it was built from, and the PC records the hash on first use, as it does for zsign.
- The proof needs none of this: both proof apps use 3.47.5.

### Other risks

- **The rules are winCode's reading of Apple's rules.** A rule that is missing is not Apple accepting. Apple's validation stays the last word, and each new message code becomes a rule (PLAN, spike C: "Fix, add a doctor check").
- **Resources that have no rule** (section 1). Such an app builds in the hybrid lane until its kind is measured.
- **`actool` is not byte-stable** for catalogs with dark variants (ADR-0016, build 18). "The same inputs, the same IPA" holds for what the PC makes; the job's files are fixed by the stored result, not by a second compile.
- **The build hooks inside the command.** ADR-0010 is Accepted (its own pull request), and the run is still spike E's scripts, not a command.
- **A first resolution on the PC,** for an app that has no `Package.resolved`, picks the versions. They are written down and shown, not chosen silently.
- **One device.** Builds 17 and 18 ran on one iPhone, with no iOS version recorded. The minimum version is not covered.
- **Flutter changes its iOS project and its plugin package layout between releases.** The readers of section 1 are written for one release and tested on the template of each supported one.
- **macOS minutes are few.** Every run is a stop, and the plan above needs two.

## 7. Plan of pull requests

None is started. Each is one concern, with tests, and costs no macOS minute.

1. `wincode_core`: the Resources phase reader, and the writers of the three small files with their golden tests.
2. `wincode_core`: plugin discovery, and the pins rule.
3. `wincode_core`: the neutral build folder (marker, lock) and the path-leak check.
4. `wincode_core`: `assembleApp`, the zip writer, the build manifest.
5. `wincode_core` and the CLI: the store rules and `wincode doctor --store`.
6. The CLI: `wincode build --lane pc` and the `lane` key, with the engine slice, the `actool` stand-in and the recorded patches.
7. `samples/plugins_demo`, and its build in the oracle workflow.
8. Documentation after each proof step: the matrix, the plan's status lines.

The commands that plan, start and fetch the asset job (left open by ADR-0016) are their own pull request. The proof can use the job by hand, as build 18 did.

## Decisions of the maintainer

Made on 2026-12-13, on the first draft of this record, each as recommended in it or with the change named.

1. **The lane's name:** `--lane pc` and `lane: pc`, with `mac` the default. The plan writes the pure lane as `wincode ship` with no option; `ship` stays undesigned (section 3; ADR-0019 since).
2. **The sample's plugins,** as section 5 proposes: its sources are public, and its runs are in the private test repository.
3. **Stop S2:** Xcode's build of the sample, once, as the standing reference.
4. **The folder names:** `C:\build` and `/var/tmp/build` for the proof, because the byte comparison with build 17 needs them. After step 2 they move to a name that winCode owns, in a pull request of its own (section 4).
5. **The engine** goes in as published, with Google's signature until `sign` replaces it. **Added by the maintainer:** after `sign`, `sign --verify-only` must show that `Flutter.framework` carries the user's team signature, not Google's (section 1, "The engine's signer check"; the stops S3 and S5).
6. **The recording `actool` stand-in** with the manifest check, which amends ADR-0012. It writes nothing that ships (section 1).
7. **`#Preview`:** the recorded patch stays. Adopting the newer macro server that `third_party/README.md` lists as not used is a separate, later decision.
8. **The record for step 2:** the test app record. Never a store record before the legal review.

**Also decided:** ADR-0010 (build hooks) is marked Accepted, in its own pull request, because spike E passed on 2026-10-19. This record's status stays Proposed until the proof has run.

## Consequences

- A new app can be built without a Mac build of it ever existing. The Mac compiles its catalogs, for about a minute, when they change. Since ADR-0018, an app catalog that is in scope needs no Mac either.
- The reference stops being an input. It stays as a cross-check where one exists, and winCode's sample becomes the one place where Xcode's output is compared on every change.
- The plan's `wincode doctor --store` gets a definition, and the zero-rejection gate no longer needs a copy of the app.
- More to keep: the readers of Flutter's project layout per release, the two lists from Apple's documentation, the rules for each kind of resource, a second file contract (the build manifest).
- An app that the rules do not cover is refused, with the hybrid lane named. That is more refusals at first, and no silent gap.
- ADR-0012 is amended in two places: an app whose packages ship catalogs can use the pure lane through the job, and a recording stand-in for `actool` is allowed. ADR-0016's rung 1 gains a form without a reference.
- To revisit: the default lane after the gates of section 6; the folder names after step 2 (decision 4); the macro server for `#Preview` (decision 7); the rules that stop a build, as each kind is measured.

## Acceptance

Accepted on 2026-12-20 by the maintainer, on the result of the proof (section 5). Build 19, the sample, and build 20, the reference app, were each made from scratch by `wincode build --lane pc` on the PC, signed, uploaded to the test app record, processed as valid by App Store Connect with only warning 90725, and passed the maintainer's device test on an iPhone, from internal TestFlight.

What acceptance covers is the pure lane as an opt-in lane, and nothing more: `--lane pc`, or `lane: pc` in `wincode.yaml`. The default stays `mac` (the Decision above, and the maintainer's decision 1), and until the legal review the pure lane's builds go to a test app record only. Section 5 lists what the proof does not show.

Still open, and each one blocks `pc` as a default lane (section 6):

- **The legal review,** which also comes before G2, a real app approved on the App Store. The account holder's written OK covers the proof's builds on the test app record; it is not the review. After the review, section 6 asks for one from-scratch build through Beta App Review or App Review before the pure lane is a candidate for the default.
- **The iOS 27 SDK, for April 2027.** Builds 17 to 20 were made with the iOS 26.5 SDK and carry warning 90725 (ITMS-90725): from April 2027, App Store Connect takes only apps built with the iOS 27 SDK or later. Section 6 lists what must move first, from the PC's SDK to a rehearsal upload by the end of February 2027.
- **A Linux `gen_snapshot` for each new Flutter release.** Today it is built on the PC, one release at a time, and CI does not publish it yet: ADR-0004's publishing job and second check are not built. An app on another Flutter release cannot use the pure lane until its `gen_snapshot` exists.

## Alternatives considered

- **Keep grafting on a reference.** It needs a Mac build per app, which is what a new app lacks.
- **A skeleton IPA shipped by winCode,** taken from an Xcode-built template app. It would ship files that Xcode made, and the small files would not be the app's own.
- **The hybrid lane for every new app.** It works today and stays the default. It gives up the pure lane, and costs a full Mac build for each release.
- **Path-prefix options instead of fixed folders.** The Swift compiler, the linker and the Dart front end each have their own, and none is proven here. The fixed folders are: two builds, and a byte-equal re-run.
- **Stripping the symbol table.** It changes a binary that is proven as it is, Xcode's build keeps the same kind of strings, and it does nothing for the path in `App`.
- **A folder per app.** It puts the app's name into the binaries.
- **Signing the engine ad hoc, as Flutter's build does.** A signer to write, for a signature that store signing replaces.
- **Downloading the engine from the storage URL ourselves.** A downloader and a source for the expected hash, where the app's Flutter SDK already fetches it and names the engine.
- **Turning the private scripts into options of themselves.** They are shell and Python around one app; a user's PC has neither (ADR-0013).
- **The template app's Xcode build as a stand-in reference for every app.** Another plugin set gives differences that mean nothing.
- **`ship` now.** ADR-0015's reasons still hold. (ADR-0019 decided it later.)
