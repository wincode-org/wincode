# Assets.car: the format spec of the catalog compiler

Status: draft 4, 2026-12-23. Written by the A side for ADR-0018. Draft 0 (2026-12-20) was written from the public sample alone. Draft 1 (2026-12-22) added the observation run of ADR-0018, section 7 (R5), and the maintainer's decisions that followed it. Draft 2 (2026-12-23) added a second, smaller run about PNG inputs and empty catalogs (R6), and the maintainer's decision of that day on the closed list. Draft 3 (2026-12-23) added no run. It answered the questions that work order step 4 raised, corrected the chunk cut (section 10), and recorded the maintainer's limits for steps 4 and 5 (section 1, "Until observed"). This draft adds no run either. It records what is out of scope for good and when the compiler stops the user (section 1), says what the observed files show about the development region and about icons of another size (section 14, questions 36 to 38), corrects section 11 on premultiplied icons, and adds twelve entries to the first compare-mode run (section 15). Nothing blocks work order steps 4 and 5. Its one question for the maintainer, the development region, was answered the same day (section 14).

Clean-room rule (CONTRIBUTING.md, ADR-0018 section 6): this file holds what the A side observed in the outputs of Apple's tools and read in permitted sources. It never looks inside Apple's tools. The B side writes the catalog compiler and its reader from this file, lzfse's source and the PNG and deflate standards, and from nothing else.

## How to read this file

**Every fact carries a source tag and, where it is not a plain reading, the check that confirmed it.** Nothing is written from memory: a guess of what to look at becomes a fact only once an observed file confirms it.

