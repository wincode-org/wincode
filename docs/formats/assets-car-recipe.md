# Assets.car: the `actool` invocations Xcode makes

## A-side observations

Clean-room rule (CONTRIBUTING.md): this file holds what the A side observes in the outputs of Apple's tools, run on Apple hardware. It never looks inside the tools themselves. It holds command lines and output files only. Paths are placeholders (below).

### The run

- **Run 44903169894** (2026-11-21, 3 min 4 s) of `.github/workflows/oracle-reference-builds.yml` as pull request 43 extends it (steps "Probe catalog", "Probe A", "Probe B" and "Save the actool lines ..."), in a private repository, on `macos-26`.
- **Versions** (`versions.txt`): macOS 26.7.2 (25G332), arm64; Xcode 26.6 (build 17F113); iphoneos SDK 26.5; `actool` 26.6 (bundle version 24765); Flutter 3.47.7 (Dart 3.13.5). The two earlier oracle runs were on macOS 26.6.2 (25G83) with the same Xcode, SDK and `actool`.
- **How Xcode was driven:** `flutter build ios --release --no-codesign -v` (`xcodebuild`, action `build`, configuration Release, iphoneos) for the apps, and `xcodebuild -scheme ProbePackage -destination 'generic/platform=iOS' -configuration Release CODE_SIGNING_ALLOWED=NO build` for the plain package. The build logs print every command line; the lines below are copied from them.
- **Recorded** (artifact `xcode-dumps`, folder `capture/`): the two probes' build logs, `<build>.actool.txt` (each line that holds `/actool `, with the two lines before it), `assets-car-files.txt` (size and SHA-256 of every `Assets.car` the builds made), `assetutil-<file>.json` (`xcrun assetutil --info`), `summary.txt`.

### The inputs

- **App catalog:** `ios/Runner/Assets.xcassets` as `flutter create` (Flutter 3.47.7) writes it: an app icon set `AppIcon` (Flutter's template artwork) and an image set `LaunchImage` (1 x 1 px at 1x, 2x and 3x). Three apps were built (the stock app, one with two plugins, and the probe app below), each with the catalog that `flutter create` wrote; their compiled catalogs are byte-identical (see "The files").
- **Package catalog (the probe):** `Assets.xcassets` with `Contents.json` and one image set `ProbeImage.imageset` (`probe@2x.png`, idiom `universal`, scale 2x). The PNG is an 8 x 8 RGBA image that the workflow generates (75 bytes): no art, no text. It is a resource, `.process("Assets.xcassets")`, of:
  - **probe A:** a Flutter plugin's Swift package, built into a generated app by Flutter (the path a package's catalog takes in a real app);
  - **probe B:** a plain Swift package that declares `.iOS(.v15)`, built by `xcodebuild` for iOS.

### What Xcode runs

Placeholders: `<xcode>` is `/Applications/Xcode_26.6.app/Contents/Developer`; `<catalog>` is the `.xcassets` folder; `<thinned>` is Xcode's scratch folder `<intermediates>/assetcatalog_output/thinned`; `<dependencies-thinned>`, `<info-plist-thinned>`, `<dependencies>`, `<info-plist>`, `<symbols-swift>`, `<symbols-objc>` and `<symbols-index>` are files in Xcode's scratch folder; `<app>` is the `.app` folder in the products folder and `<products>` is the products folder.

**For the app's catalog** (target `Runner`), in the order the log shows them:

1. `<xcode>/usr/bin/actool --version --output-format xml1`.
2. `<xcode>/usr/bin/actool --print-asset-tag-combinations --output-format xml1 <catalog>`. Once per build, for the app's catalog only. It does not run for a package's catalog (probe A), and it does not run in probe B.
3. **`GenerateAssetSymbols`:**

   ```
   actool <catalog> --compile <app> --output-format human-readable-text --notices --warnings
     --export-dependency-info <dependencies> --output-partial-info-plist <info-plist>
     --app-icon AppIcon --compress-pngs --enable-on-demand-resources YES --development-region en
     --target-device iphone --target-device ipad --minimum-deployment-target 15.0 --platform iphoneos
     --bundle-identifier <bundle id>
     --generate-swift-asset-symbols <symbols-swift> --generate-objc-asset-symbols <symbols-objc>
     --generate-asset-symbol-index <symbols-index>
   ```

   The log's `compilation-results` for it list only `<symbols-swift>`, `<symbols-objc>` and `<symbols-index>`.
4. **`CompileAssetCatalogVariant thinned`:** the invocation that makes the files (below).
5. **`LinkAssetCatalog`:** `builtin-linkAssetCatalog --thinned <thinned> --thinned-dependencies <dependencies-thinned> --thinned-info-plist-content <info-plist-thinned> --unthinned <unthinned> --unthinned-dependencies ... --unthinned-info-plist-content ... --output <app> --plist-output <info-plist>`. It is an Xcode step, not `actool`. The log then says `Emplaced <app>/Assets.car`, `<app>/AppIcon60x60@2x.png` and `<app>/AppIcon76x76@2x~ipad.png`. The folder `<unthinned>` is named but no `unthinned` compile ran in these builds.

