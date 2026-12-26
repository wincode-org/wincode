# 0018. A clean-room catalog compiler makes the app catalog on the PC

- Status: Accepted
- Date: 2026-12-20

Written as a design. Steps 2 to 11 of section 8 are done: the compiler is built, compare mode has run in full (section 3), and builds 21 and 22 carried its files to App Store Connect and onto an iPhone (2026-12-24 and 2026-12-25; section 4). **The compiler is Proven, within what those two builds cover** (section 4, "The gate is passed"). Build 23 has since proven the per-size icon set with Flutter's 19 entries (2026-12-25; section 4, "Build 23"). The one with the 25 entries of flutter_launcher_icons is not Proven: no uploaded build has carried it. The decisions below were taken with the maintainer on 2026-12-20, question by question. The format spec it is built from is `docs/formats/assets-car.md`. The words used here (catalog compiler, app catalog, package catalog, rendition, in scope, compare mode, observation run, format-watch run, hint source, Proven) are defined in `GLOSSARY.md`.

**Amended last on 2026-12-25, by the maintainer's decision: the default covers the per-size icon set too** (section 3), with either list. Flutter's 19 entries are proven by build 23 (section 4). The 25 of flutter_launcher_icons are not: compare mode alone covers them, and the maintainer decided so knowing that. `catalog_compiler: false` still turns the compiler off.

**Amended on 2026-12-25: the default has flipped** (section 3), after builds 21 and 22 had passed (section 4). The compiler makes every in-scope app catalog without a key in `wincode.yaml`. Until the decision above, one with an app icon set with an image for each size still needed `catalog_compiler: true`.

**Amended on 2026-12-24, with three decisions of the maintainer** on what the third observation run left open (the spec, section 14, "Three decisions after draft 9"). They change no file that the compiler makes:
- An app icon set with the 25 entries of flutter_launcher_icons that is not the one asked for is left out, and the log says so, like one with Flutter's 19 entries (section 3, "As built"). `actool` was not seen to do this. It is inferred from the 19 entries.
- The compiler keeps its own chunk cut (section 2).
- The message about the set that flutter_launcher_icons leaves without pictures says "probably", because a set copied by hand can look the same (section 2).