| Tag | Source | Where it is kept |
| --- | --- | --- |
| S1 | The cloud job's result for the public sample `samples/plugins_demo` at commit `4a5632b`: run 49247679675 (ADR-0017, step 1). Xcode 26.6 (17F113), `actool` 26.6 (bundle version 24765). Two catalogs: the **app catalog** (`Assets.car`, 170,456 bytes: a single-size app icon and the colour set `LaunchBackground`) and the **plugin catalog** (`demo-assets/Assets.car`, 19,096 bytes: one image set `DemoImage`, 2x, light and dark) | Private: the PC's store under `9b03a029…`. The input catalogs are in this repository under `samples/plugins_demo` |
| S2 | Xcode's own build of the same sample: oracle run 49249523135, job `plugins_demo` (ADR-0017, step 1) | Private copy of its unsigned IPA |
| R1 | Run 39513689791, a generated app icon | [assets-car-app-icon.md](assets-car-app-icon.md) |
| R2 | Run 40176056812, the same plus a launch colour and a launch image | [assets-car-launch-assets.md](assets-car-launch-assets.md) |
| R3, R4 | The capture run 44903169894 and the proof run 47323376814 | [assets-car-recipe.md](assets-car-recipe.md) |
| R5 | The observation run: oracle workflow run 51082625614 (2026-12-22, commit `8f1243d` of the private test repository's observation branch, Xcode 26.6 (17F113), `actool` 24765). Its job compiled the 22 generated catalogs of section 15 (A to Q, S, X1 to X3) with the cloud job's recipe; `actool` exited 0 for all 22. Inputs regenerated from the same generator are byte-identical to the run's (685 files) | Private: the artifact (outputs and `assetutil` dumps). The generator is in the private test repository |
| R6 | The second observation run: oracle workflow run 51264961054 (2026-12-23, commit `64eaa31` of the private test repository's second observation branch, Xcode 26.6 (17F113), `actool` 24765). Its job compiled the 29 generated catalogs of section 15, "The second run", with R5's recipe. `actool` exited 0 for 28 and 1 for EMPTY-APP; 25 gave an `Assets.car`. Its control C is byte-identical to R5's C. Inputs regenerated from the same generator are byte-identical to the run's (82 files) | Private, as R5's |
| T | The A side's reader of these files: a private tool, written test first at two seams (reading a file; decoding an lzfse rendition with L's tool, built from source). Its tests check it against S1's values recorded here and against every `assetutil` dump of R5 and R6, and it stops on any byte it cannot account for. For draft 3 it also read the files of S2 and R1 to R4, which its tests do not cover | Private, outside every repository |
| L | Apple's open-source lzfse, https://github.com/lzfse/lzfse, BSD-3-Clause | Public |
| A1 | Apple's `actool(1)` and `assetutil(1)` manual pages | Public |
| A2 | Apple's Asset Catalog Format Reference (2018), for `Contents.json` | Public |
| A3 | Apple's patent family on CgBI: US 7,716,166 B2 (published as US 2008/0177769 A1) and its divisional US 8,195,622 B2, "Method and apparatus for simplifying the decoding of data" | https://patents.google.com/patent/US7716166B2/en, https://patents.google.com/patent/US8195622B2/en |
| A4 | The comments of Apple's engineer in the W3C PNG specification's issue 45, "Formalize Apple's CgBI chunk" (2025-11-05). Only Apple's own comments are a source; the other commenters' bit layout is not (section 11) | https://github.com/w3c/PNG-spec/issues/45 |
| P | The PNG specification (W3C), and RFC 1950 and 1951 (zlib, deflate) | Public |
| H1 | Hint source: dine-accord's `docs/` (MIT). Used only to decide what to observe, never cited as the source of a fact (ADR-0018, section 6) | https://github.com/MiloLug/dine-accord/tree/main/docs |

**Marks:**
- **Observed:** read directly from the bytes.
- **Inferred:** follows from observed numbers by arithmetic or comparison, with the check given.
- **Confirmed:** checked by T on every file where it applies: the 22 of R5 and the 2 of S1 ("24 catalogs"), against `assetutil`'s dump where it reports the field. T read R6's 25 files too, without a stop, and every rule this file states for "the 24 catalogs" holds in them as well. The two exceptions, TLV 1006 and the row length of `GA8 `, are described in section 10. Draft 3 speaks of "the 35 files": every distinct `Assets.car` of S1, S2 and R1 to R6. T reads 34 of them. The other is R4's rich catalog, which holds vector layouts that T does not know, so only its container was checked.
- **Open:** not known; section 14 says what answers it.

No observed file and no excerpt of one is in this repository. Only facts about them are, as text.

Offsets count from 0. Each structure says its byte order. "LE" is little-endian, "BE" big-endian.

## 1. What the compiler reads (milestone 1)

The closed list of ADR-0018, section 1. Anything not on it makes the whole catalog out of scope.

**The catalog folder:** `<name>.xcassets`. Its `Contents.json`, when it has one, holds only `info` [S1 input]. The folder itself may lack a `Contents.json` (decision 2 of 2026-12-23, section 14: Flutter's template has none).

**`info`,** in the catalog folder's `Contents.json` and in every set's, is exactly `author` `xcode` and `version` 1. That is the only `info` that `actool` compiled in S1, R1, R2, R4, R5 and R6. Any other `info`, and a `Contents.json` without one, is out of scope until observed (below).

**Set types:** `<name>.appiconset`, `<name>.imageset` and `<name>.colorset`, directly in the catalog folder. Other folders are out of scope until an observation covers them: group folders, namespaces, any other suffix. Each set folder has a `Contents.json`. Two sets with one name (a colour set and an image set, for example) were not observed, so they are out of scope.

**Files and folders** (decision 2 of 2026-12-23):
- A file named `README.md` inside a set folder is ignored.
- **Out of scope until observed:** any other file that no `Contents.json` names (the `Contents.json` files themselves aside), a `README.md` outside a set folder and a `.DS_Store` among them, and any other folder without a `Contents.json`. The reason names the file or folder.

**`Contents.json` keys, as seen so far** (any other key or value is out of scope):

| Set | Keys and values seen | Source |
| --- | --- | --- |
| App icon, single size | `images`: one entry with `filename`, `idiom` `universal`, `platform` `ios`, `size` `1024x1024`; `info` | S1 input, R1 |
| App icon, per size | `images`: the 19 entries of Flutter's template (Flutter 3.47.5), each with `filename`, `idiom` (`iphone` 9 times, `ipad` 9 times, `ios-marketing` once), `scale` (`1x`, `2x`, `3x`) and `size` (`20x20`, `29x29`, `40x40`, `60x60`, `76x76`, `83.5x83.5`, `1024x1024`), over 15 distinct files; `info`. `actool` compiled it with one notice: that the 76 × 76 1x icon applies only to iPad apps for iOS before 10.0. **In milestone 1, as its second step, and only this list:** the same 19 entries, sizes, idioms and scales, with any file names. Any other per-size list is out of scope | R5 input M |
| Image set | `images`: entries with `filename`, `idiom` `universal`, `scale` `1x`, `2x` or `3x`; `info` | S1 input (2x), R2 (1x, 2x, 3x) |
| Colour set | `colors`: one entry with `idiom` `universal` and `color`, holding `color-space` `srgb` and `components` (`red`, `green`, `blue`, `alpha`) as decimal strings of one form, a digit, a point and three digits, such as `"0.200"`; `info` | S1 input, R2, R5 |

The `appearances` key (seen in the S1 plugin catalog's input) is milestone 2.

**Until observed** (the maintainer's limits for work order steps 4 and 5, 2026-12-23). A catalog past one of these is out of scope. The reason names the limit, and the set or file that is past it. The deployment target, the devices, the development region and the number of blocks belong to no single set or file, so there the reason gives the value.

| Limit | What was observed |
| --- | --- |
| The minimum deployment target is 15.0 | 15.0 in all 35 files. What else in a file changes with another target is open (section 4) |
| The target devices are `iphone` and `ipad`, or `iphone` alone. An iPad-only app is out | Both, and `iphone` alone (L). Never `ipad` alone |
| The development region is `en`, or none is given | `en` in every command that names one, and none given in the icon samples of R1 to R4 (section 14, questions 36 and 37) |
| The only app icon set of a catalog is `AppIcon`. One with another name is out, and so is a second one | No other name, and never two in one catalog |
| Every `Contents.json` has an `info` of author `xcode` and version 1 | No other `info`, and no `Contents.json` without one |
| A colour's alpha is 1 | 1 in all 608 colours, and every component is from 0 to 1 (section 10) |
| Set names and PNG file names are ASCII, up to 127 bytes | All are ASCII. The longest set name has 16 bytes and the longest file name 25 (section 10) |
| A PNG of colour type 2, 3 or 6 has at least one pixel that is not grey (the rule is with the PNG files, below) | No colour PNG with only grey pixels |
| A file has at most 255 blocks | 18 to 85 blocks, and 3,025 in Q (section 3) |

One rule of the writer also holds until observed: when one name starts another, the shorter one comes first in `FACETKEYS`. No file holds such a pair (section 3).

**Never observed, so not on the closed list.** No input of S1, S2 or R1 to R6 had one of these. Each is out of scope until observed. The number is that of its catalog in section 15:
- a file named `.png` that is a JPEG (27);
- a colour component in any other form than `"0.200"`: `"0xFF"`, `"255"`, `"0.2"` or `"1"`, for example (28);
- two entries of one image set at the same scale (29);
- two entries of one image set that name the same file (30). In Flutter's per-size icon set 19 entries name 15 files, and that list stays as section 9 says;
- a `filename` that differs from the file's own name only in upper and lower case (31). Names are compared letter for letter, so that a disk that ignores case gives the same answer as one that does not;
- a file whose name ends in `.PNG` (32);
- an app icon set in a catalog that is not compiled as the app's (33);
- a single-size icon whose PNG is not 1,024 × 1,024 pixels (34).

**Out of scope for good** (decision 1 before the first compare-mode run, section 14). These wait for no observation, and no catalog is made for them:
- a set's `Contents.json` whose `images` or `colors` list is missing or empty. A list whose entries name no file is another case (section 2);
- a `Contents.json` in which one object holds the same key twice;
- a `Contents.json` that starts with a byte order mark;
- a `filename`, or a symbolic link, that leads outside the set folder.

**When the compiler stops the user** (decision 2 before the first compare-mode run, section 14): only where `actool` was observed to stop. That is one case so far, an app catalog without an app icon set of the name asked for (EMPTY-APP, section 2). Any other input that the compiler cannot take is out of scope, and goes the way of every out-of-scope catalog (ADR-0018, section 1). Three of them are also reported as **probable mistakes**, because the user most likely did not mean them. The report names the file:
- a `Contents.json` that is not valid JSON (25);
- a named file that is not there (24);
- a damaged PNG (26).

Whether `actool` stops at any of the three was not observed.

**PNG files** (ADR-0018, section 1, as amended on 2026-12-22 and 2026-12-23):
- **8 bits per channel:** any colour type, interlaced or not, with no colour chunk, or only an `sRGB` chunk. Not opaque grey, though, and not a colour PNG with only grey pixels (both below).
- **Nine more cases,** each exactly as it was observed. In each one, `actool`'s whole `Assets.car` is byte-identical to that of the plain control. None is interlaced and none has a `tRNS`. "Chunks" are those beside `IHDR`, `IDAT`, `IEND` and the passed-over ones below.

| Case | Colour type and bits | Chunks | Observed as |
| --- | --- | --- | --- |
| (a) | RGB, 8 | `gAMA` 45,455 | X3 = C |
| (b) | RGB, 16, every sample an exact copy of an 8-bit value: its two bytes are equal (v × 257). The compiler reads the high byte | none | X1 = C |
| (c) | RGB, 8 | `sRGB` with intent 0, and `gAMA` 45,455 | SG = C |
| (d) | RGB, 8 | `sRGB` with intent 0, `gAMA` 45,455, and `cHRM` with the sRGB values: 31,270, 32,900, 64,000, 33,000, 30,000, 60,000, 15,000, 6,000 | SGC = C |
| (e) | RGB, 8 | `gAMA` 45,455 and the same `cHRM`, without `sRGB` | GC = C |
| (f) | palette, 1, 2 or 4 | `PLTE` | P1 = P2 = P4 = P8 |
| (g) | grey, 1; or 2 and 4 with only black and white samples (0 and 3; 0 and 15) | none | G1 = G2 = G4 = G8 |
| (h) | RGB, 8 | `sBIT` holding 8, 8, 8 or 5, 6, 5 | SBIT8 = SBIT565 = C |
| (i) | RGB, 8 | `eXIf` holding exactly one entry, orientation 1: the 26 bytes `4D 4D 00 2A 00 00 00 08 00 01 01 12 00 03 00 00 00 01 00 01 00 00 00 00 00 00` | EXIF1 = C |

  The limits of what was seen: the palette of (f) had two colours, and the grey of (g) was only black and white.
  - **A 2 or 4-bit palette with more than two colours is in scope** (answer 5 of 2026-12-23, section 14). At 8 bits, palettes of up to 90 colours were observed: all 18 lzfse renditions that come from the palette icons of Flutter's template decode to exactly their palettes' colours (R3). And with two colours the bit depth changed nothing: P1, P2, P4 and P8 give one file. Compare mode still checks it (section 15, catalog 18).
  - **A 2 or 4-bit grey image with any level between black and white is out of scope** until observed (decision 4 of 2026-12-23).
- **Everything else goes to the cloud job:**
  - `gAMA`, `cHRM`, `sBIT` or `eXIf` with another value, with another colour type, or in any combination not in the table;
  - a 16-bit PNG of another colour type, or with any sample whose two bytes differ;
  - any ICC profile;
  - any of the nine cases in an interlaced file, or with a `tRNS`.

  Two inputs of this list were observed, and both change the output: an ICC profile (X2) and an `eXIf` with a rotation (EXIF6). The others were not observed.
- **Also to the cloud job, by decision, until observed:**
  - **opaque grey** (decision 1 of 2026-12-23): a grey image, with or without an alpha channel or a `tRNS`, whose pixels are all solid. The writer refuses it, because no lzfse payload of one was observed (section 10). Every image of case (g) is one, so case (g) is refused too for now;
  - a 2 or 4-bit grey image with a level between black and white (decision 4);
  - **a colour PNG with only grey pixels** (answer 4 of 2026-12-23): colour type 2, 3 or 6, at any bit depth and in any case of the table above, with red = green = blue in every pixel. The reason names the file.
    - The rule looks at the values that the file stores: in a palette image the colour that each pixel's index names, in case (b) the high bytes.
    - Transparency does not matter, so clear pixels count too. An RGBA image whose pixels are all 0, 0, 0, 0 is out, for example. So is a black logo on a clear ground, unless a clear pixel holds another colour.
    - One pixel with unequal values puts the image in scope.

**Corrected in draft 2:** draft 1 said that `gAMA` with `cHRM` beside it had not been observed. It had. The 1,024 px icon of Flutter's template (flutter_template_images 5.0.0) is an 8-bit RGB PNG with exactly the two chunks of case (e), and R3 and R4 compiled it. Its rendition decodes to exactly the source's pixels. GC now shows the same with a control. The template's other 14 icons are 8-bit palette PNGs without a colour chunk, so all 15 icon files are in scope.

**PNG chunks and sizes.** These are the maintainer's decisions of 2026-12-22, merged with the PNG code (#80), with the cases that 2026-12-23 added. They are choices, not observations.
- **Read:** `IHDR`, `PLTE` (in a palette image), `tRNS`, `sRGB`, `gAMA`, `IDAT` and `IEND`. Since 2026-12-23 also `cHRM`, `sBIT` and `eXIf`, only in the cases above.
- **Passed over, whatever they hold:** `pHYs`, `tEXt`, `zTXt`, `iTXt`, `tIME`, `bKGD`, `hIST` and `sPLT`.
- **Any other chunk** puts the PNG out of scope, and the reason names it.
- **Also out of scope:**
  - a `PLTE` in an RGB or RGBA image;
  - bytes after `IEND`;
  - more than 64,000,000 pixels (width × height).

**What R5 and R6 showed about inputs at the edge of that list** (each against C, one opaque 48 × 48 RGB PNG at 1x, unless the row says otherwise):

| Input | Result | Status |
| --- | --- | --- |
| S: C with an `sRGB` chunk | The whole `Assets.car` is byte-identical to C's | Confirmed: `actool` ignores it, so it stays in scope |
| O: C with an empty 2x and 3x slot | Byte-identical to C's | Confirmed: empty slots add nothing |
| X3: C with `gAMA` 45,455 (1/2.2) and no `sRGB` | Byte-identical to C's | Confirmed for that one gamma value only. Case (a) |
| X1: C at 16 bits per channel, each sample the 8-bit value × 257 | Byte-identical to C's | Confirmed for samples that are exact 8-bit expansions only. Case (b). How other 16-bit values become 8-bit is not shown |
| X2: C with an ICC profile with Display P3 primaries | Two renditions: an 8-bit sRGB one, and a 16-bit one (`ARGB-16`, colour space extended sRGB) keyed `DisplayGamut` 1 (P3) | Confirmed: the profile is not ignored, so ICC profiles stay out of scope |
| H: C as an 8-bit grey PNG | One rendition with the pixel format `GA8 ` (`assetutil`: Gray, colour space gray gamma 22) | Confirmed |
| I: C as a palette PNG | One ARGB rendition, like C's | Confirmed |
| SG, SGC, GC: C with `gAMA` 45,455 beside `sRGB`, beside `sRGB` and `cHRM`, and beside `cHRM` | All three byte-identical to C's | Confirmed for those values. Cases (c), (d), (e) |
| P1, P2, P4: a two-colour palette image with 1, 2 and 4-bit indices, against P8, the same pixels with 8-bit indices | All three byte-identical to P8's | Confirmed. Case (f) |
| G1, G2, G4: a black and white image as 1, 2 and 4-bit grey, against G8, the same pixels at 8 bits | All three byte-identical to G8's | Confirmed for black and white. Case (g) |
| SBIT8, SBIT565: C with `sBIT` 8, 8, 8 and 5, 6, 5 | Both byte-identical to C's | Confirmed. Case (h) |
| EXIF1: C with `eXIf` orientation 1 | Byte-identical to C's | Confirmed. Case (i) |
| EXIF6: C with `eXIf` orientation 6 (a quarter turn) | One byte differs from C's: TLV 1006 holds 6 instead of 1 (section 10). The size and the payload are C's, so the pixels are stored as the file has them, not turned. The image can show it: any turn or flip changes at least 2,256 of its 2,304 pixels | Confirmed. Out of scope |

**Transparency** (R6; each a 48 × 48 image, confirmed against `assetutil`). The pixel formats are those of section 10:

| Input | Pixel format | Opaque |
| --- | --- | --- |
| T1: grey with alpha, with clear, partly clear and solid pixels | `GA8 ` | no |
| T2: grey with alpha, every pixel solid | `GA8 ` | yes |
| T3: grey with a `tRNS` level that some pixels have | `GA8 ` | no |
| T4: grey with a `tRNS` level that no pixel has | `GA8 ` | yes |
| T5: C's colours as RGBA, every pixel solid | ARGB, and the whole file is C's | yes |
| T6: RGB with a `tRNS` colour that some pixels have | ARGB | no |
| T7: C with a `tRNS` colour that no pixel has | ARGB, and the whole file is C's | yes |
| T8: a palette with `tRNS`: clear, partly clear and solid entries | ARGB | no |

So the pixels decide whether a rendition is opaque. That the file has an alpha channel or a `tRNS` does not matter. Grey that is all solid, as T2's and T4's, goes to the cloud job (decision 1).

**A colour PNG whose pixels are all grey** (colour type 2, 3 or 6 with red, green and blue equal everywhere) was not observed: none of the 58 distinct PNG inputs of S1, R1, R2, R5 and R6 is one, and none of the template's 15 icons. So whether `actool` stores it as `ARGB` or as `GA8 ` is **open**, and such a PNG is out of scope until observed (above). The template's launch image has colour type 4, so that rule does not concern it.

**Settings:** the platform (`iphoneos`), the minimum deployment target, the target devices (`iphone`, `ipad`), the app icon name and the development region: the values of the cloud job's recipe [R3]. Observed: the target 15.0; both devices, or `iphone` alone (L); the app icon name `AppIcon`; the development region `en`, or none given (section 14, questions 36 and 37). Any other value of these four is past a limit of "Until observed", above.

## 2. What the compiler writes

| File | In S1 | Notes |
| --- | --- | --- |
| `Assets.car` | 170,456 bytes | Sections 3 to 10 |
| `AppIcon60x60@2x.png` | 35,530 bytes, 120 × 120 | `actool` writes CgBI (section 11). winCode writes a plain PNG in milestone 1 (section 13) |
| `AppIcon76x76@2x~ipad.png` | 57,321 bytes, 152 × 152 | The same |
| `partial-Info.plist` | 713 bytes, an XML property list | `CFBundleIcons` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`], `CFBundleIconName` `AppIcon`; `CFBundleIcons~ipad` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`, `AppIcon76x76`], `CFBundleIconName` `AppIcon`. No other key. The same 713 bytes as R1's |

The image set and the colour set produce no loose file and no key in the partial `Info.plist` [R2].

**With `--target-device iphone` alone** (R5, L against K; confirmed):
- `Assets.car` holds only the phone renditions: one Icon Image and one MultiSized Image. L's Icon Image is byte-identical to K's phone one.
- Both loose PNGs are still written, the `~ipad` one included, and both are byte-identical to K's.
- In the partial `Info.plist`, `CFBundleIcons~ipad` keeps both `CFBundleIconFiles` and loses `CFBundleIconName`. `CFBundleIcons` is unchanged.

**When a catalog holds no image** (R6; confirmed). No `Assets.car` and no loose PNG is written, and the partial `Info.plist` is an empty dictionary:

| Catalog | `actool` |
| --- | --- |
| EMPTY: no set, and no app icon name asked for | exits 0, without a message |
| NOIMG: one image set, whose three slots name no file | exits 0, without a message |
| NOIMG-APP: an app icon set and an image set, no slot naming a file, compiled as the app's | exits 0, without a message |
| EMPTY-APP: no set, compiled as the app's | exits 1. The error says, in this file's words, that no catalog it was given holds an app icon set, a stickers icon set or an icon stack with the name asked for (`AppIcon`) |

So `actool` checks that the set of the app icon's name exists, not that it holds an image.

**What winCode does** (decision 3 of 2026-12-23, section 14):
- **Nothing to store** (no image and no colour): no `Assets.car`, no loose PNG and an empty partial `Info.plist`, as `actool` does in EMPTY, NOIMG and NOIMG-APP. A colour is something to store: a catalog of colour sets alone gets an `Assets.car` (A).
- **An app catalog with no app icon set** of the name asked for: an error, whose message names that name. Observed with EMPTY-APP only. It is the one input at which `actool` was seen to stop, so it is the one at which the compiler stops the user (section 1).
- **An app icon set that names no file:** a warning that the app will have no icon, whether or not the catalog is in scope.
- **Not observed:** a set that names no file beside sets that have something to store (an empty app icon set beside a launch colour, for example). Until it is, such a catalog is out of scope, by the closed list's rule, and the reason names the set.

**The loose PNGs' pixels** (R5; confirmed by decoding them against the generated sources):
- **Single-size set (K, K2, N):** they match no source file, so `actool` downscales the 1,024 px image, as section 11 expected.
- **Per-size set (M):** `AppIcon60x60@2x.png` is exactly the pixels of `Icon-App-60x60@2x.png`, not of the other 120 px file, `Icon-App-40x40@3x.png`. `AppIcon76x76@2x~ipad.png` is exactly `Icon-App-76x76@2x.png`. The given files are used as they are, re-encoded.

## 3. The container (BOM)

Observed in both S1 files. Every integer of the container is **BE**.

**The file header** (32 bytes, then zero bytes up to offset 512):

| Offset | Size | App / plugin | Meaning, and the check |
| --- | --- | --- | --- |
| 0 | 8 | `BOMStore` | Observed |
| 8 | 4 | 1 / 1 | Open |
| 12 | 4 | 29 / 22 | Inferred: the number of non-empty entries of the block table (counted: 29 and 22) |
| 16 | 4 | 168,384 / 17,024 | Inferred: the offset of the block table (it parses there) |
| 20 | 4 | 2,072 / 2,072 | Inferred: the length of the block table's region. Offset plus length is the file's size in both |
| 24 | 4 | 168,256 / 16,896 | Inferred: the offset of the variables |
| 28 | 4 | 117 / 117 | Inferred: the length of the variables, used exactly by their 7 entries |

**The block table:** a u32 count, then that many pairs (u32 offset, u32 length), then 20 zero bytes. So its region (header offset 20) is 4 + 8 × count + 20 bytes long. Confirmed in the 35 files, for both counts seen:

| Files | Blocks | Count | Region |
| --- | ---: | ---: | ---: |
| 34 | 18 to 85 | 256 | 2,072 |
| Q | 3,025 | 3,032 | 24,280 |

- **The pairs:** pair 0 is (0, 0). The blocks are pairs 1 to n, with no gap in the numbering, and every pair after them is (0, 0). Neither the table nor the variables appear as a pair.
- **The count** is the number of blocks plus one, for pair 0, rounded up to a multiple of 8, and at least 256. Inferred: Q is the only file with more than 255 blocks (3,026 rounded up is 3,032). If the table grows from 256 by a fixed step, 8 is the only step that fits, beside 347 and its multiples. By this rule 300 blocks give 304 pairs and a region of 2,456 bytes.
- **The last 20 bytes** are zero in all 35 files, and their number does not grow with the table. Their meaning is open. A writer writes 20 zero bytes.

**Where things lie** (confirmed in the 35 files):
- The first block starts at 512. Each next block, then the variables, then the block table start at the next multiple of 16 after the end of what comes before. In 11 of the files the last block ends off such a multiple.
- Every byte skipped so is zero, and the block table ends the file.
- The blocks lie in the order of their numbers (34 files; not checked in R4's rich catalog).

**How many blocks a file has** (confirmed in the 34 files that T reads): 11 + 2 × appearances + 3 × names + 2 × renditions, plus the extra nodes of a tree that has more than one.
- The 11 are `CARHEADER`, `KEYFORMAT`, `EXTENDED_METADATA`, and a header and one node for each of the four trees. An atlas counts as a rendition, not as a name.
- With one appearance, a colour set takes 5 blocks, an image set at three scales 9, and a single-size icon set for both devices 11.
- So 255 blocks hold 48 colour sets and nothing else, or a single-size icon set and 25 image sets at three scales. No tree needs a second node there: a `BITMAPKEYS` leaf has room for 126 entries, the others for more (inferred from the node sizes).

**The variables:** a u32 count (7), then per variable a u32 block number, a u8 name length and the name in ASCII, with no NUL. Both files have the same seven, in this order:

| Name | Block (app / plugin) | Kind | Section |
| --- | --- | --- | --- |
| `CARHEADER` | 1 / 1 | plain, 436 bytes | 4 |
| `RENDITIONS` | 2 / 2 | tree | 9 |
| `FACETKEYS` | 4 / 4 | tree | 7 |
| `APPEARANCEKEYS` | 6 / 6 | tree | 6 |
| `KEYFORMAT` | 14 / 14 | plain, 48 / 44 bytes | 5 |
| `EXTENDED_METADATA` | 25 / 19 | plain, 1,028 bytes | 4 |
| `BITMAPKEYS` | 26 / 20 | tree | 8 |

The app catalog has no dark variant and still has `APPEARANCEKEYS`, with one entry.

**A tree** is a 29-byte block:

| Offset | Size | Value | Meaning, and the check |
| --- | --- | --- | --- |
| 0 | 4 | `tree` | Observed |
| 4 | 4 | 1 | Confirmed constant: 1 in every tree of the 24 catalogs. Meaning open |
| 8 | 4 | a block number | Observed: the tree's root node |
| 12 | 4 | 4,096, or 1,024 for `BITMAPKEYS` | Inferred: the node size (section 3, node) |
| 16 | 4 | the number of entries | At least 1 in every tree of the 34 files: a tree without entries was never observed, so its form is open. winCode never writes one, because a catalog with nothing to store gets no `Assets.car` (section 2). Checked against `assetutil`: `RENDITIONS` 5 and 2 (its entries after the header), `FACETKEYS` 2 and 1 (the asset names), `APPEARANCEKEYS` 1 and 2 (its `Appearances`) |
| 20 | 1 | 1 for `BITMAPKEYS`, else 0 | Inferred: 1 when an entry's key is a number held in the node itself (section 8) |
| 21 | 4 | the key length, or `FFFFFFFF` | Inferred: the length of every key when all keys have one length (`RENDITIONS` 18 and 16; `APPEARANCEKEYS` 15, the length of `UIAppearanceAny`; `FACETKEYS` of the plugin file 9, `DemoImage`). `FFFFFFFF` where lengths differ (`AppIcon` 7 and `LaunchBackground` 16; `UIAppearanceAny` 15 and `UIAppearanceDark` 16). 0 for `BITMAPKEYS` |
| 25 | 4 | 0 | Confirmed constant: 0 in every tree of the 24 catalogs. Meaning open |

**A node** is a block of its own. All its integers are BE.
- **The head:** a u16 kind (1 a leaf, 0 a branch), a u16 entry count, a u32 forward and a u32 backward link, then the entries.
- **A leaf's entries:** per entry, a u32 value block and a u32 key block. In `BITMAPKEYS` the key u32 is the number itself, not a block (section 8). Then 4 zero bytes.
- **A branch's entries:** per entry, a u32 child node and a u32 separator, then one more u32, the last child.
  - A separator is the very key (the same block, or in `BITMAPKEYS` the same number) of the last entry of the subtree on its left.
  - All subtrees under a branch have the same depth.
  - Confirmed on Q's two-level `RENDITIONS`, `FACETKEYS` and `BITMAPKEYS`, whose 600 entries agree with `assetutil`.
- **Links:** a leaf's forward and backward links are the next and the previous leaf, and 0 at the ends. A branch has 0 and 0. A single leaf therefore has 0 and 0, as in S1. Confirmed on every tree of the 24 catalogs.
- **Keys of one length:** the node (leaf or branch) holds its keys a second time, in entry order, starting 4 bytes after its entries. The node block's length is then the node size plus the count times the key length (S1: 4,186 = 4,096 + 5 × 18, 4,111 = 4,096 + 15, 4,105 = 4,096 + 9, 4,128 = 4,096 + 2 × 16). Otherwise it is exactly the node size. This rule was hinted by H1 (two lines seen while checking its provenance statement), and it is confirmed on every node of the 24 catalogs. The rest of a node is zero.
- **How full a leaf gets:** in Q, the two `RENDITIONS` leaves hold 298 and 302 entries (16-byte keys), and the two `FACETKEYS` leaves 256 and 344. Eight leaves, under one branch with 7 separators, hold Q's 600 `BITMAPKEYS` entries: 75, 86, 83, 83, 66, 65, 70 and 72. When `actool` splits a node is open. A milestone 1 app catalog has at most 30 renditions (M), far below one leaf.
- **Entry order (corrected):** every tree's entries ascend by the key **as stored**, bytes compared as bytes and inline numbers as numbers. Confirmed in all 24 catalogs. Draft 0 inferred that `RENDITIONS` keys follow their attribute values. Q disproves that: the keys are little-endian u16, and byte order differs from numeric order as soon as an identifier passes 255 (0x0140 before 0x00FF, for example).
- **Names of different lengths:** the bytes decide, not the length. `AppIcon` and `ColourA` come before the shorter `Image` (N), and `LaunchBackground` before the shorter `LaunchImage` (R2). Confirmed in the 34 files. **Open:** the order when one name starts another, `Badge` and `BadgeLarge` for example. No file holds such a pair. The compiler puts the shorter one first (section 1, "Until observed").

**Block numbering varies between compiles.** The plugin catalog of S1 (the job) and of S2 (Xcode) have the same size and differ in 16 bytes, and all 16 are about `APPEARANCEKEYS`:
- The `UIAppearanceDark` name and its value got the lower block numbers in S2, the `UIAppearanceAny` ones in S1.
- So in the node the two entries' block numbers differ, two name blocks and two value blocks hold each other's bytes, and the block table's two length fields (15 and 16) are swapped.
- The node's entries keep the same order (Any, then Dark) with the same keys and values.

No `assetutil` dump of S2's file was made. Inferred: `actool` itself writes both numberings, so readers find blocks through the table, and the compiler may number blocks in any fixed order. Compare mode confirms it (section 14, question 13).

**Every block is used exactly once:** by a variable, a tree node, or an entry's key or value. A separator refers back to its leaf's key block and is not a second use. Confirmed: no block of the 24 catalogs is unused, and none is used twice.

## 4. `CARHEADER` and `EXTENDED_METADATA`

**`CARHEADER`** (436 bytes, **LE**), observed in both files:

| Offset | Size | Value | Meaning, and the check |
| --- | --- | --- | --- |
| 0 | 4 | `RATC` | Observed |
| 4 | 4 | 975 | `assetutil`'s `CoreUIVersion` |
| 8 | 4 | 17 | `assetutil`'s `StorageVersion` |
| 12 | 4 | 0 | Confirmed constant in the 24 catalogs. Meaning open |
| 16 | 4 | 5 / 2 | Confirmed: the number of `RENDITIONS` entries, in the 24 catalogs |
| 20 | 128 | `@(#)PROGRAM:CoreUI  PROJECT:CoreUI-975`, NUL-padded | `assetutil`'s `MainVersion`. Zero from the string's end to 148 |
| 148 | 256 | `Xcode 26.6 (17F113) via AssetCatalogSimulatorAgent`, NUL-padded | `assetutil`'s `AssetStorageVersion`. Zero from its end to 424 |
| 404 | 20 | zero | Confirmed constant in the 24 catalogs |
| 424 | 4 | 2 | Confirmed constant. Meaning open (`assetutil`'s `SchemaVersion` is 2) |
| 428 | 4 | 1 | Confirmed constant. Meaning open |
| 432 | 4 | 2 | Confirmed constant. Meaning open |

The numbers at 4 and 8, the strings at 20 and 148 and `EXTENDED_METADATA`'s fields are the same in the 34 files that T reads. All come from one Xcode build, 26.6 (17F113), on two versions of macOS (26.6.2 in R1 and R2, 26.7.2 in R3 and R4). **Open:** which of them change with another Xcode. No file of another one was observed. The format-watch run answers it (ADR-0018, section 5).

`Timestamp`, which `assetutil` prints, is not in the bytes: files with the same SHA-256 showed different values [R3].

**`EXTENDED_METADATA`** (1,028 bytes): `META`, then four fields of 256 bytes, each a NUL-padded ASCII string (zero after each string, checked):

| Offset | Value | Meaning |
| --- | --- | --- |
| 4 | empty | Confirmed empty in the 24 catalogs. Meaning open |
| 260 | `15.0` | `assetutil`'s `PlatformVersion` (the `--minimum-deployment-target`). The only target observed |
| 516 | `ios` | `assetutil`'s `Platform` |
| 772 | `@(#)PROGRAM:CoreThemeDefinition  PROJECT:CoreThemeDefinition-653.4  [IIO-2784.5.4]` | `assetutil`'s `Authoring Tool` |

**What winCode writes there** (ADR-0018, section 2):
- The numbers at 4 and 8 are those of the Xcode build the compiler was proven against.
- The strings at `CARHEADER` 20 and 148 and at `EXTENDED_METADATA` 772 name winCode and its version.
- **Open:** whether a reader checks those strings. Compare mode answers it.

## 5. `KEYFORMAT`

**LE.** `tmfk`, a u32 0, a u32 count, then that many u32 attribute numbers.
- **App catalog:** 9 numbers, 7, 13, 12, 15, 16, 9, 17, 1, 2 (48 bytes).
- **Plugin catalog:** 8 numbers, the same list without the 9 (44 bytes).

`assetutil`'s `Key Format` lists 9 and 8 names in the same order, which gives each number its name:

| Number | `assetutil` name | Values seen (section 9) |
| ---: | --- | --- |
| 7 | appearance | 0 any, 1 dark |
| 13 | localization | 0 |
| 12 | scale | 1 (1x), 2 (2x), 3 (3x) |
| 15 | idiom | 0 `universal`, 1 phone, 2 pad, 6 marketing |
| 16 | subtype | 0, and 1792 in the per-size icon set (section 9) |
| 24 | displaygamut | 0, and 1 (P3) for the 16-bit variant of an image with a P3 profile (X2) |
| 9 | dimension2 | 0, and the icon's `Icon Index`: 1 to 8 (section 9) |
| 8 | dimension1 | 0, and 1 for the second page of an atlas of one scale and idiom |
| 17 | identifier | the `NameIdentifier`; 0 for an atlas |
| 1 | element | 85; 9 for an atlas |
| 2 | part | 181 image, 217 colour, 218 size list, 220 icon (section 9) |

**Which attributes a catalog has** (R5, confirmed; the number for each name is the same in all 24 catalogs). The order is always: appearance, localization, scale, idiom, subtype, then the optional ones, then identifier, element, part.
- **The optional ones:**
  - displaygamut, when a rendition has a P3 variant (X2);
  - dimension2, when the catalog has an app icon (K, K2, L, M, N, P);
  - dimension1 after it, when the catalog has packed atlases (M).

  No catalog had displaygamut and dimension2 together, so their order relative to each other is not shown.
- **None of them:** colour sets and image sets alone (A, B, C to J, O, Q, S, X1, X3) have only the eight base attributes.

## 6. `APPEARANCEKEYS`

A tree. Each key is an appearance's name in ASCII, with no NUL: `UIAppearanceAny`, `UIAppearanceDark`. Each value is a 2-byte LE u16, the appearance's number (0 and 1, as `assetutil`'s `Appearances` shows). In milestone 1 there is one entry, `UIAppearanceAny` = 0.

## 7. `FACETKEYS`

A tree with one entry per asset name.
- **The key:** the name in ASCII, with no NUL. It is the set's folder name without its suffix [R2]: `AppIcon`, `LaunchBackground`, `DemoImage`.
- **The value:** 18 bytes of LE u16: 0, 0, then 3, then three pairs (attribute number, value):

| Name | Pairs |
| --- | --- |
| `AppIcon` | (1, 85), (2, 220), (17, 6849) |
| `LaunchBackground` | (1, 85), (2, 217), (17, 995) |
| `DemoImage` | (1, 85), (2, 181), (17, 24344) |

So each name names its element, its part and its identifier. Confirmed: every `FACETKEYS` value of the 24 catalogs is two zeros, then exactly these three pairs. The atlases of section 10 have no facet. **Open:** the two leading zeros.

**`NameIdentifier`** (R5, 606 names over the 24 catalogs):
- **One number per name:** the same name has the same value in every catalog. Confirmed in 24 catalogs; R1 to R3 agree. `AppIcon` is 6849 and `Image` 36218 throughout.
- **16-bit:** values up to 65,531.
- **Not unique:** the 606 names give 604 distinct values. `ColourA` (catalogs A, B, N, P) and `c354` (Q) share 5976, and `ColourB` and `c355` share 41913. No catalog holds both names of a pair, in R5 or in any other of the 34 files. So what `actool` does when two names of one catalog get the same number is **open**.
- **Linear in the characters, for four-letter names:** for the 600 names `c000` to `c599`, the value is the same constant plus 35,937 × (the characters as a base-33 number), mod 65,536. That makes one constant fit all 600 (inferred, checked on all 600).
- **Not linear across lengths:** the three seven-character names need two different constants, and no starting value fits all lengths.
- **Open:** how the number is really derived. Whether a reader needs that value, or only a number unique within the file, is the real question, and compare mode answers it (section 14, question 4).

**What winCode writes** (the maintainer's decision of 2026-12-22, ADR-0018, section 2): its own `NameIdentifier`, not `actool`'s.
- **16 bits.**
- **Not 0:** 0 is the identifier of `actool`'s atlases, and no name had it.
- **Unique within the file.**
- **Deterministic:** it depends only on the catalog's names, so the same catalog gets the same values in every compile, on every platform.
- **Used everywhere the identifier appears:** the same value in the name's `FACETKEYS` value, in its renditions' keys and as its `BITMAPKEYS` key.

The function is the compiler's own and is written down with it. That two names of one catalog never share a value is part of the rule, unlike in `actool`'s output (where no catalog was seen to hold both names of a pair). **Open:** whether Apple's readers accept identifiers that are not `actool`'s. Compare mode's run on step A answers it (ADR-0018, section 3).

## 8. `BITMAPKEYS`

A tree with the flag 1 at offset 20 and node size 1,024. Each entry's second u32 is a `NameIdentifier` itself (995, 6849, 24344). Each value is a list of LE i32: 1, 0, 4 + 4n, n, then n numbers, where n is the `KEYFORMAT` count (52 and 48 bytes):

| Identifier | The n numbers (in `KEYFORMAT` order) |
| --- | --- |
| 995 `LaunchBackground` | −1, 1, 2, 1, 1, 1, −1, −1, −1 |
| 6849 `AppIcon` | −1, 1, 2, 6, 1, 3, −1, −1, −1 |
| 24344 `DemoImage` | −1, 1, 4, 1, 1, −1, −1, −1 |

**Confirmed for values below 32:** each number is a bit mask of the values that the name's renditions use for that attribute (bit v set for value v), and −1 for appearance, identifier, element and part. The check covers all 26 numbers above:
- `AppIcon` uses idioms 1 and 2, so the mask is 6; scale 1 gives 2; dimension2 0 and 1 give 3.
- `LaunchBackground` uses idiom 0 (mask 1) and dimension2 0 (mask 1).
- `DemoImage` uses scale 2, so the mask is 4.

R5 extends the check to 629 entries in the 24 catalogs, and 628 follow the rule.
- **The exception:** M's `AppIcon`, whose renditions use subtype 0 and 1792. Its subtype number is 65,537, bits 0 and 16, where bit 1792 cannot exist. How a value of 32 or more maps to a bit is open.
- **There is exactly one entry per facet identifier.** Atlases have none.

**Open:** why appearance is −1 even where Any and Dark both occur.

## 9. `RENDITIONS`

A tree with one entry per rendition. Its key is n LE u16, the attribute values in `KEYFORMAT` order (18 and 16 bytes). Its value is the rendition (section 10).

**The S1 keys** (attributes in `KEYFORMAT` order), in their order in the node:

| Catalog | appearance | localization | scale | idiom | subtype | dimension2 | identifier | element | part | `assetutil` entry |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| app | 0 | 0 | 1 | 0 | 0 | 0 | 995 | 85 | 217 | Color `LaunchBackground` |
| app | 0 | 0 | 1 | 1 | 0 | 0 | 6849 | 85 | 218 | MultiSized Image, phone |
| app | 0 | 0 | 1 | 1 | 0 | 1 | 6849 | 85 | 220 | Icon Image, phone, 1,024 px |
| app | 0 | 0 | 1 | 2 | 0 | 0 | 6849 | 85 | 218 | MultiSized Image, pad |
| app | 0 | 0 | 1 | 2 | 0 | 1 | 6849 | 85 | 220 | Icon Image, pad, 1,024 px |
| plugin | 0 | 0 | 2 | 0 | 0 | — | 24344 | 85 | 181 | Image `light@2x.png` |
| plugin | 1 | 0 | 2 | 0 | 0 | — | 24344 | 85 | 181 | Image `dark@2x.png` (`Appearance` dark) |

**Checked:** each value's length is `assetutil`'s `SizeOnDisk` of that entry: 260, 236, 75,732, 236, 75,732, 575 and 581.

**Part numbers by kind:** 217 colour, 218 MultiSized Image (the icon's size list), 220 Icon Image, 181 Image.

**The app icon** gives one Icon Image and one MultiSized Image per target device (phone, pad), from one `universal` source image [R1, S1]. Image sets and colour sets keep the idiom `universal` [R2, S1].

**An image set** gives one rendition per filled slot, keyed by its scale: F has three, at scales 1, 2 and 3 [R5]. A rendition of D (the PNG declared 2x) differs from C's only in the header's scale field and in the key; the pixel payload is identical (confirmed byte by byte).

**The per-size app icon set** (R5, catalog M, Flutter's template; confirmed against `assetutil`): 30 renditions in all.

| Kind | Count | What |
| --- | ---: | --- |
| MultiSized Image | 4 | **Phone:** sizes 20, 29, 40, 60 with indexes 1 to 4. **Phone, subtype 1792:** one size, 90 with index 7. **Pad:** 20, 29, 40, 76, 83 with indexes 1, 2, 3, 5, 6. **Marketing:** 1,024 with index 8. Sizes are in points, and the 83.5 point icon is listed as 83 |
| Icon Image, stored in an atlas (layout 1003, section 10) | 17 | Every phone and pad icon of scale 1 to 3, with one exception (the next row). Each icon's dimension2 is its index: 1 for 20, 2 for 29, 3 for 40, 4 for 60, 5 for 76, 6 for 83.5 |
| Icon Image, stored on its own | 3 | **The 1,024 px marketing icon:** idiom 6 (marketing), index 8, lzfse. **The 180 px `60x60@3x` file a second time:** keyed scale 2, subtype 1792, index 7, lzfse; the phone scale 3 `60x60@3x` reference (index 4) stays. **The phone `29x29@1x` icon:** rle, alone outside the atlases. The pad's `29x29@1x` is in an atlas |
| PackedImage, the atlases (layout 1004) | 6 | **Keys:** identifier 0, element 9, part 181, one per scale and idiom, a second page with dimension1 1. **Names:** `ZZZZPackedAsset-<scale>.1.0-gamut0`. **Sizes:** from 64 × 64 to 324 × 170. lzfse |

A file that both the phone and the pad entries name (for example `Icon-App-20x20@2x.png`) gives one rendition per idiom. **Open:** why the 180 px icon is also stored as 90 points at 2x with subtype 1792 (a class of device, it seems), and why one 29 px icon is rle. One per-size set was observed.

**The per-size set in winCode's lzfse-only plan** (milestone 1, second step; ADR-0018, sections 1 and 2). This says what M's atlases and its rle icon mean for a compiler that writes neither, and which parts are untested.
- **The atlases are a way of storing, not part of the set.**
  - In M, 17 of the 20 icons are references (layout 1003): a rectangle in one of 6 atlas pages, with no pixels of their own.
  - The other 3 are bitmaps of their own (layout 12): the 1,024 px marketing icon and the 180 px copy (lzfse), and the phone's 29 px icon (rle).
  - So `actool` itself stores some icons of this very set without an atlas.
- **winCode writes every one of the 20 icons as a bitmap of its own:**
  - layout 12, lzfse, the five bitmap TLVs with its own width, height and row length (section 10);
  - keyed exactly as `actool` keys that icon, whether in M it is a reference or a bitmap (the same idiom, scale, subtype, dimension2, identifier, element 85 and part 220).
- **It writes no atlas,** and with them none of their parts:
  - no reference;
  - no layout 1003 or 1004, no TLV 1010;
  - no atlas key (identifier 0, element 9);
  - no `ZZZZPackedAsset` name;
  - no dimension1 attribute in `KEYFORMAT`, which in R5 appeared only with atlases (section 5).

  The catalog's `KEYFORMAT` is then K's, with dimension2: nine attributes.
- **The rle icon** (the phone's `Icon-App-29x29@1x.png`) is written with lzfse, like every other icon. lzfse is what `actool` used for the other 19 icons' pixels (direct, or in the atlas pages), so the form is observed for icons of this set. Why `actool` chose rle for that one is unexplained.
- **Kept as in M:**
  - the 4 size lists (section 9's table), the subtype 1792 list with its single size 90, index 7, included;
  - the 180 px copy of `Icon-App-60x60@3x.png`, keyed scale 2, subtype 1792, index 7;
  - the marketing icon (idiom 6, index 8);
  - each icon's index by point size;
  - the `BITMAPKEYS` entry of the icon name, with each attribute's mask. For the subtype it is 65,537, the value observed for subtypes 0 and 1792 (section 8), written for exactly that case.
- **The loose PNGs** come from the given `Icon-App-60x60@2x.png` and `Icon-App-76x76@2x.png` pixels, as `actool` does (section 2), written as plain PNGs (section 13).

So, by the observations, the per-size set can be done without atlases and without rle: each part of what winCode writes occurs in R5. A direct icon bitmap, lzfse icon pixels, a direct 29 px icon, the size lists and the subtype entries are each observed. **Their combination is not.**

**Open, and untested until compare mode's run on that step (ADR-0018, section 3):**
- whether Apple's readers accept the small icons as bitmaps of their own where `actool` packs them;
- whether anything needs the atlases or the dimension1 attribute;
- what subtype 1792 means, and whether the 180 px copy and its size list are needed;
- whether 65,537 is right for the subtype mask in a catalog without atlases (it was observed with them);
- whether a per-size set compiled so is accepted by App Store Connect and shows on a device. No planned build carries one: builds 21 and 22 both have single-size sets (ADR-0018, section 4).

## 10. A rendition

**LE.** A 184-byte header, then the TLVs, then the payload. **Confirmed:** 184 + the TLVs' length + the payload's length equals the value's length for every rendition of the 24 catalogs (671 renditions in R5, 7 in S1).

The table below gives S1's values. What R5 adds follows it.

**The header:**

| Offset | Size | Icon Image | Image | Colour | MultiSized | Meaning, and the check |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 4 | `ISTC` | `ISTC` | `ISTC` | `ISTC` | Observed |
| 4 | 4 | 1 | 1 | 1 | 1 | Open |
| 8 | 4 | 0 | 16 | 0 | 0 | Open: flags |
| 12 | 4 | 1,024 | 96 | 0 | 0 | `assetutil`'s `PixelWidth` |
| 16 | 4 | 1,024 | 96 | 0 | 0 | `assetutil`'s `PixelHeight` |
| 20 | 4 | 100 | 200 | 0 | 0 | Inferred: the scale × 100 (`Scale` 1 and 2) |
| 24 | 4 | the bytes `BGRA` | `BGRA` | 0 | 0 | Inferred: the four letters `ARGB` read as a LE u32, `assetutil`'s `Encoding` ARGB |
| 28 | 4 | 1 | 1 | 0 | 0 | Open (`assetutil`'s `Colorspace` is `srgb` for all four kinds) |
| 32 | 4 | 0 | 0 | 0 | 0 | Open |
| 36 | 4 | 12 | 12 | 1,009 | 1,010 | Open: a layout or kind number |
| 40 | 128 | `icon-1024.png` | `light@2x.png` | `LaunchBackground` | `AppIcon` | NUL-padded. For bitmaps, `assetutil`'s `RenditionName` (the input file's name); for the others, the set's name |
| 168 | 4 | 104 | 104 | 28 | 28 | Inferred: the TLVs' total length |
| 172 | 4 | 1 | 1 | 1 | 1 | Open |
| 176 | 4 | 0 | 0 | 0 | 0 | Open |
| 180 | 4 | 75,444 | 287 | 48 | 24 | Inferred: the payload's length |

**What R5 adds to the header** (confirmed on every rendition of the 24 catalogs, against `assetutil` where it reports the field):
- **Offset 4** is always 1, **32** always 0, **172** always 1 and **176** always 0. Their meaning is open; the reader requires those values.
- **Offset 8 (flags)** is 16 exactly on the image sets' renditions: the ones for which `assetutil` prints `Template Mode`. It is 0 on every other kind. It does not carry opacity (G, an image with transparency, has 16, like C).
- **Offset 24 (pixel format)**, the letters read as a LE u32:
  - `ARGB`: 4 bytes a pixel, `assetutil` ARGB;
  - `GA8 `: `assetutil` Gray (colour model Monochrome), for every grey input: plain grey, grey with alpha and grey with a `tRNS` (H in R5; T1 to T4, T9 and G1 to G8 in R6). How many bytes a pixel takes depends on the compression and on the opacity ("Row length" and "The pixels" below);
  - `RGBW`: `assetutil` ARGB-16. 8 bytes a pixel, inferred from its row length (48 pixels, 384 bytes).

  0 for colours and size lists.
- **Offset 28 (colour space):**
  - 1 srgb;
  - 2 gray gamma 22 (every `GA8 ` rendition);
  - 4 extended srgb (X2's P3 variant);
  - 0 for colours and size lists, whose colour space is in their payload.
- **Offset 36 (layout):**
  - 12 a bitmap;
  - 1003 a reference into an atlas;
  - 1004 an atlas;
  - 1009 a colour;
  - 1010 a size list.

  No other value occurs.
- **Offset 40 (name):** the input file's name for bitmaps and references, the atlas's own name for an atlas, and the set's name otherwise. All are ASCII, and the longest are 28 bytes (an atlas) and 25 (a file). **Open:** how `actool` stores a name that is not ASCII, or one that does not fit. With a NUL after it, the field has room for 127 bytes (inferred).

**The TLVs** are a u32 type, a u32 length, then that many bytes. Bitmaps have five:

| Type | Length | Icon Image (1,024 px) | Image (96 px) | Meaning |
| ---: | ---: | --- | --- | --- |
| 1001 | 20 | u32 1, 0, 0, 1,024, 1,024 | u32 1, 0, 0, 96, 96 | Open: one rectangle, x 0, y 0, the full size? |
| 1003 | 28 | u32 1, 0, 0, 0, 0, 1,024, 1,024 | u32 1, 0, 0, 0, 0, 96, 96 | Open |
| 1004 | 8 | u32 0, then the float32 1.0 | the same | Open |
| 1006 | 4 | 1 | 1 | The orientation, as `eXIf` numbers it (R6, below) |
| 1007 | 4 | 4,096 | 384 | Inferred: bytes per row of ARGB pixels (width × 4) |

Colours and MultiSized Images have two: 1004 (8 zero bytes) and 1006 (u32 1).

**The TLVs across R5** (confirmed on every rendition of the 24 catalogs; no other type and no other value occurs in them. R6 adds one value, 6 in TLV 1006):

| Type | Bitmap (layout 12) | Reference (1003) | Atlas (1004) | Colour, size list |
| ---: | --- | --- | --- | --- |
| 1001 | 1, 0, 0, width, height | the same | 1, 0, 0, 0, 0 | absent |
| 1003 | 1, 0, 0, 0, 0, width, height | the same | absent | absent |
| 1004 | u32 0, float32 1.0 | the same | the same | u32 0, float32 0.0 |
| 1006 | 1 | 1 | 1 | 1 |
| 1007 | the row's length in bytes (below) | absent | the row's length | absent |
| 1010 | absent | the link (below) | absent | absent |

The order is always 1001, 1003, 1010, 1004, 1006, 1007, skipping the absent ones.

**The orientation (TLV 1006)** is the orientation of the PNG's `eXIf` chunk, and 1 without one. Confirmed for 1 and 6 (EXIF1 and EXIF6 against C); the other values were not observed. `assetutil` does not report it. A writer in milestone 1 always writes 1, because a rotation is out of scope (section 1).

**Row length (TLV 1007):** the width times the bytes below, rounded up to a multiple of 32. Inferred, and it holds for all 66 values (36 in R5, 4 in S1, 26 in R6):

| Pixel format | In lzfse | In deepmap2 (and rle, for `ARGB`) |
| --- | --- | --- |
| `ARGB` | 4 | 4 |
| `GA8 `, not opaque | 2 (T9) | 4 (T1, T3) |
| `GA8 `, opaque | **not observed** | 1 (H, T2, T4, G1 to G8) |
| `RGBW` | not observed | 8 (X2) |

- **Examples:** 4 × 700 = 2,800 gives 2,816; 4 × 180 = 720 gives 736; 4 × 122 = 488 gives 512; 1 × 48 = 48 gives 64; 2 × 1,024 = 2,048 stays 2,048.
- **In lzfse it is the length of a decoded row.** Where it is longer than the pixels, the decoded rows end with zero bytes. Confirmed for `ARGB`, at 5 widths where the rounding adds bytes.
- **For `GA8 ` in lzfse the rounding is inferred, not observed.** T9's 2 × 1,024 bytes are a multiple of 32 already, so T9 cannot show it. The rounding holds for `ARGB` in lzfse and for `GA8 ` in deepmap2, where it adds bytes: a 1-pixel row takes 32 (R3), and an opaque 48-pixel row 64 (H).
- **A deepmap2 row length does not tell the lzfse one:** for grey with transparency it is 4 × the width in one and 2 × in the other. So the 1 of an opaque grey image in deepmap2 says nothing certain about lzfse, and the writer refuses such an image until it is observed (section 1).

**The link (TLV 1010), on a reference:**

| Offset | Size | Value |
| --- | --- | --- |
| 0 | 4 | `KLNI` |
| 4 | 4 | 0 |
| 8 | 16 | four u32: x, y, width and height of the rectangle in the atlas. The width and height are the rendition's own |
| 24 | 2 | u16 12 (always; meaning open) |
| 26 | 2 | u16 the length of the rest, from offset 30 |
| 28 | 2 | u16 0 |
| 30 | | (attribute number, value) pairs of u16: the non-zero attributes of the atlas's key. Element 9, part 181, scale, idiom, and dimension1 when it is 1. Then a pair (0, 0) |

**What a reference points to:** the only rendition whose key has those values and 0 everywhere else, an atlas. That holds for all 17 references, and `assetutil` gives a reference the atlas's compression. **The rectangle's y counts from the atlas's bottom edge,** while the atlas's rows are stored top down. Confirmed: cut so, all 17 rectangles reproduce their source files' pixels exactly. Counted from the top, only the one that is centred vertically does. A reference has no payload (length 0).

**The colour payload** (48 bytes, LE):
- `RLOC`, a u32 1, a u32 1, a u32 4 (the number of components), then four float64: 0.20000000298023224, 0.4000000059604645, 0.6000000238418579 and 1.0.
- **Every colour observed has alpha 1 and components from 0 to 1:** 606 read by T, and 2 more in `assetutil`'s dump of R4's rich catalog. How another alpha or a component outside that range is stored is **open**.
- These are the input's decimal strings rounded to float32 and stored as float64, which answers R2's question about the stored form. R5 confirms it for 605 colours (B's `ColourB` 0.8, 0.1, 0.3 and Q's 600).
- **The second u32** is 1 in all 605 colours, which are all srgb in `assetutil`. Inferred: the colour space, with the numbering of header offset 28.

**The MultiSized payload** (24 bytes, LE):
- `SISM`, a u32 1, a u32 1 (the number of sizes, as `assetutil`'s `Sizes` has one), then per size a u32 width (1,024), a u32 height (1,024) and a u32 index (1). That is `assetutil`'s `1024x1024 index:1`.
- The idiom shown there comes from the key.

**Bitmap and atlas payloads** start with `MLEC` and three u32. Every one of the 40 bitmap and atlas payloads of the 24 catalogs (36 in R5, 4 in S1) is accounted for to its last byte (confirmed).

| Field | Value | Status |
| --- | --- | --- |
| First u32 | Flags. **Value 2: opaque.** It is set exactly on the renditions `assetutil` calls `Opaque`, 36 of 36 in R5 and 26 of 26 in R6. **Value 1:** set exactly on the lzfse payloads, 21 of 21 (17 in R5, 2 in S1, 2 in R6), and on no other. The values add up: an opaque lzfse payload has 3 | Value 2 confirmed; value 1 inferred |
| Second u32 | The compression: 1 rle, 4 lzfse, 11 deepmap2 | Confirmed against `assetutil` on every one |
| Third u32 | lzfse: the number of chunks. rle and deepmap2: the length of the body that follows these 16 bytes | Confirmed by the byte count |
| lzfse body | That many chunks, each `KCBC`, u32 0, u32 0, u32 the chunk's rows, u32 the stream's length, then one whole lzfse stream [L] of that length, which ends with `bvx$`. The chunks end exactly at the payload's end | Confirmed; the two zero fields' meaning is open |

**What makes a rendition opaque** (R5, R6; confirmed): every pixel is fully solid. An alpha channel or a `tRNS` in the file does not matter when no pixel uses it (section 1, "Transparency").

**How `actool` cuts a payload into chunks** (inferred from the 31 lzfse payloads of the 34 files, at 8 heights: 64, 102, 126, 170, 180, 184, 272 and 1,024):
- **The cut:** ⌊height / 3⌋ rows a chunk, and one more chunk for the remainder when there is one. 1,024 rows give 341, 341, 341 and 1; 102 give 34 three times; 184 give 61, 61, 61 and 1.
- **The exception:** the 64-row atlas page (64 × 64 pixels, in M and in R3's template app) has two chunks of 32, where ⌊64 / 3⌋ is 21.
- **Corrected in draft 3:** drafts 1 and 2 named one rule for both, a chunk of at least 32 rows. That is not the only rule that fits. A row of that page is 256 bytes, so 32 rows are also 8,192 bytes, and also half the page. Three rules fit all 31 payloads, and they part on small images:

| Rule for the rows of a chunk (the last chunk has what remains) | 44 rows of 192 bytes | 48 rows of 192 bytes | 70 rows of 416 bytes |
| --- | --- | --- | --- |
| **max(32, ⌊height / 3⌋)** | 32, 12 | 32, 16 | 32, 32, 6 |
| max(⌊height / 3⌋, as many rows as fill 8,192 bytes) | 43, 1 | 43, 5 | 23, 23, 23, 1 |
| ⌊height / 2⌋ up to 64 rows, ⌊height / 3⌋ above | 22, 22 | 24, 24 | 23, 23, 23, 1 |

- **Open: the cut of an image under 96 rows, or whose chunk of ⌊height / 3⌋ rows has less than 8,192 bytes.** Above both, the three rules agree. Below 64 rows and from 65 to 101 nothing was observed.
- **The compiler cuts by the first rule,** which gives an image of up to 32 rows one chunk. Every chunk names its own rows, so the pixels are the same under any cut. Whether Apple's readers mind another cut than `actool`'s is for compare mode.

**Each chunk decompresses** with L's reference tool to exactly its rows × the row length (TLV 1007) bytes. Confirmed for every chunk.

**The pixels** (confirmed with T's second seam, against the sources):
- **No layout was assumed:** all 24 orders of the 4 stored bytes and 3 alpha modes (straight, premultiplied and rounded, premultiplied and truncated) were tried.
- **Byte order:** each pixel is stored **B, G, R, A**. It is the only one of the 24 orders that reproduces S1's icon source, and it holds for every icon of M.
- **Premultiplication:** colours are **premultiplied by alpha, rounded**: stored = (c × a + 127) ÷ 255, integer division. On K2's icon, with transparent pixels, that is the only one of the 72 combinations that reproduces the source exactly, for both of its renditions. An opaque image cannot tell the alpha modes apart.
- **Grey with alpha (`GA8 `, not opaque, in lzfse):** 2 bytes a pixel, **grey, then alpha**, the grey premultiplied by alpha and rounded with the same formula. Confirmed on T9's two renditions, whose pixels are clear, partly clear and solid: of the 6 combinations tried (2 orders, 3 alpha modes), it is the only one that reproduces the source exactly. The grey value is the PNG's own, with no conversion.
- **Row order:** rows are stored top down.
- **Padding:** a row's padding up to the row length is zero bytes.

**Not decoded:** the payloads of the 18 deepmap2 and the one rle renditions of R5, and of the 24 deepmap2 ones of R6. For R6 this means: that two inputs are stored alike is shown by equal files, and how T1's and T3's pixels are laid out is not known. No permitted source describes either, and winCode writes neither (ADR-0018).

**The digest** that `assetutil` prints as `SHA1Digest` is the **SHA-256 of the rendition's whole value** (header, TLVs and payload). Confirmed for all 671 renditions of R5 and all 28 of R6. The 32 bytes appear nowhere in the file, so a writer does not store them. C, O, S, X1 and X3 share one digest because their renditions are equal; D's differs because its scale byte does.

## 11. The loose icon PNGs as `actool` writes them (CgBI)

This section holds facts about `actool`'s output. **winCode does not write this form in milestone 1:** it writes plain PNG files (section 13; ADR-0018, section 2). CgBI stays a later option, after the legal review. The facts are kept here for that option, and for compare mode, which decodes `actool`'s files.

Observed in both S1 files (120 × 120 and 152 × 152). The chunks, in order:

| Chunk | Length | Content |
| --- | ---: | --- |
| `CgBI` | 4 | `50 00 20 06` |
| `IHDR` | 13 | width, height, bit depth 8, colour type 6 (RGBA), compression 0, filter 0, interlace 0 |
| `gAMA` | 4 | 45,455 |
| `sRGB` | 1 | 0 |
| `cHRM` | 32 | 31,270, 32,900, 64,000, 33,000, 30,000, 60,000, 15,000, 6,000 |
| `eXIf` | 68 | A big-endian TIFF block: one IFD entry 0x8769 pointing to an Exif IFD with 0xA001 = 1, 0xA002 = the width, 0xA003 = the height |
| `iDOT` | 28 | Not a chunk of the PNG specification. BE u32: 2, 0, 60, 40, 60, 60, 17,721 (120 px file); 2, 0, 76, 40, 76, 76, 28,686 (152 px file). See below |
| `IDAT` | | two chunks, at file offsets 242 and 17,923 (120 px) and 242 and 28,888 (152 px) |
| `IEND` | 0 | |

**What was checked:**
- **CRCs:** every chunk's CRC is the standard one [P], over the chunk type and data, `CgBI` and `iDOT` included.
- **Compression:** the joined `IDAT` data does not inflate as a zlib stream, and does inflate as raw deflate (RFC 1951), to height × (1 + 4 × width) bytes (57,720 and 92,568).
- **Two parts:** each `IDAT` chunk is a raw-deflate stream of its own, and inflates alone to exactly half the rows (28,860 = 60 × 481 and 46,284 = 76 × 609).
- **`iDOT`, inferred:** a u32 count of parts (2), then per part three u32: its first row, its number of rows, and the offset of its `IDAT` chunk counted from the start of the `iDOT` chunk. Checked in both files: (0, 60, 40) and (60, 60, 17,721) in the 120 px file, where `iDOT` starts at 202 and the `IDAT` chunks at 242 = 202 + 40 and 17,923 = 202 + 17,721; (0, 76, 40) and (76, 76, 28,686) in the 152 px file, with 28,888 = 202 + 28,686.
- **Filters:** every row has filter type 0 (None): 120 of 120 rows and 152 of 152.
- **Byte order:** B, G, R, A. The source icon's blue channel has a mean of 128.0, and red and green 127.5. In the CgBI files byte 0 has a mean of 128.0, bytes 1 and 2 have 127.5, and byte 3 is 255 everywhere.
- **Premultiplication:** not observable in these two files, because alpha is 255 everywhere. K2 and T9 show it (below).

**What Apple's own public documents say** [A3, A4]. Each point agrees with the observations above, or is not observable in them:
- A critical chunk named `CgBI` comes before `IHDR`. Observed.
- `IDAT` carries no compression header and no check value. Observed: raw deflate.
- The components are in another order, B, G, R, A in the patent's example. Observed.
- The colours are premultiplied by alpha. Not observable in S1. Observed in K2 and T9 (below).
- An opaque image is stored with four channels, its alpha ignored. Observed: colour type 6, alpha 255.
- Every row uses the same filter type. Observed: None.
- Apple's engineer, in A4: the chunk is "deprecated", "ideally no new files should be created", and values other than those seen "may work, it's not guaranteed".

Xcode 26.6's `actool` still writes it for a full-colour icon (S1). ADR-0018 records Apple's statement and the patent's status for the legal review. Milestone 1 does not write CgBI, so neither blocks it.

**Not used for CgBI** (ADR-0018, section 6):
- The Apple Wiki's "PNG CgBI Format" page: CC BY-SA, and it says the format was "reverse-engineered" without saying how.
- The meanings of the `CgBI` bits that other commenters give in A4: they rest on a decompile of Apple's `pngcrush`.
- Upstream pngcrush's notes: drawn partly from the `strings` of Apple's binary.
- Third-party readers and writers that do not state how their authors learned the format: stb_image, pngdefry, pincrush, swift-png, PNGDecrush, go-png-cgbi, iospng, ipin.py (GPL-3.0) and iPyPNG (its author says it was mostly written by a language model).

None of them qualifies as a hint source, because none states that it was made from outputs only.

**R5, for an icon with transparency (K2):**
- `actool` writes the `CgBI` bytes `50 00 20 02` (confirmed, both loose PNGs).
- The opaque icons write `50 00 20 06`: K, L, M and N.
- A grey icon with transparency (T9, R6) gives the same form as K2: `50 00 20 02`, colour type 6 (RGBA), the same chunks.
- **Their colours are premultiplied by alpha** (confirmed for K2 and T9, all four loose PNGs). Corrected in draft 4: earlier drafts said that this cannot be read from downscaled pixels. It can, in two ways:
  - No colour value in the four files is above its pixel's alpha. In the same downscale without premultiplication, 14,221 to 33,975 values per file are.
  - Section 13's downscale of the source, premultiplied, is within 3 of `actool`'s value everywhere. Not premultiplied, it is up to 253 away.
- So compare mode has to undo the premultiplication of `actool`'s loose PNGs before it compares them with winCode's, which are not premultiplied (section 13).

**Open:**
- What the four `CgBI` bytes mean. Their bits are not taken from any source.
- Which of `gAMA`, `sRGB`, `cHRM`, `eXIf` and `iDOT` a reader needs, and whether a single `IDAT` without `iDOT` is accepted.

## 12. lzfse

The stream format is that of Apple's reference implementation [L]. The B side reads it there and ports it (ADR-0018, section 2).

Facts the compiler relies on, read in [L] (`src/lzfse_internal.h`):
- The block magics are `bvx$` (end of stream), `bvx-` (uncompressed), `bvx1`, `bvx2` (lzfse compressed) and `bvxn` (lzvn compressed).
- An uncompressed block's header is the magic, then a u32 holding the number of raw bytes in the block.

Step A writes streams made of `bvx-` blocks and a `bvx$`; build 21 carries it. Step B writes what the ported encoder makes; build 22 carries it (ADR-0018, section 4).
- **The wrapper is known** (section 10): `MLEC`, then `KCBC` chunks of one stream each, cut as `actool` cuts them. The compiler writes the same wrapper, and the same cut except perhaps on small images, where `actool`'s is open (section 10). Only the streams' blocks differ in step A (`bvx-` where `actool` writes `bvx2`).
- **Whether Apple's readers accept those blocks there** is for compare mode's run on step A (question 2). It does not stop the B side from starting.

## 13. Where winCode departs from `actool` on purpose (ADR-0018)

| What | `actool` (S1) | winCode |
| --- | --- | --- |
| Tool strings (`CARHEADER` 20 and 148, `EXTENDED_METADATA` 772) | Apple's tools | winCode and its version |
| Bitmap compression | lzfse for icons, deepmap2 for image sets | lzfse for every bitmap: uncompressed `bvx-` blocks in build 21 (step A), the ported encoder from build 22 (step B) |
| Image packing | packs a per-size icon set's icons into atlases (R5, M: 6 atlases, 17 references), and stores one 29 px icon with rle | none: one rendition of its own per icon, lzfse, as section 9 describes for the per-size set. `actool` itself stores some icons so (the 1,024 px and the 180 px ones in M, every single-size icon), so the form is observed. That Apple's readers accept all of a per-size set's icons so is for compare mode |
| Loose icon PNGs: the form | CgBI for a full-colour icon (S1, section 11); plain palette PNGs for the template's flat placeholder (R3) | a plain PNG [P]: `IHDR` (8 bits, colour type 6, no interlace), `sRGB` (intent 0, as `actool`'s files carry), zlib-compressed `IDAT`, `IEND`. No `CgBI`, `iDOT` or other chunk. Pixels in R, G, B, A order, not premultiplied, as the PNG specification defines |
| Loose icon PNGs: the pixels, from a single-size set | its own downscale | an area-average downscale, by the rules below, so the pixels differ |
| Block numbering | an order that can vary between compiles (section 3) | one fixed order |
| `NameIdentifier` | a number derived from the name in a way not known, not unique (section 7) | its own value: 16-bit, not 0, unique within the file, deterministic (section 7; decision of 2026-12-22) |
| An app icon set that names no file | no message (R6, NOIMG-APP) | a warning that the app will have no icon (section 2) |

**The downscale** (the maintainer's decision of 2026-12-22, merged with the PNG code in #80):
- **Values:** the sRGB values as they are stored, with no conversion to linear light.
- **Each new pixel** is the average of the old pixels it covers, each weighted by the part of it that is covered.
- **Colours are also weighted by alpha,** so a clear pixel's colour does not count.
- **Integers only, rounded half up,** so every platform gives the same bytes.
- **A pixel whose alpha comes out as 0** is written as 0, 0, 0, 0.

## 14. Questions and answers, after the observation runs (R5, R6)

Each question keeps the number it had in draft 0. **Confirmed**, **inferred** and **open** have the meaning of "How to read this file". The catalogs are those of section 15. Questions 16 to 21 came up after R5 and are answered by R6.

**Blocking questions of draft 0:**

1. **The per-size app icon set.**
   - *Answer:* its keys are Flutter's 19 entries (section 1). `actool` stores 30 renditions: 4 size lists, 20 icons (17 of them as references into 6 atlases) and the 6 atlases (section 9). The loose PNGs take the given 120 and 152 px files' pixels exactly (section 2).
   - *Catalogs:* M, against K.
   - *Status:* confirmed. **Open:** why the 180 px icon is stored a second time as 90 points at 2x with subtype 1792, and why one 29 px icon is rle. One per-size set was observed.
   - *After decision 2:* winCode writes the set without atlases and without rle (section 9). The open points are for compare mode.
2. **The bitmap payload.**
   - *Answer:* `MLEC` flags (opaque, lzfse), compression and a chunk count or a length; `KCBC` chunks of one lzfse stream each; pixels B, G, R, A, premultiplied with rounding, rows top down, padded with zero bytes to a multiple of 32 (section 10).
   - *Catalogs:* K, K2, L, M, N, P and S1 for lzfse; C to J, O, S, X1 to X3 for the other compressions.
   - *Status:* confirmed. The chunk cut is inferred, and open for small images (section 10). The opaque flag's companion, value 1, is inferred. **Open:** whether Apple's readers accept one unchunked stream, or step A's uncompressed blocks (compare mode). J was stored as deepmap2, so it did not show chunking. The icons and atlases did.
3. **The header fields and TLVs that differ by kind.**
   - *Answer:* field 8 marks image-set renditions, 28 is the colour space and 36 the layout (5 values). 172 is always 1, and the TLVs' values per layout are in section 10.
   - *Catalogs:* all 22, and S1.
   - *Status:* confirmed as values. **Open:** what 172, 1001, 1003 and 1004 mean (1006 is the orientation, question 20). Each takes one value or one shape per layout in all 24 catalogs, so a writer can write those values.
4. **`NameIdentifier`.**
   - *Answer:* one 16-bit number per name, the same in every catalog. It is not unique: two pairs of names collide. For four-letter names it is linear in the characters (section 7).
   - *Catalogs:* Q and all others.
   - *Status:* **open**. Neither the derivation nor whether any unique number works is known.
   - *After decision 1:* winCode writes its own value (section 7), so the derivation no longer blocks anything. Whether Apple's readers accept it is for compare mode.
5. **The digest.**
   - *Answer:* `SHA1Digest` is the SHA-256 of the rendition's whole value, and it is not stored in the file.
   - *Catalogs:* all 671 renditions of R5.
   - *Status:* confirmed. A writer has nothing to write for it.
6. **Image sets at other scales, an empty slot, opaque against alpha.**
   - *Answer:* the scale changes only the scale field and the key (D, E). Three scales give three renditions (F). Empty slots change nothing; O's file is C's. Alpha changes only the opaque flag and the payload (G). A grey PNG gives the `GA8 ` format and gray gamma 22 (H). A palette PNG gives an ARGB rendition (I).
   - *Catalogs:* C to I, O.
   - *Status:* confirmed.
7. **When `KEYFORMAT` has dimension2, and the attributes' order.**
   - *Answer:* dimension2 comes with an app icon, dimension1 with atlases and displaygamut with a P3 variant. Colour sets and image sets alone, or together, have the eight base attributes. The order is fixed (section 5).
   - *Catalogs:* A, C, K, M, N, Q, X2.
   - *Status:* confirmed.
8. **`CARHEADER` 12, 424, 428, 432 and `EXTENDED_METADATA`'s first field.**
   - *Answer:* 0; 2, 1, 2; and empty, in all 24 catalogs.
   - *Status:* confirmed as constants. **Open:** their meaning. A writer writes those values.
9. **The tree fields at 4 and 25, the node's two words, and trees of more than one node.**
   - *Answer:* 1 and 0 in every tree. The two words are the leaves' forward and backward links. Branch nodes, separators and the key copies are described in section 3.
   - *Catalogs:* Q, and all 24 for the constants.
   - *Status:* confirmed. **Open:** when `actool` splits a node. A milestone 1 app catalog fits one leaf.
10. **`--target-device iphone` alone.**
    - *Answer:* only the phone renditions. Both loose PNGs are written anyway, and the iPad half of the partial `Info.plist` loses `CFBundleIconName` (section 2).
    - *Catalogs:* L, against K.
    - *Status:* confirmed.

**Non-blocking questions of draft 0:**

11. **CgBI with transparency:** the bytes are `50 00 20 02` (section 11). *Catalogs:* K2. *Status:* confirmed. The rest of question 11 stays open, for the later option only.
12. **Dark appearances:** not covered by R5 (milestone 2). *Status:* open.
13. **Whether readers need sorted entries, the 16-byte alignment, a block numbering or Apple's tool strings:** `actool` always sorts by the stored key (section 3), aligns blocks to 16 and names itself. Whether readers need any of it is for compare mode. *Status:* open.
14. **lzfse where `actool` writes deepmap2:** for compare mode, in ARGB and in `GA8 `. *Status:* open.
15. **Plain loose PNGs at App Store Connect:** build 21 answers it. *Status:* open.

**Questions after R5, answered by R6:**

16. **The pixel format of grey with transparency.**
    - *Answer:* `GA8 ` in gray gamma 22, for an alpha channel and for a `tRNS` alike. In lzfse: 2 bytes a pixel, grey then alpha, the grey premultiplied and rounded (section 10).
    - *Catalogs:* T1, T3, and T9 for the bytes.
    - *Status:* confirmed. **Open:** the same in deepmap2, which winCode does not write.
17. **What sets the opaque flag.**
    - *Answer:* the pixels. The flag is set when every pixel is solid, whatever the file's colour type and chunks (section 1, "Transparency").
    - *Catalogs:* T2 and T5 against T1 for the alpha channel; T4 and T7 against T3, T6 and T8 for `tRNS`.
    - *Status:* confirmed.
18. **Palette indices and grey samples of 1, 2 and 4 bits.**
    - *Answer:* stored as their 8-bit siblings are; the files are byte-identical.
    - *Catalogs:* P1, P2, P4 against P8; G1, G2, G4 against G8.
    - *Status:* confirmed for what the images hold: two palette colours, and black and white. **Open:** grey levels between black and white at 2 and 4 bits. They are out of scope (decision 4 below) and in section 15's last list.
19. **`gAMA` 45,455 beside `sRGB`, `cHRM` or both.**
    - *Answer:* no change; the files are byte-identical to C's, as with `sRGB` alone (S).
    - *Catalogs:* SG, SGC, GC, against C.
    - *Status:* confirmed for 8-bit RGB and those values.
20. **`sBIT` and `eXIf`.**
    - *Answer:* `sBIT` and orientation 1 change nothing. Orientation 6 changes one thing, TLV 1006, which holds the orientation. The pixels are not turned.
    - *Catalogs:* SBIT8, SBIT565, EXIF1, EXIF6, against C.
    - *Status:* confirmed for those values. What a reader does with the orientation was not observed.
21. **Empty catalogs, and sets without images.**
    - *Answer:* no `Assets.car`, no loose PNG and an empty partial `Info.plist`. It is an error only when the set of the app icon's name does not exist (section 2).
    - *Catalogs:* EMPTY, EMPTY-APP, NOIMG, NOIMG-APP.
    - *Status:* confirmed. What winCode does with one is decision 3 below.

**Questions of work order step 4** (draft 3), from the files already observed. None needed a run. The last column says what answers an open one: a catalog of section 15's last list (its number there), or something else.

| | Question | Answer | Status | Answered by |
| ---: | --- | --- | --- | --- |
| 22 | The block table past 255 blocks | The same form, with more pairs. The count is rounded up to a multiple of 8. The last 20 bytes are zero (section 3) | Form confirmed (Q), count inferred, meaning of the 20 bytes open | 22 |
| 23 | The order of names | By their bytes, not their length (section 3) | Confirmed. Open when one name starts another | 13 |
| 24 | Where the variables and the block table start | At the next multiple of 16, always (section 3) | Confirmed in the 35 files | |
| 25 | The chunks of an image under 64 rows | None observed. Three rules fit what was, and 48 rows give 32 and 16 by one of them only (section 10) | Open | 9, 10 |
| 26 | `GA8 ` in lzfse: byte order and row padding | Grey, then alpha. The rows' padding to 32 bytes does not show at T9's width (section 10) | Order confirmed, padding inferred | 8, 10 |
| 27 | A colour PNG whose pixels are all grey | None observed (section 1) | Open | 17 |
| 28 | 2 and 4-bit palettes with more than two colours | None observed (section 1) | Open | 18 |
| 29 | A colour with alpha below 1, or a component outside 0 to 1 | None observed, in 608 colours (section 10) | Open | 11, 12 |
| 30 | Names that are not ASCII, or are over 127 bytes | None observed (section 10) | Open | 19, 20 |
| 31 | Two names of one catalog with the same `NameIdentifier` | None observed (section 7) | Open | 21 |
| 32 | A tree without entries | None observed (section 3) | Open | No catalog is known to give one |
| 33 | An app icon set not named `AppIcon` | None observed (section 1) | Open | 14, 15 |
| 34 | The version numbers with another Xcode | One Xcode build observed (section 4) | Open | The format-watch run |
| 35 | The `info` values that `actool` accepts | Author `xcode` with version 1 (section 1) | Confirmed for that pair, open for any other | 23 |

**Questions before the first compare-mode run** (draft 4), from the files already observed. None needed a run:

| | Question | Answer | Status | Answered by |
| ---: | --- | --- | --- | --- |
| 36 | Which development regions were observed | `en`, and none given. Every command that names a region names `en`: all 51 of R5 and R6, S1's, S2's, and Xcode's own in R1 to R4. The app icon samples of R1 to R4 called `actool` without the option | Confirmed | |
| 37 | Whether the region changes any output | Between none given and `en`, nothing (below). Another region was never given | Inferred for none against `en`. Open for any other, which is out of scope until observed (section 1) | 35 |
| 38 | Whether an icon PNG that is not 1,024 × 1,024 was ever compiled as a single-size icon | No. All 12 single-size compiles (the icon samples of R1 to R4, S1, S2, K, K2, L, N, P and T9) had a PNG of exactly that size. The smaller icons observed all belong to per-size sets | Confirmed that there was none. What `actool` does with one is open | 34 |
| 39 | A missing named file, broken JSON, a damaged PNG and the inputs of section 1, "Never observed" | None observed | Open | 24 to 34 |

**For question 37,** the icon samples of R1 to R4 (no region) were compared with S1 (`en`), which has the same icon and the same launch colour:
- **`Assets.car`:** R2, R3 and R4 hold all five of S1's renditions, at the same keys and byte for byte. R1, which has no colour, holds the four of the icon. `KEYFORMAT`, `EXTENDED_METADATA`, `APPEARANCEKEYS`, `CARHEADER` (its number of renditions aside), and the facets and `BITMAPKEYS` entries of the names they share are equal too.
- **The partial `Info.plist`** is the same 713 bytes.
- **The loose PNGs** have exactly the same pixels. Their form differs (plain PNG against CgBI). In R4's replays, leaving out `--compress-pngs` alone also changes the loose PNGs.
- **Other options differ too:** the samples also lack `--compress-pngs`, `--enable-on-demand-resources` and `--export-dependency-info`. The renditions are equal all the same, so none of these changed them either.
- **The limit:** `en` may simply be what `actool` takes when no region is given. So this says nothing about another region.

**The closed list's edge (section 1), in R5:** an `sRGB` chunk, empty slots, `gAMA` 1/2.2 and exact 16-bit expansions change nothing; an ICC profile does. *Catalogs:* S, O, X3, X1, X2. *Status:* confirmed for those inputs.

**Determinism:** N and P, the same catalog compiled twice, gave byte-identical files. *Status:* confirmed for a catalog without appearances.

### Decisions after R5 (the maintainer, 2026-12-22)

1. **`NameIdentifier`:** the compiler gives each name its own 16-bit value, deterministic and unique within the file (section 7). Compare mode confirms that Apple's readers accept it.
2. **Per-size icon sets stay in milestone 1.**
   - The B side implements the single-size set first, then the per-size set as a step of its own.
   - The per-size step follows M's structure for Flutter's 19 entries, without atlases and without rle (section 9), checked by compare mode.
   - No new observation run is made now.
3. **The closed list gains exactly two PNG cases:** `gAMA` 45,455 alone on an 8-bit RGB PNG, and a 16-bit RGB PNG whose samples are all exact copies of 8-bit values (section 1). Everything else at that edge still goes to the cloud job.

### The decision after R6 (the maintainer, 2026-12-23)

**The rule:** a case moves into scope only if its output is byte-identical to its 8-bit or plain control's, and only for the exact colour type and chunks observed. Everything else stays with the cloud job.

**What moved,** for the B side to change in `decodePng` (the cases of section 1's table):
- **(c), (d), (e):** 8-bit RGB with `gAMA` 45,455 beside `sRGB` (intent 0), beside `sRGB` and the sRGB `cHRM`, or beside that `cHRM` alone.
- **(f):** palette images with 1, 2 or 4-bit indices.
- **(g):** grey images of 1, 2 or 4 bits.
- **(h):** 8-bit RGB with `sBIT` 8, 8, 8 or 5, 6, 5.
- **(i):** 8-bit RGB with an `eXIf` that holds only orientation 1.

All of them: not interlaced and without `tRNS`.

**What did not move:** `eXIf` with a rotation, because its output differs, and every other value, colour type or combination, because none was observed.

### Four more decisions (the maintainer, 2026-12-23)

1. **Opaque grey:** the writer refuses it and the catalog goes to the cloud job, until it is observed (section 1).
2. **Files and folders:** a catalog's top folder without `Contents.json` is accepted, and so is a `README.md` inside a set folder, which is ignored. Any other file that no `Contents.json` names, and any other folder without `Contents.json`, is out of scope until observed. The reason names the file or folder (section 1).
3. **A catalog with no image** (and no colour): as `actool` does in EMPTY, NOIMG and NOIMG-APP, no `Assets.car`, no loose PNG and an empty partial `Info.plist`. As in EMPTY-APP, a missing app icon set is an error with a clear message. An app icon set that names no file also gives a warning that the app will have no icon (section 2).
4. **Case (g) at 2 and 4 bits:** only black and white samples are in scope. Other levels are out until observed (section 1).

### The limits for step 4 (the maintainer, 2026-12-23)

Only the deployment target 15.0, only colours with alpha 1, only ASCII names up to 127 bytes, at most 255 blocks, and the shorter name first, all until observed. Section 1, "Until observed", holds them with what was observed. The form of a larger block table is now known (question 22), but the limit of 255 stands until the maintainer lifts it.

### Five answers before step 5 (the maintainer, 2026-12-23)

Draft 3 found five kinds of input that no run had shown and no decision named. Section 1 holds the rules.

1. **An app icon set not named `AppIcon`, and a second app icon set in the catalog:** out of scope until observed.
2. **An iPad-only app:** out of scope until observed.
3. **An `info` other than author `xcode` with version 1, or a `Contents.json` without `info`:** out of scope until observed. The catalog folder may still lack a `Contents.json`.
4. **A PNG of colour type 2, 3 or 6 whose pixels all have red = green = blue:** out of scope until observed. The stored values decide, those of clear pixels included.
5. **A 2 or 4-bit palette with more than two colours:** stays in scope, for the reason given in section 1. Compare mode still checks it.

### Two decisions before the first compare-mode run (the maintainer, 2026-12-23)

Section 1 holds the rules.

1. **Out of scope for good, with no catalog needed:** a missing or empty `images` or `colors` list; a repeated JSON key; a byte order mark; and a file name or a symbolic link that leads outside the set folder.
2. **The compiler stops the user only where `actool` was observed to stop.** Broken JSON, a missing named file and a damaged PNG are out of scope, and are reported as probable mistakes.

### The development region (the maintainer, 2026-12-23)

**Only `en`, or none given, is in scope until observed.** Any other region is past a limit of section 1, as the A side proposed: only `en` and none were observed (question 36), and between those two nothing changes (question 37). Catalog 35 can lift the limit. No question is left for the maintainer.

### Flutter's default launch image

**The image:** three PNGs of one pixel (`LaunchImage.png`, `@2x`, `@3x`), 8-bit grey with alpha, the pixel fully clear, with no chunk beside `IHDR`, `IDAT` and `IEND` (flutter_template_images 5.0.0). `actool` stores it as three `GA8 ` renditions that are not opaque, in deepmap2 [R3, R4].

**For writing it, the spec has every field:**

| Part | What the compiler writes | From |
| --- | --- | --- |
| Keys | scale 1, 2 and 3, element 85, part 181, the name's identifier. The scale mask of its `BITMAPKEYS` entry is 14 | R2, R3, R4 |
| Header | flags 16, 1 × 1, the scale × 100, `GA8 `, colour space 2, layout 12, the file's name | R3, R4 |
| TLVs | the five of a bitmap, with row length 32 | R3, R4; 2 × 1 rounded up to 32 gives the same |
| Payload | `MLEC` flags 1 (lzfse, not opaque), compression 4, one `KCBC` chunk of 1 row | T9; one chunk is inferred (section 10) |
| Row | 0, 0 (the grey premultiplied by alpha 0, then the alpha), then 30 zero bytes | T9's rule |

Not observed: `GA8 ` in lzfse in an image set, because `actool` uses deepmap2 there. That is question 14, for compare mode.

**For reading its catalog:** the template has no `Contents.json` in the catalog folder (3.47.5, and 3.47.7, the version that R3 and R4 used), and it puts a `README.md` in `LaunchImage.imageset`. Both are accepted (decision 2).

R3 and R4 compiled the catalog of an app made by `flutter create`, and `actool`'s only notice was the one about the 76 × 76 1x icon. Inferred: it accepts both. The run did not keep a listing of its input.

**The whole default catalog** also holds the per-size icon set, so it compiles only after milestone 1's second step.

### What still blocks the B side

**Nothing blocks work order steps 4 and 5** (the container, the catalog blocks and the reader; then reading the catalog; ADR-0018, section 8). No question is left for the maintainer. Sections 3 to 10 hold for the 24 catalogs and for R6's 25 files, and R6 showed no new block, layout or TLV type.

**What goes to the cloud job only until it is observed:**
- opaque grey, and with it case (g);
- 2 and 4-bit greys with levels between black and white;
- a file that no `Contents.json` names (a `README.md` in a set folder aside), and a folder other than the top one without `Contents.json`;
- a set that names no file beside sets that have something to store;
- two sets with one name;
- broken JSON, a missing named file and a damaged PNG, each also reported as a probable mistake;
- the inputs of section 1, "Never observed";
- a catalog past one of the limits of section 1, "Until observed".

Section 15's last list holds the catalogs that answer them.

The B side implements milestone 1 in the order of ADR-0018, section 8: the single-size icon set, image sets and colour sets first, then the per-size icon set.

**Open, but for compare mode and the Proven builds, not before the start:**
- the acceptance of winCode's own identifiers (decision 1);
- the acceptance of step A's uncompressed blocks (question 2);
- the per-size step's open points (section 9);
- the acceptance of winCode's chunk cut on small images (section 10);
- questions 13 to 15.

**The one gap without a planned answer:** no planned build carries a per-size icon set, because builds 21 and 22 are single-size (ADR-0018, section 4). Until a build with one is Proven, a per-size set is compiled only for an app that has opted in, and the default flip covers the single-size set alone. Which build carries a per-size set, and when, is open.

## 15. The observation runs

### The first run (R5)

**Made on 2026-12-22 as R5** (oracle workflow run 51082625614: 42 seconds of job time, all 22 catalogs compiled; the answers are in section 14). One run of the oracle workflow in the private test repository (`RUN`; ADR-0018, section 7). It compiles generated catalogs with the cloud job's recipe [R3], each differing from another in one thing, and keeps every output with its `assetutil --info` dump. No input is art of an app; all are generated. The artifact stays private, and this file records what it shows.

| Catalog | Differs from | Answers |
| --- | --- | --- |
| A: one colour set, `srgb` | — | the minimum container, `KEYFORMAT` without images |
| B: A with a second colour | A | tree growth, entry order, identifiers |
| C: one image set, one opaque RGB PNG at 1x | — | the bitmap payload at its simplest (2, 3, 6) |
| D: C at 2x; E: C at 3x; F: C with 1x, 2x and 3x | C | the scale fields and TLVs |
| G: C with an RGBA PNG with transparent pixels | C | premultiplication, byte order, the opaque flag |
| H: C with a grey PNG; I: C with a palette PNG | C | how inputs of other colour types are stored |
| J: C with an image whose height is not a multiple of 341 (say 700 × 700) | C | `KCBC` chunking |
| K: a single-size app icon, opaque full colour | — | the icon (already in S1); with it, the loose PNGs |
| K2: K with an RGBA icon that has transparent pixels, as an observation only, since App Store Connect refuses such a 1,024 px icon | K | premultiplication inside `Assets.car` (question 2), and the `CgBI` bytes of `actool`'s loose PNGs (question 11) |
| L: K with `--target-device iphone` only | K | question 10 |
| M: the per-size app icon set of Flutter's template (generated pixels, the template's `Contents.json`) | K | question 1 |
| N: A + C + K in one catalog | A, C, K | attribute order, dimension2, block order |
| O: C with an empty 2x and 3x slot in `Contents.json` | C | empty slots |
| P: N compiled twice | N | determinism for catalogs without appearances |
| Q: 600 colour sets named `c000` to `c599`, with generated values | — | trees bigger than one node (question 9), and enough `NameIdentifier` values to test how they are derived (question 4) |
| S: C with an `sRGB` chunk (rendering intent 0) | C | whether an `sRGB` chunk changes `actool`'s output: the closed list lets one in (section 1), and it was never observed |

Inputs that the closed list does not include are in the same run as X1 (16 bits per channel), X2 (an ICC profile with Display P3 primaries) and X3 (`gAMA` without `sRGB`). Section 1 says what each did.

### The second run (R6)

**Made on 2026-12-23 as R6** (oracle workflow run 51264961054: 38 seconds of job time). The same generator, recipe and privacy as R5. C is the control, and its `Assets.car` is byte-identical to R5's.

| Catalog | Differs from | Answers |
| --- | --- | --- |
| C: as in R5 | — | the control |
| T1 to T8: grey, RGB, RGBA and palette images with an alpha channel or a `tRNS`, used by some pixels or by none (section 1, "Transparency") | C | 16, 17 |
| T9: a single-size app icon, grey with alpha | — | 16: the bytes of a pixel, since `actool` writes lzfse for icons |
| P8, and P1, P2, P4: one two-colour palette image with 8, 1, 2 and 4-bit indices | P8 | 18 |
| G8, and G1, G2, G4: one black and white image as grey of 8, 1, 2 and 4 bits | G8 | 18 |
| SG, SGC, GC: C with `gAMA` 45,455 beside `sRGB`, `sRGB` and `cHRM`, and `cHRM` | C | 19 |
| SBIT8, SBIT565: C with `sBIT` 8, 8, 8 and 5, 6, 5 | C | 20 |
| EXIF1, EXIF6: C with `eXIf` orientation 1 and 6 | C | 20 |
| EMPTY, EMPTY-APP: a catalog with no set, compiled as a bundle's and as the app's | — | 21 |
| NOIMG, NOIMG-APP: sets whose slots name no file, compiled as a bundle's and as the app's | — | 21 |

### To carry in the first compare-mode run

So that no separate observation run is needed (the maintainer, 2026-12-23), the first compare-mode run (ADR-0018, section 8, step 7) also compiles these with `actool`, with A, C, H, K, N and T1 as controls. D, L and Q are compared as R5 recorded them. The run keeps `actool`'s files, its exit code and message, and the `assetutil` dumps for all of them. A case then moves into scope by the rule of section 14, "The decision after R6". The run is prepared (ADR-0018, section 3, "As built"), and has not been made.

**Out of scope today,** so winCode refuses them and nothing of its own is compared. The numbers are those that section 14 uses, so they skip some:

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 1 | A single-size app icon in 8-bit opaque grey, with several levels | its source, decoded (lzfse, as for T9) | the bytes per pixel and the row length of opaque `GA8 ` in lzfse |
| 2 | Image sets of 2-bit and 4-bit grey that hold every level, each with an 8-bit grey image of the same levels (× 85 and × 17) | the 8-bit one, byte for byte | the levels between black and white |
| 3 | C with one more PNG in the set folder, which no `Contents.json` names | C | whether the file changes anything |
| 4 | C with a `.DS_Store` in the top folder and in the set folder | C | the same |
| 5 | C with its image set moved into a subfolder without `Contents.json` | C | whether the folder counts, and the asset's name |
| 6 | An app catalog with a colour set and an app icon set that names no file | A | whether the empty set adds anything to `Assets.car` or to the partial `Info.plist` |
| 7 | A colour set and an image set, both named `Image` | A, C | what two sets with one name give |
| 8 | A per-size app icon set with Flutter's 19 entries, every icon grey with alpha | its sources, decoded | the row padding of `GA8 ` in lzfse: M's 180 px icon is stored on its own in lzfse, and 2 × 180 = 360 bytes is no multiple of 32. Also whether atlases of grey icons are `GA8 ` |
| 9 | A per-size app icon set with two entries: phone `20x20` at 2x (40 px) and phone `29x29` at 3x (87 px) | its sources, decoded | the chunk cut of small images. In M a 60 px icon alone on its page gave a page of 64 × 64, so these should give pages of 44 and 91 rows (inferred). At 44 rows the three rules of section 10 differ |
| 10 | N, and an image set of grey with alpha, 50 × 48 pixels, each at the deployment targets 13.0, 15.0 and the newest the SDK supports (26.5 with Xcode 26.6's iphoneos SDK [R1]) | the same catalog at 15.0 | what the target changes besides its own field: the header's numbers, `KEYFORMAT`, the compression, the loose PNGs. If a target gives lzfse for image sets, they also show the chunk cut at 48 rows and the row padding of `GA8 ` (2 × 50 = 100 bytes) |
| 11 | A with alpha 0.5 | A | how such an alpha is stored, and whether it changes the other components |
| 12 | A with a component of 1.2 and one of −0.1 | A | whether `actool` refuses, clamps or stores them |
| 14 | K with its app icon set named `BrandIcon`, asked for by that name | K | the names of the loose PNGs and the values in the partial `Info.plist` |
| 15 | K with a second app icon set, `BrandIcon`, that is not asked for | K | whether the second set is stored, and whether it gives loose PNGs |
| 16 | K with `--target-device ipad` alone, an iPad-only app | K, L | the renditions, the loose PNGs and the partial `Info.plist` |
| 17 | H's levels as an RGB PNG, and T1's pixels as an RGBA PNG | H, T1, byte for byte | whether grey pixels in a colour PNG are stored as `GA8 ` or as `ARGB` |
| 23 | A with another `author`, and A without `info` | A, byte for byte | whether `info` changes anything |

**The others.** winCode compiles 13, 18, 21 and the 127-byte names of 20, and compare mode compares those as any other. It refuses 19, 22 and the 130-byte names of 20, which are past a limit of section 1:

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 13 | Two colour sets, `Badge` and `BadgeLarge` | A | the order when one name starts the other |
| 18 | A 2-bit palette image with 4 colours and a 4-bit one with 16, each with an 8-bit image of the same pixels | the 8-bit one, byte for byte | palettes with more than two colours |
| 19 | A with a set name that is not ASCII, and C with such a file name | A, C | how the name is stored, in the facet and in the header |
| 20 | A with a set name of 127 and of 130 bytes, and C with file names of those lengths | A, C | what happens at the end of the 128-byte field |
| 21 | Two colour sets, `ColourA` and `c354`. R5 gave both the identifier 5976 | A, Q | what `actool` does when two names of one catalog get the same identifier |
| 22 | 49 colour sets: Q's `c000` to `c048` | Q | the count of the block table just past 255 blocks. The file has 258, and the rule of section 3 gives 264 pairs |

**Mistakes, near mistakes and another region** (added in draft 4). winCode refuses 24 to 35 today (section 1), and nothing of its own is compared. Each is one small catalog, 28 one for each form. **For each, the run records `actool`'s exit code and its message as well as its files,** because the compiler stops the user only where `actool` does. Catalog 35 can lift the limit on the development region (section 14):

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 24 | C with a 2x entry whose named file is not there | C | whether `actool` stops, and whether it still stores the 1x image |
| 25 | A and C in one catalog, the image set's `Contents.json` cut off before its last brace | A | whether `actool` stops, and whether it still stores the colour |
| 26 | C with a 2x entry whose PNG is cut off in the middle of its `IDAT` | C | the same as 24, for a damaged PNG |
| 27 | C with its PNG replaced by a JPEG of the same picture, still named `image.png` | C | whether `actool` goes by the name or by the content, and what it stores |
| 28 | A with its red component given as `"0xFF"`, as `"255"`, as `"0.2"` and as `"1"`: four catalogs, so that a form that stops `actool` does not hide the others | A: byte for byte for `"0.2"`, since A has `"0.200"`; the stored red for the others | how each form is read. `"1"` could mean 1.0 or 1 of 255 |
| 29 | C with a second 1x entry, which names another PNG of the same size | C | whether `actool` stops, and which of the two it stores |
| 30 | C with a 2x entry that names the same file as the 1x one | C and D, whose renditions these should be | whether one file can fill two slots |
| 31 | C with its `Contents.json` naming `Image.png`, while the file is `image.png` | C | whether `actool` finds the file, and which of the two names it stores. The run also records whether the runner's disk ignores case, because the answer holds only for such a disk |
| 32 | C with its file named `image.PNG`, in the folder and in `Contents.json` | C | whether the suffix's case matters |
| 33 | K compiled as a package's catalog, with the recipe's package form and so without `--app-icon` | K | whether the icon is stored, and whether there are loose PNGs and keys in the partial `Info.plist` |
| 34 | K with a PNG of 512 × 512 pixels in its one `1024x1024` entry | K | whether `actool` stops, stores the image as it is or scales it, and what the size list and the loose PNGs hold |
| 35 | N with `--development-region fr` | N, byte for byte, the loose PNGs and the partial `Info.plist` included | whether the region changes any output |

**No catalog answers these:** a tree without entries, because none is known to give one; and the version numbers of another Xcode, which the format-watch run shows.