**For a package's catalog** (target `<package>_<package>`, the resource bundle): the same `CompileAssetCatalogVariant thinned` and `LinkAssetCatalog` steps, with `--output <products>/<bundle>.bundle`, and `Emplaced <bundle>.bundle/Assets.car`. The package's library target (`<package>`) has its own `GenerateAssetSymbols`, with `--compile <products>`, no `--app-icon`, `--enable-on-demand-resources NO`, a `--bundle-identifier` that Xcode derives from the package name (`probe-assets.probe-assets` in A, `probe-package.ProbePackage` in B), and one flag more: `--generate-swift-asset-symbol-extensions NO` before `--generate-swift-asset-symbols`.

The order of these tasks differs between targets (in A, the package's `CompileAssetCatalogVariant` came before its `GenerateAssetSymbols`; in the app's target it was the other way round).

### The invocation that makes the files

Taken from `CompileAssetCatalogVariant thinned`. The flags are in the order of the log; the line breaks are added.

**App catalog** (`<thinned>` holds the results):

```
actool <catalog> --compile <thinned> --output-format human-readable-text --notices --warnings
  --export-dependency-info <dependencies-thinned>
  --output-partial-info-plist <info-plist-thinned>
  --app-icon AppIcon --compress-pngs --enable-on-demand-resources YES --development-region en
  --target-device iphone --target-device ipad --minimum-deployment-target 15.0 --platform iphoneos
```

**Package catalog:**

```
actool <catalog> --compile <thinned> --output-format human-readable-text --notices --warnings
  --export-dependency-info <dependencies-thinned>
  --output-partial-info-plist <info-plist-thinned>
  --compress-pngs --enable-on-demand-resources NO --development-region en
  --target-device iphone --target-device ipad --minimum-deployment-target 15.0 --platform iphoneos
```

- **The two differ in two places:** `--app-icon AppIcon` (app only) and the value of `--enable-on-demand-resources` (`YES` for the app, `NO` for a package).
- **Same in every context seen:** the app line was identical, apart from paths, in the three apps. The package line was identical, apart from paths, in probe A (built into an app) and probe B (built alone).
- **Not in this invocation:** `--bundle-identifier`, `--generate-swift-asset-symbols`, `--generate-objc-asset-symbols`, `--generate-asset-symbol-index` and `--generate-swift-asset-symbol-extensions` (they belong to `GenerateAssetSymbols`), and `--errors` (it is in no invocation of these logs).
- **Results the log lists for it:** for the app, `<info-plist-thinned>`, `AppIcon60x60@2x.png`, `AppIcon76x76@2x~ipad.png` and `Assets.car`; for a package, `<info-plist-thinned>` and `Assets.car`. One notice for the app: `76x76@1x app icons only apply to iPad apps targeting releases of iOS prior to 10.0`.
- **Where the values come from:** the log's build settings of the app show `IPHONEOS_DEPLOYMENT_TARGET = 15.0`. Probe B declares `.iOS(.v15)`. The invocation got 15.0 in both probes (the app's setting in A, the declared platform in B), and these runs do not say what a package that declares another value would get.

### The files

| File | Size | SHA-256 | Notes |
| --- | ---: | --- | --- |
| App `Assets.car` (`<app>/Assets.car`) | 66,920 | `f718b33ef4760c4e4073d4943e9688d3e4bd7147d7470ced5079cdb4b6987352` | The same bytes in the three apps. The two earlier runs gave the same size. |
| App `AppIcon60x60@2x.png` | 987 | `9d328d1d45f386375e28736159b4ffa53c4930e3962016dbf98b029a4e80121c` | A plain PNG: `IHDR` is the first chunk. |
| App `AppIcon76x76@2x~ipad.png` | 1,362 | `29a53a06908d2de7e2c0d4b50d967cc61acb33f76689c207e43f28e9724c3996` | A plain PNG. |
| Package `Assets.car` (`<bundle>.bundle/Assets.car`) | 18,248 | `e25626d6c3a80a38912aa26479ea40cc5b7455a90376d7ef9592acef68d1e4b7` | The same bytes in probe A and probe B, although the bundle, the target and the package have other names and the builds are in other folders. |

**`assetutil --info`**, app catalog: 33 entries after the header: 20 "Icon Image", 3 "Image" (`LaunchImage`, 1 x 1 px, scales 1, 2, 3), 4 "MultiSized Image" and 6 "PackedImage". The package catalog: 1 entry, an "Image" `ProbeImage`, idiom `universal`, scale 2, 8 x 8 px, `Encoding` ARGB, `Compression` deepmap2, `Opaque` true, `SizeOnDisk` 357, `NameIdentifier` 25482. The header of both:

| Field | Value |
| --- | --- |
| `Platform`, `PlatformVersion` | `ios`, `15.0` |
| `StorageVersion`, `SchemaVersion` | 17, 2 |
| `CoreUIVersion`, `DumpToolVersion` | 975, 975.2 |
| `AssetStorageVersion` | `Xcode 26.6 (17F113) via AssetCatalogSimulatorAgent` |
| `Authoring Tool` | `@(#)PROGRAM:CoreThemeDefinition  PROJECT:CoreThemeDefinition-653.4  [IIO-2784.5.4]` |
| `MainVersion` | `@(#)PROGRAM:CoreUI  PROJECT:CoreUI-975` |

The app's three dumps are equal except for `Timestamp`, and so are the two package dumps. **`Timestamp` is not in the file's bytes:** files with the same SHA-256 gave different values (app: 1795263576, 1795263599, 1795263626; package: 1795263616, 1795263631), all inside the run's window (2026-11-21, 12:19 to 12:20 UTC). Whether it is the file's modification time was not tested.

**Loose icon PNGs and `--compress-pngs`.** The flag was passed (the invocation above), and the two loose PNGs in `<app>` are plain PNG files with a palette (colour type 3). A store IPA that Xcode made elsewhere (not part of this run) has the `CgBI` chunk as the first chunk of its two loose icon PNGs. So for this icon, the template's flat placeholder, the flag does not give the CgBI variant in the `build` action. For a full-colour icon it does: see [the first compile on real inputs](#the-first-compile-on-real-inputs), below.

### What this run does not show (the proof run, below, answers the first two)

- **The `archive` and export actions** (the proof run answers the archive; the export is open). Every file above comes from the `build` action. Whether `archive` runs the same invocation and gives the same `Assets.car` is open. Where the loose PNGs become CgBI is answered by the first compile on real inputs, below: in `actool`, for a full-colour icon.
- **Whether `actool`, started alone with the invocation above, gives the same bytes** (answered below). Nor whether the `--print-asset-tag-combinations` pass, the `GenerateAssetSymbols` pass, or `--compress-pngs` changes the bytes of `Assets.car` or of the PNGs.
- **Whether the same input gives the same bytes on another run, runner image or Xcode build.** Only one runner image was used, and the earlier runs recorded sizes, not the SHA-256 of `Assets.car`.
- **Other catalogs.** No vector or PDF image set, no colour set and no accent colour (the colour set of `assets-car-launch-assets.md` was compiled with another invocation), and no flag that a catalog or a build setting of that kind would add.
- **A package that declares another deployment target than the app,** and an app whose `IPHONEOS_DEPLOYMENT_TARGET` is not 15.0.
- **The `unthinned` variant.** No build ran it.

## The proof run

### The run

- **Run 47323376814** (2026-12-04, run 7 of the workflow in the private test repository, 3 min 56 s, billed 4 macOS minutes): the oracle workflow as pull request 47 extends it (the steps that start with "Proof"), on `macos-26`. The same versions as the capture run: macOS 26.7.2 (25G332), Xcode 26.6 (17F113), `actool` 26.6 (24765), Flutter 3.47.7.
- **What it did:** started `actool` alone with the recipe's line (`tools/asset-recipe/recipe.json`, run by `compile.py`, nothing of Xcode's build around it) on the catalogs that Xcode had just built, and compared the files byte for byte (SHA-256) with Xcode's own. It also built an archive of the template app (`flutter build ipa --no-codesign`) and a plain package with a richer catalog.
- **Recorded** (artifact `xcode-dumps`, folder `proof/`): `replay-report.txt`, `replay.json`, `assetutil-<replay>.json`, every replay's folder with its command, output and exit status, `archive-build.log`, `archive-build.actool.txt`, `probe-rich-build.log`.

### Observations

**1. The recipe reproduces Xcode's bytes for the app catalog.** Replayed alone, `actool` wrote files equal to Xcode's, for the `build` action and for the archive:

| File | Size | SHA-256 | Xcode `build` | Xcode `archive` |
| --- | ---: | --- | --- | --- |
| `Assets.car` | 66,920 | `f718b33e…987352` (as in the capture) | equal | equal |
| `AppIcon60x60@2x.png` | 987 | `9d328d1d…80121c` | equal | equal |
| `AppIcon76x76@2x~ipad.png` | 1,362 | `29a53a06…c3996` | equal | equal |
| partial `Info.plist` | 713 | `b974a0c3…95c2a` | equal to Xcode's `thinned` file | not compared |