**Amended on 2026-12-24, after the third observation run** (the spec's R9, catalogs 69 to 90). It ran `actool` alone. The maintainer decided what follows from it on the condition that the files do not contradict it, and none does (the spec, section 14, "Decisions after R9"):
- The per-size icon set comes with two lists: Flutter's 19 entries and the 25 of flutter_launcher_icons, in any order, for one device or both, at any target in scope (section 1). For such a set, one device alone changes nothing in the files.
- The compiler stops the user at a single-size icon of any size other than 1,024 × 1,024, square or not (section 2).
- A fault in a per-size set, and the set that flutter_launcher_icons leaves without pictures when its `ios` setting is a name, are out of scope and probable mistakes (section 2).
- An alpha may have one to three digits, an app icon set may lie in a group folder, and that folder's `Contents.json` may be `{}` (section 1).
- `actool` cuts small images by another rule than the one known after R7. The compiler keeps its own cut (section 2).

The compiler takes these from its version 4 on. The spec also says what step B, the lzfse encoder, has to give, and what its compare-mode run has to check (the spec, section 12).

**Amended on 2026-12-24, after the second compare-mode run** (the spec's R8), which was the first with rung 2. It passed: Apple's loader gives every image and colour of winCode's files, equal to the source (section 3).
- By the maintainer's standing rule and decision 1 after R7, more cases move into scope (section 1; the spec, section 14, "What moves after R8"). The compiler takes them from its version 3 on.
- Rung 1 allows one more difference that atlases explain (section 3).
- `actool` was seen to stop at three more inputs, and to leave out what the user wrote at others. The maintainer decided on these the same day (section 2; the spec, section 14, "Decisions after R8"): the compiler stops at every wrong square size of a single-size icon and at an empty `Contents.json` of a set. The other cases stay out of scope, as probable mistakes.
- There is no limit on the number of app icon sets that were not asked for, nor on the levels of group folders (section 1).

**Amended on 2026-12-23, after the first compare-mode run** (the spec's R7; its section 14, "The decision after R7"). By the maintainer's standing rule, cases move into scope whose output is byte-identical to a control's, or whose form is now fully known and confirmed (section 1). `actool` was seen to stop at two more inputs, so the compiler stops there too (section 2). The maintainer's six decisions of the same day on what the run left open are in the spec, section 14, "Six decisions after R7":
- the target, the region and the author of an `info` are no longer limited to the values seen, and a colour's components with a decimal point are not either (section 1);
- the limit of 255 blocks is gone, and a file holds at most 126 names (section 1);
- a missing file in an image set that still has an image is a warning (section 1);
- the chunk cut follows the rule that fits every payload observed, which is inferred (section 2);
- the other cases stay out of scope, some as probable mistakes (sections 1 and 2), and eight small catalogs for them go into Part B's run (section 8, step 7).

The amendments below are older.

**Amended on 2026-12-22** with the maintainer's three decisions after the observation run (the spec, section 14, "Decisions after R5"). The compiler gives each name its own identifier (section 2). The per-size icon set is milestone 1's second step, without atlases (sections 1, 2 and 8). The closed list gains two exact PNG cases (section 1). The observation run is made (section 7).

**Amended on 2026-12-23** with the maintainer's decision after a second, smaller observation run (the spec, section 14, "The decision after R6"). The closed list gains the exact PNG cases which that run showed to change nothing (section 1). Four more decisions of the same day (the spec, section 14, "Four more decisions") keep opaque grey, and grey levels between black and white at 2 and 4 bits, with the cloud job, accept a top folder without `Contents.json` and a `README.md` in a set folder, and say what a catalog with no image gives (sections 1 and 2).

**Amended again on 2026-12-23** with the maintainer's limits for steps 4 and 5 of the work (section 8). Until more is observed, a catalog is in scope only with:
- the deployment target 15.0, and both devices or the iPhone alone;
- one app icon set at most, named `AppIcon`;
- an `info` of author `xcode` and version 1 in every `Contents.json`;
- colours with alpha 1;
- ASCII names up to 127 bytes;
- no colour PNG whose pixels are all grey;
- at most 255 blocks in its `Assets.car`.

When one name starts another, the writer puts the shorter one first. Section 1, "Until observed", holds these. The first compare-mode run also compiles the catalogs that can lift them (section 8, step 7).

**Amended a third time on 2026-12-23** with two decisions before the first compare-mode run (the spec, section 14):
- Some inputs are out of scope for good, and no observation is awaited for them (section 1).
- The compiler stops the user only where `actool` was observed to stop. It no longer stops for a missing file, a PNG it cannot decode or an icon of the wrong size: those are out of scope (section 2).

**Amended a fourth time on 2026-12-23** with the maintainer's decision on the development region: only `en`, or none given, is in scope until observed (section 1, and the spec, sections 1 and 14).

**Amended a fifth time on 2026-12-23,** with the maintainer's approval of compare mode's design: how rung 2 checks the app icon, and the source image as its third reference (section 3). After its first run, rung 1 also says what `actool`'s atlases may change (section 3).

## Context

- **Every catalog needs a Mac today.** The cloud job of ADR-0016 runs Apple's `actool` on a macOS runner and makes every compiled asset catalog of the app: the app catalog, the package catalogs, and the two loose icon PNGs next to the app's `Assets.car`. Build 18 made those files Proven. The pure lane of ADR-0017 takes them from the job, and `assembleApp` refuses a `.car` that anything else made. So any new app, and any change of an app's icon, costs a macOS run and the maintainer's `RUN`.
- **A Flutter app's own catalog is small.** `flutter create` writes an app icon set and a launch image set. The pure lane adds a launch colour set, since it has no storyboard. Packages such as `flutter_launcher_icons` and `flutter_native_splash` write the same kinds of sets, sometimes with dark variants.
- **The clean-room rule** (CONTRIBUTING.md, the plan) splits the work. The A side observes the outputs of Apple's tools and writes the spec in `docs/formats/`. The B side writes the implementation from that spec only.
- **`actool` is not byte-stable itself.** With build 18, two of the three package catalogs with dark variants gave other bytes on a second compile (ADR-0016, section 14).
- **Others write `Assets.car` now.** A survey made on 2026-12-20 found two MIT-licensed writers that run without Xcode, both from 2026 (section 9). So these sentences were out of date:
  - `docs/PLAN.md`: "The two pieces no open-source project provides yet: … an `Assets.car` compiler".
  - ADR-0016, Context: "no open format description covers vector and packed renditions".
  - `docs/producer-matrix.md`, "What remains Apple-made": the same words as ADR-0016.

  They were corrected on 2026-12-24, with the record of build 21. The plan's quote of xtool's author ("asset catalogs require reverse engineering") is history, but xtool now has a draft that uses a catalog writer (section 9).

## Decision

- **winCode writes its own catalog compiler** (in Dart, in `packages/wincode_core`), clean-room, from `docs/formats/assets-car.md` only. It turns an in-scope app catalog into the files `actool` makes from it: `Assets.car`, the two loose icon PNGs and the partial `Info.plist`.
- **Scope by milestone, with a closed list.**
  - Milestone 1: the app icon, PNG image sets and sRGB colour sets, in the default appearance only. It comes in two steps: the single-size icon set first, then the per-size icon set, with the list of Flutter's template or that of flutter_launcher_icons.
  - Milestone 2: dark appearances.
  - Package catalogs stay with the cloud job. A catalog with anything outside the list is never compiled in part.
- **Lzfse is the one storage form for bitmap renditions,** in two steps. Step A, a writer that emits uncompressed lzfse blocks, goes into build 21. Step B, a port of Apple's open-source encoder, goes into build 22. There is no image packing.
- **The loose icon PNGs are plain PNG files in milestone 1,** not the CgBI form `actool` writes. Apple's CgBI patent family must not block milestone 1, and Apple calls the chunk deprecated. Build 21 was the test of plain PNGs, and App Store Connect accepted them (section 4). CgBI stays a later option after the legal review.
- **Opt-in per app** until the compiler is Proven, then the default for in-scope catalogs. It has been the default since 2026-12-25 (section 3). The build manifest names the producer of every `Assets.car`, and ADR-0017's rule ("a `.car` only from the cloud job") gains this second producer.
- **The gate is Proven.** Build 21 (the public sample) and build 22 (the measured app) carry an app catalog from the compiler.
  - The everyday check in public CI runs on Linux and Windows, no macOS: the spec's rules, plus winCode's own reader on winCode's own file. The lzfse check against the C reference runs on Linux only.
  - Apple's readers (`assetutil`, the Simulator, `assetutil`'s thinning) are used only in compare mode and in format-watch runs, behind `RUN`.
  - Bytes are reported, never required.
- **A fixed format version.** The compiler writes the version it was proven with. A weekly Linux job notices a new Xcode build on the runner image, and a format-watch run checks it, behind `RUN`.
- **Sources:** only `actool` output of public samples, Apple's public documents, and Apple's open-source lzfse. dine-accord's `docs/` is the one hint source. Nothing derived from disassembling Apple software is read. No `actool` output goes into the public repo.

## 1. Scope

| Milestone | In scope | Out of scope (the whole catalog goes to the cloud job) |
| --- | --- | --- |
| 1 | **App icon set**, both forms. **Step 1:** the single-size icon set, one 1,024-pixel image (idiom `universal`, platform `ios`). **Step 2:** the per-size icon set, with exactly one of two lists: the 19 entries of Flutter's template, or the 25 of flutter_launcher_icons (since R9; the spec, section 1). Any other per-size list is out of scope, and the reason names the entries that are missing or extra. **Image sets**: PNG at 1x, 2x and 3x, idiom `universal`. **Colour sets**: `srgb`, idiom `universal`. Default appearance only. With them, the two loose icon PNGs (plain PNG) and the partial `Info.plist` | Every other set type, key or value: appearances, `template-rendering-intent`, `localizable`, `compression-type`, `on-demand-resource-tags`, `preserves-vector-representation`, any idiom other than those listed, PDF, SVG, HEIF and JPEG files |
| 2 | Milestone 1, plus the dark appearance of image and colour sets, and the dark and tinted app icons | The same list without appearances |
| Not planned | Package catalogs (the cloud job makes them), vector images, packed images, data sets, localised assets, on-demand resources | |

- **The closed list is in the spec.** It holds every set type, every `Contents.json` key and every value the milestone supports. A key or value not on it is never given a guessed meaning: it makes the catalog out of scope.
- **PNG inputs in milestone 1:**
  - In scope: 8 bits per channel, any colour type (grey, grey with alpha, RGB, RGBA, palette with or without transparency), interlaced or not, with no colour chunk or only an `sRGB` chunk. That includes opaque grey (since R7).
  - In scope since 2026-12-22, and only these exact cases, which the observation run showed `actool` to ignore:
    - an 8-bit RGB PNG, not interlaced, whose only colour chunk is `gAMA` 45,455 (1/2.2);
    - a 16-bit RGB PNG, not interlaced, with no colour chunk, every sample an exact copy of an 8-bit value (read as its high byte).
  - In scope since 2026-12-23, by one rule: `actool`'s output is byte-identical to that of the 8-bit or plain control, and only for the exact colour type and chunks observed. The spec, section 1, lists them with their values, as cases (c) to (i), all without interlacing or `tRNS`:
    - an 8-bit RGB PNG with `gAMA` 45,455 beside `sRGB`, beside `sRGB` and the sRGB `cHRM`, or beside that `cHRM` alone;
    - a palette PNG of 1, 2 or 4 bits, or a grey one, at any level (since R7);
    - an 8-bit RGB PNG with `sBIT` (8, 8, 8 or 5, 6, 5), or with an `eXIf` that holds only orientation 1.
  - Out of scope, so the catalog goes to the cloud job: every other 16-bit PNG, any embedded ICC profile (Display P3, for example; `actool` adds a P3 rendition for one), `gAMA`, `cHRM`, `sBIT` or `eXIf` with another value, colour type or combination, and APNG.
  - A colour PNG with only grey pixels is stored as the grey PNG of the same pixels, as `actool` does (since R7). In scope: 8-bit RGB and RGBA, and since R8 also an 8-bit palette with only grey colours, 8-bit RGB with a grey `tRNS`, and 8-bit RGB with `sRGB` and `gAMA` 45,455. Since R8, the colour of a fully clear pixel of an 8-bit RGBA image does not count. A 16-bit one is out of scope, because `actool` adds a P3 rendition for it. So is every other form, until observed. The reason names the file.
  - The PNG decoder is new code in `wincode_core`, built on Dart's own zlib, not a new dependency.
- **Files and folders** (2026-12-23): the catalog's top folder may lack `Contents.json`, and a `README.md` inside a set folder is ignored. Since R7, so are a `.DS_Store` and, with a warning, a PNG in an image set's folder that no `Contents.json` names. One level of group folder without `Contents.json` may hold image sets. Since R8, group folders may lie in one another at any depth, and may hold colour sets, a `Contents.json` with only an `info`, and a text file. Since R9 they may also hold an app icon set, and their `Contents.json` may be `{}`. One with a point in its name is out of scope, whatever the suffix (the spec, section 1). An unnamed `.PNG` in an image set's folder is ignored too. Any other file that no `Contents.json` names, and any other folder without `Contents.json`, makes the catalog out of scope, and the reason names it.
- **Out of scope for good** (2026-12-23), with no observation awaited:
  - a set's `Contents.json` whose `images` or `colors` list is missing or empty;
  - a `Contents.json` with a repeated key in one object, or with a byte order mark;
  - a file name or a symbolic link that leads outside the set folder.
- **Until observed** (2026-12-23): `actool`'s output was seen only inside these limits, so a catalog past one of them is out of scope. The reason names the limit, and the set or file that is past it. The spec, section 1, says what was observed for each.
  - The minimum deployment target is from 13.0 to 26.5. Only the version text in the file differs between the targets observed. Since R8 it may also be written with one or with three numbers, and is stored as it was given.
  - An `info` has version 1, with any author, or is missing.
  - A colour's red, green and blue with a decimal point may have any value that the spec's form can write, also outside 0 to 1, because one rule explains every value seen. Since R8 one rule is left for the others too, so these are in scope: whole numbers from 0 to 255, hexadecimal ones from 0x00 to 0xFF, and an alpha from 0 to 1 with three digits after the point, or since R9 with one to three (the spec, section 10).
  - Set names and PNG file names are ASCII.
  - `Assets.car` holds at most 126 names (image sets, colour sets and the app icon set). Then no tree in it needs a second node (the spec, section 3).

  **Lifted by R7, or by the decisions after it:** the number of blocks, the development region, the devices (iPad alone is in), the app icon set's name (any ASCII name), app icon sets that were not asked for (ignored, in any number), the length of a name, and the order when one name starts another (confirmed).
- **Compiled as `actool` does, since R7:** one file in two entries of an image set, a file name ending in `.PNG` in an image set (with a warning; since R8 also for a single-size app icon), an image set with a named file that is not there, when at least one other is (with a warning that names the file), an app icon set without a file beside colour sets (with the warning that the app has no icon), and an app icon set alone in a package's catalog (nothing is stored). Since R8 also an app icon set without a file beside image sets, an image set without a file beside other sets, and app icon sets that were not asked for, of the kinds observed (the spec, section 2).
- **An out-of-scope catalog is never compiled in part.** With the compiler on, it goes to the cloud job when the app has one. Otherwise the build stops and says which key or file made it out of scope.

**Scenario:** an app made with `flutter_native_splash` has a launch image with a dark variant. In milestone 1 its whole app catalog goes to the cloud job, not half of it.

## 2. What it makes

**The files** are those the cloud job delivers for an app catalog, in a folder and a manifest of the job's shape, so that the assembler handles both producers the same way (ADR-0016, section 7):
- `Assets.car`;
- `AppIcon60x60@2x.png` and `AppIcon76x76@2x~ipad.png`;
- `partial-Info.plist`, with the `CFBundleIcons` and `CFBundleIcons~ipad` keys that `mergeAssetPartialPlist` puts into the app's `Info.plist` (ADR-0017).

**The settings** are the cloud job's inputs, read from the project: the minimum deployment target, the device families, the development region and the app icon name. Section 1, "Until observed", says which values are in scope. The compiler reads the catalog from the build folder's copy of the commit. It runs natively on Windows and on Linux, without WSL2. The same inputs and the same compiler version always give the same bytes.

**How renditions are stored:**
- **One storage form for every bitmap rendition: lzfse.** `actool` writes lzfse for the app icon, so Apple's reader is known to read it there, and Apple publishes its reference code (`lzfse/lzfse`, BSD-3-Clause, which is MIT-compatible). deepmap2, which `actool` uses for image sets, is described only in the hint source and is far more complex, so it is not used. Apple's loader accepts lzfse where `actool` itself writes deepmap2 (compare mode, R8).
- **Step A, carried by build 21:**
  - a Dart port of the lzfse decoder, for winCode's reader;
  - a writer that emits lzfse streams made only of the format's uncompressed blocks. Every lzfse decoder reads those, and no compression code is needed.
  - The cost is size: a 1,024-pixel icon takes about 4 MB per idiom instead of about 75 KB, so build 21's app catalog holds about 8 MB of icon. As measured, build 21's `Assets.car` has 8,408,440 bytes, and its signed IPA, which is a zip, is 208,467 bytes larger than build 19's.
  - A compare-mode run checks step A before build 21. This separates errors of the container from errors of the codec.
- **Step B, carried by build 22:** a Dart port of the lzfse encoder.
  - A second compare-mode run checks it before build 22.
  - Both ports keep Apple's BSD-3-Clause notice.
  - Linux CI builds the C reference from source and checks both directions against it: winCode's encoder output decoded by the reference, and the reference's output decoded by winCode's decoder.
  - **As built,** the check is stricter: every stream has the bytes of the reference's library, given the same output buffer (below, "As built").
- **After build 22, step B's form is the one that ships.**
- **The cut into chunks** follows the rule that fitted every payload observed up to R8 (decision of 2026-12-23, after R7; the spec, section 10): thirds of the height, larger chunks for a narrow or small image, and one stream without chunks when that covers all of it. It replaced the older rule before Part B, so that rung 2 tested the form that ships.
  - **R9 shows one payload that it does not fit,** and another rule that fits them all. The compiler keeps its own: every chunk names its rows, so the pixels are the same under any cut, the loader reads this one (R8), and today's files keep their bytes. Step B uses it too. The maintainer decided so on 2026-12-24, so the cut is winCode's own and does not follow `actool`'s.
- **No image packing.** One rendition per image. `actool` stores an image so when no other image of its kind has the same scale, and packs the others into atlases, in image sets as in icon sets (the spec, section 9; R7). Compare mode allows for it (section 3). For the per-size icon set, where `actool` packs 17 of the 20 icons into 6 atlases and stores one with rle (with the 25 entries: 24 of 26 into 9 atlases, and no rle), winCode writes each icon as an lzfse bitmap of its own, keyed as `actool` keys it, with no atlas, no reference and no rle. The spec, section 9, says why that is possible from what was observed, and what stays untested until compare mode.
- **Identifiers (decision of 2026-12-22):** `actool`'s way of numbering names (`NameIdentifier`) is not known, and two names can get the same number in two catalogs. The compiler gives each name its own 16-bit value: not 0, unique within the file, deterministic. That value goes into the name's facet, its renditions' keys and its bitmap key (the spec, section 7). Compare mode has confirmed that Apple's readers accept it: `assetutil` (R7) and the loader (R8).

**The loose icon PNGs are plain PNG files** (decision of 2026-12-20), not CgBI:
- **The form:** a standard PNG (the W3C PNG specification): 8 bits per channel, RGBA (colour type 6, as `actool`'s files have), not interlaced, an `sRGB` chunk, and zlib-compressed `IDAT`. There is no `CgBI`, no `iDOT` and no other chunk.
- **Why not CgBI, which `actool` writes for a full-colour icon** (the spec, section 11):
  - the CgBI patent family must not block milestone 1 (section 6);
  - Apple's engineer calls the chunk deprecated.
- **What proves it:** build 21, the first upload with plain loose icon PNGs. App Store Connect accepted them without an error or a warning about them (2026-12-24, section 4).
  - Had it refused them, every app catalog would have gone back to the cloud job.
  - CgBI stays a later option, after the legal review, under an amendment of this record.
  - The spec keeps its CgBI observations as facts about `actool`.
- **The pixels:**
  - For a single-size icon set, they are downscaled from the 1,024-pixel image with a plain area-average filter. `actool`'s filter is unknown, so the pixels are not `actool`'s.
  - For a per-size icon set, `actool` uses the given 120 and 152 pixel files as they are (R5, R7, R9). So winCode writes those files' pixels without resampling.

**Header numbers and tool names:**
- `CoreUIVersion`, `StorageVersion` and `SchemaVersion` carry the values of the Xcode build the compiler was proven against (Xcode 26.6 today: 975, 17 and 2), because readers use them to choose how to parse.
- The tool strings (`MainVersion`, `AssetStorageVersion`, `Authoring Tool`) name winCode and its version, never Xcode, CoreUI or CoreThemeDefinition: a false value is never written (ADR-0011, rule 2).
- If compare mode or a Proven build shows that a reader needs Apple's string, this record is amended with that evidence.

**What the compiler refuses, and what `doctor --store` checks:**
- **The compiler stops the user only where `actool` was observed to stop** (2026-12-23). For the icon's size, the maintainer extended this from the sizes observed to every other one (2026-12-24). These are four cases:
  - an app catalog without the app icon set;
  - since R7, a set's `Contents.json` that ends before its JSON is complete. Only the form that was observed stops the user, by the maintainer's decision when the B side built it (the spec, section 14, "Two corrections to draft 5");
  - since R8, a set's `Contents.json` of 0 bytes;
  - a single-size icon whose PNG is not 1,024 × 1,024 pixels. `actool` was seen to stop at 512 (R7), 1,023 and 2,048 pixels (R8), all square, and at 1,024 × 512 (R9). Up to version 3 the compiler stopped at square ones only.
- Any other input it cannot compile faithfully is out of scope, with the reason. The catalog goes to the cloud job, or the build ends for want of a producer when the app has no job (section 1).
- These of them are also reported as probable mistakes, because the user most likely did not mean them. `actool` was not seen to stop at any (R7, R8, R9):
  - an image set that a missing file leaves with no image, and an app icon whose file is missing;
  - two images at one scale in one set, and since R8 an entry without a file before one with a file at the same scale;
  - a damaged PNG;
  - any other syntax error in a set's `Contents.json`, a comma after the last entry included, although `actool` reads such a file (R8);
  - since R9, an entry of a per-size set whose file has the wrong size, that names no file, or whose file is missing. The report names the entry and the file;
  - since R9, an app icon set with none of its files, all of which are in the `AppIcon.appiconset` beside it. flutter_launcher_icons leaves one so with `ios: "<name>"`, but a set copied by hand can look the same. So the message says what is missing and how to fix it, and that the package was *probably* run with that setting. It does not say so as a fact (the spec, section 1).
- A catalog with nothing to store (no image and no colour) gives no `Assets.car`, no loose PNG and an empty partial `Info.plist`. An app icon set whose entries name no file gives a warning that the app will have no icon.
- App Store rules about the art stay in `doctor --store`, which reads the compiler's file with winCode's reader. One example: a 1,024-pixel icon with an alpha channel.
- Catalogs made by the cloud job keep being checked through the job's `assetutil` dump.

## 3. Beside the cloud job

- **A second producer.** The build manifest gives every `Assets.car` and every loose icon PNG its producer: the cloud job (ADR-0016) or the catalog compiler, with the compiler's version and the SHA-256 of its manifest.
  - `assembleApp`'s rule becomes: a `.car` comes from the cloud job or the catalog compiler, as the build manifest says, never from the `actool` stand-in.
  - `doctor --store` compares each catalog with the manifest of its producer.
  - This amends ADR-0017, section 1.
- **Opt-in per app** in `wincode.yaml` until the compiler is Proven, as the pure lane was opt-in in ADR-0017. That ended on 2026-12-25 ("The default flipped", below). With the compiler on, out-of-scope catalogs and every package catalog still go to the job.
- **Compare mode** is an option of the cloud job. On the same inputs it runs `actool` and takes winCode's file, then:
  - rung 1: `assetutil --info` of both. Every entry must match on what the app sees: name, kind, idiom, scale, appearance, pixel size, colour values, opaque and template mode. Compression, encoding, size on disk, digests, `NameIdentifier` and the tool strings may differ;
    - **Atlases** (2026-12-23, after the first run). `actool` packs images into atlases, and winCode never does (section 2). So two differences are allowed, and listed in the report: an atlas (`PackedImage`) that only `actool`'s file has, and the number of removed renditions that `assetutil` writes into a thinned file, when each number is true of its own file. Every image that `actool` packs still has an entry of its own, and that entry is compared like any other. An atlas in winCode's file, and an image that is missing or differs, still fail;
    - **The atlases' number** (2026-12-24, after the second run). Where `actool` makes several atlases of one scale and idiom, it numbers them with the attribute `kCRThemeDimension1Name`, and `assetutil` lists that in the header's `Key Format`. winCode's file has no such attribute. This is allowed, and listed in the report, only when the atlases of each scale and idiom are numbered from 0 up, no other entry uses the attribute, and nothing else in the header differs. A control breaks the rule in four ways;
    - **An opaque flag that `assetutil` does not show** (2026-12-25, after the third run). `assetutil` prints `Opaque` `false` for a bitmap without compression, whatever the file holds (the spec, section 10). `actool` stores some small icons so, and winCode never does. So `false` for `actool`'s and `true` for winCode's is allowed, and listed in the report, only when `actool`'s bitmap has no compression and the opaque flag is there in `actool`'s file, where compare mode reads it. A wrong opaque flag of winCode's on an icon with transparency still fails. A control breaks the rule in three ways;
  - rung 2: a generic test app in the Simulator loads every image and colour through Apple's public API, from winCode's file and from `actool`'s. The decoded pixels and colour values must be equal for every rendition inside `Assets.car`. The loose icon PNGs are checked for size, for being valid standard PNG files, and for closeness to `actool`'s decoded pixels (the mean difference is reported, not gated).
    - **The third reference is the source** (2026-12-23): the PNG or the colour that both files were made from. winCode's file must match it by the spec's premultiply and rounding rules. Where `actool`'s file does not match it and winCode's does, the report says so on its own, and the maintainer decides.
    - **The app icon is not loaded by its name** (2026-12-23). Since iOS 18, `UIImage(named:)` is reported to return nothing for an app icon ([a thread in Apple's developer forums](https://developer.apple.com/forums/thread/841307); not tried here). So the icon's image is also compiled as an image set, and that is what the test app loads. The icon rendition itself is covered by rung 1. The home screen shows it too: the app is installed twice, with each app catalog, and a screenshot of each is kept for a person to look at. The screenshots are never part of the verdict;
  - **thinning:** `assetutil` thins winCode's file for each target device class, as App Store Connect does on its side, and reads the result back. A failure there predicts an upload that stays in processing. That this is App Store Connect's step is an inference from another project's report (section 9), not a measurement.

  **As built, rung 1 and thinning** (step 7, part A, 2026-12-23; `tools/asset-recipe/compare.py` and its README):
  - Any field of an `assetutil` entry that is not on the list of what may differ counts as a difference, also one that nobody has seen yet. The creation time is on that list, beside those named above.
  - The device classes are iPhone at 2x and 3x, and iPad at 2x. Both files are thinned, and compared by the same rules.
  - The partial `Info.plist` and the names of the loose PNGs are compared as well.
  - A run contains comparisons whose answer is known, such as a wrong colour, a missing rendition and a damaged file. If one goes unnoticed, the run is reported as broken. The rule for atlases has four of its own: an atlas in winCode's file, each image missing in turn, each image differing in turn, and a wrong number of removed renditions.
  - What a run saved can be judged again by a changed rule, without a Mac (`compare.py judge`).
  - **The first run** (2026-12-23, `RUN`; R7): winCode compiled 28 of the 75 catalogs, and all 28 match `actool`'s by this rule. One of them has atlases. The run itself said "different", because the rule for atlases did not exist yet. Its saved results were judged again with it, and every control was noticed.
  - **The second run** (2026-12-24, `RUN`; R8): winCode compiled 66 of the 111 catalogs. The run said "different" for one of them, because the rule for the atlases' number did not exist yet. Judged again with it, all 66 match, and all 16 controls were noticed.
  - **The third run** (2026-12-24, `RUN`; R10): winCode compiled all 50 catalogs with its version 5. The run said "different" for one of them, because the rule for the opaque flag did not exist yet. Judged again with it, all 50 match, and all 18 controls were noticed.
  - `assetutil --validate-file` counts only if it refuses the damaged files of the same run. Since the lzfse encoder (step B) they are the file cut in half and one with a broken block of each kind, `bvx2`, `bvxn` and `bvx-`. A kind that winCode's file of the base catalog does not have makes the run broken.
  - It is not an option of a user's `wincode-assets.yml` yet: only winCode's oracle can run it.

  **As built, rung 2** (step 7, part B, 2026-12-24; `tools/asset-recipe/compare_simulator.py`, `catalog_loader.swift` and the README):
  - winCode's file and `actool`'s are each compared with the source, separately. The very same difference in both files does not count against winCode, and one that only `actool`'s file has is listed for the maintainer. The names of the colour spaces have no source, so they are compared between the two files.
  - The pixels are the loaded image's own bytes, premultiplied. An image whose form the script does not know is drawn into an 8-bit sRGB bitmap instead.
  - A rendition that neither file gives makes the run broken, because then nothing was compared.
  - There is a control for each kind of check: one level of one pixel in a colour, a transparent and a grey image and in the icon's picture, an image one pixel wider, a missing scale, a missing image, a wrong colour, a wrong alpha, a missing colour, a grey image stored as a colour one, one changed bit in winCode's file, and three wrong loose icons. Each must show what is wrong with it, and nothing else.
  - **Since the lzfse encoder (step B),** one bit is changed in a block of each kind, `bvx2`, `bvxn` and `bvx-`, always in an image that the app loads. In a `bvx-` block that is one pixel. In a compressed block it can be any number of pixels, or an image that does not load, so either one is accepted, for that image alone. The run also counts the kinds of stream in the images that it loaded from winCode's files. It is broken when one of the 15 that the spec asks for (section 12 there) is missing.
  - The Simulator runs iOS 26.5, or 26.4 when 26.5 is missing or does not boot.
  - **Its first run** (2026-12-24, `RUN`; the spec's R8): **passed** on iOS 26.5, with all 15 controls noticed. From winCode's files, 93 images and 77 colours were loaded by name, and each equals its source. `actool`'s own colour images are not exact: 56 of 58 differ from their source by at most 1 of 255, because deepmap2 is not exact for them. The icon shows on the home screen from both files, and looks the same.
  - **Its second run** (2026-12-24, `RUN`; the spec's R10): **passed** in the same Simulator, with all 17 controls noticed. It was the first with the compressed blocks of version 5. From winCode's files, 103 images and 161 colours were loaded by name. Each image equals its source, and all 15 kinds of stream were among them. The maintainer looked at the two home screens on 2026-12-25, and they look the same.

  winCode's own oracle runs it on public samples, and a user may run it in their private repository. No build needs it, and every run of it needs `RUN`.
- **The default flips** once the compiler is Proven. An app whose only catalog is in scope then builds with no macOS minute at all. **The default flipped on 2026-12-25,** when builds 21 and 22 had both passed (section 4). It covers image sets too, although neither build has one: compare mode alone covers those.
- **The per-size icon set was an exception to the flip,** because builds 21 and 22 both have single-size sets (section 4). An app had to opt in with `catalog_compiler: true` until a build with a per-size set was Proven. **The maintainer ended the exception on 2026-12-25, for both lists:**
  - **Flutter's 19 entries** are proven by build 23 (section 4).
  - **The 25 entries of flutter_launcher_icons** are not proven: no uploaded build has carried them. Compare mode alone covers them: winCode's files for them have the same entries as `actool`'s (R10). They are on by default by the maintainer's decision, not by the gate of section 4.

**As built (step 6, and the changes after the two compare-mode runs and the third observation run, 2026-12-24).** This part describes the compiler's version 5, which follows sections 1 and 2 as amended after R9 and has the encoder of step B. Build 21 was made with version 2, and build 22 with version 5 (section 4). Compare mode has run on version 5 too (section 3).

- **The key is `catalog_compiler`** in `wincode.yaml`: true or false without quotes, allowed in `defaults`, and read by `--lane pc` only. Until 2026-12-25 it was off when absent.

  | The key | What the compiler makes |
  | --- | --- |
  | Absent, or `true` | Every in-scope app catalog |
  | `false` | Nothing. The cloud job makes every catalog, and the lane makes the same IPA and the same build manifest as before the compiler existed |

- **What the lane does with the compiler on,** once the commit is copied and before anything long runs:

  | The app's catalog | The cloud job | What happens |
  | --- | --- | --- |
  | In scope | Not needed for it | The compiler makes it. A job result is asked for only when `wincode-assets.json` lists a package catalog |
  | Out of scope | Listed, and its result is in the store | The job makes the app's catalog, whole. The reason is in the log and the notes |
  | Out of scope | Listed, with no matching result | The build stops with the reason and the hash, and says that the cloud job must run for this commit (`RUN`) |
  | Out of scope | The app's catalog is not listed, or there is no `wincode-assets.json` | The build stops with the reason, and says what to change in the catalog or how to add it to the job |
  | In scope but for its app icon, at which the compiler stops the user (section 2): the set is missing, or the PNG of its single-size icon is not 1,024 × 1,024 pixels, square or not | Whatever it is | The build stops, says what to fix, and suggests no run. If something else in that catalog is out of scope too, the icon's problem is said first, as a probable mistake, and the rows above apply. A build setting that is out of scope, or a second app catalog, does not change the stop |
  | A set's `Contents.json` ends before its JSON is complete, or has 0 bytes | Whatever it is | The build stops, names each such file, and suggests no run, whatever else is found |

- **Broken JSON** stops the build only in the two forms that were observed: a set's file that is cut off, and one of 0 bytes. Any other syntax error in a set's `Contents.json` is out of scope and a probable mistake, with its line. That includes a comma after the last entry, and a file with only spaces or line breaks. A file that is not UTF-8, and the broken `Contents.json` of the catalog folder or of a group folder, are out of scope only.
- **Two entries of one image set at one scale, of which only one names a file,** are out of scope and a probable mistake in both orders. The spec has the order that was observed, the empty entry first (R8, 65). The maintainer decided the same for the other one when version 3 was built (2026-12-24).
- **The per-size icon set** is compiled with either list, whole, whatever the devices are. A fault in one (a file of other pixels, an entry without a file, a file that is not there) is out of scope and a probable mistake, and every such entry is named. For any other list of sizes, the reason names what is missing and what is extra against the nearer of the two lists.
- **What flutter_launcher_icons leaves with `ios: "<name>"`** has a message of its own in place of one for each file: what that setting did, and which files to move from `AppIcon.appiconset` into the set of that name. Since then the maintainer has decided that the message says "probably" (section 2). Its words still have to follow (the spec, section 14, "What the B side changes after draft 9").
- **What the compiler leaves out on purpose** is said in the log: the app icon sets that were not asked for, in any number, each of a kind that the spec lists (section 2 there). A per-size one has to have the 19 entries of Flutter's template **or the 25 of flutter_launcher_icons**, in any order, each with a file of the right size. Leaving out one with the 25 entries is the maintainer's decision (2026-12-24) and was not observed: an app with flavors has one such set for each flavor. Two of these sets with one name, in two group folders, stay out of scope. In a package's catalog, such a set is in scope only when it is alone, as it was observed.
- **Probable mistakes and warnings** are printed when they are found, and listed as WARN before the result, so they come before anything that suggests a run. Beside a cut-off or empty `Contents.json`, the probable mistakes are listed as warnings. winCode starts no run.
- **The settings** are read for the app's target and the configuration being built. These make the catalog out of scope, besides the limits of section 1: more than one app catalog, no app icon name, and an `ASSETCATALOG_COMPILER_*` setting other than the icon name and those that only generate names for code (`…GENERATE_…ASSET_SYMBOL…`). What Flutter's template sets is in scope.
- **A list with both kinds.** While `wincode-assets.json` lists the app's catalog beside a package's, the app's folder stays in `inputs_sha256`, so a changed icon still asks for a new job result. The compiler's file is used and the job's copy of it left out. A build that stops for want of that result says that the `app` entry can be removed.
- **The compiler's version** is a number of its own, `5` now. It is in the file ("winCode catalog compiler 5"), in its manifest and in the build manifest. A test pins the hashes of the sample catalogs' output beside it, and fails when the output changes and the number does not. Version 2 cuts small images into other chunks (section 2), with the same pixels. The files of every sample of version 1 without such an image are the same, but for the number. An image whose only coloured pixels are fully clear was in scope in version 1, and not in version 2. Version 3 takes more catalogs, that image among them when it is 8-bit RGBA, and makes the same files as version 2, but for the number, from every sample that version 2 took. So does version 4 from every sample that version 3 took. Version 5 takes the same catalogs as version 4 and compresses every bitmap. The pixels of every sample are the same, and in the files only the streams, their lengths and the places of the blocks differ.
- **The lzfse encoder** (step B, in version 5) is a port of both of Apple's compressors, with the output buffer of the raw length plus 12 bytes that the spec gives. It writes `bvx2` and `bvxn` blocks, and a `bvx-` block where neither gets smaller. It never writes `bvx1`. All bitmaps use it, and there is no setting for it.
  - **Checked byte for byte** against Apple's library in Linux CI, called with the same buffer: every stream of every sample catalog, and 1,631 inputs on both sides of the limits in the source. A digest of the library's streams is pinned, so Windows sees a change too.
  - **Measured:** the public sample's `Assets.car` has 170,392 bytes (8,408,440 with version 4), and that of a new Flutter app with the 25 icons of flutter_launcher_icons 2,409,800 (5,216,360). The compiler takes less than 0.1 s longer for the first, with 38 MB of memory instead of 55, and about 0.2 s longer for the second, with up to 63 MB instead of 53.
- **The compiler's manifest** has the job's shape, with `catalog_compiler` in place of the recipe's hash. When the compiler made the app's catalog, it is kept as `catalog-manifest.json` beside `build-manifest.json`, which records its SHA-256 for each file. It is never in the app or the IPA.
- **`assembleApp`** takes the root `Assets.car` and a loose icon PNG at the root only from the job or the compiler, and a bundle's `.car` only from the job.
- **The path-leak check** (ADR-0017, section 4) takes winCode's own name in the compiler's files for what it is. A project folder or a git remote called `wincode` is not searched for in those files, since the tool strings must name winCode (section 2). It still is in every other file. The first build of the public sample with the key on, from winCode's own repository, stopped there.
- **`doctor --store`** reads the compiler's file with winCode's reader: the icon that the `Info.plist` names is there at 1,024 pixels for each device family, and it is opaque. A device family whose icon key names none fails. In an app for the iPad alone, the name is read from `CFBundleIcons~ipad`, the only key that has it. A launch colour or image that is not in the file is a warning. A set with an icon for each size has its 1,024-pixel icon once, as the marketing icon, and that one counts for each device family. It compares each of the compiler's files with `catalog-manifest.json`. A catalog of the job is checked as before.

## 4. Acceptance

**The gate is Proven** (the producer matrix's word), in two builds on the test app record, as ADR-0017 did:

| Build | App | The compiler makes | Its form | The cloud job makes |
| --- | --- | --- | --- | --- |
| 21 | the public sample `samples/plugins_demo` | its app catalog (single-size icon, launch colour) and the two loose icon PNGs | lzfse step A (uncompressed blocks), plain loose PNGs | its plugin catalog, which has a dark variant |
| 22 | the measured app | its app catalog (full-colour single-size icon, launch colour, no dark variant) and the two loose icon PNGs | lzfse step B (the encoder), plain loose PNGs | its four package catalogs |

Both apps have a single-size icon set: one 1,024 px `universal` image (`samples/plugins_demo`; and the measured app, ADR-0016, section 13). So builds 21 and 22 prove the single-size step, and no planned build proves the per-size step. Compare mode checks it. Build 23 was added for it afterwards ("Build 23", below).

Build 21 was the first upload with plain loose icon PNGs, and App Store Connect accepted it ("Build 21", below).

For each build, in order:
1. A compare-mode run (`RUN`) on that build's form.
2. The usual checks: `sign`, `sign --verify-only`, `preflight`, `upload --dry-run`, `doctor --store`.
3. `UPLOAD`, then valid in App Store Connect.
4. The maintainer's device test: the home-screen icon, the launch colour, and the icon in TestFlight, on one iPhone. iPad is not covered.

### Build 21 (2026-12-24)

**Passed.** The public sample `samples/plugins_demo`, made from scratch by `wincode build --lane pc`, with its app catalog from the catalog compiler, version 2. winCode was `main` with #94. Nothing ran on macOS.

- **The sample's one change** is `catalog_compiler: true` in its `wincode.yaml`. It was made for this build only. On `main` the sample had no key, which left the compiler off until the default flipped (section 3). The build ran in a private clone with the same files as the public sample. The identity of the test record is set in a configuration outside the repository.
- **The compare-mode run on this form** is the second one (R8, section 3), which ran the same version 2.
- **What the compiler made:** `Assets.car` (8,408,440 bytes: a single-size icon and the launch colour, the icon in uncompressed lzfse blocks) and the two loose icon PNGs, as plain PNG files. The build manifest names "the catalog compiler 2" as the producer of all three. The plugin's catalog came from the stored result of the cloud job (`9b03a029…`, as in build 19), so no `RUN` was needed.
- **The unsigned IPA:** 52 files, 6,892,303 bytes, each with its producer. A second build from empty folders gave the same bytes, manifests included.
- **Against the same build with the key off:** only those three files differ. The build with the key off differs from build 19's only in `CFBundleVersion`.
- **The checks before the upload:** `sign`, `sign --verify-only`, `preflight` (20 builds, the highest 20, so 21 was free), `upload --dry-run` and `doctor --store` passed.
- **What was sent:** the signed IPA, version 1.0.0 (21), 6,734,732 bytes, to the test record, internal group only, after the maintainer had read those results and typed `UPLOAD`.
- **Apple's answer:** valid, about two minutes after the upload started, with no error. The only notice was warning 90725, the iOS 26.5 SDK notice of builds 17 to 20 (ADR-0017, section 6). **App Store Connect accepted plain loose icon PNGs.**
- **The device test,** by the maintainer: an iPhone 15 on iOS 27.2.1, installed from TestFlight. The icon in TestFlight, the icon on the home screen, in Spotlight and in Settings, and the launch colour at two launches were right. The app opens and works, and shows the plugin's image in light and in dark mode (that image is the cloud job's).

**What it proves,** in the producer matrix's sense and for this form only: a single-size icon, a launch colour, uncompressed lzfse (step A), plain loose icon PNGs, and version 2 of the compiler, on one iPhone.
- The launch colour is only in the compiler's `Assets.car`, so iOS on a device read that file and found the colour by its name.
- The icon is in `Assets.car` and in the loose PNGs. Which of them iOS showed cannot be told from the test. The compiler made both.

**What it does not prove:**
- App Review;
- an iPad, and any other iOS version;
- image sets in the app catalog: the sample's has none, so compare mode alone covers them;
- the per-size icon set;
- the compressed form (step B), which build 22 carried (below);
- versions 3 to 5 of the compiler, with the cases that move into scope with them.

So the gate stayed open until build 22 had passed too.

### Build 22 (2026-12-25)

**Passed.** The measured app, made from scratch by `wincode build --lane pc`, with its app catalog from the catalog compiler, version 5. winCode was `main` with #107. Nothing ran on macOS.

- **The app and its identity** are those of build 20 (ADR-0017, section 5): the same commit in a private clone, and the test record's identity in a configuration outside the repository. The one difference is `catalog_compiler: true` in that configuration, set for this build only.
- **The compare-mode run on this form** is the third one (R10, section 3), which ran the same version 5. It is run 7 of the workflow in the private test repository. On 2026-12-25 the maintainer looked at its two home screens, and they look the same.
- **What the compiler made:** `Assets.car` (981,688 bytes: a single-size icon for iPhone and iPad, and the launch colour) and the two loose icon PNGs, as plain PNG files. The icon's 8,388,608 bytes of pixels take 961,950 bytes, in 26 `bvx2` blocks and no block of another kind. winCode's reader gives back exactly the pixels of the source PNG. `actool`'s file for the same catalog has 981,720 bytes (the producer matrix, row 8). The build manifest names "the catalog compiler 5" as the producer of all three.
- **The four package catalogs** came from the stored result of the cloud job (`39dd07e0…`, as in build 20), so no `RUN` was needed.
- **The unsigned IPA:** 906 files, 29,088,185 bytes, each with its producer. A second build from empty folders gave the same bytes, manifests included.
- **Against the same build with the key off:** only the compiler's three files differ. The build with the key off differs from build 20's only in `CFBundleVersion`.
- **The checks before the upload:** `sign`, `sign --verify-only`, `preflight` (21 builds, the highest 21, so 22 was free), `upload --dry-run` and `doctor --store` passed, the last with build 20's three warnings (ADR-0017, section 5).
- **Not run:** `tools/ipa-diff` and `tools/ipa-declarations` against the Xcode-built copy. Build 20 was compared with that copy, and build 22 differs from build 20 only in the compiler's three files and `CFBundleVersion`.
- **What was sent:** the signed IPA, version 1.0 (22), 28,958,706 bytes, to the test record, after the maintainer had read those results and typed `UPLOAD`.
- **Apple's answer:** valid, 3 minutes 39 seconds after the commit, with no error. The only notice was warning 90725, the iOS 26.5 SDK notice of builds 17 to 21.
- **The device test,** by the maintainer on 2026-12-25: an iPhone 15 on iOS 27.3.1, installed from TestFlight. Everything was fine. The list was build 21's: the icon in TestFlight, on the home screen, in Spotlight and in Settings, the launch colour at two launches, and the app itself, with its packages' images in light and in dark mode (those are the cloud job's).

**What it proves,** beside build 21: the compressed form (step B) and version 5 of the compiler, for a single-size icon and a launch colour, in a second app, on one iPhone. As in build 21, the test cannot tell whether iOS showed the icon of `Assets.car` or a loose PNG. The compiler made both.

### The gate is passed (2026-12-25)

**The compiler is Proven, within what builds 21 and 22 cover:** an app catalog with a single-size icon and a launch colour, plain loose icon PNGs, and the form that ships, step B in version 5.

**What the two builds do not prove:**
- **the per-size icon set,** which neither app has. Build 23 carried one afterwards ("Build 23", below);
- image sets in the app catalog, which neither app has. Compare mode alone covers them (R8 and R10);
- `bvxn` blocks on a device: neither file has one. Apple's loader read them in the Simulator (R10);
- the other cases that came into scope after version 2, such as colour PNGs with only grey pixels. Compare mode covers them;
- an iPad, and any iOS version other than 27.2.1 and 27.3.1, so not the minimum version either;
- App Review.

### Build 23 (2026-12-25)

**Passed.** The public sample `samples/plugins_demo` with the per-size icon set of Flutter's template, made from scratch by `wincode build --lane pc`, with its app catalog from the catalog compiler, version 5. winCode was `main` with #109. The maintainer added this build after the gate had passed, for the per-size step alone.

**Nothing came from the cloud job.** The app had no `wincode-assets.json`, and no file of the IPA has the job as its producer. Nothing ran on macOS. It is the first uploaded build whose every catalog winCode compiled on the PC.

**What differs from the public sample on `main`** (commit `632be87`), all of it in a private clone:

| Where | The difference |
| --- | --- |
| `ios/Runner/Assets.xcassets/AppIcon.appiconset` | Replaced whole by the one that `flutter create` of Flutter 3.47.5 writes, byte for byte: a `Contents.json` with 19 entries and 15 PNG files, in place of one 1,024-pixel image. The launch colour is the sample's |
| `pubspec.yaml`, `pubspec.lock` | Without the entry of `demo_assets`, the local plugin that has a catalog with a dark variant |
| `lib/main.dart` | Without what used that plugin: its import and that of `dart:typed_data`, the two calls that load its image, the row that shows it, and its mention in a comment |
| `wincode-assets.json` | Deleted. The plugin's folder is still there, and nothing uses it |
| The configuration, outside the repository | The identity of the test record, and `catalog_compiler: true` |
| The build number | 23 |

- **In the unsigned IPA,** against a complete build of the unchanged sample from the same commit: 44 files are equal, 2 are gone (the `Assets.car` and the `Info.plist` of the plugin's bundle), and 6 differ. These are the compiler's three files, `App`, `Runner`, and `Info.plist`, where only `CFBundleIdentifier` and `CFBundleVersion` differ.
- **The compare-mode run on this form** is the third one (R10, section 3), which ran the same version 5 on samples with Flutter's 19 entries.
- **What the compiler made:** `Assets.car` (64,728 bytes: 20 icons, each a bitmap of its own, their size lists and the launch colour) and the two loose icon PNGs, as plain PNG files. The 20 icons are one for each entry and the copy of the 180-pixel one (the spec, section 9). winCode's reader gives back exactly the pixels of the source PNG for each of them. The icons have 43 `bvx2` and 7 `bvxn` blocks.
- **The unsigned IPA:** 50 files, 6,579,152 bytes, each with its producer. A second build from empty folders gave the same bytes, manifests included.
- **The same build without the key** stopped before anything long ran, and named `catalog_compiler: true`, as `main` had it then.
- **The checks before the upload:** `sign`, `sign --verify-only`, `preflight` (22 builds, the highest 22, so 23 was free), `upload --dry-run` and `doctor --store` passed, the last with one warning, the iOS 26.5 SDK notice.
- **What was sent:** the signed IPA, version 1.0.0 (23), 6,423,676 bytes, to the test record, after the maintainer had read those results and typed `UPLOAD`.
- **Apple's answer:** valid, 3 minutes 39 seconds after the commit, with no error. The only notice was warning 90725, the iOS 26.5 SDK notice of builds 17 to 22.
- **The device test,** by the maintainer on 2026-12-25: an iPhone 15 on iOS 27.3.1, installed from TestFlight. The answer was "it works perfect". The list for it was the icon on the home screen, in Settings and in Spotlight, the launch colour at two launches, the version and build number, and the plugins. The answer does not go through it point by point. An iPad was not reported.

**What it proves:** a per-size icon set with Flutter's 19 entries, with one bitmap for each icon and no atlas, from version 5 of the compiler, on one iPhone.

**What it does not prove:**
- the 25 entries of flutter_launcher_icons. Compare mode alone covers them (R10);
- the icons for the iPad, which an iPhone does not show, and any other iOS version;
- `bvxn` blocks on a device: the seven icons that have one are for 1x and 2x, and an iPhone 15 has a 3x screen;
- which icon iOS showed, that of `Assets.car` or a loose PNG, as in builds 21 and 22. The compiler made both;
- App Review.

### Between the builds

**Every day, in public CI (Linux and Windows, no macOS):**
- the spec's rules (the closed list, the inputs at which it stops, the probable mistakes, the layout rules);
- winCode's reader on winCode's own file: every rendition is read back and equals what the inputs say;
- lzfse against the C reference, on Linux only.

`assetutil` and the Simulator are used only in compare mode and format-watch runs.

**Bytes are reported, never required.** `actool` is not byte-stable itself, and byte equality would mean reproducing choices that no source of fact describes (deepmap2, packing, `NameIdentifier` values) and the CgBI form that milestone 1 does not write.

**The limit, said plainly:** a reader written from the same spec as the writer checks that the two agree, not that the format is right. Compare mode and the Proven builds check that.

## 5. Future Xcode changes

- **A fixed format.** The compiler writes one format version, the one it was proven with. The spec records its header values. It does not follow the newest `actool`.
- **A watcher that costs no macOS minute.** A weekly Linux job reads the Xcode builds listed for GitHub's macOS runner image. When a new one appears, it fails a check that names it.
- **The format-watch run**, one `RUN` per new Xcode build, about 3 to 4 macOS minutes:
  - the new `actool` compiles the public sample catalogs, and its header fields and entry kinds are compared with the spec;
  - the new Xcode's `assetutil` (rung 1 and thinning) and the newest iOS Simulator (rung 2) read winCode's files for the same inputs.
- **What a finding does:**
  - A changed header field or a new entry kind updates the spec before any code changes.
  - A reader that refuses winCode's file turns the compiler off, so catalogs go back to the job until it is fixed.
- **A change already in sight:** Icon Composer `.icon` bundles, a newer source form of app icons that one surveyed project already compiles (section 9). It is out of scope. A Flutter template that starts using it would show up in the format-watch run's inputs.

## 6. Clean room and sources

**The A side reads only:**
- **`actool` output of public catalogs:** the cloud job's result for `samples/plugins_demo` (run 49247679675, kept on the PC under its hash, `9b03a029…`), the four earlier oracle and proof runs recorded in `docs/formats/`, and the observation runs of section 7;
- **Apple's public documents:**
  - the `actool(1)` and `assetutil(1)` manual pages;
  - the Asset Catalog Format Reference (for `Contents.json`);
  - WWDC 2018 session 227;
  - for CgBI, Apple's patent family US 7,716,166 B2 and US 8,195,622 B2, and the comments of Apple's engineer in the W3C PNG specification's issue 45;
- **Apple's open-source lzfse**, `lzfse/lzfse`, BSD-3-Clause;
- **the PNG and deflate standards;**
- **one hint source:** dine-accord's `docs/` (MIT), below.

**The hint source, for the legal review:**

| Field | Value |
| --- | --- |
| What | The documentation folder of dine-accord, a Rust `Assets.car` compiler and reader |
| Where | https://github.com/MiloLug/dine-accord/tree/main/docs |
| Licence | MIT (the repository's `LICENSE`, checked through GitHub's API on 2026-12-20) |
| Its own provenance statement | "Every fact here is read from actool output: the corpus listed in `tests/corpus/corpus.toml` (CoreUI 308 to 1010; macOS, iOS, tvOS and Mac Catalyst) and other `Assets.car` files committed to public GitHub repositories, named where cited." (`docs/format.md`). That cannot be checked from outside |
| How winCode uses it | Only to decide what an observation run looks at. A fact enters winCode's spec only when a winCode observation run shows it, and the spec cites that run, naming the document as the hint. No text or code is copied from it |
| Seen so far | Two lines about tree nodes, read while checking the provenance statement on 2026-12-20. The spec marks the one fact they hinted at, which the public sample confirmed |

**Not read at all,** whatever their licence, because they come from disassembling or class-dumping Apple software, or build on sources that did:
- dbg.re's "A Deep Dive into Apple's .car File Format" (2026);
- Timac's "Reverse engineering the .car file format" (2018) and CARParser;
- ThemeEngine;
- xcbuild's `libcar` (its `car_format.h` carries ThemeEngine's copyright);
- AssetKit (its first pull request says it was written "against the public reverse-engineering writeups by Timac (2018) and dbg.re (2026)");
- osxbom (it ships a disassembly of Apple's `lsbom`);
- the CoreUI-API tools: cartool, acextract, Asset Catalog Tinkerer, Samra, cartools, QLCARFiles;
- for CgBI:
  - the bit meanings that other commenters give in the W3C issue (they rest on a decompile of Apple's `pngcrush`);
  - upstream pngcrush's notes (partly from the `strings` of Apple's binary);
  - the Apple Wiki page (CC BY-SA; "reverse-engineered", method not given).

**Not read by anyone who works on the catalog compiler** (added 2026-12-26): the asset catalog code and docs of xtool 2.0 and of xcross. Both tools handle asset catalogs, and winCode has not checked where their knowledge of the format comes from.

Third-party CgBI readers and writers that do not say how their authors learned the format are not used either: stb_image, pngdefry, pincrush, swift-png, PNGDecrush, go-png-cgbi, iospng, ipin.py and iPyPNG. None states an outputs-only origin, so none qualifies as a hint source.

**For the legal review, on CgBI:**
- **The patent family.** US 7,716,166 B2 and US 8,195,622 B2 describe the CgBI form.
  - Google Patents lists both as lapsed for unpaid fees, in 2018 and 2016, and calls its status data an assumption.
  - A PCT filing (PCT/US2007/026075) exists, and no foreign counterpart was checked.
  - **Milestone 1 writes no CgBI** (decision of 2026-12-20), so this review does not block it. A CgBI writer would come only after the review, under an amendment of this record.
- **Apple's position.** In the W3C issue, Apple's engineer calls the chunk "deprecated" and says "ideally no new files should be created". Xcode 26.6's `actool` still writes it for a full-colour icon (the spec, section 11). The spec keeps those observations as facts about `actool`, and the format-watch run notices if a new Xcode stops writing it.

**Background knowledge.** The A side's general knowledge of the format comes from sources it cannot name. It is used only as a guess of what to check. Every fact in the spec states the check that confirmed it on an observed file, and nothing is written from memory.

**The B side** reads only `docs/formats/assets-car.md`, lzfse's source (for the port) and the PNG and deflate standards. It does not read the hint source, the observed files or any other project's code.

**Code copied into winCode:** only Apple's lzfse (BSD-3-Clause, MIT-compatible), as a Dart port that keeps its notice. Nothing from any other project.

**Note, 2026-12-25:** winCode is no longer MIT-licensed ([ADR-0020](0020-source-available-licence.md)). The ported files stay under BSD-3-Clause, which is compatible with winCode's new licence too, and keep their notice.

**Never in the public repo:** `actool`'s output. The spec records observations as text, as the earlier notes do. The files stay in the private test repository and on the PC. The measured app's stored result (`39dd07e0…`) is not a source: its app catalog is the owner's art, and its package catalogs came from a run in the owner's repository.

## 7. Observe, then the spec, then code

Before any compiler code there is one observation run: `RUN`, the private test repository, about 3 to 4 macOS minutes, run by the maintainer from the Actions page.
- `actool` compiles generated catalogs, each differing from another in one thing. The list is in the spec, section 15.
- The artifact stays private. The spec records what it shows.
- A second, smaller run on 2026-12-23 (R6: PNG inputs and empty catalogs) followed the same rules.
- So did a third one on 2026-12-24 (R9: the per-size icon set, and six small questions), 44 seconds of job time for 23 compiles.
- The B side starts only when the spec's milestone 1 sections have no blocking open question.

Compare mode, the format-watch runs and the two Proven builds come after, each with its own `RUN` or `UPLOAD`.

## 8. The work, in order

The implementation plan (a local spec under `.scratch/`, made with the issue-tracker skill) breaks this down. In outline:

1. The observation run (made on 2026-12-22, R5) and the spec completed for milestone 1 (draft 1, with the decisions of the same day).
2. lzfse step A: the decoder port and the uncompressed-block writer, checked against the C reference on Linux.
3. The PNG decoder, and the plain PNG writer for the loose icons.
4. The container and the catalog blocks: writer and reader.
5. Reading the catalog: the closed list, the settings, the partial `Info.plist`, the loose icon PNGs.
6. The producer, the opt-in key, the assembler's rule, and `doctor --store` through winCode's reader.
7. Compare mode in the cloud job, and its run on step A's output (`RUN`). The same run compiles the catalogs of the spec's section 15, last list, with `actool`, so that the limits of section 1 can be lifted without an observation run of their own. It records `actool`'s exit code and message as well, because they decide where the compiler may stop the user (section 2). Its first part (rung 1, thinning and those catalogs) was run on 2026-12-23 (R7). The B side's changes from R7 are in the spec, section 14, and the chunk cut among them comes before the next part. **Both parts were run on 2026-12-24 (R8), so this step is done.** Rung 2 (Part B) passed. The first part was repeated on the compiler's version 2 and compiled 35 more small catalogs with `actool` (the spec, section 15). Its one difference in 66 catalogs was the atlases' number, which `actool` alone needs. Judged again with the rule for it (section 3), it passed as well. The B side's changes from R8 are in the spec, section 14, and make the compiler's version 3.
8. Build 21: step A, plain loose PNGs (`UPLOAD`, device test). **Done on 2026-12-24:** sent to the test record, processed as valid, and passed the maintainer's device test. App Store Connect accepted the plain PNGs (section 4, "Build 21").
9. lzfse step B: the encoder port, and a compare-mode run on its output (`RUN`). The B side can build it from the spec and Apple's lzfse source alone: the spec, section 12, has the blocks, the output buffer, the chunks and what the run has to check. The run needs no new catalog for it, because the images of R8 give every kind of block. The six catalogs that the spec first listed for this run were compiled by the third observation run (step 11).
   - **The B side has built the encoder as the compiler's version 5** (2026-12-24). **Its compare-mode run is made** (2026-12-24, R10), and both parts pass (section 3). The maintainer looked at its two home screens on 2026-12-25, and they look the same. Compare mode had the change that it needed for it: its controls damage a block of each kind, and it counts what it loaded (section 3).
10. Build 22: step B, plain loose PNGs (`UPLOAD`, device test). **Done on 2026-12-25:** sent to the test record, processed as valid, and passed the maintainer's device test (section 4, "Build 22"). With it the compiler is Proven, within what the two builds cover.
11. The per-size icon set (milestone 1's second step): Flutter's 19 entries and the 25 of flutter_launcher_icons, in the structure of the spec's section 9, without atlases or rle, and a compare-mode run on it (`RUN`). No planned build carries one (section 4).
    - **The third observation run is made** (2026-12-24, R9; `actool` and `assetutil` alone). It answered what the spec could not about the per-size set (the spec, section 14, "Questions answered by the third observation run").
    - **The B side has built it as the compiler's version 4** (2026-12-24; the spec, section 14, "What the B side changes after R9"), with the change that `doctor --store` needs for it: a per-size set has its 1,024-pixel icon under the marketing idiom alone, not for each device family. Its compare-mode run was step 9's (R10), with version 5.
    - **Build 23 carried one with Flutter's 19 entries** (2026-12-25, `UPLOAD`): processed as valid, and passed the maintainer's device test (section 4, "Build 23").
12. The Linux watcher and the format-watch run, at any point after step 4.

Steps 2 to 10 cover the single-size icon set, image sets and colour sets.

## 9. What the survey found

Checked on 2026-12-20. "Checked" means the licence or the quoted sentence was read through GitHub's API. The rest is the survey's reading of the projects' own pages.

| Project | Licence | What it is | Used by winCode |
| --- | --- | --- | --- |
| [MiloLug/dine-accord](https://github.com/MiloLug/dine-accord) | MIT (checked) | Rust compiler and reader. The broadest coverage: image sets, colours, data, vectors, app icons, atlases, deepmap2, lzfse. No App Store or device acceptance claimed | Its `docs/` as the one hint source; no code |
| [xtool-org/AssetKit](https://github.com/xtool-org/AssetKit) | MIT (checked), vendors lzfse (BSD-3-Clause) | Swift compiler, CoreUI 970. A fix for uploads stuck in processing merged on 2026-12-18 and not independently verified. xtool's pull request 325 to use it is an open draft (checked) | Not read (its lineage cites dbg.re). If xtool merges it, a later update of `third_party/xtool` would carry it. winCode would not call it unless this record changes |
| [facebookarchive/xcbuild](https://github.com/facebookarchive/xcbuild) | BSD-3-Clause (the PATENTS file was removed in 2019) | C++, old format (CoreUI 305), zlib only, archived in 2021 | Not read |
| albertogferrario/ios-car-writer | BSD-3-Clause | A fork of xcbuild's `libcar` | Not read |
| [blacktop/ipsw](https://github.com/blacktop/ipsw), skytoup/car-parser, devcxm/carfile-go, Timac/CARParser | MIT (checked, CARParser per the survey) | Readers | Not read |
| iineva/bom | No licence | Reader | Not read |
| bomutils, stuckliste | GPL-2.0-or-later, GPL-3.0 | BOM only | Not read |
| `apple-bom` (indygreg/apple-platform-rs) | MIT or Apache-2.0 | BOM reader; writer work in progress | Not read |
| [lzfse/lzfse](https://github.com/lzfse/lzfse) | BSD-3-Clause (checked) | Apple's reference compressor | Ported (section 2) |

## Consequences

- An app whose only catalog is in scope builds with no Mac at all, since the default has flipped. Changing its icon costs no macOS minute.
- The cloud job stays: for package catalogs, for out-of-scope app catalogs, and as the oracle of compare mode and the format-watch runs.
- New code to keep: the compiler, a reader, a PNG decoder and writer, and an lzfse port, all in `wincode_core`. The closed list grows only by milestone, each step backed by an observation.
- The loose icon PNGs differ from Xcode's in form (plain against CgBI) as well as in pixels. App Store Connect accepted them so in builds 21 and 22, and the icon looked right on an iPhone.
- Up to version 4, an app catalog with an icon is large: about 8 MB of icon in uncompressed lzfse blocks, as in build 21. The encoder ended that with version 5. Build 22 was the first to carry it: its `Assets.car` has 981,688 bytes.
- winCode's identifiers differ from `actool`'s for the same names. `assetutil` accepts them (R7), and so does Apple's loader in the Simulator (R8). On an iPhone, iOS found the launch colour of builds 21 and 22 by its name.
- The per-size icon set is Proven with Flutter's 19 entries (build 23). With the 25 entries of flutter_launcher_icons it depends on compare mode alone.
- Each new Xcode build costs one format-watch run. A finding in it can turn the compiler off until the spec and the code catch up.
- The everyday check proves agreement with the spec, not with Apple. Only compare mode and Proven builds do that, and they need `RUN` and `UPLOAD`.
- ADR-0017 is amended in one place: the producer of a `.car` (section 3). ADR-0016 gains compare mode as an option of the job.

## Acceptance

Accepted on 2026-12-25 by the maintainer, on the result of the proof (section 4). Build 21, the public sample, and build 22, the measured app, each carried an app catalog that the compiler made on the PC. Both were uploaded to the test app record, processed as valid by App Store Connect with only warning 90725, and passed the maintainer's device test on an iPhone, from TestFlight.

What acceptance covers is what those two builds cover, and nothing more: an app's own catalog with a single-size icon and a launch colour, and the two loose icon PNGs as plain PNG files, in the form that ships (step B, version 5). Section 4, "The gate is passed", lists what the builds do not show.

**Build 23 adds the per-size icon set with Flutter's 19 entries** (2026-12-25). It was uploaded, processed as valid and tested on an iPhone in the same way, with only warning 90725 (section 4, "Build 23").

Not covered:

- **The per-size icon set with the 25 entries of flutter_launcher_icons.** No uploaded build has carried it. Compare mode alone covers it. Section 3 says when the compiler makes a per-size set.
- **Image sets in the app catalog.** They are in scope, and on by default like the rest (section 3), but no uploaded build has carried one. Compare mode alone covers them.
- **Milestone 2,** the dark appearances, which is not built (section 1). Such a catalog goes to the cloud job, and so does every package catalog.
- **A new Xcode build.** The watcher and the format-watch run of section 5 are not built yet (section 8, step 12), so nothing reports one by itself.

## Alternatives considered

- **Adopt dine-accord or AssetKit now.**
  - Neither is Proven at App Store Connect.
  - AssetKit's lineage runs through a writeup made by disassembling CoreUI.
  - dine-accord's black-box claim cannot be checked; it is a month old, and its Windows build is untested.
  - Either one adds a second language's toolchain to every build.
  - Kept as candidate producers for package catalogs, each under its own record and the same compare mode and Proven gate.
- **Byte equality with `actool`.** `actool` is not byte-stable itself, and it would mean reproducing deepmap2, packing and `NameIdentifier` values from no source of fact, again for each Xcode build.
- **CgBI loose icon PNGs in milestone 1, as `actool` writes them.** They were the only form Proven when this was decided (build 21 has since proven plain ones). But the CgBI patent family must not block milestone 1, and Apple's engineer calls the chunk deprecated. Kept as a later option, after the legal review.
- **The lzfse encoder before both Proven builds.** Both builds would then carry the form that ships. Rejected so that build 21 tests the container, the catalog blocks and the plain PNGs without the encoder, and build 22 adds only the encoder.
- **Everything in one milestone** (vectors, packing, package catalogs). The longest path to the first Proven build, for files the cloud job already makes.
- **deepmap2 for image sets, as `actool` does.** Only the hint source describes it, and one form keeps the reader and the writer small.
- **zlib from Dart's own library.** No code to write, but modern `actool` was never seen to write it, and the principle is one observed form.
- **A scheduled macOS run** to catch format changes. It would spend minutes without the maintainer's `RUN`. The Linux watcher costs nothing until something changes.
- **Apple's tool strings in the header.** A false value, which ADR-0011 rule 2 forbids, unless a reader is shown to need it.
- **Adding the `image` package for PNG.** A new dependency for a few hundred lines on top of Dart's zlib.