The partial `Info.plist` has the same SHA-256 as the one of the earlier icon sample (a different invocation and a different icon set, the same icon name `AppIcon`).

**2. The archive makes the same files.** The archive's `Assets.car` and both PNGs equal the `build` action's, byte for byte. Its log runs the same two tasks with the same flags in the same order (`GenerateAssetSymbols`, then `CompileAssetCatalogVariant thinned`; the tag-combination pass and `--version` once); only the paths differ, and `--compile` points into the archive's intermediates. In both actions, the files in Xcode's `thinned` folder equal the files that `LinkAssetCatalog` put into the `.app`: that step copied them unchanged.

**3. Package catalogs.** The probe catalog replayed equals the bundles of probe A and probe B (`e25626d6…`, 18,248 bytes). The rich catalog, replayed, does **not** equal Xcode's file:

| | Size | SHA-256 |
| --- | ---: | --- |
| Xcode (package built alone) | 28,824 | `12bdce49a6055e49913724b775c1b1d714f62e168ff845d7807e5b8a8c4a83b0` |
| Replay | 28,824 | `a9d7109aafcd9a3c684e7008c7939f0db791afad58863cd4894c6f418b514787` |

The sizes are equal, and `assetutil --info` of the two files has the same header and the same 16 entries (all fields except `Timestamp`). The command lines are equal apart from paths (Xcode's `CompileAssetCatalogVariant thinned` of `ProbeRich_ProbeRich` against the replay's). The catalog's 16 entries are: 2 "Color" (the second is the dark variant), 9 "Image" (`Photo` at three scales, and the PDF and the SVG each rendered at three scales), 3 "PackedImage" and 2 "Vector" (the PDF, 3,742 bytes on disk; the SVG, 361).

**4. Determinism.** The app recipe run twice gave identical files, and so did the bundle recipe on the probe catalog. The rich catalog was replayed once, and Xcode built it once.

**5. Ablations on the app catalog** (each compared with Xcode's `build` files):

| Replay | `Assets.car` | Loose PNGs |
| --- | --- | --- |
| The recipe's line | equal | equal |
| `--print-asset-tag-combinations` run first | equal | equal |
| without `--compress-pngs` | equal | **differ**: 862 and 1,226 bytes (Xcode's: 987 and 1,362), still plain PNG |
| the symbol pass's flags added (`--bundle-identifier`, `--generate-*`) | nothing written | nothing written: `actool` exited 0 and wrote no file into the `--compile` folder |
| `--enable-on-demand-resources NO` instead of `YES` | equal | equal |

So, for this catalog: the tag-combination pass changes no byte; the symbol pass writes none of the delivered files; the on-demand-resources value changes none; and `--compress-pngs` changes the loose PNGs (and not `Assets.car`), in a way that makes them bigger.

**6. CgBI.** The replayed PNGs, Xcode's `build` PNGs and Xcode's archive PNGs all have `IHDR` as the first chunk: plain PNG files with a palette (colour type 3). A store IPA that Xcode made elsewhere has the `CgBI` chunk first. So neither `actool --compress-pngs`, nor the `build` action, nor the `archive` action writes the CgBI variant for the template app's icon, a flat placeholder. This run does not show where a store IPA's CgBI PNGs come from; the first compile on real inputs (below) does: `actool` itself, for a full-colour icon.

### What the proof run does not show

- **Why the rich catalog's bytes differ.** The run kept the replay's file but not Xcode's, and ran each only once. It cannot tell whether `actool` is not deterministic for vector, PDF, SVG, packed or colour renditions, or whether Xcode's invocation differs in something the command line does not show.
- **The export.** No IPA was made.
- **Another runner image or Xcode build,** a real package's catalog, an accent colour, a deployment target other than 15.0, and the `unthinned` variant.
- **Whether an IPA with plain loose PNGs, where a store build has CgBI ones, is accepted and shows the same icon on a device.** For an app with a full-colour icon the question does not arise: `actool` writes CgBI ones, equal to the store build's (below).

## The first compile on real inputs

The asset catalog job of ADR-0016 (section 13) compiled the measured app's own catalog with the recipe's line, in the owner's private repository, with Xcode 26.6 (17F113). Only the result for the loose icon PNGs is recorded here.

- **The input:** the app icon set has one image, 1,024 x 1,024 pixels, full colour (RGB, colour type 2), idiom `universal`.
- **The output:** both loose PNGs have the `CgBI` chunk as the first chunk (RGBA, colour type 6), and both have the same SHA-256 as the loose PNGs of the Xcode-built store IPA of the same app.

So `actool --compress-pngs` writes the CgBI variant itself. The plain PNGs of the capture and of the proof run came from the template app's flat placeholder icon, for which `actool` writes palette PNGs. Which property of an icon decides the form (its colours, its alpha, the number of its images) is not shown: two icons were seen. The export step was not run.
