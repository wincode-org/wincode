# Assets.car: the format spec of the catalog compiler

Status: draft 12, 2026-12-25. Written by the A side for ADR-0018. Draft 0 (2026-12-20) was written from the public sample alone. Draft 1 (2026-12-22) added the observation run of ADR-0018, section 7 (R5), and the maintainer's decisions that followed it. Draft 2 (2026-12-23) added a second, smaller run about PNG inputs and empty catalogs (R6), and the maintainer's decision of that day on the closed list. Draft 3 (2026-12-23) added no run. It answered the questions that work order step 4 raised, corrected the chunk cut (section 10), and recorded the maintainer's limits for steps 4 and 5 (section 1, "Until observed"). Draft 4 (2026-12-23) added no run either. It recorded what is out of scope for good and when the compiler stops the user (section 1), said what the observed files show about the development region and about icons of another size (section 14, questions 36 to 38), corrected section 11 on premultiplied icons, and added twelve entries to the first compare-mode run (section 15). Draft 5 (2026-12-23) added that run (R7). It answered the questions that the run settles (section 14, "Questions answered by the first compare-mode run"), corrected what sections 9 and 10 said about small images, moved cases into scope by the standing rule (section 14, "The decision after R7"), recorded the maintainer's six decisions on what the run left open (section 14, "Six decisions after R7"), planned eight catalogs for Part B's run (section 15), and told the B side what to change (section 14). Draft 6 (2026-12-24) added no run. It recorded two decisions of the maintainer that made rules of draft 5 narrower, about a broken `Contents.json` and about `.PNG` (section 14, "Two corrections to draft 5"), and planned 25 more numbers for Part B's run (section 15). Draft 7 (2026-12-24) added that run (R8): what `actool` does with catalogs 36 to 68, and what Apple's loader does with winCode's files. It moved cases into scope by the standing rule (section 14, "What moves after R8"), recorded the maintainer's decisions of the same day on what that rule does not settle (section 14, "Decisions after R8"), and told the B side what to change for the compiler's version 3 (section 14). Draft 8 (2026-12-24) added no run. It answered the B side's questions about the per-size icon set from the files already observed (section 14, "Questions before the per-size step"), wrote its 19 entries and its four size lists out in full (sections 1 and 9), described a second list that milestone 1 is to support (section 1), recorded what build 21 showed, and planned the third observation run (section 15). Draft 9 (2026-12-24) added that run (R9). It answered catalogs 69 to 90 (section 14, "Questions answered by the third observation run") and recorded the maintainer's decisions about them ("Decisions after R9"). It took the second per-size list into scope, with everything about it (sections 1 and 9), and corrected two rules: what an icon's index is (section 9), and how `actool` cuts a payload into chunks (section 10). It said what step B, the lzfse encoder, has to give (section 12), and what the B side changes for the compiler's version 4 (section 14). Draft 10 (2026-12-24) added no run. It recorded three decisions of the maintainer (section 14, "Three decisions after draft 9"): an app icon set with the 25 entries that is not asked for is left out like one with 19 (section 2), the compiler keeps its own chunk cut (section 10), and the message about the `ios` setting of flutter_launcher_icons says "probably" (section 1). Draft 11 (2026-12-25) took one answer from the third compare-mode run (R10): what `assetutil` prints as `Opaque` is not always the flag that the file holds (section 10). The compiler changes nothing for it (section 14, "The one difference of the third compare-mode run"). This draft takes a second answer from it: Apple's loader reads `bvx2` and `bvxn` blocks in image sets (section 12). It also says that compare mode has the rule that draft 11 asked for (section 14). The compiler changes nothing for either.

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
| R7 | The first compare-mode run: oracle workflow run 51404417851 (2026-12-23, commit `d61e951` of the private test repository's compare branch, Xcode 26.6 (17F113), `actool` 24765, `assetutil` 975.20, macOS 26.7.3). `actool` compiled 75 generated catalogs with the cloud job's recipe: 55 for the numbered entries of section 15's last lists, some with the image they are compared with; the 6 controls; and 14 more that winCode compiles. It exited 0 for 73 and 1 for two (25 and 34), and 71 gave an `Assets.car`. Its controls A, C, H, K and N are byte-identical to R5's, and T1 to R6's | Private, as R5's |
| R8 | The second compare-mode run: oracle workflow run 51573920184 (2026-12-24, commit `b4a6b2b` of the private test repository's second compare branch; Xcode, `actool`, `assetutil` and macOS as in R7). **Part A:** `actool` compiled 111 generated catalogs: R7's 75, catalogs 36 to 68 of section 15 (two for 66 and for 68), and `small-images`. It exited 0 for 106 and 1 for five (25, 34, 40, 41 and 55), and 104 gave an `Assets.car`. Every file of R7's 75 catalogs came out byte-identical to R7's. **Part B:** a test app in the iOS 26.5 Simulator (iPhone 17 Pro) loaded 93 images and 77 colours by their names, from winCode's files and from `actool`'s (ADR-0018, section 3, rung 2). winCode's files were made by its compiler, version 2 | Private, as R5's |
| R9 | The third observation run: oracle workflow run 51633664849 (2026-12-24, commit `9acd7da` of the private test repository's third observation branch, Xcode 26.6 (17F113), `actool` 24765). `actool` compiled catalogs 69 to 90 of section 15 and M again, 23 compiles in all, with R5's recipe. It exited 0 for 22 and 1 for one (69), and those 22 gave an `Assets.car`. Its control M is byte-identical to R5's | Private, as R5's |
| R10 | The third compare-mode run: oracle workflow run 51681925036 (2026-12-24, commit `d8952d3` of the private test repository's third compare branch; Xcode, `actool`, `assetutil` and macOS as in R7). In its Part A `actool` compiled 50 catalogs, samples of winCode's compiler, version 5. It exited 0 for all, and 48 gave an `Assets.car`. In its Part B the test app loaded 103 images and 161 colours by their names, from winCode's files and from `actool`'s, in the same Simulator as in R8. **This file takes from it only what it shows about the opaque flag, about a per-size set of mixed kinds, and about the lzfse blocks that the loader reads.** The rest of its results is not recorded here yet | Private, as R5's |
| T | The A side's reader of these files: a private tool, written test first at two seams (reading a file; decoding an lzfse rendition with L's tool, built from source). Its tests check it against S1's values recorded here and against every `assetutil` dump of R5 and R6, and it stops on any byte it cannot account for. For draft 3 it also read the files of S2 and R1 to R4, which its tests do not cover. For draft 5 it was widened by four forms that R7 showed (section 10: a bitmap stored without compression, an lzfse bitmap without chunks, opaque grey in lzfse; and names that are not ASCII). With them it reads all 71 files of R7, and accounts for every byte of their bitmaps. For draft 7 it was widened by two more (section 10: deepmap2 in chunks, and the pixel format `GA16`). With them it reads all 104 files of R8, and accounts for every byte in the same way. For draft 9 it was widened by an atlas in one stream without chunks (section 10). With it, it reads all 22 files of R9, in the same way | Private, outside every repository |
| B21 | Build 21 (2026-12-24; ADR-0018, section 4): the public sample with its app catalog from winCode's compiler, version 2. App Store Connect accepted it, and it was installed from TestFlight on an iPhone 15 with iOS 27.2.1 | ADR-0018, section 4, "Build 21" |
| F | The Flutter package flutter_launcher_icons 0.14.4 (MIT): `lib/ios.dart` and `lib/constants.dart` at the tag `v0.14.4`, and the files that this version wrote for a made-up project with an opaque RGB icon (2026-12-24, on Linux). Used only for the icon list, the PNGs and the setting that it writes, which are inputs of `actool` | https://github.com/fluttercommunity/flutter_launcher_icons |
| L | Apple's open-source lzfse, https://github.com/lzfse/lzfse, BSD-3-Clause, at commit `e634ca58` (2017-05-22) | Public |
| A1 | Apple's `actool(1)` and `assetutil(1)` manual pages | Public |
| A2 | Apple's Asset Catalog Format Reference (2018), for `Contents.json` | Public |
| A3 | Apple's patent family on CgBI: US 7,716,166 B2 (published as US 2008/0177769 A1) and its divisional US 8,195,622 B2, "Method and apparatus for simplifying the decoding of data" | https://patents.google.com/patent/US7716166B2/en, https://patents.google.com/patent/US8195622B2/en |
| A4 | The comments of Apple's engineer in the W3C PNG specification's issue 45, "Formalize Apple's CgBI chunk" (2025-11-05). Only Apple's own comments are a source; the other commenters' bit layout is not (section 11) | https://github.com/w3c/PNG-spec/issues/45 |
| P | The PNG specification (W3C), and RFC 1950 and 1951 (zlib, deflate) | Public |
| H1 | Hint source: dine-accord's `docs/` (MIT). Used only to decide what to observe, never cited as the source of a fact (ADR-0018, section 6) | https://github.com/MiloLug/dine-accord/tree/main/docs |

**Marks:**
- **Observed:** read directly from the bytes.
- **Inferred:** follows from observed numbers by arithmetic or comparison, with the check given.
- **Confirmed:** checked by T on every file where it applies: the 22 of R5 and the 2 of S1 ("24 catalogs"), against `assetutil`'s dump where it reports the field. T read R6's 25 files too, without a stop, and every rule this file states for "the 24 catalogs" holds in them as well. The two exceptions, TLV 1006 and the row length of `GA8 `, are described in section 10. Draft 3 speaks of "the 35 files": every distinct `Assets.car` of S1, S2 and R1 to R6. T reads 34 of them. The other is R4's rich catalog, which holds vector layouts that T does not know, so only its container was checked. Draft 5 adds the 71 files of R7. Every rule that this file states for "the 24 catalogs", "the 34 files" or "the 35 files" was checked on them too, and holds, except where section 9 or 10 says otherwise. Draft 7 adds the 104 files of R8, 71 of which are R7's again. Draft 9 adds the 22 files of R9.
- **The loader:** Apple's `UIImage(named:)` and `UIColor(named:)`, as the test app of Part B called them, in R8 and in R10. What this file says of the loader was seen in one Simulator, the same in both runs. On a device there is one observation: an iPhone found build 21's launch colour, by its name, in the compiler's file [B21].
- **Open:** not known; section 14 says what answers it.

No observed file and no excerpt of one is in this repository. Only facts about them are, as text.

Offsets count from 0. Each structure says its byte order. "LE" is little-endian, "BE" big-endian.

## 1. What the compiler reads (milestone 1)

The closed list of ADR-0018, section 1. Anything not on it makes the whole catalog out of scope.

**The catalog folder:** `<name>.xcassets`. Its `Contents.json`, when it has one, holds only `info` [S1 input]. The folder itself may lack a `Contents.json` (decision 2 of 2026-12-23, section 14: Flutter's template has none).

**`info`,** in the catalog folder's `Contents.json` and in every set's, is exactly `author` `xcode` and `version` 1. That is the only `info` that `actool` compiled in S1, R1, R2, R4, R5 and R6. R7 adds a `Contents.json` without `info`, and one other author: both change nothing (23). An `info` is therefore in scope when it is missing, or when it holds exactly an `author`, with any text, and `version` 1 (decision 1 after R7, section 14). That is for the catalog folder's `Contents.json` and for every set's. A group folder's has the rule above.

**Set types:** `<name>.appiconset`, `<name>.imageset` and `<name>.colorset`, directly in the catalog folder or in a group folder. Each set folder has a `Contents.json`.

**A group folder** leaves no trace: its sets are stored as if they lay in the catalog folder, under their own names, and the group's own name is stored nowhere. Every file is the control's in all eleven catalogs observed (R7, 5; R8, 58 to 64; R9, 73 to 75). In scope:
- **Where:** directly in the catalog folder, or inside another group folder, at any depth. Two and three levels were observed (59, 73). That a deeper one leaves no trace either is inferred, and accepted by decision 6 after R8.
- **Its name:** without a point, in ASCII or not (64). A folder with a point in its name is out of scope, whatever the suffix (decision 7 after R8), because the suffix may name a kind of set that this file does not know. Observed all the same: a folder named `Group.v2` changed nothing (63).
- **Its `Contents.json`:** none, or one that holds an `info` and nothing else (60). Or an empty object, `{}` (75). The catalog folder's own may be `{}` as well (23).
- **What it holds:** image sets, colour sets (61), app icon sets (74), or nothing at all (58). 74 has the single-size set that is asked for, one folder down, and its files are K's, the loose PNGs and the partial `Info.plist` included. For a per-size set, for one that is not asked for, and further down it is inferred (decision 3 after R9).

Out of scope until observed: a group folder's `Contents.json` with any other key (a namespace, for example).

**Two sets with one name** are out of scope, also when one of them is in a group folder. R7 showed one such pair (section 7), which is not enough to know the form. One case is no such pair: an app icon set that was not asked for may have the name of an image set, because nothing of it is stored (R8, 51).

**Files and folders** (decision 2 of 2026-12-23):
- A file named `README.md` inside a set folder is ignored.
- **Ignored too, since R7:** a `.DS_Store` in the catalog folder or in an image set's folder (4), and a PNG in an image set's folder that no `Contents.json` names (3). `actool` warns about the PNG and not about the `.DS_Store`. The compiler does the same.
- **Ignored too, since R8:** an unnamed PNG whose name ends in `.PNG`, in an image set's folder (57), and a file whose name ends in `.txt`, in a group folder (62). `actool` gives no message for either, not even the warning that it gives for `.png`.
- **Out of scope until observed:** any other file that no `Contents.json` names (the `Contents.json` files themselves aside), a `README.md` outside a set folder among them, and any other folder without a `Contents.json`. The reason names the file or folder.

**`Contents.json` keys, as seen so far** (any other key or value is out of scope):

| Set | Keys and values seen | Source |
| --- | --- | --- |
| Group folder | `info` only, or no key at all | R8, 60; R9, 75 |
| App icon, single size | `images`: one entry with `filename`, `idiom` `universal`, `platform` `ios`, `size` `1024x1024`; `info` | S1 input, R1 |
| App icon, per size | `images`: the 19 entries of Flutter's template, or the 25 of flutter_launcher_icons, each with `filename`, `idiom`, `scale` and `size`; `info`. "The per-size lists", below, has both in full, and says what is in scope. In milestone 1, as its second step | R5 input M; R3 and R4 (the template itself); R7, 8; R9, 76 to 90 |
| Image set | `images`: entries with `filename`, `idiom` `universal`, `scale` `1x`, `2x` or `3x`; `info` | S1 input (2x), R2 (1x, 2x, 3x) |
| Colour set | `colors`: one entry with `idiom` `universal` and `color`, holding `color-space` `srgb` and `components` (`red`, `green`, `blue`, `alpha`) as strings in one of the forms of section 10, "The colour payload"; `info` | S1 input, R2, R5, R7, R8, R9 |

The `appearances` key (seen in the S1 plugin catalog's input) is milestone 2.

**The per-size lists** (the app icon set that is asked for). Two are in scope: the 19 entries of Flutter's template, and the 25 of flutter_launcher_icons. "Pixels" is the width and the height of the file. "Index" is the icon's number in `Assets.car`. **It is the rank of the entry's size among the sizes of its own list,** so one size can have another index in the other list (section 9).

**Flutter's template** (3.47.5): 19 entries over 15 files.

| | `idiom` | `size` | `scale` | Pixels | Index | `filename` in the template |
| ---: | --- | --- | --- | ---: | ---: | --- |
| 1 | `iphone` | `20x20` | `2x` | 40 | 1 | `Icon-App-20x20@2x.png` |
| 2 | `iphone` | `20x20` | `3x` | 60 | 1 | `Icon-App-20x20@3x.png` |
| 3 | `iphone` | `29x29` | `1x` | 29 | 2 | `Icon-App-29x29@1x.png` |
| 4 | `iphone` | `29x29` | `2x` | 58 | 2 | `Icon-App-29x29@2x.png` |
| 5 | `iphone` | `29x29` | `3x` | 87 | 2 | `Icon-App-29x29@3x.png` |
| 6 | `iphone` | `40x40` | `2x` | 80 | 3 | `Icon-App-40x40@2x.png` |
| 7 | `iphone` | `40x40` | `3x` | 120 | 3 | `Icon-App-40x40@3x.png` |
| 8 | `iphone` | `60x60` | `2x` | 120 | 4 | `Icon-App-60x60@2x.png` |
| 9 | `iphone` | `60x60` | `3x` | 180 | 4 | `Icon-App-60x60@3x.png` |
| 10 | `ipad` | `20x20` | `1x` | 20 | 1 | `Icon-App-20x20@1x.png` |
| 11 | `ipad` | `20x20` | `2x` | 40 | 1 | `Icon-App-20x20@2x.png` |
| 12 | `ipad` | `29x29` | `1x` | 29 | 2 | `Icon-App-29x29@1x.png` |
| 13 | `ipad` | `29x29` | `2x` | 58 | 2 | `Icon-App-29x29@2x.png` |
| 14 | `ipad` | `40x40` | `1x` | 40 | 3 | `Icon-App-40x40@1x.png` |
| 15 | `ipad` | `40x40` | `2x` | 80 | 3 | `Icon-App-40x40@2x.png` |
| 16 | `ipad` | `76x76` | `1x` | 76 | 5 | `Icon-App-76x76@1x.png` |
| 17 | `ipad` | `76x76` | `2x` | 152 | 5 | `Icon-App-76x76@2x.png` |
| 18 | `ipad` | `83.5x83.5` | `2x` | 167 | 6 | `Icon-App-83.5x83.5@2x.png` |
| 19 | `ios-marketing` | `1024x1024` | `1x` | 1,024 | 8 | `Icon-App-1024x1024@1x.png` |

**The list of flutter_launcher_icons** [F] (R9, 80): 25 entries over 21 files. Milestone 1 supports it as well (the maintainer, 2026-12-24), because many Flutter apps have it. Version 0.14.4 writes it, in this order, when the app has no dark and no tinted icon. The six entries that Flutter's list does not have are in bold.

| | `idiom` | `size` | `scale` | Pixels | Index | `filename` as the package writes it |
| ---: | --- | --- | --- | ---: | ---: | --- |
| 1 | `iphone` | `20x20` | `2x` | 40 | 1 | `Icon-App-20x20@2x.png` |
| 2 | `iphone` | `20x20` | `3x` | 60 | 1 | `Icon-App-20x20@3x.png` |
| 3 | `iphone` | `29x29` | `1x` | 29 | 2 | `Icon-App-29x29@1x.png` |
| 4 | `iphone` | `29x29` | `2x` | 58 | 2 | `Icon-App-29x29@2x.png` |
| 5 | `iphone` | `29x29` | `3x` | 87 | 2 | `Icon-App-29x29@3x.png` |
| 6 | `iphone` | `40x40` | `2x` | 80 | 3 | `Icon-App-40x40@2x.png` |
| 7 | `iphone` | `40x40` | `3x` | 120 | 3 | `Icon-App-40x40@3x.png` |
| 8 | `iphone` | **`57x57`** | `1x` | 57 | 5 | `Icon-App-57x57@1x.png` |
| 9 | `iphone` | **`57x57`** | `2x` | 114 | 5 | `Icon-App-57x57@2x.png` |
| 10 | `iphone` | `60x60` | `2x` | 120 | 6 | `Icon-App-60x60@2x.png` |
| 11 | `iphone` | `60x60` | `3x` | 180 | 6 | `Icon-App-60x60@3x.png` |
| 12 | `ipad` | `20x20` | `1x` | 20 | 1 | `Icon-App-20x20@1x.png` |
| 13 | `ipad` | `20x20` | `2x` | 40 | 1 | `Icon-App-20x20@2x.png` |
| 14 | `ipad` | `29x29` | `1x` | 29 | 2 | `Icon-App-29x29@1x.png` |
| 15 | `ipad` | `29x29` | `2x` | 58 | 2 | `Icon-App-29x29@2x.png` |
| 16 | `ipad` | `40x40` | `1x` | 40 | 3 | `Icon-App-40x40@1x.png` |
| 17 | `ipad` | `40x40` | `2x` | 80 | 3 | `Icon-App-40x40@2x.png` |
| 18 | `ipad` | **`50x50`** | `1x` | 50 | 4 | `Icon-App-50x50@1x.png` |
| 19 | `ipad` | **`50x50`** | `2x` | 100 | 4 | `Icon-App-50x50@2x.png` |
| 20 | `ipad` | **`72x72`** | `1x` | 72 | 7 | `Icon-App-72x72@1x.png` |
| 21 | `ipad` | **`72x72`** | `2x` | 144 | 7 | `Icon-App-72x72@2x.png` |
| 22 | `ipad` | `76x76` | `1x` | 76 | 8 | `Icon-App-76x76@1x.png` |
| 23 | `ipad` | `76x76` | `2x` | 152 | 8 | `Icon-App-76x76@2x.png` |
| 24 | `ipad` | `83.5x83.5` | `2x` | 167 | 9 | `Icon-App-83.5x83.5@2x.png` |
| 25 | `ios-marketing` | `1024x1024` | `1x` | 1,024 | 11 | `Icon-App-1024x1024@1x.png` |

- **The files** are named `<prefix>-<size>@<scale>.png`. The prefix is `Icon-App`, so by default the shared icons have the template's own names. Each file has exactly its entry's pixels, and an opaque RGB icon gives 8-bit RGB PNGs with no other chunk than `IHDR`, `IDAT` and `IEND`. For a flavor, the set and the prefix are both `AppIcon-<flavor>` (read in the source, not tried).
- **The `Contents.json`** is JSON on one line, without a line break at its end. An entry's keys are `size`, `idiom`, `filename`, `scale`, and the `info` is `version` 1 and `author` `xcode`.
- **With a dark or a tinted icon** the package writes another list, with the idiom `universal` and `appearances`. That is milestone 2.

**In scope,** the same for both lists:
- **exactly these entries,** each once, **in any order.** M's entries in the reverse order give M's files (85). For the 25 this is inferred (decision 5 after R9);
- **every entry names a file, the file is there, and it is a PNG of exactly the entry's pixels;**
- **one file may stand in several entries** when it has the pixels of each. In both lists the phone's and the pad's entry of one size and scale already share a file (in the template 1 and 11, 3 and 12, 4 and 13, 6 and 15). It may also be one of another size and scale: 89 names one file of 120 pixels in the phone's `40x40` 3x and `60x60` 2x entries. Each entry still gives a rendition of its own, with the name and the pixels of the file that it names;
- **every form of PNG that is in scope below.** Three kinds of set were observed, and all have the same structure: opaque colour (M, 80), grey with transparency (R7, 8) and colour with transparency (90). A set that mixes kinds stores each icon by its own pixels, as an image set does. R10 has one with four kinds: opaque grey, grey with transparency, colour with transparency and opaque colour. Each icon has the pixel format and the opaque flag of its own file's pixels;
- **both devices, or one alone** (76, 77, 81, 82), and **every deployment target from 13.0 to 26.5** (78, 79, 83, 84). One device alone changes no file (section 2), and the target changes only its own text (section 4).

**What does not matter:**
- **The order of the keys inside an entry.** The template writes `size`, `idiom`, `filename`, `scale`, and M's file has them sorted by name. Both give the same structure: confirmed.
- **The files' names.** Any ASCII name, except one that ends in `.PNG`: that was observed for a single-size set only (56), so here it stays out of scope. Only the renditions' headers hold the name (section 10).

**Out of scope, and a probable mistake** (decision 6 after R9): an entry of a list above whose file has other pixels, that names no file, or whose file is not there. The report names the entry (idiom, size and scale), and the file when it has one, with the pixels found and the pixels wanted. `actool` stops at none of the three: it leaves the icon out (86 to 88; the table of probable mistakes, below).

**Out of scope: every other per-size list** (decision 9 after R9). The reason says which entries are missing and which are extra. It compares with the list above that has fewer of both together, and with Flutter's when both have as many. An entry that stands twice is an extra one. `actool` compiles such a list, with a warning for each size that is required and missing (R7, 9).

**`actool`'s notices.** It compiles both lists with exit 0 and without a warning, but it says of some entries that they apply only to old versions of iOS:

| Entries | Applies only to | Given for |
| --- | --- | --- |
| the pad's `76x76` 1x (both lists) | iPad apps for iOS before 10.0 | both devices, and the iPad alone |
| the phone's `57x57` 1x and 2x (the 25) | iPhone apps for iOS before 7.0 | both devices, and the iPhone alone |
| the pad's `50x50` 1x and 2x, and `72x72` 1x and 2x (the 25) | iPad apps for iOS before 7.0 | both devices, and the iPad alone |

So the 25 entries give seven notices, one for each of these. None is given when the set is not the one asked for (48). The target does not change them (78, 79, 83, 84). The compiler does not repeat the one about 76 × 76 (decision 1 before the per-size step, section 14), because the user can do nothing about it: the entry is Flutter's own. The other six are the same case, with the package's own entries, so it does not repeat them either.

**When the package's `ios` setting is a name** and not `true`: out of scope, and a probable mistake with a message of its own (decision 10 after R9). Read in the package's source, `lib/ios.dart` at 0.14.4, and seen in the files that it wrote for `ios: "LauncherIcon"` [F]. Call the name `<name>`:

| What the package does | Where |
| --- | --- |
| It writes the 21 pictures, named `<name>-<size>@<scale>.png` | into `AppIcon.appiconset`, beside the pictures that are there |
| It writes the `Contents.json` with the 25 entries, which name those pictures | into `<name>.appiconset`, a set that it creates and that holds nothing else |
| It writes `<name>` as the app icon name (`ASSETCATALOG_COMPILER_APPICON_NAME`) | into the project file, from the first build configuration on that is based on an `.xcconfig` file. In Flutter's template (3.47.5) that reaches all three of the app |

- **So** the app asks for `<name>`, and every file that this set names is missing there. The whole set without a file was not tried with `actool`. With one file missing, `actool` leaves that icon out (88), and a single-size set without its file gives an app without an icon (43).
- **How to recognise it:** an app icon set, not named `AppIcon`, whose `Contents.json` names files, none of which is in its folder, while every one of them is in the `AppIcon.appiconset` beside it. That is enough for the message below. The prefix, the number of entries and the name asked for need not be checked: the sign is the same with a dark or tinted icon, and when the project file still asks for `AppIcon`.
- **The sign does not prove the cause.** A set that was copied by hand can look the same, for example when a `Contents.json` was copied into a new set without its pictures. So the message keeps what the compiler sees apart from what it supposes (decision 3 after draft 9).
- **What the message says,** in the compiler's words:
  - **As a fact:** the set `<name>` names files, none of them is in its folder, and all of them are in the `AppIcon.appiconset` beside it. So the icon `<name>` has no pictures.
  - **As a guess, with the word "probably":** flutter_launcher_icons was probably run with `ios: "<name>"`. That setting puts the pictures into `AppIcon.appiconset` and only their list into `<name>.appiconset`. The message never says that the package was run, or that the setting did this here.
  - **How to fix it:** put the files that the set names into `<name>.appiconset`. Move them, or copy them when `AppIcon` names them too. That is right for both causes.
- **After a run of the package** the files are `<name>-*.png`, and `AppIcon` does not name them. Once they are moved, `<name>` is a complete set of the 25 entries, and `AppIcon` is again what it was before.
- **The other way,** `ios: true` and a second run of the package, replaces the pictures of `AppIcon` and sets the name back to it. It leaves the files `<name>-*.png` and the folder `<name>.appiconset` behind, and both keep the catalog out of scope until the user deletes them.
- **Not a mistake:** `ios: "AppIcon"`. Then pictures and list land in one folder, with the prefix `AppIcon`. A flavor's do as well.

**Until observed** (the maintainer's limits for work order steps 4 and 5, 2026-12-23). A catalog past one of these is out of scope. The reason names the limit, and the set or file that is past it. The deployment target and the number of names belong to no single set or file, so there the reason gives the value.

| Limit | What was observed |
| --- | --- |
| The minimum deployment target is from 13.0 to 26.5, both included. It is written as one, two or three whole numbers with points between them, without leading zeros. They are compared as numbers, and a missing one counts as 0 | 13.0, 15.0 and 26.5 (R7; with both per-size lists R9, 78, 79, 83 and 84), `15` and `15.0.1` (R8, 68). Only the target's own text differs between them, and it is stored as it was given (section 4). Between them it is inferred, and accepted by decision 1 after R7 |
| An `info` has `version` 1 | The authors `xcode` and `someone`, and no `info` at all. All give the same files (23). Any author is accepted by decision 1 after R7 |
| A colour's components and its alpha have one of the forms of section 10, "The colour payload" | The forms and values listed there |
| Set names and PNG file names are ASCII | Two names that are not (19). Their form is known only for those two (section 7) |
| A colour PNG with only grey pixels is one of the forms marked in scope with the PNG files, below | Those forms (R7, 17; R8, 36, 37, 66 and 67) |
| A colour PNG whose only pixels that are not grey are fully clear is of colour type 6, at 8 bits, with no colour chunk or only an `sRGB` one (below) | One such image (R8, 39) |
| A file holds at most 126 names: its image sets, its colour sets and its app icon set, as many as `FACETKEYS` has entries | 49 names in one node of each tree (22), and 600 names in trees of more nodes (Q; section 3) |

**Lifted by R7, or by the decisions after it** (sections 2, 3 and 10 have the forms):
- **The development region:** any, or none. `en`, `fr` and none were observed, and none of them changes anything (section 14, questions 36 and 37).
- **The number of blocks:** no limit of its own. The number of names has one instead (above).
- **The devices:** both, `iphone` alone, or `ipad` alone (16; with both per-size lists R9, 76, 77, 81 and 82).
- **The app icon set's name:** any ASCII name, `BrandIcon` was observed (14). An app icon set that is not the one asked for is ignored (15; section 2).
- **The length of names:** an ASCII name of more than 127 bytes is cut in the rendition's header and whole in `FACETKEYS` (20).
- **The order of names:** when one name starts another, the shorter one comes first. Confirmed for colour sets and for image sets (13).

**What R7 showed of the inputs never observed before** (the number is that of the catalog in section 15).

**In scope now:**
- a colour component as `"0.2"`, `"0xFF"`, `"255"` or `"1"` (28; section 10 says what each means);
- two entries of one image set, at different scales, that name the same file (30): one rendition for each, as if the file were there twice;
- a file of an image set whose name ends in `.PNG` (32). `actool` compiles it and warns that the suffix is not valid. The compiler does the same. This holds for image sets only (section 14, "Two corrections to draft 5");
- an image set with an entry whose named file is not there, when at least one other entry's file is (24; decision 3 after R7). The entry counts as one that names no file, and a warning names the missing file. `actool` does the same;
- an app icon set in a catalog that is not compiled as the app's (33), when it is the only set in that catalog: nothing is stored for it, so the result is that of a catalog that holds no image (section 2). Beside other sets in such a catalog it was not observed, and is out of scope. Section 2 says the same.

**In scope since R8:**
- a single-size app icon whose file's name ends in `.PNG` (56). `actool` compiles it, stores that name, and warns that the file has no valid extension. The compiler does the same. A file of a per-size set with such a name was not observed;
- an image set whose entries name no file, beside sets that have something to store (53). It adds nothing, and `actool` gives no message;
- the group folders and the ignored files above, and the app icon sets of section 2.

**In scope since R9:**
- an alpha with one or two digits after the point (70, 71; section 10);
- a group folder whose `Contents.json` is `{}` (75), and an app icon set in a group folder (74);
- both per-size lists, in the forms above.

**Still out of scope:**
- two entries of one image set at the same scale, of which only one names a file. A probable mistake (below), in both orders (decision 4 before the per-size step, section 14). With the empty entry first (R8, 65), `actool` stores nothing for the other one. This was the set's only file, so no `Assets.car` was written, with exit 0 and a warning that, in this file's words, the set has an entry that belongs nowhere. The other order, with the empty entry second, was not observed;
- a file named `.png` that is a JPEG (27). `actool` goes by the content and stores the picture without a message. Its pixels could not be read (deepmap2), and winCode has no JPEG decoder;
- two entries of one image set at the same scale that both name a file (29). `actool` stores the first and warns about the other. A probable mistake (below; decision 4 after R7);
- a `filename` that differs from the file's own name only in upper and lower case (31). On a disk that ignores case, `actool` still says that the file does not exist. So names are compared letter for letter, as the compiler does, and this is a missing file. In 31 it was the set's only one.

**Out of scope for good** (decision 1 before the first compare-mode run, section 14). These wait for no observation, and no catalog is made for them:
- a set's `Contents.json` whose `images` or `colors` list is missing or empty. A list whose entries name no file is another case (section 2);
- a `Contents.json` in which one object holds the same key twice;
- a `Contents.json` that starts with a byte order mark;
- a `filename`, or a symbolic link, that leads outside the set folder.

**When the compiler stops the user** (decision 2 before the first compare-mode run, section 14): only where `actool` was observed to stop. The icon's size goes one step further, from the four sizes observed to every other one (decision 1 after R8, decision 1 after R9). These are four cases:

| Input | What `actool` does | Observed with |
| --- | --- | --- |
| An app catalog without an app icon set of the name asked for | exits 1 with an error | EMPTY-APP (section 2) |
| A set's `Contents.json` that is cut off: the file ends before its JSON is complete | exits 1 with an error that names the set. It still writes the files of the other sets | 25: an image set's, cut off before its last brace |
| A set's `Contents.json` of 0 bytes | the same, with the same error | R8, 55: an image set's |
| A single-size app icon, in the set that was asked for, whose PNG is not 1,024 × 1,024 pixels, square or not | exits 1. It warns that the image has the wrong size, then gives the error that the set of the name asked for has nothing it can use. It writes no `Assets.car` | 512 × 512 (34), 1,023 × 1,023 and 2,048 × 2,048 (R8, 41 and 40), and 1,024 × 512 (R9, 69), all with the same messages. For every other size it is inferred |

**A cut-off file and an empty one are the only forms of broken JSON that stop the user** (section 14, "Two corrections to draft 5" and "Decisions after R8"). Empty means 0 bytes: a file that holds only spaces or line breaks was not observed. The others go to the cloud job like any out-of-scope catalog:

| Broken `Contents.json` | Out of scope | A probable mistake |
| --- | --- | --- |
| A set's, with any other syntax error. A comma after the last entry is one, although `actool` reads such a file (R8, 54; decision 3 after R8). A file that is cut off inside a text and then has a line break is one too: the line break inside the text is the error, and it comes before the file's end | yes | yes, with the line |
| A set's, that is not UTF-8 | yes | no |
| The catalog folder's own, or a group folder's, broken in any way, cut off and empty included | yes | no |

In each of the four cases that stop the user, the compiler stops with a message in its own words that names the set or the file. Any other input that the compiler cannot take is out of scope, and goes the way of every out-of-scope catalog (ADR-0018, section 1). These are also reported as **probable mistakes**, because the user most likely did not mean them. The report names the file:

| Input | What `actool` does |
| --- | --- |
| An image set in which no named file is there, so that it is left with no image | In 31, the only set of its catalog: exits 0, warns, and writes no `Assets.car`. Beside a colour set (R8, 42): exits 0, warns, and every file is the one that the colour set alone gives |
| An app icon set whose named file is not there | Beside a colour set (R8, 43): exits 0, warns, and stores the colour alone. The partial `Info.plist` is empty and there is no loose PNG, so the app has no icon |
| Two entries of one image set at one scale that both name a file (29) | exits 0, warns, and stores the first |
| Two entries of one image set at one scale, of which only one names a file, in either order | The second one names it (R8, 65): exits 0, warns, and leaves that file out. The first one names it: not observed |
| A syntax error in a set's `Contents.json`, other than a file that is cut off or empty (above) | A comma after the last entry (R8, 54): exits 0 without a message, and every file is the control's. No other was observed |
| A damaged PNG (26) | exits 0 without any message, and stores an image of the size that the PNG's header gives. What it holds could not be read |
| A per-size set, asked for, in which a file has other pixels than its entry | The phone's `60x60` 2x file at 119 × 119 (R9, 86): exits 0, warns of the size and that the icon is required, and leaves the icon out. Section 2 says what is then missing |
| A per-size set, asked for, in which an entry names no file | The same entry (R9, 87): exits 0, warns only that the icon is required. Every file is 86's |
| A per-size set, asked for, in which a named file is not there | The same entry (R9, 88): exits 0, warns that the file does not exist and that the icon is required. Every file is 86's |
| A set that flutter_launcher_icons made with `ios: "<name>"` ("The per-size lists", above) | Not observed |

`actool` was not seen to stop at any of these, so the compiler does not either.

**PNG files** (ADR-0018, section 1, as amended on 2026-12-22 and 2026-12-23):
- **8 bits per channel:** any colour type, interlaced or not, with no colour chunk, or only an `sRGB` chunk. That includes opaque grey since R7. A colour PNG with only grey pixels has a rule of its own (below).
- **Nine more cases,** each exactly as it was observed. In each one, `actool`'s whole `Assets.car` is byte-identical to that of the plain control. None is interlaced and none has a `tRNS`. "Chunks" are those beside `IHDR`, `IDAT`, `IEND` and the passed-over ones below.

| Case | Colour type and bits | Chunks | Observed as |
| --- | --- | --- | --- |
| (a) | RGB, 8 | `gAMA` 45,455 | X3 = C |
| (b) | RGB, 16, every sample an exact copy of an 8-bit value: its two bytes are equal (v × 257). The compiler reads the high byte. Not when every pixel is grey (below) | none | X1 = C |
| (c) | RGB, 8 | `sRGB` with intent 0, and `gAMA` 45,455 | SG = C |
| (d) | RGB, 8 | `sRGB` with intent 0, `gAMA` 45,455, and `cHRM` with the sRGB values: 31,270, 32,900, 64,000, 33,000, 30,000, 60,000, 15,000, 6,000 | SGC = C |
| (e) | RGB, 8 | `gAMA` 45,455 and the same `cHRM`, without `sRGB` | GC = C |
| (f) | palette, 1, 2 or 4 | `PLTE` | P1 = P2 = P4 = P8 |
| (g) | grey, 1, 2 or 4, at any level. The 8-bit value is the sample × 255, × 85 or × 17 | none | G1 = G2 = G4 = G8; and with every level, R7's two pairs of 2 |
| (h) | RGB, 8 | `sBIT` holding 8, 8, 8 or 5, 6, 5 | SBIT8 = SBIT565 = C |
| (i) | RGB, 8 | `eXIf` holding exactly one entry, orientation 1: the 26 bytes `4D 4D 00 2A 00 00 00 08 00 01 01 12 00 03 00 00 00 01 00 01 00 00 00 00 00 00` | EXIF1 = C |

  R7 widened (f) and (g), which had been seen with two colours, and with black and white only.
  - **A 2 or 4-bit palette with more than two colours is in scope** (answer 5 of 2026-12-23, section 14). At 8 bits, palettes of up to 90 colours were observed: all 18 lzfse renditions that come from the palette icons of Flutter's template decode to exactly their palettes' colours (R3). And with two colours the bit depth changed nothing: P1, P2, P4 and P8 give one file. R7 confirms it: a 2-bit palette of 4 colours and a 4-bit one of 16 each give the same file as the 8-bit image of the same pixels (18).
  - **A 2 or 4-bit grey image with levels between black and white is in scope** since R7: each gives the same file as the 8-bit grey image of the same levels (2).
- **Everything else goes to the cloud job:**
  - `gAMA`, `cHRM`, `sBIT` or `eXIf` with another value, with another colour type, or in any combination not in the table;
  - a 16-bit PNG of another colour type, or with any sample whose two bytes differ;
  - any ICC profile;
  - any of the nine cases in an interlaced file, or with a `tRNS`.

  Two inputs of this list were observed, and both change the output: an ICC profile (X2) and an `eXIf` with a rotation (EXIF6). The others were not observed.
- **Opaque grey** is in scope since R7: a grey image, with or without an alpha channel or a `tRNS`, whose pixels are all solid. Section 10 has its form in lzfse. Every image of case (g) is one.
- **A colour PNG with only grey pixels** is stored as the grey image with the same pixels. "Grey" means red = green = blue in the values that the file stores, in every pixel. Clear pixels have a rule of their own (below).

  | The colour PNG | Stored exactly as | Status |
  | --- | --- | --- |
  | Colour type 2, 8 bits, without a `tRNS` | the 8-bit grey PNG (colour type 0) of the same levels: `GA8 `, opaque | Confirmed: the whole file is H's (17). In scope |
  | Colour type 6, 8 bits, with at least one pixel that is not solid | the 8-bit grey PNG with alpha (colour type 4) of the same pixels: `GA8 `, not opaque | Confirmed: the whole file is T1's (17). In scope |
  | Colour type 6, 8 bits, every pixel solid | the 8-bit grey PNG of the same levels: `GA8 `, opaque | Confirmed: the whole file is H's (R8, 37). In scope |
  | Colour type 3, 8 bits, without a `tRNS`, every colour of the palette grey | the same | Confirmed: the whole file is H's (R8, 36). In scope |
  | Colour type 2, 8 bits, with a `tRNS` whose colour is grey and that some pixels have | the 8-bit grey PNG with the same level in its `tRNS`: `GA8 `, not opaque | Confirmed: the whole file is that image's (R8, 66). In scope |
  | Case (c): colour type 2, 8 bits, with `sRGB` and `gAMA` 45,455 | the 8-bit grey PNG of the same levels | Confirmed: the whole file is H's (R8, 67). In scope |
  | Case (b): colour type 2, 16 bits | **not** as the grey PNG: H's rendition, and a second one in 16 bits for P3 (below) | Observed (R8, 38). Out of scope |
  | Any other: a palette of 1, 2 or 4 bits, one with a `tRNS`, or one with a colour that is not grey and that no pixel uses; a `tRNS` that no pixel has; the other cases of the table above | the grey PNG, by the same rule | Inferred, not observed. Out of scope until observed. The reason names the file |

  **The 16-bit image** (R8, 38) gives two renditions: one that is H's byte for byte, and one with the pixel format `GA16`, keyed `DisplayGamut` 1 (P3), in deepmap2 (`assetutil`: 16 bits, GRAY-16, extended gray). So the file has the displaygamut attribute, like X2's. In colour the same kind of PNG gives one plain rendition (X1), so case (b) holds only for images with a pixel that is not grey.

- **A colour PNG whose only pixels that are not grey are fully clear** is stored as the grey image that has the same visible pixels (R8, 39): the whole file is T1's, so `GA8 `, not opaque. A fully clear pixel's colour does not count, neither for this choice nor in what is stored. **In scope as observed:** colour type 6, 8 bits, with no colour chunk or only an `sRGB` one. **Out of scope until observed:** the same in a palette or with a `tRNS`. The reason names the file.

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

So the pixels decide whether a rendition is opaque. That the file has an alpha channel or a `tRNS` does not matter. Grey that is all solid, as T2's and T4's, is in scope since R7 (above).

**A colour PNG whose pixels are all grey** is stored as the grey image is, with one exception at 16 bits (R7, 17; R8, 36 to 39, 66 and 67; the rule above). No input before R7 was one.

**Settings:** the platform (`iphoneos`), the minimum deployment target, the target devices (`iphone`, `ipad`), the app icon name and the development region: the values of the cloud job's recipe [R3]. Observed: the targets 13.0, 15.0 and 26.5, `15` and `15.0.1`; both devices, `iphone` alone (L) or `ipad` alone (R7, 16), and all of these with both per-size lists (R9, 76 to 84); the app icon names `AppIcon` and `BrandIcon`; the development regions `en` and `fr`, or none given (section 14, questions 36 and 37). "Until observed", above, says what is in scope for the target, and what no longer has a limit.

## 2. What the compiler writes

| File | In S1 | Notes |
| --- | --- | --- |
| `Assets.car` | 170,456 bytes | Sections 3 to 10 |
| `AppIcon60x60@2x.png` | 35,530 bytes, 120 × 120 | `actool` writes CgBI (section 11). winCode writes a plain PNG in milestone 1 (section 13) |
| `AppIcon76x76@2x~ipad.png` | 57,321 bytes, 152 × 152 | The same |
| `partial-Info.plist` | 713 bytes, an XML property list | `CFBundleIcons` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`], `CFBundleIconName` `AppIcon`; `CFBundleIcons~ipad` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`, `AppIcon76x76`], `CFBundleIconName` `AppIcon`. No other key. The same 713 bytes as R1's, and as those of every per-size set with all its icons, of 19 entries (R4, R5, R7, R9) or of 25 (R9) |

The image set and the colour set produce no loose file and no key in the partial `Info.plist` [R2].

**With another app icon name** (R7, 14 against K; confirmed): the name takes the place of `AppIcon` everywhere. The loose PNGs are `<name>60x60@2x.png` and `<name>76x76@2x~ipad.png`, with K's bytes. In the partial `Info.plist` the values are `<name>60x60`, `<name>76x76` and `<name>`. In `Assets.car` only the facet, the identifier and the name in the size lists' headers differ.

**An app icon set that is not the one asked for, in the app's catalog,** changes nothing: every file is the one that the catalog gives without it. In scope, in any number. One, two and three were observed (R7, 15; R8, 48; R9, 72). That more of them change nothing either is inferred, and accepted by decision 6 after R8. Each has to be of one of these kinds:
- a single-size set, a per-size set with Flutter's 19 entries (48), or a single-size set that names no file (49);
- a per-size set with the 25 entries of flutter_launcher_icons. No catalog had one that was not asked for, so this is inferred from the 19 entries, and accepted by decision 1 after draft 9. An app with flavors has several, one for each flavor;
- a single-size set whose PNG is 512 × 512 (50). `actool` does not stop, as it does when that set is the one asked for. It warns about the size, and the compiler does the same. No other wrong size was observed in such a set, so any other is out of scope. None stops the user;
- a set with the name of an image set (51).

In both lists every entry needs its file, with the pixels of section 1's table, and the order of the entries does not matter here either (decision 5 after R9). The compiler says in the log which sets it left out.

Out of scope until observed: such a set with the name of a colour set, one with any other fault, such as a missing file, and a per-size one that names no file (decision 2 before the per-size step, section 14).

**In a package's catalog,** where no app icon name is asked for, an app icon set is in scope only when it is the only set there (33). Beside other sets it was not observed, and is out of scope. Section 1 says the same.

**With an icon file whose name ends in `.PNG`** (R8, 56 against K; confirmed): the loose PNGs and the partial `Info.plist` are K's. In `Assets.car` only the name in the headers of the two icon renditions differs, by those three letters.

**A single-size set with `--target-device iphone` alone** (R5, L against K; confirmed):
- `Assets.car` holds only the phone renditions: one Icon Image and one MultiSized Image. L's Icon Image is byte-identical to K's phone one.
- Both loose PNGs are still written, the `~ipad` one included, and both are byte-identical to K's.
- In the partial `Info.plist`, `CFBundleIcons~ipad` keeps both `CFBundleIconFiles` and loses `CFBundleIconName`. `CFBundleIcons` is unchanged.

**A single-size set with `--target-device ipad` alone** (R7, 16 against K; confirmed), the mirror image:
- `Assets.car` holds only the pad renditions, each byte-identical to K's.
- Both loose PNGs are still written, byte-identical to K's.
- In the partial `Info.plist`, `CFBundleIcons` keeps its `CFBundleIconFiles` and loses `CFBundleIconName`. `CFBundleIcons~ipad` is unchanged.

**A per-size set with one device alone** (R9, 76 and 77 against M, 81 and 82 against 80; confirmed). **Nothing is left out:** `Assets.car`, both loose PNGs and the partial `Info.plist` are byte-identical to those for both devices. The other device's icons and size lists stay, and so do both halves of the plist, each with its `CFBundleIconFiles` and its `CFBundleIconName`. Only `actool`'s notices follow the device (section 1).

**When a catalog holds no image** (R6; confirmed). No `Assets.car` and no loose PNG is written, and the partial `Info.plist` is an empty dictionary:

| Catalog | `actool` |
| --- | --- |
| EMPTY: no set, and no app icon name asked for | exits 0, without a message |
| NOIMG: one image set, whose three slots name no file | exits 0, without a message |
| NOIMG-APP: an app icon set and an image set, no slot naming a file, compiled as the app's | exits 0, without a message |
| R7, 33: an app icon set alone, compiled as a package's, so that no app icon name is asked for | exits 0, without a message |
| R8, 65: an image set alone, with two entries at 1x of which only the second names a file | exits 0, with a warning (section 1) |
| EMPTY-APP: no set, compiled as the app's | exits 1. The error says, in this file's words, that no catalog it was given holds an app icon set, a stickers icon set or an icon stack with the name asked for (`AppIcon`) |

So `actool` checks that the set of the app icon's name exists, not that it holds an image.

**What winCode does** (decision 3 of 2026-12-23, section 14):
- **Nothing to store** (no image and no colour): no `Assets.car`, no loose PNG and an empty partial `Info.plist`, as `actool` does in EMPTY, NOIMG and NOIMG-APP. A colour is something to store: a catalog of colour sets alone gets an `Assets.car` (A).
- **An app catalog with no app icon set** of the name asked for: an error, whose message names that name. Observed with EMPTY-APP. Section 1, "When the compiler stops the user", has the other inputs at which it stops.
- **An app icon set that names no file:** a warning that the app will have no icon, whether or not the catalog is in scope.
- **An app icon set that names no file, beside colour sets** (R7, 6), **image sets** (R8, 52) or both: it adds nothing. Every file is the one that the other sets alone give, and the partial `Info.plist` is empty. In scope, with the warning above.
- **An image set that names no file, beside sets that have something to store** (R8, 53: beside an app icon, a colour and an image): it adds nothing. Every file is the one that the other sets give. In scope. `actool` gives no message.
- **A set whose named files are all missing** is another case. It is out of scope, and a probable mistake (section 1).

**The loose PNGs' pixels** (R5; confirmed by decoding them against the generated sources):
- **Single-size set (K, K2, N):** they match no source file, so `actool` downscales the 1,024 px image, as section 11 expected.
- **Per-size set (M):** `AppIcon60x60@2x.png` is exactly the pixels of `Icon-App-60x60@2x.png`, not of the other 120 px file, `Icon-App-40x40@3x.png`. `AppIcon76x76@2x~ipad.png` is exactly `Icon-App-76x76@2x.png`. The given files are used as they are, re-encoded. R7's grey per-size set (8) shows the same, and so do the 25 entries (R9, 80). They come from the files of two entries: the phone's `60x60` 2x and the pad's `76x76` 2x.
- **With transparent pixels** (R9, 90): the same two files' pixels, premultiplied, because `actool` writes them as CgBI (section 11). winCode writes the files' own values (section 13).
- **With the phone's `60x60` 2x icon left out** (R9, 86 to 88): there is no `AppIcon60x60@2x.png`, and the pad's PNG is M's. In the partial `Info.plist` (590 bytes) `CFBundleIcons` keeps only its `CFBundleIconName`, and `CFBundleIcons~ipad` lists only `AppIcon76x76`, beside its name.
- **A per-size set that lacks those two sizes** (R7, 9) gives no loose PNG, and the partial `Info.plist` has `CFBundleIconName` without `CFBundleIconFiles`.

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
| R7, 22 (49 colour sets) | 258 | 264 | 2,136 |

- **The pairs:** pair 0 is (0, 0). The blocks are pairs 1 to n, with no gap in the numbering, and every pair after them is (0, 0). Neither the table nor the variables appear as a pair.
- **The count** is the number of blocks plus one, for pair 0, rounded up to a multiple of 8, and at least 256. Confirmed: R7's 22 has 258 blocks and exactly the 264 pairs that this rule had given before the run, and Q has 3,032 for its 3,025. By this rule 300 blocks give 304 pairs and a region of 2,456 bytes.
- **The last 20 bytes** are zero in all 35 files, and their number does not grow with the table. Their meaning is open. A writer writes 20 zero bytes.

**Where things lie** (confirmed in the 35 files):
- The first block starts at 512. Each next block, then the variables, then the block table start at the next multiple of 16 after the end of what comes before. In 11 of the files the last block ends off such a multiple.
- Every byte skipped so is zero, and the block table ends the file.
- The blocks lie in the order of their numbers (34 files; not checked in R4's rich catalog).

**How many blocks a file has** (confirmed in the 34 files that T reads): 11 + 2 × appearances + 3 × names + 2 × renditions, plus the extra nodes of a tree that has more than one.
- The 11 are `CARHEADER`, `KEYFORMAT`, `EXTENDED_METADATA`, and a header and one node for each of the four trees. An atlas counts as a rendition, not as a name.
- With one appearance, a colour set takes 5 blocks, an image set at three scales 9, and a single-size icon set for both devices 11.
- So 48 colour sets and nothing else take 253 blocks, and one more takes the file past 255. A single-size icon set and 25 image sets at three scales take 249.
- **At most 126 names keep every tree at one node** (the limit of section 1; decision 2 after R7). A node of 1,024 bytes has room for 126 entries and one of 4,096 bytes for 510: its size, less the 12 bytes of the head and the 4 zero bytes, by 8. `BITMAPKEYS` has one entry for each name. 126 image sets at three scales give 378 `RENDITIONS` entries. Inferred from the node sizes. Q fits it: each of its leaves is at least half full and none is over that room.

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
- **How full a leaf gets:** in Q, the two `RENDITIONS` leaves hold 298 and 302 entries (16-byte keys), and the two `FACETKEYS` leaves 256 and 344. Eight leaves, under one branch with 7 separators, hold Q's 600 `BITMAPKEYS` entries: 75, 86, 83, 83, 66, 65, 70 and 72. When `actool` splits a node is open, and winCode never needs to: section 1 limits a file to 126 names.
- **Entry order (corrected):** every tree's entries ascend by the key **as stored**, bytes compared as bytes and inline numbers as numbers. Confirmed in all 24 catalogs. Draft 0 inferred that `RENDITIONS` keys follow their attribute values. Q disproves that: the keys are little-endian u16, and byte order differs from numeric order as soon as an identifier passes 255 (0x0140 before 0x00FF, for example).
- **Names of different lengths:** the bytes decide, not the length. `AppIcon` and `ColourA` come before the shorter `Image` (N), and `LaunchBackground` before the shorter `LaunchImage` (R2). Confirmed in the 34 files. When one name starts another, the shorter one comes first: `Badge` before `BadgeLarge`, for two colour sets and for two image sets. Confirmed (R7, 13).

**Block numbering varies between compiles.** The plugin catalog of S1 (the job) and of S2 (Xcode) have the same size and differ in 16 bytes, and all 16 are about `APPEARANCEKEYS`:
- The `UIAppearanceDark` name and its value got the lower block numbers in S2, the `UIAppearanceAny` ones in S1.
- So in the node the two entries' block numbers differ, two name blocks and two value blocks hold each other's bytes, and the block table's two length fields (15 and 16) are swapped.
- The node's entries keep the same order (Any, then Dark) with the same keys and values.

No `assetutil` dump of S2's file was made. Inferred: `actool` itself writes both numberings, so readers find blocks through the table, and the compiler may number blocks in any fixed order. R7 shows it for `assetutil` and R8 for the loader, which both read winCode's own numbering (section 14, question 13).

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
| 260 | `15.0` | `assetutil`'s `PlatformVersion` (the `--minimum-deployment-target`), as text |
| 516 | `ios` | `assetutil`'s `Platform` |
| 772 | `@(#)PROGRAM:CoreThemeDefinition  PROJECT:CoreThemeDefinition-653.4  [IIO-2784.5.4]` | `assetutil`'s `Authoring Tool` |

**Another deployment target** (R7, 10; two catalogs, each at 13.0, 15.0 and 26.5). **Only this text changes:** 1 byte of the whole file at 13.0, and 3 at 26.5, all in the field at 260. Confirmed, for every kind of rendition in the two catalogs:

| What | At 13.0 and at 26.5, against 15.0 |
| --- | --- |
| A colour; an opaque `ARGB` image (deepmap2); the app icon's two images (lzfse) and its two size lists; a grey image with transparency (deepmap2) | Byte-identical: header, TLVs and payload, so the compression too |
| `CARHEADER`, `KEYFORMAT`, the trees, the block table, the file's size | Byte-identical |
| The loose icon PNGs, the partial `Info.plist` and `actool`'s messages | The same |

**The text is stored as it was given** (R8, 68; confirmed for five texts): `15` and `15.0.1` are stored so. Nothing else in the file differs from 15.0's, and the loose PNGs and the partial `Info.plist` are the same.

So a file for one of these targets needs nothing besides its own version text. The run shows no target at which anything else starts to change. Between 13.0 and 26.5 that is inferred, because both ends are equal to the middle. The maintainer accepted the whole range (decision 1 after R7). Below 13.0 and above 26.5 it is open. Not in the two catalogs: atlases, a colour with transparency and opaque grey.

**What winCode writes there** (ADR-0018, section 2):
- The numbers at 4 and 8 are those of the Xcode build the compiler was proven against.
- The strings at `CARHEADER` 20 and 148 and at `EXTENDED_METADATA` 772 name winCode and its version.
- Neither `assetutil` (R7) nor the loader (R8) checks those strings: both read winCode's files.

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
| 9 | dimension2 | 0, and the icon's `Icon Index`: 1 to 8 with Flutter's 19 entries, 1 to 11 with the 25 of flutter_launcher_icons (section 9) |
| 8 | dimension1 | The number of an atlas among those of its scale and idiom: 0 to 5 |
| 17 | identifier | the `NameIdentifier`; 0 for an atlas |
| 1 | element | 85; 9 for an atlas |
| 2 | part | 181 image, 217 colour, 218 size list, 220 icon (section 9) |

**Which attributes a catalog has** (R5, confirmed; the number for each name is the same in all 24 catalogs). The order is always: appearance, localization, scale, idiom, subtype, then the optional ones, then identifier, element, part.
- **The optional ones:**
  - displaygamut, when a rendition has a P3 variant (X2);
  - dimension2, when the catalog has an app icon (K, K2, L, M, N, P);
  - dimension1 after it, when one scale and idiom has more than one atlas (M, R7's 8, R8's `small-images`, and every per-size set of R9). It numbers them from 0 up, whatever their names: `small-images` has six at 1x, under four names. R7's atlases of image sets are the only ones of their scale, and their catalog has no dimension1. No other rendition's key uses the attribute, in any file of R5 to R9.

  `assetutil` keeps the list as it is when it thins a file, also when no rendition that is left uses an attribute (R8, 378 thinned files).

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
- **Not unique:** the 606 names give 604 distinct values. `ColourA` (catalogs A, B, N, P) and `c354` (Q) share 5976, and `ColourB` and `c355` share 41913. When one catalog holds both names of a pair, `actool` gives the second another number (R7, 21): `ColourA` keeps 5976 and `c354` gets 4555. So within a file its numbers are unique too. Confirmed for one pair. How it picks the other number is open.
- **Linear in the characters, for four-letter names:** for the 600 names `c000` to `c599`, the value is the same constant plus 35,937 × (the characters as a base-33 number), mod 65,536. That makes one constant fit all 600 (inferred, checked on all 600).
- **Not linear across lengths:** the three seven-character names need two different constants, and no starting value fits all lengths.
- **Open:** how the number is really derived. Whether a reader needs that value, or only a number unique within the file, is the real question. `assetutil` (R7) and the loader (R8) need only the second (section 14, question 4).

**Two sets with one name** (R7, 7: a colour set and an image set, both `Image`). `actool` exits 0 without a message and stores both renditions, under one identifier. There is one facet, and it names the image's part (181), and one `BITMAPKEYS` entry. **Open:** which set gets the facet in other pairs, and how the entry's masks combine when the two differ. So such a catalog stays out of scope.

**A name that is not ASCII** (R7, 19; one name of each kind, observed only). The input was composed (one code point for `ö`) in both:

| Where | How it is stored |
| --- | --- |
| A set's name in its `FACETKEYS` key | UTF-8, decomposed: `o`, then U+0308 |
| The same set's name in the rendition's header | UTF-8, composed |
| A file's name in the rendition's header | UTF-8, decomposed |

Open: other characters, an input that is already decomposed, and which form an app's lookup needs. Out of scope.

**A name of more than 127 bytes** (R7, 20): the `FACETKEYS` key holds the whole name (130 bytes were observed), and the rendition's header its first 127 bytes (section 10).

**What winCode writes** (the maintainer's decision of 2026-12-22, ADR-0018, section 2): its own `NameIdentifier`, not `actool`'s.
- **16 bits.**
- **Not 0:** 0 is the identifier of `actool`'s atlases, and no name had it.
- **Unique within the file.**
- **Deterministic:** it depends only on the catalog's names, so the same catalog gets the same values in every compile, on every platform.
- **Used everywhere the identifier appears:** the same value in the name's `FACETKEYS` value, in its renditions' keys and as its `BITMAPKEYS` key.

The function is the compiler's own and is written down with it. That two names of one catalog never share a value is part of the rule. `actool` keeps to it as well (above). `assetutil` accepts identifiers that are not `actool`'s: it lists and thins winCode's files (R7). So does the loader: it finds every image and colour of winCode's files by its name (R8). In R8, winCode's number differs from `actool`'s for all 159 names compared, each counted once per catalog.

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
- **The per-size sets in full.** Only the mask of dimension2 differs between the two lists, because the 25 entries have more sizes (section 9). It has one bit for 0 and one for each index:

  | | `actool`, with dimension2 and dimension1 in `KEYFORMAT` | winCode, without dimension1 (section 9) |
  | --- | --- | --- |
  | Flutter's 19 entries (M; R7, 8; R9): dimension2 0 to 8 | −1, 1, 14, 70, 65,537, 511, 1, −1, −1, −1 | −1, 1, 14, 70, 65,537, 511, −1, −1, −1 |
  | The 25 of flutter_launcher_icons (R9, 80 to 84): dimension2 0 to 11 | −1, 1, 14, 70, 65,537, 4,095, 1, −1, −1, −1 | −1, 1, 14, 70, 65,537, 4,095, −1, −1, −1 |

  The others are the same in both: scales 1 to 3 (14), idioms 1, 2 and 6 (70), the exception above, and dimension1 0. The numbers stay the same when one device alone is asked for (R9, 76, 77, 81, 82).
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
| PackedImage, the atlases (layout 1004) | 6 | **Keys:** identifier 0, element 9, part 181, one per scale and idiom, or more, numbered by dimension1 (section 5). **Names:** `ZZZZPackedAsset-<scale>.1.0-gamut0`. **Sizes:** from 64 × 64 to 324 × 170. lzfse |

A file that both the phone and the pad entries name (for example `Icon-App-20x20@2x.png`) gives one rendition per idiom. **Open:** why the 180 px icon is also stored as 90 points at 2x with subtype 1792 (a class of device, it seems), and why the 29 px icon is rle. It is stored on its own because no other icon has its scale and idiom: with the 25 entries the phone's 57 px icon does, and then both are packed (R9, 80).

**The index is a rank** (R9; corrected in draft 9). Earlier drafts gave each size a fixed number. That fits Flutter's list only.
- **The rule:** take the sizes in points of all entries, each size once, whatever its idiom and scale, with 83.5 as 83.5. When the phone's `60x60` 3x is among the entries, add 90, for the 180 px copy. Sort them, the smallest first. The index is the place in that order, counted from 1. Index 0 belongs to the size lists.

  | Points | 20 | 29 | 40 | 50 | 57 | 60 | 72 | 76 | 83.5 | 90 (the 180 px copy) | 1,024 |
  | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
  | Flutter's 19 entries | 1 | 2 | 3 | | | 4 | | 5 | 6 | 7 | 8 |
  | The 25 of flutter_launcher_icons | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 |

- **Confirmed** on every per-size file: every key and every size list of M, of R7's 8 and 9, and of R9's 76 to 90. A single-size icon follows it too: its one size, 1,024, has index 1.
- **What does not fit:** a fixed number per size, the order of the entries in the list, and a rank that leaves out the 90 points. Each fails on 80.
- **One order for all idioms:** the phone's list and the pad's list count in the same row of numbers, so each has gaps.

**Corrected in draft 8:** three per-size sets were observed, not one. M, Flutter's own template (R3, R4) and R7's 8 have the same 30 keys, sizes, scales, size lists, atlas rectangles and file names, and the same `BITMAPKEYS` entry (confirmed by comparing them field by field).

**The four size lists in full,** for Flutter's 19 entries (confirmed, the same in every such set):

| | scale | idiom | subtype | dimension2 | The sizes: width, height, index |
| --- | ---: | ---: | ---: | ---: | --- |
| Phone | 1 | 1 | 0 | 0 | 20, 20, 1; 29, 29, 2; 40, 40, 3; 60, 60, 4 |
| Phone, subtype 1792 | **1** | 1 | 1792 | 0 | 90, 90, 7 |
| Pad | 1 | 2 | 0 | 0 | 20, 20, 1; 29, 29, 2; 40, 40, 3; 76, 76, 5; 83, 83, 6 |
| Marketing | 1 | 6 | 0 | 0 | 1,024, 1,024, 8 |

**The four size lists of the 25 entries** (R9, 80 to 84; confirmed):

| | scale | idiom | subtype | dimension2 | The sizes: width, height, index |
| --- | ---: | ---: | ---: | ---: | --- |
| Phone | 1 | 1 | 0 | 0 | 20, 20, 1; 29, 29, 2; 40, 40, 3; 57, 57, 5; 60, 60, 6 |
| Phone, subtype 1792 | **1** | 1 | 1792 | 0 | 90, 90, 10 |
| Pad | 1 | 2 | 0 | 0 | 20, 20, 1; 29, 29, 2; 40, 40, 3; 50, 50, 4; 72, 72, 7; 76, 76, 8; 83, 83, 9 |
| Marketing | 1 | 6 | 0 | 0 | 1,024, 1,024, 11 |

For both lists:
- **The order inside a size list** is ascending, and a size stands once, however many scales it has.
- **The rest of each key:** appearance 0, localization 0, dimension1 0 where `KEYFORMAT` has it, the icon name's identifier, element 85, part 218.
- **All four have scale 1.** The list with subtype 1792 does too, although the icon that belongs to it, the 180 px copy, has scale 2.
- **The header and the TLVs** are those of a single-size icon's list (section 10): width, height, scale, pixel format and colour space 0, layout 1010, and the set's name.
- **The payload** is the one of section 10, with the number of sizes in the order above. For the 19 entries: 4, 1, 5 and 1 sizes, so 60, 24, 72 and 24 bytes. For the 25: 5, 1, 7 and 1, so 72, 24, 96 and 24 bytes.

**The per-size set of 25 entries in full** (R9, 80; confirmed against `assetutil`): 39 renditions, which are 26 icons, 4 size lists and 9 atlases. `KEYFORMAT` is M's.
- **The icons' keys.** All have appearance 0, localization 0, dimension1 0, the icon name's identifier, element 85 and part 220:

  | Icon | scale | idiom | subtype | dimension2 | In `actool`'s file |
  | --- | --- | ---: | ---: | --- | --- |
  | Entries 1 to 11 of section 1's table | the entry's | 1 | 0 | the entry's index | references |
  | Entries 12 to 24 | the entry's | 2 | 0 | the entry's index | references |
  | Entry 25, 1,024 × 1,024 | 1 | 6 | 0 | 11 | a bitmap of its own, lzfse |
  | The 180 px copy: the file of entry 11 a second time | **2** | 1 | **1792** | 10 | a bitmap of its own, lzfse |

- **Each rendition's name** is its file's name, the copy's is that of entry 11's file.
- **The pixels:** all 26 decode to exactly their files' pixels.
- **The atlases,** which winCode does not write, for reading `actool`'s file: phone 1x 92 × 60; phone 2x 240 × 206 and 44 × 44; phone 3x 306 × 272 and 64 × 64; pad 1x 154 × 132; pad 2x 324 × 170, 250 × 230 and 104 × 62.
- **There is no rle,** because no small icon is alone.

**When `actool` packs** (R7; inferred). In every file of R5, R6 and R7, an image is packed when at least one other image of the catalog has the same scale, idiom, subtype, pixel format and opacity, and stored on its own when none has. That holds for all 156 groups of such images, 11 of which have two or more:
- **Image sets are packed too.** One catalog holds two image sets of grey with transparency. Their renditions are references into one atlas per scale (`ZZZZPackedAsset-<scale>.0.1-gamut0`, idiom universal, `GA8 `, deepmap2). In the same catalog an opaque and a transparent colour image, each the only one of its kind, are bitmaps of their own.
- **It fits M:** the phone's 29 px icon, the marketing icon and the 180 px copy are each the only image of their kind.
- **It fits R7's 9:** two icons at two scales, and no atlas.
- **It holds in R8 too,** for all 141 groups of its 104 files. `small-images` packs images of 2,048 × 2 and of 3 × 700 pixels.
- **It holds in R9 too,** for all 118 groups of its 22 files.
- **An atlas's name** is `ZZZZPackedAsset-<scale>.<opaque>.<grey>-gamut0`, where each of the last two is 1 for yes and 0 for no. Inferred from every atlas of R5 to R9, which show all four pairs. Atlases of one name are pages of one kind: `small-images` has three that hold opaque colour images.
- **Open:** how large an image may be and still be packed.

**An icon of 29 × 29 pixels on its own** is stored in the simplest forms seen: rle in M (`ARGB`), and without any compression in grey (`GA8 `): with transparency in R7's 8, and opaque in R10's set of mixed kinds. In that set it is the phone's and the pad's icon, each the only opaque grey image of its scale and idiom (section 10).

**A per-size set of grey icons with transparency** (R7, 8; Flutter's 19 entries): M's structure throughout. The same renditions, keys, size lists, atlas sizes and rectangles, all in `GA8 ` and lzfse. The atlases' names end in `.0.1-gamut0`, where M's end in `.1.0-gamut0`. Confirmed: all 20 icons decode to exactly their sources' pixels.

**A per-size set of colour icons with transparency** (R9, 90; the 19 entries): M's structure throughout, with the same keys, sizes, size lists, atlas sizes and rectangles, and the same partial `Info.plist`. No bitmap has the opaque flag, and the atlases' names end in `.0.0-gamut0`. Confirmed: 19 of the 20 icons decode to exactly their sources' pixels, premultiplied. The other is the 29 px one in rle, which T does not decode.

**One file in two entries of another size and scale** (R9, 89): M's structure. The phone's `40x40` 3x icon has the name and the pixels of the `60x60` 2x file that its entry names. Everything else is M's.

**A per-size set with one icon left out** (R9, 86 to 88; all three give the same file): 29 renditions. The phone's `60x60` 2x is gone. Every other icon keeps its key, and the size lists are M's, with 60 in the phone's, because the 3x icon still has that size.

**A per-size set with only two entries** (R7, 9): the phone's size list has only those two sizes, with the indexes 1 and 2. There is no list for the pad, for marketing or for subtype 1792. `actool` warns about each required size that is missing.

**The per-size set in winCode's lzfse-only plan** (milestone 1, second step; ADR-0018, sections 1 and 2). This says what M's atlases and its rle icon mean for a compiler that writes neither, and which parts are untested.
- **The atlases are a way of storing, not part of the set.**
  - In M, 17 of the 20 icons are references (layout 1003): a rectangle in one of 6 atlas pages, with no pixels of their own.
  - The other 3 are bitmaps of their own (layout 12): the 1,024 px marketing icon and the 180 px copy (lzfse), and the phone's 29 px icon (rle).
  - So `actool` itself stores some icons of this very set without an atlas.
- **winCode writes every icon as a bitmap of its own,** one for each entry of section 1's table and the 180 px copy: 20 for Flutter's list, 26 for the other one:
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
  - the 4 size lists of the list in question (above), the subtype 1792 one with its single size 90 included;
  - the 180 px copy of the phone's `60x60` 3x file, keyed scale 2, subtype 1792, with the index of the 90 points (7 or 10);
  - the marketing icon (idiom 6, index 8 or 11);
  - each icon's index, by its rank;
  - the `BITMAPKEYS` entry of the icon name, with each attribute's mask. For the subtype it is 65,537, the value observed for subtypes 0 and 1792 (section 8), written for exactly that case.
- **The loose PNGs** come from the files of the phone's `60x60` 2x and the pad's `76x76` 2x entry, as `actool` does (section 2), written as plain PNGs (section 13).
- **So Flutter's list gives 24 renditions,** 20 icons and 4 size lists, and the other one 30, 26 and 4.

So, by the observations, the per-size set can be done without atlases and without rle: each part of what winCode writes occurs in R5. A direct icon bitmap, lzfse icon pixels, a direct 29 px icon, the size lists and the subtype entries are each observed. **Their combination is not.**

**Open, and untested until compare mode's run on that step (ADR-0018, section 3):**
- whether Apple's readers accept the small icons as bitmaps of their own where `actool` packs them;
- whether anything needs the atlases or the dimension1 attribute in a per-size set. For image sets the loader needs neither (R8). Rung 1 allows the attribute in `actool`'s key format where it only numbers atlases (ADR-0018, section 3);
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
  - `RGBW`: `assetutil` ARGB-16. 8 bytes a pixel, inferred from its row length (48 pixels, 384 bytes);
  - `GA16`: `assetutil` GRAY-16, for the P3 rendition of a 16-bit PNG with only grey pixels (R8, 38). winCode does not write it.

  0 for colours and size lists.
- **Offset 28 (colour space):**
  - 1 srgb;
  - 2 gray gamma 22 (every `GA8 ` rendition);
  - 4 extended srgb (X2's P3 variant);
  - 6 extended gray (the `GA16` rendition of R8's 38);
  - 0 for colours and size lists, whose colour space is in their payload.
- **Offset 36 (layout):**
  - 12 a bitmap;
  - 1003 a reference into an atlas;
  - 1004 an atlas;
  - 1009 a colour;
  - 1010 a size list.

  No other value occurs.
- **Offset 40 (name):** the input file's name for bitmaps and references, the atlas's own name for an atlas, and the set's name otherwise. The field holds at most 127 bytes and always ends with a NUL: a name of 127 bytes is stored whole, and of one of 130 bytes the first 127 are stored, for a set and for a file alike. Confirmed for ASCII names (R7, 20). Section 7 has names that are not ASCII.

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

**Row length (TLV 1007):** the width times the bytes below, rounded up to a multiple of 32. Inferred, and it holds for all 66 values before R7 (36 in R5, 4 in S1, 26 in R6), for all 98 of R7, for all 145 of R8 and for all 160 of R9:

| Pixel format | In lzfse | In deepmap2 (and rle, for `ARGB`) |
| --- | --- | --- |
| `ARGB` | 4 | 4 |
| `GA8 `, not opaque | 2 (T9; R7, 8) | 4 (T1, T3) |
| `GA8 `, opaque | 2 (R7, 1) | 1 (H, T2, T4, G1 to G8) |
| `RGBW` | not observed | 8 (X2) |
| `GA16`, opaque | not observed | 2 (R8, 38) |

- **Examples:** 4 × 700 = 2,800 gives 2,816; 4 × 180 = 720 gives 736; 4 × 122 = 488 gives 512; 1 × 48 = 48 gives 64; 2 × 1,024 = 2,048 stays 2,048.
- **In lzfse it is the length of a decoded row.** Where it is longer than the pixels, the decoded rows end with zero bytes. Confirmed for `ARGB`, at 5 widths where the rounding adds bytes.
- **For `GA8 ` in lzfse the rounding is confirmed** (R7, 8): at 5 widths, from 122 to 324 pixels, where it adds 4 to 28 bytes, all zero. Those images are not opaque. The opaque one has 1,024 pixels a row, where the rounding adds nothing, so for it the rounding is inferred from `actool`'s files. The loader reads winCode's opaque grey images with rows rounded so, at 4 widths where the rounding adds bytes (1, 40, 46 and 88; R8).
- **Without compression** (`GA8 `, 29 × 29 pixels; not opaque in R7, 8, and opaque in R10): 2 bytes a pixel, rounded the same way.
- **A deepmap2 row length does not tell the lzfse one:** for grey with transparency it is 4 × the width in one and 2 × in the other, and for opaque grey 1 × and 2 ×.

**The link (TLV 1010), on a reference:**

| Offset | Size | Value |
| --- | --- | --- |
| 0 | 4 | `KLNI` |
| 4 | 4 | 0 |
| 8 | 16 | four u32: x, y, width and height of the rectangle in the atlas. The width and height are the rendition's own |
| 24 | 2 | u16 12 (always; meaning open) |
| 26 | 2 | u16 the length of the rest, from offset 30 |
| 28 | 2 | u16 0 |
| 30 | | (attribute number, value) pairs of u16: the non-zero attributes of the atlas's key. Element 9, part 181, scale, idiom, and dimension1 when it is not 0. Then a pair (0, 0) |

**What a reference points to:** the only rendition whose key has those values and 0 everywhere else, an atlas. That holds for all 17 references, and `assetutil` gives a reference the atlas's compression. **The rectangle's y counts from the atlas's bottom edge,** while the atlas's rows are stored top down. Confirmed: cut so, all 17 rectangles reproduce their source files' pixels exactly. Counted from the top, only the one that is centred vertically does. A reference has no payload (length 0).

**The colour payload** (48 bytes, LE):
- `RLOC`, a u32 1, a u32 1, a u32 4 (the number of components), then four float64: 0.20000000298023224, 0.4000000059604645, 0.6000000238418579 and 1.0.
- **Each component is read on its own,** from its text. What is in scope follows decision 1 after R7 (section 14): a whole range where exactly one rule explains every value seen, and only the values seen where more than one does.

| Component | The rule | In scope |
| --- | --- | --- |
| Red, green or blue **with a decimal point** | **The number that the text gives, rounded to float32 (to the nearest, ties to even), then stored as float64.** Nothing is clamped, inside 0 to 1 or outside | An optional minus sign, one digit, a point, and one to three digits: any number from −9.999 to 9.999, except a minus zero |
| Red, green or blue **as a whole number** | **The number divided by 255 in float64,** and **not** rounded to float32. Compute it as one division, not as a multiplication by 1 ÷ 255 (below) | `"0"` to `"255"`: digits only, without a leading zero |
| Red, green or blue **in hexadecimal** | The same, for the number that the digits give | `"0x00"` to `"0xFF"`: `0x`, then exactly two digits, the letters in upper case |
| **Alpha** | **The number that the text gives, rounded to float32, then stored as float64,** as for a component with a decimal point. It changes nothing else: the other components are not multiplied by it | One digit, a point, and one to three digits, from 0 to 1: `"0.0"` to `"1.000"` (decision 2 after R9). Every other form is out: `"1"` and `"0xFF"` were never seen as an alpha, nor was one below 0 or above 1 |

- **With a decimal point, one rule explains every value seen:** 605 colours of R5 (B's `ColourB` 0.8, 0.1, 0.3 and Q's 600), which answers R2's question about the stored form, and in R7 `"1.200"` and `"-0.100"` (12) and `"0.2"`, which gives the same file as `"0.200"` (28). Texts with one and with three digits after the point were seen. For all 22,197 texts of the form above, rounding straight from the text and rounding by way of float64 give the same float32, so the rule has one result. A longer text, an exponent, a plus sign and a minus zero were not seen.
- **As a whole number, one rule is left** (R7, 28; R8, 44 and 45). `"1"`, `"33"`, `"128"`, `"196"` and `"255"` are stored as exactly the float64 quotient. Multiplying by the float64 of 1 ÷ 255 gives another last bit for 33 and 196, and rounding to float32 fails for every value but 255. The two ways to compute it differ at 24 of the 256 numbers, so a writer has to divide. `"1"` is almost black, and `"1.000"` is full.
- **In hexadecimal it is the same rule** (R7, 28; R8, 44 and 45): `"0xFF"`, `"0x21"` (33) and `"0xC4"` (196). `"0xC4"` and `"196"` in one colour are stored as the same number. Not seen: a letter in lower case, `0X`, and one digit or more than two.
- **For alpha, one rule is left** (R7, 11; R8, 46 and 47; R9, 70 and 71): `"0.300"` is stored as 0.30000001192092896 and `"0.700"` as 0.699999988079071, which are the float32 values. Without the rounding they would be other numbers. `"0.3"` gives the same files as `"0.300"`, byte for byte. `"0.25"` is stored as 0.25, which float32 holds exactly, so it fits the rule but does not show the rounding for two digits.
- **What the loader makes of a value outside 0 to 1** (R8): with 1.2 stored, the colour that the app gets has 1.0, and with −0.1 it has 0.0. It is the same from `actool`'s file, so such a colour looks the same from both.
- **The second u32** is 1 in all 605 colours, which are all srgb in `assetutil`. Inferred: the colour space, with the numbering of header offset 28.

**The MultiSized payload** (LE; 12 bytes, and 12 more for each size, so 24 for a single-size icon):
- `SISM`, a u32 1, a u32 with the number of sizes (1 here, as `assetutil`'s `Sizes` has one), then per size a u32 width (1,024), a u32 height (1,024) and a u32 index (1). That is `assetutil`'s `1024x1024 index:1`. Section 9 has the lists of a per-size set.
- The idiom shown there comes from the key.

**Bitmap and atlas payloads** start with `MLEC` and three u32. Every one of the 40 bitmap and atlas payloads of the 24 catalogs (36 in R5, 4 in S1) is accounted for to its last byte (confirmed).

| Field | Value | Status |
| --- | --- | --- |
| First u32 | Flags. **Value 2: opaque.** `assetutil` prints it as `Opaque`, but not for a bitmap without compression (corrected in draft 11, below). **Value 1: the payload is made of chunks.** Corrected in draft 5: earlier drafts took it for lzfse. It is set exactly on the payloads that start with `KCBC`: 21 before R7, 37 in R7, 58 in R8 and 142 in R9. It does not depend on the compression: one of R8's is an atlas in deepmap2 (`small-images`, 2,158 × 704, in chunks of 485 and 219 rows). R7 has one lzfse payload without chunks, and there it is not set. The values add up: an opaque payload in chunks has 3 | Both confirmed |
| Second u32 | The compression: 0 none, 1 rle, 4 lzfse, 11 deepmap2 | Confirmed against `assetutil` on every one. For 0 it prints no `Compression` |
| Third u32 | With value 1: the number of chunks. Without it: the length of the body that follows these 16 bytes | Confirmed by the byte count |
| Body without compression | The rows as they are, each of the row length. Observed for `GA8 ` alone: with transparency (R7, 8), and opaque, where the second byte of each pixel is 255 (R10) | Confirmed by their pixels |
| lzfse body without chunks | One whole lzfse stream of all the rows. Two sizes observed, both `ARGB`: 40 × 40 (R7, 9) and an atlas of 44 × 44 (R9, 80 to 84) | Confirmed by their pixels |
| lzfse body in chunks | That many chunks, each `KCBC`, u32 0, u32 0, u32 the chunk's rows, u32 the stream's length, then one whole lzfse stream [L] of that length, which ends with `bvx$`. The chunks end exactly at the payload's end | Confirmed; the two zero fields' meaning is open |

**What makes a rendition opaque** (R5, R6; confirmed): every pixel is fully solid. An alpha channel or a `tRNS` in the file does not matter when no pixel uses it (section 1, "Transparency"). The compression does not matter either.

**What `assetutil` prints as `Opaque`** (R10; corrected in draft 11). It prints the stored flag, value 2, for every bitmap with a compression. For one without, it prints `false`, also when the flag is set. Earlier drafts said that the two are always the same.
- **Where they agree:** 302 of the 304 bitmaps and atlases in the different files that `actool` made in R5 to R10, in lzfse, deepmap2 and rle. The other two are the only opaque ones without compression.
- **Those two** are the 29 × 29 opaque grey icons of R10's set of mixed kinds, the phone's and the pad's. `actool` set value 2 on both, and every pixel is its source's, with 255 as the second byte. `assetutil` prints `false` for both.
- **Nothing but the compression explains it.** winCode's file has the same two renditions, for the same idiom, scale and icon index. The first 180 bytes of the header, the TLVs, the flags and the decoded pixels are equal, and the keys differ only in the identifier, which is winCode's own on purpose (section 13). Only the compression differs, with the payload's length and body: none in `actool`'s, lzfse in winCode's. For winCode's, `assetutil` prints `true`.
- **Confirmed** for `GA8 ` at this one size. **Inferred** for any other bitmap without compression, since no other was seen.
- **So a printed `false` proves nothing about a bitmap without compression.** Its flag has to be read from the file.

**How `actool` cuts a payload into chunks** (inferred from every lzfse payload observed, R3 to R9: 16 sizes, from 40 × 40 to 1,024 × 1,024). **Corrected again in draft 9:**
- **The number of parts** is ⌈width × height ÷ 2,048⌉, and 3 at most.
- **One part:** one stream of all the rows, without `KCBC`.
- **Two or three parts:** ⌊height ÷ parts⌋ rows a chunk, and one more chunk for the remainder when there is one. 1,024 rows give 341, 341, 341 and 1; 102 give 34 three times; 184 give 61, 61, 61 and 1.
- **Small images:** 40 × 40 and 44 × 44 pixels are not cut. 64 × 64 gives 32 and 32, in `ARGB` and in `GA8 `. 92 × 60 gives 20, 20 and 20. 87 × 87 gives 29, 29 and 29.
- **It counts pixels, not bytes.** Any number from 2,048 to 2,759 fits as well as 2,048.
- **The rules that do not fit:**

| Rule for the rows of a chunk (the last chunk has what remains) | Where it fails |
| --- | --- |
| max(32, ⌊height / 3⌋), the compiler's rule until R7 | 87 rows: it gives 32, 32 and 23 |
| max(⌊height / 3⌋, as many rows as fill 8,192 bytes) | 64 rows of `GA8 `, which are 128 bytes each: it gives one chunk |
| ⌊height / 2⌋ up to 64 rows, ⌊height / 3⌋ above | 40 rows: it gives 20 and 20 |
| max(⌊height / 3⌋, as many rows as hold 2,048 pixels), the compiler's rule since R7 | 92 × 60 (R9, the phone's 1x atlas of 80 to 84): it gives 23, 23 and 14. It fits the other 15 sizes |

**What the compiler writes: its rule since R7, unchanged** (decision 5 after R7, and decision 2 after draft 9). For a bitmap of `width` × `height` pixels:
  1. rows = max(⌊height ÷ 3⌋, ⌈2,048 ÷ width⌉), with the width in pixels, not the padded row;
  2. when rows is at least the height, the payload is one lzfse stream of all the rows, without `KCBC`. The flag of value 1 is not set, and the third u32 is the stream's length;
  3. otherwise the chunks hold that many rows each, the last one what remains. The flag of value 1 is set, and the third u32 is the number of chunks.
- **It is no longer a copy of `actool`'s cut.** The two differ for some small images only. Of the icons of both per-size lists these are the ones of 50, 57, 58, 60, 72 and 76 pixels: 60 × 60 gives 35 and 25 rows, where `actool`'s rule gives 30 and 30.
- **It stays, because the cut is free.** Every chunk names its own rows, so the pixels are the same under any cut. The loader reads winCode's images with this one (R8): 31 sizes from 1 × 1 to 1,024 × 1,024 pixels, 9 of them in one stream and 22 in chunks. Another cut would change the bytes of files that are right today, and gain nothing.
- **It holds for every bitmap,** in image sets too, where `actool` writes deepmap2 and so shows no lzfse cut. An image of 1 × 1 pixel becomes one stream.

**Each chunk decompresses** with L's reference tool to exactly its rows × the row length (TLV 1007) bytes. Confirmed for every chunk.

**The pixels** (confirmed with T's second seam, against the sources):
- **No layout was assumed:** all 24 orders of the 4 stored bytes and 3 alpha modes (straight, premultiplied and rounded, premultiplied and truncated) were tried.
- **Byte order:** each pixel is stored **B, G, R, A**. It is the only one of the 24 orders that reproduces S1's icon source, and it holds for every icon of M.
- **Premultiplication:** colours are **premultiplied by alpha, rounded**: stored = (c × a + 127) ÷ 255, integer division. On K2's icon, with transparent pixels, that is the only one of the 72 combinations that reproduces the source exactly, for both of its renditions. An opaque image cannot tell the alpha modes apart.
- **Grey with alpha (`GA8 `, not opaque, in lzfse):** 2 bytes a pixel, **grey, then alpha**, the grey premultiplied by alpha and rounded with the same formula. Confirmed on T9's two renditions, whose pixels are clear, partly clear and solid: of the 6 combinations tried (2 orders, 3 alpha modes), it is the only one that reproduces the source exactly. The grey value is the PNG's own, with no conversion. R7's 20 grey icons (8) confirm it, on widths where rows are padded, and in an image stored without compression.
- **Opaque grey (`GA8 `, opaque, in lzfse):** also 2 bytes a pixel, **grey, then 255**. Confirmed on R7's two renditions (1), an icon with all 256 levels: every pixel is its source's.
- **Row order:** rows are stored top down.
- **Padding:** a row's padding up to the row length is zero bytes.

**Not decoded:** the payloads of the 18 deepmap2 and the one rle renditions of R5, of the 24 deepmap2 ones of R6, of the 59 of R7, of the 86 of R8, and of the 2 deepmap2 and 11 rle ones of R9. For R6 this means: that two inputs are stored alike is shown by equal files, and how T1's and T3's pixels are laid out is not known. No permitted source describes either, and winCode writes neither (ADR-0018).

**deepmap2 is not exact for colours** (R8; what the loader gives from `actool`'s files, compared with the sources): 56 of 58 colour images differ from their source, by at most 1 of 255 in a channel and never in the alpha. All 35 grey images are exact. The same images from winCode's files are all exact, because lzfse loses nothing.

**The digest** that `assetutil` prints as `SHA1Digest` is the **SHA-256 of the rendition's whole value** (header, TLVs and payload). Confirmed for all 671 renditions of R5, all 28 of R6, all 232 of R7, all 341 of R8 and all 534 of R9. The 32 bytes appear nowhere in the file, so a writer does not store them. C, O, S, X1 and X3 share one digest because their renditions are equal; D's differs because its scale byte does.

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

**R7, grey icons:**
- **An opaque grey icon** (1) gives the form of the opaque colour ones: `50 00 20 06`, colour type 6 (RGBA), the same chunks.
- **A per-size set in grey with transparency** (8) gives another form, because the given files are used as they are: a plain PNG of colour type 4 (grey with alpha), with `iDOT` and without `CgBI`, `gAMA`, `sRGB`, `cHRM` or `eXIf`. Its pixels are the source's, not premultiplied. Confirmed for both files.

**R9, per-size sets in colour:** the CgBI form of S1, with the `CgBI` bytes `50 00 20 06` for opaque icons (M, 80) and `50 00 20 02` with transparency (90). Beside `CgBI`, `IHDR`, `iDOT`, `IDAT` and `IEND` there is no other chunk: no `gAMA`, `sRGB`, `cHRM` or `eXIf`. With transparency the pixels are the source's, premultiplied. Confirmed for all of these files.

**Open:**
- What the four `CgBI` bytes mean. Their bits are not taken from any source.
- Which of `gAMA`, `sRGB`, `cHRM`, `eXIf` and `iDOT` a reader needs, and whether a single `IDAT` without `iDOT` is accepted.

## 12. lzfse

The stream format is that of Apple's reference implementation [L]. The B side reads it there and ports it (ADR-0018, section 2).

Facts the compiler relies on, read in [L] (`src/lzfse_internal.h`):
- The block magics are `bvx$` (end of stream), `bvx-` (uncompressed), `bvx1`, `bvx2` (lzfse compressed) and `bvxn` (lzvn compressed).
- An uncompressed block's header is the magic, then a u32 holding the number of raw bytes in the block.

Step A writes streams made of `bvx-` blocks and a `bvx$`. Build 21 carried it, and was accepted [B21]. Step B writes what the ported encoder makes; build 22 carries it (ADR-0018, section 4).
- **The wrapper is known** (section 10): `MLEC`, then `KCBC` chunks of one stream each, or one stream alone for a small image. The compiler writes the same wrapper, with its own cut (section 10, "What the compiler writes"). Only the streams' blocks differ in step A (`bvx-` where `actool` writes `bvx2` and `bvxn`).
- **Apple's loader accepts those blocks there** (R8; question 2): every image of winCode's files, all of them in `bvx-` blocks, decodes to exactly its source's pixels, at 1x, 2x and 3x. `assetutil` reads the files that hold them, without decoding (R7).
- **It accepts step B's blocks as well** (R10; "What the loader reads" below).

**Step B, the encoder.** The B side can build it from this file and [L] alone. It ports [L]'s encoder, with the defaults of [L]'s `lzfse_tunables.h`.

**Which blocks a reader accepts in an `Assets.car`.** The second column counts the 164 different lzfse streams of `actool`'s files that T has read:

| Block | In `actool`'s files | In winCode's files | What is known of readers |
| --- | --- | --- | --- |
| `bvx2` | 147 streams of 4,096 to 1,396,736 raw bytes, in 1 to 36 blocks | since step B (the compiler's version 5) | **Confirmed** by the loaded pixels of image sets (R10) |
| `bvxn` | 17 streams of 416 to 2,624 raw bytes, one block each | since step B | **Confirmed**, the same way (R10) |
| `bvx-` | none | every stream of step A; in step B's files where neither of the others gets smaller | **Confirmed** by the loaded pixels (R8, R10) |
| `bvx1` | none | none | Not observed. A writer must not use it. [L]'s encoder never writes it |
| `bvx$` | the end of every stream | the same | Confirmed |

**What the loader reads** (R10, Part B; confirmed). The test app asked for every image of the image sets in winCode's files, made by the compiler's version 5. **All 103 images came back as exactly their source's pixels,** at 1x, 2x and 3x. How many of them have each kind of block (one image can have several):

| Block | Colour, opaque | Colour, with transparency | Grey, opaque | Grey, with transparency | Together |
| --- | ---: | ---: | ---: | ---: | ---: |
| `bvx2` | 37 | 15 | 10 | 14 | 76 |
| `bvxn` | 5 | 9 | 4 | 21 | 39 |
| `bvx-` | 17 | 1 | 1 | 1 | 20 |

- **The forms:** 9 of the images have a stream of more than one block, 32 have blocks of different kinds, and 46 are one stream without chunks.
- **The loader does decode the blocks.** With one bit changed in a `bvx2`, a `bvxn` or a `bvx-` block, each in a copy of the file, that image alone was no longer right.
- **Not shown by it:** a device, and an app icon's own rendition, because the loader was asked for image sets only. `actool` writes `bvx2` and `bvxn` for app icons itself.

**[L]'s encoder makes what `actool` writes.** Given the decoded bytes of each of those 164 streams, [L]'s own tool gives the same stream, byte for byte, for 138: all 128 streams of up to 112,320 raw bytes, and 10 of the 36 longer ones. The other 26 differ in length by at most 0.22 %. So no setting is missing. Equal bytes are not required of winCode (ADR-0018, section 4).

**Which block the encoder writes** (read in [L], and tried with it):

| Raw bytes of the stream | What it writes |
| --- | --- |
| Fewer than 4,096 | One `bvxn` block. One `bvx-` block when lzvn does not make it smaller |
| 4,096 or more | One or more `bvx2` blocks. One `bvx-` block when the result does not fit the output buffer |

- **So the port needs both compressors,** lzfse and lzvn, and the way back to `bvx-`. All three kinds occur in the compiler's files: a chunk can be as short as one row, and a row is at least 32 bytes.
- **The output buffer is part of the rule,** because the encoder falls back to `bvx-` when it is full. The compiler gives it **the raw length plus 12 bytes**. That is exactly the length of the `bvx-` form with its `bvx$`, so the encoder never fails, and no stream is longer than step A's. Tried with [L] on the 150 different streams of winCode's files in R8: every one decodes to its input, and together they shrink from 27,712,008 to 8,411,478 bytes.
- **To compare with [L] byte for byte,** call its library with the same buffer. Its command line tool starts with a buffer of the raw length and doubles it when that is too small, so data that does not compress can come out differently.

**How the streams go into the payload:**
- **The cut is step A's** (section 10, "What the compiler writes"). It depends on the pixels alone, not on the compressed length.
- **Each chunk is one whole stream of its own.** It is encoded without anything from the chunk before it, and ends with its own `bvx$`. That is how `actool` does it: each of the 138 equal streams above was made from its own chunk's bytes alone.
- **The lengths are those of the compressed streams:** the u32 at 16 of a `KCBC` chunk, and the third u32 of an `MLEC` without chunks. The raw length stands nowhere else. It is the chunk's rows × the row length (TLV 1007).
- **One payload may mix the kinds.** `actool`'s icons of 1,024 grey pixels a row have three chunks of `bvx2` and a last one, a single row of 2,048 bytes, of `bvxn`.
- **Nothing else changes:** the compression stays 4, and the flags, the row length, the header and every other block are step A's. The compiler's version number goes up.

**What compare mode has to check on step B's files** (`RUN`, before build 22). R10 was this run. Points 1 to 4 passed: the first after a new rule (section 14, "The one difference of the third compare-mode run"), the others as the run left them. In point 5 the picture passed as an image set. The home screen is for a person to look at:
1. **Rung 1 and thinning,** as before. They say nothing about the streams, because `assetutil` does not decode them.
2. **Rung 2, the real test:** every image that the loader gives from winCode's file equals its source, pixel for pixel. For `bvx2` and `bvxn`, R10 is the first proof.
3. **That every kind was loaded.** The run counts the blocks of the images that it loads, in winCode's files. It is broken, not passed, when one of these is missing: `bvx2`, `bvxn` and `bvx-`, each in colour and in grey, opaque and with transparency; a stream of more than one block; an image whose chunks are of different kinds; and one stream without chunks. **The images of R8 are enough:** [L]'s encoder makes every one of these from them.
4. **A control inside a compressed stream:** one changed bit in a `bvx2` block has to be noticed.
5. **The icon,** as in R8: its picture is loaded as an image set, and the home screen is looked at by a person. The icon's own rendition cannot be loaded by its name.

**Answered:** the loader reads `bvx2` and `bvxn` in an image set ("What the loader reads" above). This was the open question of this section.

## 13. Where winCode departs from `actool` on purpose (ADR-0018)

| What | `actool` (S1) | winCode |
| --- | --- | --- |
| Tool strings (`CARHEADER` 20 and 148, `EXTENDED_METADATA` 772) | Apple's tools | winCode and its version |
| Bitmap compression | lzfse for icons, deepmap2 for image sets | lzfse for every bitmap: uncompressed `bvx-` blocks in build 21 (step A), the ported encoder from build 22 (step B) |
| Image packing | packs images of one kind and scale into atlases: a per-size icon set's (R5, M: 6 atlases, 17 references) and image sets' (R7). It stores one 29 px icon with rle | none: one rendition of its own per icon, lzfse, as section 9 describes for the per-size set. `actool` itself stores some icons so (the 1,024 px and the 180 px ones in M, every single-size icon), so the form is observed. That Apple's readers accept all of a per-size set's icons so, also those of the 25 entries (R9: 9 atlases, 24 references), is for compare mode |
| Loose icon PNGs: the form | CgBI for a full-colour icon (S1, section 11); plain palette PNGs for the template's flat placeholder (R3) | a plain PNG [P]: `IHDR` (8 bits, colour type 6, no interlace), `sRGB` (intent 0, as `actool`'s files carry), zlib-compressed `IDAT`, `IEND`. No `CgBI`, `iDOT` or other chunk. Pixels in R, G, B, A order, not premultiplied, as the PNG specification defines |
| Loose icon PNGs: the pixels, from a single-size set | its own downscale | an area-average downscale, by the rules below, so the pixels differ |
| Block numbering | an order that can vary between compiles (section 3) | one fixed order |
| `NameIdentifier` | a number derived from the name in a way not known, unique within one file but not across files (section 7) | its own value: 16-bit, not 0, unique within the file, deterministic (section 7; decision of 2026-12-22) |
| An app icon set that names no file | no message (R6, NOIMG-APP) | a warning that the app will have no icon (section 2) |
| Icons of a per-size set for old versions of iOS | a notice for each: one with Flutter's list, seven with that of flutter_launcher_icons (section 1) | no message (decision 1 before the per-size step, section 14) |
| Loose icon PNGs: the pixels, from a per-size set | the given files' pixels, premultiplied in CgBI | the given files' pixels, not resampled and not premultiplied |
| The cut into chunks | the rule of section 10, "How `actool` cuts a payload" | a rule of its own, which cuts some small images elsewhere (section 10, "What the compiler writes"). The pixels are the same |

**The downscale** (the maintainer's decision of 2026-12-22, merged with the PNG code in #80):
- **Values:** the sRGB values as they are stored, with no conversion to linear light.
- **Each new pixel** is the average of the old pixels it covers, each weighted by the part of it that is covered.
- **Colours are also weighted by alpha,** so a clear pixel's colour does not count.
- **Integers only, rounded half up,** so every platform gives the same bytes.
- **A pixel whose alpha comes out as 0** is written as 0, 0, 0, 0.

## 14. Questions and answers, after the observation runs (R5, R6, R9) and the compare-mode runs (R7, R8, R10)

Each question keeps the number it had in draft 0. **Confirmed**, **inferred** and **open** have the meaning of "How to read this file". The catalogs are those of section 15. Questions 16 to 21 came up after R5 and are answered by R6. The decisions further down are kept as they were taken. "The decision after R7" and "Six decisions after R7" lift some of their limits, and section 1 holds what is in force. What R7 and R8 answer is marked in the questions below, and listed in "Questions answered by the first compare-mode run" and "Questions answered by the second compare-mode run". "What moves after R8", "Decisions after R8" and "Questions before the per-size step" are the newest parts, and hold where an older one says otherwise.

**Blocking questions of draft 0:**

1. **The per-size app icon set.**
   - *Answer:* its keys are Flutter's 19 entries (section 1). `actool` stores 30 renditions: 4 size lists, 20 icons (17 of them as references into 6 atlases) and the 6 atlases (section 9). The loose PNGs take the given 120 and 152 px files' pixels exactly (section 2).
   - *Catalogs:* M, against K.
   - *Status:* confirmed. **Open:** why the 180 px icon is stored a second time as 90 points at 2x with subtype 1792, and why one 29 px icon is rle. Every per-size set of 19 entries has this structure (M; R4; R7, 8; R9). The 25 entries of flutter_launcher_icons have the same kinds of parts, with other indexes (section 9).
   - *After decision 2:* winCode writes the set without atlases and without rle (section 9). The open points are for compare mode.
2. **The bitmap payload.**
   - *Answer:* `MLEC` flags (opaque, in chunks), compression and a chunk count or a length; `KCBC` chunks of one lzfse stream each, or one stream alone; pixels B, G, R, A, premultiplied with rounding, rows top down, padded with zero bytes to a multiple of 32 (section 10).
   - *Catalogs:* K, K2, L, M, N, P and S1 for lzfse; C to J, O, S, X1 to X3 for the other compressions.
   - *Status:* confirmed. The chunk cut is inferred (section 10, corrected after R7 and again after R9). The opaque flag's companion, value 1, means chunks (R7). `actool` itself writes one unchunked stream for a small image (R7). Apple's loader accepts step A's uncompressed blocks and gives exactly the source's pixels, at 1x, 2x and 3x (R8), and step B's compressed ones the same way (R10). `assetutil` reads the files that hold them, but it does not decode the streams. J was stored as deepmap2, so it did not show chunking. The icons and atlases did.
3. **The header fields and TLVs that differ by kind.**
   - *Answer:* field 8 marks image-set renditions, 28 is the colour space and 36 the layout (5 values). 172 is always 1, and the TLVs' values per layout are in section 10.
   - *Catalogs:* all 22, and S1.
   - *Status:* confirmed as values. **Open:** what 172, 1001, 1003 and 1004 mean (1006 is the orientation, question 20). Each takes one value or one shape per layout in all 24 catalogs, so a writer can write those values.
4. **`NameIdentifier`.**
   - *Answer:* one 16-bit number per name, the same in every catalog. It is not unique: two pairs of names collide. For four-letter names it is linear in the characters (section 7).
   - *Catalogs:* Q and all others.
   - *Status:* any number that is unique within the file works, for `assetutil` (R7) and for the loader (R8): confirmed. The derivation stays **open**, and nothing needs it.
   - *After decision 1:* winCode writes its own value (section 7).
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
   - *Status:* confirmed. **Open:** when `actool` splits a node. With at most 126 names, no tree needs a second one (section 3).
10. **`--target-device iphone` alone.**
    - *Answer:* only the phone renditions. Both loose PNGs are written anyway, and the iPad half of the partial `Info.plist` loses `CFBundleIconName` (section 2).
    - *Catalogs:* L, against K.
    - *Status:* confirmed.

**Non-blocking questions of draft 0:**

11. **CgBI with transparency:** the bytes are `50 00 20 02` (section 11). *Catalogs:* K2. *Status:* confirmed. The rest of question 11 stays open, for the later option only.
12. **Dark appearances:** not covered by R5 (milestone 2). *Status:* open.
13. **Whether readers need sorted entries, the 16-byte alignment, a block numbering or Apple's tool strings:** `actool` always sorts by the stored key (section 3), aligns blocks to 16 and names itself. winCode's files keep the first two, and have their own numbering and their own tool strings. `assetutil` lists and thins all 27 of them that hold an `Assets.car` as it does `actool`'s (R7), and the loader finds everything in them (R8). *Status:* neither needs `actool`'s block numbering or Apple's tool strings: confirmed. Open for unsorted entries and another alignment, which nothing tries.
14. **lzfse where `actool` writes deepmap2:** `assetutil` lists it with the same fields and thins it, in `ARGB` and in `GA8 ` (R7). The loader decodes it to exactly the source's pixels, opaque or not (R8). *Status:* confirmed for both.
15. **Plain loose PNGs at App Store Connect:** accepted, without an error or a warning about them [B21]. *Status:* confirmed, for one build with a single-size icon. App Review has not seen one.

**Questions after R5, answered by R6:**

16. **The pixel format of grey with transparency.**
    - *Answer:* `GA8 ` in gray gamma 22, for an alpha channel and for a `tRNS` alike. In lzfse: 2 bytes a pixel, grey then alpha, the grey premultiplied and rounded (section 10).
    - *Catalogs:* T1, T3, and T9 for the bytes.
    - *Status:* confirmed. **Open:** the same in deepmap2, which winCode does not write.
17. **What sets the opaque flag.**
    - *Answer:* the pixels. The flag is set when every pixel is solid, whatever the file's colour type and chunks (section 1, "Transparency").
    - *Catalogs:* T2 and T5 against T1 for the alpha channel; T4 and T7 against T3, T6 and T8 for `tRNS`.
    - *Status:* confirmed. For a bitmap without compression, `assetutil` does not show the flag (section 10, R10).
18. **Palette indices and grey samples of 1, 2 and 4 bits.**
    - *Answer:* stored as their 8-bit siblings are; the files are byte-identical.
    - *Catalogs:* P1, P2, P4 against P8; G1, G2, G4 against G8.
    - *Status:* confirmed for what the images hold: two palette colours, and black and white. R7 confirms it for 4 and 16 palette colours and for every grey level at 2 and 4 bits.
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
| 22 | The block table past 255 blocks | The same form, with more pairs. The count is rounded up to a multiple of 8. The last 20 bytes are zero (section 3) | Form and count confirmed (Q; R7, 22). Meaning of the 20 bytes open | |
| 23 | The order of names | By their bytes, not their length (section 3) | Confirmed. When one name starts another, the shorter one is first: confirmed (R7, 13) | |
| 24 | Where the variables and the block table start | At the next multiple of 16, always (section 3) | Confirmed in the 35 files | |
| 25 | The chunks of an image under 64 rows | R7 shows 40 and 87 rows, R9 44, 60 and 62. The four rules of the earlier drafts fail, and a fifth fits all 16 sizes (section 10) | Inferred, for `actool`. The compiler keeps its own cut | |
| 26 | `GA8 ` in lzfse: byte order and row padding | Grey, then alpha, for opaque grey as well. The rows are padded to 32 bytes (section 10) | Confirmed (R7, 1 and 8) | |
| 27 | A colour PNG whose pixels are all grey | Stored exactly as the grey image with the same pixels, with transparency and without (section 1) | Confirmed at 8 bits for colour types 2, 3 and 6, and for two more forms (R7, 17; R8, 36, 37, 66 and 67). At 16 bits it is not so: a second rendition is added (R8, 38). Inferred for the others | |
| 28 | 2 and 4-bit palettes with more than two colours | Stored as the 8-bit image of the same pixels is | Confirmed (R7, 18) | |
| 29 | A colour with alpha below 1, or a component outside 0 to 1 | Stored as given: not clamped, and the components not multiplied by alpha (section 10) | Confirmed for 0.5, 1.2 and −0.1 (R7, 11 and 12). An alpha is rounded to float32 (R8, 46 and 47) | |
| 30 | Names that are not ASCII, or are over 127 bytes | Over 127 bytes: cut in the header, whole in the facet. Not ASCII: UTF-8, decomposed in two of three places (section 7) | Confirmed for the length. Observed once for each kind of name that is not ASCII, and open in general | |
| 31 | Two names of one catalog with the same `NameIdentifier` | The second name gets another number (section 7) | Confirmed for one pair (R7, 21). How it is picked is open | |
| 32 | A tree without entries | None observed (section 3) | Open | No catalog is known to give one |
| 33 | An app icon set not named `AppIcon` | Its name takes `AppIcon`'s place everywhere. A second set, not asked for, is ignored (section 2) | Confirmed (R7, 14 and 15) | |
| 34 | The version numbers with another Xcode | One Xcode build observed (section 4) | Open | The format-watch run |
| 35 | The `info` values that `actool` accepts | Author `xcode` with version 1 (section 1) | Confirmed for that pair, for one other author and for no `info` at all, all with the same files (R7, 23). Open for another version | |

**Questions before the first compare-mode run** (draft 4), from the files already observed. None needed a run:

| | Question | Answer | Status | Answered by |
| ---: | --- | --- | --- | --- |
| 36 | Which development regions were observed | `en`, and none given. Every command that names a region names `en`: all 51 of R5 and R6, S1's, S2's, and Xcode's own in R1 to R4. The app icon samples of R1 to R4 called `actool` without the option | Confirmed | |
| 37 | Whether the region changes any output | Between none given and `en`, nothing (below). `fr` changes nothing either | Confirmed for `fr` against `en`: every file is the same (R7, 35). Inferred for none against `en`, and for any other, which decision 1 after R7 accepts | |
| 38 | Whether an icon PNG that is not 1,024 × 1,024 was ever compiled as a single-size icon | No. All 12 single-size compiles (the icon samples of R1 to R4, S1, S2, K, K2, L, N, P and T9) had a PNG of exactly that size. The smaller icons observed all belong to per-size sets | Confirmed that there was none. With one of 512 × 512 (R7, 34), 1,023 × 1,023 or 2,048 × 2,048 (R8, 41 and 40), `actool` stops (section 1) | |
| 39 | A missing named file, a cut-off `Contents.json`, a damaged PNG and the inputs that section 1 lists under "What R7 showed" | None observed before R7 | Answered by R7, 24 to 34 (below) | |

**For question 37,** the icon samples of R1 to R4 (no region) were compared with S1 (`en`), which has the same icon and the same launch colour:
- **`Assets.car`:** R2, R3 and R4 hold all five of S1's renditions, at the same keys and byte for byte. R1, which has no colour, holds the four of the icon. `KEYFORMAT`, `EXTENDED_METADATA`, `APPEARANCEKEYS`, `CARHEADER` (its number of renditions aside), and the facets and `BITMAPKEYS` entries of the names they share are equal too.
- **The partial `Info.plist`** is the same 713 bytes.
- **The loose PNGs** have exactly the same pixels. Their form differs (plain PNG against CgBI). In R4's replays, leaving out `--compress-pngs` alone also changes the loose PNGs.
- **Other options differ too:** the samples also lack `--compress-pngs`, `--enable-on-demand-resources` and `--export-dependency-info`. The renditions are equal all the same, so none of these changed them either.
- **The limit:** `en` may simply be what `actool` takes when no region is given. R7 adds `fr`, compared with `en` on one catalog with a colour, an image and an icon (35): every file is the same, byte for byte.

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
2. **The compiler stops the user only where `actool` was observed to stop.** Broken JSON, a missing named file and a damaged PNG are out of scope, and are reported as probable mistakes. (R7 then showed `actool` stop at one form of broken JSON: see section 1.)

### The development region (the maintainer, 2026-12-23)

**Only `en`, or none given, is in scope until observed.** Any other region is past a limit of section 1, as the A side proposed: only `en` and none were observed (question 36), and between those two nothing changes (question 37). Catalog 35 can lift the limit. No question is left for the maintainer.

### Questions answered by the first compare-mode run

R7 (2026-12-23). The number is the catalog's in section 15. "Same files" means that every file is byte-identical to the control's: `Assets.car`, the loose PNGs and the partial `Info.plist`. The bitmaps in lzfse were decoded and compared with their sources' pixels. Those in deepmap2 cannot be decoded, so for them only equal bytes show equal pixels.

| | Question | Answer | Status |
| ---: | --- | --- | --- |
| 1 | Opaque grey in lzfse | 2 bytes a pixel, grey then 255. Both icons decode to the source exactly | Confirmed. The row's rounding is inferred for it |
| 2 | Grey at 2 and 4 bits with every level | Same files as the 8-bit images | Confirmed |
| 3 | A PNG that no `Contents.json` names | Same files as C. A warning | Confirmed |
| 4 | A `.DS_Store` in the catalog folder and in the set folder | Same files as C. No message | Confirmed |
| 5 | An image set in a folder without `Contents.json` | Same files as C | Confirmed |
| 6 | An app icon set that names no file, beside a colour | Same files as A | Confirmed |
| 7 | A colour set and an image set of one name | Both stored under one identifier, with one facet (section 7) | Observed, one pair |
| 8 | A per-size icon set in grey with transparency | M's structure in `GA8 `. The rows' padding is confirmed. All 20 icons decode to their sources | Confirmed |
| 9 | Small icons and the chunk cut | No atlas. 40 rows in one stream without chunks, 87 rows as 29, 29, 29 (section 10) | Observed. The rule is inferred |
| 10 | Deployment targets 13.0 and 26.5 | Only the version text differs (section 4) | Confirmed for both. Inferred between them, open outside |
| 11 | Alpha 0.5 | Stored as 0.5, nothing else changes | Confirmed |
| 12 | Components 1.2 and −0.1 | Stored so, not clamped | Confirmed |
| 13 | The order when one name starts another | The shorter one first | Confirmed |
| 14 | An app icon set with another name | The name replaces `AppIcon` everywhere (section 2) | Confirmed |
| 15 | A second app icon set | Same files as K | Confirmed |
| 16 | An iPad-only app | The mirror image of L (section 2) | Confirmed |
| 17 | A colour PNG with only grey pixels | Same files as the grey PNG of the same pixels, without transparency (H) and with it (T1) | Confirmed for colour types 2 and 6 |
| 18 | Palettes of 4 and 16 colours at 2 and 4 bits | Same files as the 8-bit images | Confirmed |
| 19 | Names that are not ASCII | UTF-8, decomposed in two of three places (section 7) | Observed, one name of each kind |
| 20 | Names of 127 and 130 bytes | Whole in the facet, cut at 127 bytes in the header | Confirmed |
| 21 | Two names with one identifier | The second gets another one | Confirmed for one pair |
| 22 | The block table at 49 colour sets | 258 blocks, 264 pairs, a region of 2,136 bytes, as section 3's rule had given | Confirmed |
| 23 | Another author, and no `info` | Same files as A, both | Confirmed |
| 24 | A named file that is not there | Same files as C, exit 0, a warning that names the file | Confirmed |
| 25 | A `Contents.json` that is cut off before its last brace | Exit 1 and an error. The files of the other set are A's | Confirmed for this form of broken JSON only |
| 26 | A damaged PNG | Exit 0, no message. An image of the declared size is stored | Confirmed. What it shows is open |
| 27 | A JPEG named `.png` | Exit 0, no message. It is stored | Confirmed. Its pixels are open |
| 28 | `"0.2"`, `"0xFF"`, `"255"`, `"1"` | 0.2, 1, 1 and 1 ÷ 255 (section 10) | Confirmed for these four |
| 29 | Two entries at one scale | Same files as C: the first is stored. A warning about the other | Confirmed for this order |
| 30 | One file in two entries | One rendition for each scale: C's and D's | Confirmed |
| 31 | A name that differs in case only | "Does not exist", on a disk that ignores case. Nothing is stored | Confirmed |
| 32 | A name ending in `.PNG`, in an image set | C's rendition with that name. A warning | Confirmed for image sets |
| 33 | An app icon set in a package's catalog | Nothing is stored. Exit 0, no message | Confirmed for a set alone in its catalog |
| 34 | An icon of 512 × 512 pixels | Exit 1, no `Assets.car` (section 1) | Confirmed |
| 35 | The development region `fr` | Same files as N | Confirmed |

**winCode's own files in R7** (what `assetutil` says of them; ADR-0018, section 3). winCode compiled 28 of the 75 catalogs, and one of them holds no image. In the other 27, whole and thinned for three device classes, `assetutil` lists every image and colour with the same fields as in `actool`'s file, but for those that may differ. `actool`'s atlases are the one other difference, and ADR-0018 allows it. So `assetutil` takes winCode's own identifiers, tool strings and block numbering, lzfse where `actool` writes deepmap2, and no atlas. It does not decode a stream, so R7 left open whether Apple's loader draws them. R8 answered it: the loader gives every image exactly (below, "Questions answered by the second compare-mode run").

### The decision after R7

**The maintainer's standing rule** (2026-12-23): a case moves into scope only if `actool`'s output is byte-identical to its control's, or if its form is now fully known and confirmed. It moves for what was observed and no further. The six decisions below then go further in some places.

**What moves:**

| By | Cases |
| --- | --- |
| Byte-identical output | Grey at 2 and 4 bits with any level (2). An unnamed PNG in an image set's folder (3). A `.DS_Store` in the catalog folder or an image set's folder (4). One group folder level without `Contents.json`, with image sets (5). An app icon set without a file, beside colour sets (6). A second app icon set (15). Colour types 2 and 6 with only grey pixels, the second with transparency (17). No `info`, or the other author observed (23). `"0.2"` (28). The region `fr` (35) |
| A form that is known and confirmed | Opaque grey, and with it case (g) (1). The targets 13.0 and 26.5 (10). Alpha 0.5 (11). The components 1.2 and −0.1 (12). Another ASCII name of the app icon set (14). `ipad` alone (16). ASCII names over 127 bytes (20). `"0xFF"`, `"255"` and `"1"` (28). One file at two scales (30). `.PNG` in an image set (32). An app icon set alone in a package's catalog (33) |
| By a decision of the maintainer (below) | More than 255 blocks (22) |
| Already in scope, now confirmed | The order of names (13). Palettes of more than two colours at 2 and 4 bits (18). Two names to which `actool` once gave one identifier (21) |

**What stays out, and why:**

| Case | Why |
| --- | --- |
| Two sets with one name (7) | One pair was seen. Which set gets the facet in general, and how the masks combine, is not known |
| Another per-size icon list (9) | One list was seen. It gives no loose PNG, and `actool` warns that required icons are missing |
| Names that are not ASCII (19) | One name of each kind. Two forms of one name in one file, and other characters are not known |
| A missing file (24, 31), two entries at one scale (29) | The files are the control's, but an image that the user named is left out. So the maintainer decided (below, 3 and 4) |
| A damaged PNG (26), a JPEG named `.png` (27) | What `actool` stores for them cannot be read |
| A cut-off `Contents.json` (25), the 512 px icon (34) | `actool` stops, so the compiler now stops the user (section 1) |

### Six decisions after R7 (the maintainer, 2026-12-23)

The A side proposed six changes. The maintainer decided on each. Section 1 holds the rules.

1. **Ranges.**
   - **Accepted:** any deployment target from 13.0 to 26.5, any development region, and any author in an `info`, whose version stays 1.
   - **Accepted on a condition:** alpha from 0 to 1, components outside 0 to 1, and whole and hexadecimal numbers up to 255, but only where one written rule explains every value seen. Where two rules fit, only the observed values are in scope. The condition gives (section 10):

     | | Rules that fit | In scope |
     | --- | --- | --- |
     | A component with a decimal point | one | the range |
     | A whole number | two | `"1"` and `"255"` |
     | A hexadecimal number | more than one | `"0xFF"` |
     | Alpha | two | `"1.000"` and `"0.500"` |

   - **Not yet:** the grey rule for palette PNGs, for RGBA with every pixel solid and for 16-bit PNGs. Out of scope until Part B's run shows it.
   - **Not yet:** an error for any wrong size of a single-size icon. Only 512 × 512 stops the user. Any other wrong size is out of scope and a probable mistake.
2. **More than 255 blocks: accepted.** There is no limit on blocks, and at most 126 names.
3. **A missing named file: accepted for image sets.** The rest is compiled with a warning, but only when the set still has at least one image. A missing icon file, or a set left with no image, is out of scope and a probable mistake.
4. **Two images at one scale: accepted.** They stay out of scope, as a probable mistake.
5. **The chunk cut: accepted.** The rule that fits every observed payload replaces the older one before Part B. It stays marked inferred.
6. **An image whose only coloured pixels are fully clear: accepted.** It is out of scope until observed.

Eight small catalogs for what is still open go into Part B's run (section 15, "The second compare-mode run"). It was made on 2026-12-24 as R8.

### Two corrections to draft 5 (the maintainer, 2026-12-24)

Draft 5 made two rules wider than what R7 had shown. Section 1 has the rules as they are now. The B side built them so.

1. **Broken JSON.** Draft 5 stopped the user at any `Contents.json` of a set "that is not valid JSON". Only a file that ends before its JSON is complete was observed (25), so only that stops the user:
   - any other syntax error in a set's `Contents.json` is out of scope and a probable mistake, reported with its line;
   - a file that is not UTF-8 is out of scope;
   - a broken `Contents.json` of the catalog folder itself is out of scope, and not a probable mistake;
   - a file that is cut off inside a text and followed by a line break counts as another syntax error.
2. **`.PNG`.** A name that ends in `.PNG` is accepted in image sets only, with the warning. For an app icon it is out of scope until observed.

### Questions answered by the second compare-mode run

R8 (2026-12-24). The number is the catalog's in section 15, and "same files" means what it means for R7.

| | Question | Answer | Status |
| ---: | --- | --- | --- |
| 36 | A palette PNG with only grey colours | Same files as H | Confirmed |
| 37 | An RGBA PNG with only grey pixels, every one solid | Same files as H | Confirmed |
| 38 | A 16-bit RGB PNG with only grey pixels | H's rendition, and a second one in `GA16` for P3 (section 1) | Observed, one image |
| 39 | Colour only in fully clear pixels | Same files as T1: the clear pixels' colour does not count | Confirmed for colour type 6 |
| 40, 41 | A single-size icon of 2,048 × 2,048 and of 1,023 × 1,023 pixels | Exit 1, no `Assets.car`, and the messages of 34 | Confirmed for both |
| 42 | An image set whose only file is missing, beside a colour | Same files as A. Exit 0, a warning that names the file | Confirmed |
| 43 | An icon set whose file is missing, beside a colour | Same files as A: no icon, and an empty partial `Info.plist`. Exit 0, a warning that names the file | Confirmed |
| 44, 45 | Whole and hexadecimal numbers | The number ÷ 255 in float64 (section 10) | Confirmed. One rule is left |
| 46, 47 | Alpha 0.3 and 0.7 | Rounded to float32 (section 10) | Confirmed. One rule is left |
| 48 | Two more icon sets, one of them per size | Same files as K. No message | Confirmed |
| 49 | A second icon set without a file | Same files as K. No message | Confirmed |
| 50 | A second icon set of 512 × 512 pixels | Same files as K. Exit 0, a warning about the size | Confirmed |
| 51 | A second icon set with the image set's name | Same files as N. No message | Confirmed |
| 52 | An icon set without a file, beside an image | Same files as C. No message | Confirmed |
| 53 | An image set without a file, beside other sets | Same files as N. No message | Confirmed |
| 54 | A comma after the last entry | Same files as N. Exit 0, no message | Confirmed for this one place |
| 55 | An empty `Contents.json` in an image set | Exit 1 and the error of 25. The other sets' files are written | Confirmed |
| 56 | An icon file named `.PNG` | K's files, with that name in two headers. A warning | Confirmed for a single-size set |
| 57 | An unnamed `.PNG` | Same files as C. No message | Confirmed |
| 58 to 64 | Group folders: empty, nested, with a `Contents.json`, with a colour set, with a text file, named `Group.v2`, with a name that is not ASCII | Same files as the control's, all seven. No message | Confirmed |
| 65 | An entry without a file before one with a file, both at 1x | The image is not stored: no `Assets.car`. Exit 0, and a warning that the set has an entry that belongs nowhere | Confirmed for this order |
| 66 | An RGB PNG with only grey pixels and a `tRNS` | Same files as its grey twin | Confirmed |
| 67 | An RGB PNG with only grey pixels, `sRGB` and `gAMA` | Same files as H | Confirmed |
| 68 | The targets `15` and `15.0.1` | Stored as given. Nothing else differs from N | Confirmed |

**What Apple's loader does with winCode's files** (R8, Part B; the iOS 26.5 Simulator). Its 56 catalogs that hold something to load have 93 images and 77 colours. The app asked for each by name, from winCode's file and from `actool`'s:
- **It needs none of `actool`'s own choices:** not its name identifiers, not its tool strings, not its block numbering, and not its atlases.
- **It reads the uncompressed lzfse form at 1x, 2x and 3x** (73, 11 and 9 images): `ARGB` and `GA8 `, opaque or not, in one stream or in chunks. Every pixel is exactly the source's, premultiplied by the rule of section 10.
- **It gives every image the size, scale and colour space** that it gives for `actool`'s file.
- **Colours** are equal from both files. A component above 1 comes out as 1.0 and one below 0 as 0.0, from both files alike.
- **The home screen** shows the icon from winCode's `Assets.car` and loose PNGs. The two icons were compared in one screenshot, without their rounded edges: they differ by at most 2 of 255 in a channel.

**winCode's own files in R8, seen by `assetutil`** (Part A): winCode compiled 66 of the 111 catalogs, called 43 out of scope and stopped at 2 (25 and 34). Whole and thinned, the 66 match `actool`'s by rung 1's rules. One of them needed a new rule first: the dimension1 attribute in `actool`'s key format (section 5; ADR-0018, section 3).

### What moves after R8

By the maintainer's standing rule ("The decision after R7"), for what was observed and no further. Sections 1, 2 and 10 hold the rules.

**Together in one catalog:** each rule is applied on its own, as those of R7 are, so forms that each change nothing may occur together. The maintainer accepted this on 2026-12-24. No catalog was made for each combination.

| By | Cases |
| --- | --- |
| Byte-identical output | Three more forms of a colour PNG with only grey pixels, and case (c) of one (36, 37, 66, 67). Colour only in fully clear pixels (39). App icon sets that are not asked for: two of them, a per-size one, one without a file, one of 512 × 512 pixels, one with an image set's name (48 to 51). An icon set without a file beside an image set (52). An image set without a file beside other sets (53). An unnamed `.PNG` (57). Group folders (58 to 62 and 64) |
| A form that is known and confirmed | A single-size icon file named `.PNG` (56). The targets written with one and with three numbers (68) |
| Decision 1 after R7: one rule is left | Whole numbers from 0 to 255, hexadecimal ones from 0x00 to 0xFF, and alpha from 0 to 1 (44 to 47) |

**What stays out:** the 16-bit image (38), because `actool` adds a P3 rendition that winCode does not write. Also a group folder with a point in its name (63), by the maintainer's decision, although its output is the control's.

### Decisions after R8 (the maintainer, 2026-12-24)

The standing rule does not settle these. Sections 1, 2 and 10 hold the rules, and the compiler follows them from its version 3 on.

| | Case | What was observed | Decision |
| ---: | --- | --- | --- |
| 1 | A single-size icon of a wrong size | `actool` stops at 512, 1,023 and 2,048 pixels, all square, with the same messages (34, 40, 41). No other size, and no PNG that is not square, was observed | **The compiler stops the user at every square size other than 1,024.** An icon that is not square stays out of scope and a probable mistake |
| 2 | An empty `Contents.json` of a set | `actool` stops with the same error as at a cut-off file (55) | **The compiler stops the user,** only for a set's file of 0 bytes |
| 3 | A comma after the last entry of a list | `actool` reads the file. The output is the control's (54) | Out of scope and a probable mistake, reported with its line |
| 4 | A set left with no image, because its named file is missing | `actool` only warns. Without the icon's file the app has no icon (43). An image set is left out (42) | Out of scope and a probable mistake, both |
| 5 | Two entries at one scale, the first without a file | `actool` only warns. The file that the second one names is left out (65) | Out of scope, and now a probable mistake too. Later extended to both orders (decision 4 before the per-size step) |
| 6 | Limits that stood only because no more was tried | Two app icon sets that are not asked for (48), two levels of group folders (59), and an alpha with three digits after the point (44 to 47) | **No limit** on the number of such icon sets, nor on the levels. **The alpha keeps its limit:** one or two digits were not observed |
| 7 | A group folder with a point in its name | `Group.v2` changes nothing (63) | Out of scope, whatever the suffix. 63 stays an observation |

What 1 and 6 say beyond the observed cases is inferred. The third observation run (R9) tried an icon that is not square, the two alphas, a third icon set and a third level. "Decisions after R9", below, extend 1 and lift the alpha's limit in 6.

### Questions before the per-size step

Asked by the B side before it builds the per-size set (2026-12-24), and answered from the files already observed. None needed a run. "Not observed" means that no saved file shows it. The last column has the catalog of section 15 that will.

| | Question | Answer | Status | Answered by |
| ---: | --- | --- | --- | --- |
| 40 | The partial `Info.plist` for the full 19 entries | The single-size set's, byte for byte: 713 bytes, both `CFBundleIconFiles` lists and both names (section 2) | Confirmed: M, R7's 8, and the template in R4 | |
| 41 | The full keys of the four size lists | Section 9 has them. The one with subtype 1792 has scale 1 | Confirmed: the same in all three sets | |
| 42 | `iphone` alone and `ipad` alone, with a per-size set | For a single-size set, only the asked device's renditions stay, both loose PNGs are written, and the other device's half of the plist loses its name (section 2). Whether that holds for a per-size set, and what becomes of the marketing icon and the 180 px copy, no file showed | Answered by R9 (below) | 76, 77 |
| 43 | Whether the deployment target changes anything in a per-size set | All three were compiled at 15.0. In the kinds of rendition that R7 compared, only the version text changes (section 4). Atlases and size lists of a per-size set were not among them | Answered by R9 (below) | 78, 79 |
| 44 | A file of the wrong size, and an entry without a file | A single-size set stops `actool`, or is warned about when it is not asked for (sections 1 and 2). A list that lacks entries altogether gives exit 0, and a warning for each size that is required (9) | Answered by R9 (below) | 86 to 88 |
| 45 | `actool`'s notice about the 76 × 76 1x icon | Given in every compile of the 19 entries as the asked set, and not for a set that is not asked for (48) | Confirmed. Decision 1 below | |
| 46 | The 19 entries, and whether their order matters | Section 1 has them. All sets observed have Flutter's order. The order of the keys inside an entry does not matter: confirmed | The order of the entries: answered by R9 (below) | 85 |
| 47 | A per-size set that is not asked for and names no file | A single-size one changes nothing (49), and so does a per-size one with its files (48) | Not observed. Decision 2 below | none planned |
| 48 | An app icon set beside other sets in a package's catalog | Alone, nothing is stored (33). Sections 1 and 2 now both say that only this is in scope | Beside other sets: not observed | none planned |
| 49 | `{}` as a group folder's `Contents.json` | As the catalog folder's own it changes nothing (23). A group folder with only an `info` changes nothing either (60) | Answered by R9 (below), which lifts decision 3 | 75 |
| 50 | Two entries of one image set at one scale, of which only one names a file | The empty one first: the file is left out (65) | The empty one second: not observed. Decision 4 below | none planned |

The numbers in the last column and those in brackets are catalogs, not questions.

**The maintainer's decisions** (2026-12-24):

1. **The notice about the 76 × 76 1x icon:** the compiler does not repeat it (section 1).
2. **A per-size set that is not asked for and names no file:** out of scope until observed (section 2).
3. **`{}` as a group folder's `Contents.json`:** out of scope until observed. R9 observed it (75), and it is in scope (section 1).
4. **Two entries of one image set at one scale, of which only one names a file:** out of scope and a probable mistake, in both orders (section 1).
5. **A second per-size list:** milestone 1 is to support the 25 entries that flutter_launcher_icons writes, once they are observed. R9 observed them (80), and they are in scope (section 1).

### Questions answered by the third observation run

R9 compiled catalogs 69 to 90 of section 15. "The same files" means byte for byte: `Assets.car`, the loose PNGs and the partial `Info.plist`.

| | Question | What `actool` did | Status |
| ---: | --- | --- | --- |
| 69 | A single-size icon of 1,024 × 512 pixels | Exit 1, with the messages of 34: a warning about the size, then the error that the set has nothing it can use. No `Assets.car`, no loose PNG, an empty partial `Info.plist` | Confirmed. Decision 1 below |
| 70 | An alpha of `"0.3"` | The same files as `"0.300"` (46) | Confirmed. In scope |
| 71 | An alpha of `"0.25"` | A's file, but for the stored alpha, which is 0.25 | Confirmed. In scope. The value does not show the rounding (section 10) |
| 72 | Three app icon sets that are not asked for, two single-size and one per-size | The same files as K | Confirmed |
| 73 | An image set three folders down | The same files as C | Confirmed |
| 74 | The app icon set in a group folder | The same files as K | Confirmed for the single-size set. In scope |
| 75 | `{}` as a group folder's `Contents.json` | The same files as C | Confirmed. In scope |
| 76, 77 | A per-size set for one device alone | The same files as M, for the iPhone and for the iPad. The notice about 76 × 76 is missing for the iPhone | Confirmed. In scope. A single-size set behaves otherwise (section 2) |
| 78, 79 | A per-size set at 13.0 and at 26.5 | M's files, but for the target's text in `Assets.car` | Confirmed. In scope |
| 80 | The 25 entries of flutter_launcher_icons | Exit 0, seven notices, 39 renditions, both loose PNGs and M's partial `Info.plist` (sections 1, 2, 8 and 9) | Confirmed. In scope |
| 81, 82 | The same for one device alone | The same files as 80. The notices are those of the asked device | Confirmed. In scope |
| 83, 84 | The same at 13.0 and at 26.5 | 80's files, but for the target's text | Confirmed. In scope |
| 85 | The 19 entries in the reverse order | The same files as M | Confirmed. In scope. Inferred for the 25 |
| 86 | The phone's `60x60` 2x file at 119 × 119 pixels | Exit 0, with warnings. The icon and its loose PNG are left out (sections 2 and 9) | Confirmed for this entry. Out of scope, a probable mistake |
| 87 | That entry without a file | The same files as 86, with one warning | The same |
| 88 | That entry's file is not there | The same files as 86, with warnings that name the file | The same |
| 89 | The phone's `40x40` 3x entry names the `60x60` 2x file | M's structure. The icon has that file's name and pixels. No warning | Confirmed. In scope |
| 90 | Every icon in colour with transparency | M's structure, without the opaque flag (section 9) | Confirmed. In scope |

### Decisions after R9 (the maintainer, 2026-12-24)

Taken before the results were read, each on the condition that the files do not contradict it. **None of them does.** Sections 1, 2 and 10 hold the rules, and the compiler follows them from its version 4 on.

1. **The icon's size** (69): a single-size icon of any size other than 1,024 × 1,024 stops the user, square or not. That goes further than the four sizes observed. It extends decision 1 after R8.
2. **The alpha** (70, 71): one to three digits after the point are in scope, because one rule explains every alpha seen. It lifts the limit of decision 6 after R8.
3. **Sets and folders** (72 to 75): in scope, since each gives its control's files. So an app icon set may lie in a group folder.
4. **Devices and targets of a per-size set** (76 to 79, 81 to 84): the iPhone alone, the iPad alone and the targets from 13.0 to 26.5 are in scope, for both lists.
5. **The order of the entries** (85): any order is in scope, for both lists.
6. **Faults in a per-size set** (86 to 88): a file of the wrong size, an entry without a file and a missing file are out of scope and a probable mistake. The report names the entry and the file.
7. **One file in two entries** (89): in scope, when its pixels fit both.
8. **Colour icons with transparency** in a per-size set (90): in scope.
9. **Any other per-size list** is out of scope, and the reason says which entries are missing or extra.
10. **The set that flutter_launcher_icons makes with `ios: "<name>"`:** out of scope and a probable mistake. The message says what the setting did and how to fix it. Decision 3 after draft 9 changes its words.

**One older decision no longer says what it said.** Decision 5 after R7 gave the compiler the chunk cut that fits every payload observed. R9 shows a payload that it does not fit (section 10). The maintainer has decided that the compiler keeps its cut (below).

### Three decisions after draft 9 (the maintainer, 2026-12-24)

Draft 9 left the first two open. None of the three rests on a new observation.

1. **An app icon set with the 25 entries of flutter_launcher_icons that is not the one asked for** is left out of every file, and the log says so, like one with Flutter's 19 entries (section 2). What speaks for it: sets of 19 entries that are not asked for change nothing (48, 72), and nothing of such a set is stored. It is inferred for the 25.
2. **The compiler keeps its own chunk cut** (section 10). It is not `actool`'s, and does not become so: the pixels are the same under any cut, Apple's loader reads this one (R8), and the bytes of today's files stay as they are.
3. **The message about the `ios` setting of flutter_launcher_icons** (section 1). The sign stays as it is: a set with none of its files, all of them in the `AppIcon.appiconset` beside it. But a set copied by hand can look the same, so the message says "probably", and never states as a fact that the package was run.

### Flutter's default launch image

**The image:** three PNGs of one pixel (`LaunchImage.png`, `@2x`, `@3x`), 8-bit grey with alpha, the pixel fully clear, with no chunk beside `IHDR`, `IDAT` and `IEND` (flutter_template_images 5.0.0). `actool` stores it as three `GA8 ` renditions that are not opaque, in deepmap2 [R3, R4].

**For writing it, the spec has every field:**

| Part | What the compiler writes | From |
| --- | --- | --- |
| Keys | scale 1, 2 and 3, element 85, part 181, the name's identifier. The scale mask of its `BITMAPKEYS` entry is 14 | R2, R3, R4 |
| Header | flags 16, 1 × 1, the scale × 100, `GA8 `, colour space 2, layout 12, the file's name | R3, R4 |
| TLVs | the five of a bitmap, with row length 32 | R3, R4; 2 × 1 rounded up to 32 gives the same |
| Payload | `MLEC` flags 0 (not in chunks, not opaque), compression 4, the stream's length, then one lzfse stream of 1 row | T9, and the cut of section 10, which is inferred. Changed by decision 5 after R7: it was one `KCBC` chunk |
| Row | 0, 0 (the grey premultiplied by alpha 0, then the alpha), then 30 zero bytes | T9's rule |

`actool` never writes `GA8 ` in lzfse in an image set, because it uses deepmap2 there. R7 compiled this catalog with winCode too: `assetutil` lists all three images as in `actool`'s file, but for the compression. That file still had the older cut. In R8, with the cut of today, the loader reads all three from winCode's file, and each is the source's clear pixel.

**For reading its catalog:** the template has no `Contents.json` in the catalog folder (3.47.5, and 3.47.7, the version that R3 and R4 used), and it puts a `README.md` in `LaunchImage.imageset`. Both are accepted (decision 2).

R3 and R4 compiled the catalog of an app made by `flutter create`, and `actool`'s only notice was the one about the 76 × 76 1x icon. Inferred: it accepts both. The run did not keep a listing of its input.

**The whole default catalog** also holds the per-size icon set, so it compiles only after milestone 1's second step.

### What still blocks the B side

**Nothing blocks the compiler's version 4,** the per-size set with both lists (below), **or step B,** the lzfse encoder (section 12). R9 showed no new block, layout or TLV type.

**No question is left for the maintainer.** The two that draft 9 left open are decided ("Three decisions after draft 9"), and "What the B side changes after draft 9" has what follows.

**What goes to the cloud job** is what section 1 leaves out. "The decision after R7", "Six decisions after R7" and "What moves after R8" list what stays out, with the reasons. "Decisions after R8", "Decisions after R9" and "Three decisions after draft 9" have the maintainer's decisions on what those runs left open.

The B side implements milestone 1 in the order of ADR-0018, section 8: the single-size icon set, image sets and colour sets first, then the per-size icon set.

**Answered by R8:** Apple's loader accepts winCode's own identifiers (decision 1), step A's uncompressed blocks (question 2), the chunk cut on small images (section 10), and what questions 13 and 14 ask of it. This was seen in the Simulator.

**Answered by R10:** the loader reads step B's compressed blocks, `bvx2` and `bvxn`, in an image set (section 12). This was seen in the same Simulator.

**Answered by build 21** [B21]: an iPhone read the launch colour from the compiler's file, by its name, so iOS on a device reads winCode's container and its identifiers. App Store Connect accepted the file and the plain loose PNGs (question 15). The icon was right too, but iOS may have taken it from the loose PNGs. Not shown by it: an image set, a per-size icon set, an iPad.

**Open, but for compare mode and the Proven builds, not before the start:**
- the per-size step's open points (section 9).

**The one gap without a planned answer:** no planned build carries a per-size icon set, because builds 21 and 22 are single-size (ADR-0018, section 4). Until a build with one is Proven, a per-size set is compiled only for an app that has opted in, and the default flip covers the single-size set alone. Which build carries a per-size set, and when, is open.

### What the B side changes after R7

This list made the compiler's version 2. Where the list after R8, below, says otherwise, that one holds.

By section of this file, with the maintainer's six decisions in it. Each line names a rule, and the section has it in full.

**Two of these change what a catalog that is in scope today gives,** so the compiler's version number goes up, and the hashes pinned beside it change:
- the chunk cut (section 10): other bytes for small images, with the same pixels;
- an image whose only coloured pixels are fully clear (section 1): it goes out of scope.

The chunk cut has to be in before Part B's run (ADR-0018, section 8, step 7).

| Section | Change |
| --- | --- |
| 1, `info` | Accept a `Contents.json` without `info`, and any text as the author. The version stays 1 |
| 1, set types | Accept a group folder in the one form described. Its image sets are read as if they lay in the catalog folder. Two sets with one name stay out, also when one of them is in a group folder |
| 1, files and folders | Ignore a `.DS_Store` in the two places named. Ignore a PNG that no `Contents.json` names in an image set's folder, with a warning that names it |
| 1, "Until observed" | Replace the limits by those of the table. The target has a range, compared as numbers, and one way to be written. The number of names has a limit. Drop the limits on the region, the devices, the icon set's name, a name's length and the number of blocks |
| 1, inputs in scope now | Accept one file in two entries of an image set at different scales. Accept a name that ends in `.PNG` in an image set, with a warning. Ignore an app icon set in a catalog that is not the app's, when it is alone |
| 1, a missing named file | In an image set where at least one other named file is there: treat the entry as one that names no file, compile the rest, and warn with the file's name. In every other case the catalog is out of scope and the missing file is a probable mistake |
| 1, "When the compiler stops the user" | Stop at a set's `Contents.json` that is cut off, and at a single-size icon of the size named. Both are errors with a message of their own that names the set or the file, no longer a reason for the cloud job, and the lane treats them as it treats the missing app icon set. A cut-off `Contents.json` is no longer a probable mistake, and any other syntax error in a set's still is one, with its line. No other wrong icon size is an error |
| 1, probable mistakes | Follow the table: a set left with no image, a missing icon file, two entries at one scale, a damaged PNG, and an icon of any other wrong size. Each is out of scope, and the report names the file |
| 1, PNG files | Accept opaque grey, and case (g) at every level: scale a sample to 8 bits as the table says. Store a colour PNG with only grey pixels as grey, in the two forms marked in scope. The third row of that table stays out. A colour PNG whose only pixels that are not grey are fully clear goes out of scope |
| 2, the app icon name | Use the asked name for the loose PNGs, the partial `Info.plist`, the facet and the size lists |
| 2, a second app icon set | Leave it out of every file. Say so in the log |
| 2, `ipad` alone | Write the pad renditions only, both loose PNGs, and the partial `Info.plist` as described |
| 2, a set without a file | Beside colour sets, an app icon set without a file adds nothing, and the warning stays |
| 3 | The writer has to work past 255 blocks, by the block table's rule as it is. No tree needs a second node, because of the limit on names. The order of names is confirmed as it is |
| 4 | Write the deployment target that was asked for as the version text. Nothing else depends on it |
| 7 | Keep a long name whole in the facet's key |
| 10, header | Cut the name field at 127 bytes, so that a NUL always follows |
| 10, row length and pixels | Write opaque grey with 2 bytes a pixel, grey then 255, the opaque flag set, and the row rounded like the others |
| 10, colour payload | Follow the table of forms. A component with a decimal point: any number of the form given, rounded to float32, not clamped. A whole number, a hexadecimal one and an alpha: only the texts that the table lists, compared as texts. Any other text is out of scope, and the reason gives the set, the component and the text. Do not multiply by the alpha |
| 10, the chunk cut | Replace the rule by the one under "What the compiler writes": the number of rows, one stream without chunks for a small image, and the flag and the third u32 that go with each form |
| 10, `MLEC` | Name the flag of value 1 "chunks", not "lzfse". The reader also accepts a body without chunks and one without compression |
| 14, Flutter's default launch image | Its payload follows the new cut: see the table there |
| 11 and 13 | A grey icon's loose PNGs keep section 13's form: colour type 6, with red, green and blue all the grey value |

For each accepted input, a test from the rule in this file. For each input that stays out, a test that it still does, and that the reason names it.

### What the B side changes after R8 (the compiler's version 3)

This list made the compiler's version 3. Where a list below says otherwise, that one holds.

By section of this file, as for R7. Each line names a rule, and the section has it in full.

**No catalog that is in scope today gives other bytes,** but for the version number in the tool strings. Version 3 accepts more catalogs, and it stops the user at two more inputs, both of which are out of scope today. So the hashes pinned beside the version change through that number alone, and a test can show it.

| Section | Change |
| --- | --- |
| 1, set types | Accept group folders in the forms listed: at any depth, a name without a point (ASCII or not), no `Contents.json` or one with only an `info`, with image sets, colour sets or nothing in them. A folder with a point in its name stays out, whatever the suffix. So does an app icon set in a group folder. Two sets with one name stay out, wherever they lie |
| 1, set types | Accept an app icon set that was not asked for beside an image set of the same name |
| 1, files and folders | Ignore an unnamed PNG whose name ends in `.PNG` in an image set's folder, and a file whose name ends in `.txt` in a group folder. `actool` warns about neither, so no warning is needed |
| 1, "Until observed", the target | Accept one, two or three numbers. Compare them as numbers, a missing one as 0, with 13.0 and 26.5 as the ends. `26.5.1` is above the end. A leading zero stays out |
| 1, in scope since R8 | Accept a single-size icon file whose name ends in `.PNG`, with a warning. In a per-size set it stays out |
| 1, in scope since R8 | Accept an image set whose entries name no file, beside sets that have something to store. It adds nothing: no facet, no rendition |
| 1, "When the compiler stops the user" | Stop at two more inputs: a single-size icon of any square size other than 1,024 × 1,024, and a set's `Contents.json` of 0 bytes. Treat them as the 512 × 512 icon and the cut-off file are treated today. The size counts only in the set that was asked for. Neither is a probable mistake any more |
| 1, probable mistakes | Two entries of one image set at one scale, of which only one names a file, in either order: a probable mistake now, and still out of scope (for the order that was not observed, decision 4 before the per-size step). An icon that is not square stays one, and so does a comma after the last entry, with its line |
| 1, PNG files | Store as grey the forms that the table marks in scope: an 8-bit palette whose colours are all grey, an 8-bit RGBA image that is all solid, an 8-bit RGB one with a grey `tRNS` that some pixels have, and case (c). A 16-bit one stays out |
| 1, PNG files | For an 8-bit RGBA image, leave the fully clear pixels out when deciding whether it is grey |
| 2, icon sets not asked for | Accept any number, each of the kinds listed, and leave them out of every file. Say so in the log, as today. Warn about the size of one of 512 × 512 pixels. Any other wrong size in such a set stays out of scope, and does not stop the user |
| 2, a set without a file | An app icon set without a file adds nothing beside image sets either. The warning stays |
| 4 | Write the target's text as it was given |
| 10, colour payload | Follow the table of forms. **A whole or hexadecimal number:** divide it by 255 in float64, in one division, and do not round to float32. **An alpha:** any number of the form given, rounded to float32. Any other text stays out, an alpha with one or two digits after the point included. The reason gives the set, the component and the text |

**Not to change in version 3:**
- where the compiler stops the user, and what it calls a probable mistake, but for the lines about them above;
- two entries of one image set at one scale stay out also when one of them names no file (65). Reading the empty one as an empty slot would store an image that `actool` leaves out;
- how anything is stored: sections 3, 5, 7, 8, 9 and the bitmaps of section 10 hold as they are, and the loader accepts them.

For each accepted input, a test from the rule in this file. For each input that stays out, a test that it still does, and that the reason names it.

### What the B side changes after R9 (the compiler's version 4)

This list made the compiler's version 4. Where the list after draft 9, below, says otherwise, that one holds.

By section of this file, as before. Each line names a rule, and the section has it in full. Version 4 is milestone 1's second step, the per-size set with both lists, and the other cases that R9 settled.

**No catalog that is in scope in version 3 gives other bytes,** but for the version number in the tool strings. Version 4 accepts more catalogs, and it stops the user at one more input, which is out of scope today. So the hashes pinned beside the version change through that number alone, and a test can show it.

| Section | Change |
| --- | --- |
| 1, the per-size lists | Accept both lists, 19 and 25 entries, by their set of (idiom, size, scale), in any order, each entry once. Every entry needs a file of exactly its pixels. One file may serve several entries, in any idiom, size and scale. A name that ends in `.PNG` stays out |
| 1, the per-size lists | Any other list is out of scope. The reason names the missing and the extra entries, against the nearer of the two lists |
| 1, probable mistakes | In a set whose list is one of the two: a file of other pixels, an entry without a file, and a missing file. Out of scope, and the report names the entry and the file, for every such entry |
| 1, the package's `ios` setting | Recognise the set whose files all lie in the `AppIcon.appiconset` beside it, and say what the setting did and how to fix it, in place of 25 reports of a missing file |
| 1, `actool`'s notices | Repeat none of the seven |
| 1, "When the compiler stops the user" | Stop at a single-size icon of any size other than 1,024 × 1,024, square or not, in the set that was asked for. An icon that is not square is no probable mistake any more |
| 1, set types | Accept an app icon set in a group folder, at any depth, whether it is asked for or not. Accept `{}` as a group folder's `Contents.json`. Two sets with one name stay out, wherever they lie |
| 2, one device alone | For a per-size set, ignore the device: write every icon, every size list, both loose PNGs and both halves of the partial `Info.plist`. For a single-size set nothing changes: there the other device's renditions and its `CFBundleIconName` are left out |
| 2, the loose PNGs | From a per-size set, take the pixels of the phone's `60x60` 2x and the pad's `76x76` 2x file as they are. Do not resample and do not premultiply. The form is section 13's |
| 2, icon sets not asked for | A per-size one may have its 19 entries in any order. One with the 25 entries stays out until the maintainer decides |
| 8 | The icon's `BITMAPKEYS` entry for each list, without dimension1. The mask of dimension2 is 511 or 4,095, and the subtype's number is 65,537 |
| 9, the index | Compute it as a rank, by the rule there: the sizes of the whole set, with 90 for the 180 px copy. No fixed table per size |
| 9, the renditions | One bitmap for each entry and one for the 180 px copy, each keyed as there, and the four size lists of the list in question. 24 renditions for the 19 entries, 30 for the 25. No atlas, no reference, no rle, no dimension1 |
| 9, the 180 px copy | The phone's `60x60` 3x file a second time, with scale 2 in the key and in the header, subtype 1792, and the index of the 90 points |
| 9, the marketing icon | Idiom 6, scale 1. It is the only icon of 1,024 pixels in the file, so whatever looks for that icon in a per-size set, `doctor --store` for example, has to look there. The phone and the pad have none |
| 10, colour payload | Accept an alpha of one digit, a point and one to three digits, from 0 to 1. The rule stays: the number, rounded to float32 |

**The old bytes that must not change:**
- every catalog in scope in version 3, whatever it holds: its `Assets.car` but for the version number, its loose PNGs and its partial `Info.plist`;
- **the cut into chunks** (section 10). `actool`'s own rule is now known better, and the compiler does not follow it;
- **single-size sets for one device alone,** which leave the other device out as before (L; R7, 16). The rule for per-size sets must not reach them;
- a single-size icon's index, 1, and its mask of dimension2, 3. The rank gives both;
- an alpha with three digits after the point;
- the compiler's `bvx-` streams. Step B is a change of its own, with a version number of its own (section 12).

**Not to change in version 4:** what the compiler does with a missing file in an image set, with two entries at one scale, and with a wrong size in an icon set that is not asked for. R9 says nothing about these.

For each accepted input, a test from the rule in this file. For each input that stays out, a test that it still does, and that the reason names it. For both lists, one test that reads back every key, index, size list and mask of sections 8 and 9.

### What the B side changes after draft 9

**No file changes,** so the compiler's version stays 5. Only a message does.

| Section | Change |
| --- | --- |
| 1, the package's `ios` setting | Keep the sign. Change the message: say as a fact only what the compiler sees, say "probably" about flutter_launcher_icons, and tell the user to move the files, or to copy them when `AppIcon` names them too |
| 2, icon sets not asked for | A per-size one with the 25 entries is left out and logged, like one with the 19. Versions 4 and 5 do so already (ADR-0018, section 3), so the rule of the list above, that such a set stays out of scope, is gone |
| 10, the chunk cut | Nothing |

Two tests for the message: a set as the package leaves it, and one whose `Contents.json` was copied by hand from `AppIcon`, so that `AppIcon` names the same files. Both get the same words, "probably" among them.

### The one difference of the third compare-mode run

R10's Part A found one catalog that differs, a per-size set of mixed kinds. For its 29 × 29 opaque grey icon at 1x, the phone's and the pad's, `assetutil` prints `Opaque` `false` from `actool`'s file and `true` from winCode's.

**The files agree.** Both hold the opaque flag, as the pixels ask. `assetutil` does not show it for `actool`'s icon, because that one is stored without compression (section 10).

**What the B side changes: nothing.** The compiler sets the flag when every pixel is solid, whatever the compression, and that is right. It must not clear the flag to match the printed value: the file would then differ from `actool`'s. It also keeps lzfse for this icon (section 13). The compiler's version stays as it is.

**What compare mode does since then.** In R10 it compared the printed values alone, so it counted this as a difference. Now it allows a different `Opaque`, and lists it, only when all of these are true:
- `assetutil` prints no `Compression` for `actool`'s bitmap;
- it prints `false` for that one and `true` for winCode's;
- **`actool`'s file holds value 2 for it.** Compare mode reads it from the file. `assetutil` prints `false` for an uncompressed icon with transparency as well (R7, 8), so without this check a wrong opaque flag of winCode's would pass.

**R10, judged again with this rule** (2026-12-25): no difference is left that counts. All 50 catalogs match, these two icons are listed as allowed, and all 18 controls were noticed. One of them plants the fault that the last point is about.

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

### The first compare-mode run (R7)

**Made on 2026-12-23 as R7** (2 minutes and 3 seconds in all). Section 14, "Questions answered by the first compare-mode run", has the answers. The rest of this part is the plan as it was written before the run, so "today" in it means before R7.

So that no separate observation run is needed (the maintainer, 2026-12-23), the first compare-mode run (ADR-0018, section 8, step 7) also compiles these with `actool`, with A, C, H, K, N and T1 as controls. D, L and Q are compared as R5 recorded them. The run keeps `actool`'s files, its exit code and message, and the `assetutil` dumps for all of them. A case then moves into scope by the rule of section 14.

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

### The second compare-mode run (R8)

**Made on 2026-12-24 as R8** (Part A 92 seconds, Part B 4 minutes and 29 seconds). Section 14, "Questions answered by the second compare-mode run", has the answers. The rest of this part is the plan as it was written before the run. Beside the catalogs below, the run compiled all of R7's again and one more, `small-images`: images of sizes at which the chunk cut changes.

Part B is rung 2, the Simulator (ADR-0018, section 3). Part A's checks run again in the same dispatch, because the compiler's version 2 writes other bytes for small images, and that job runs `actool` on every catalog anyway. So these need no run of their own. winCode refuses all of them (66's grey twin aside), so nothing of its own is compared, and an `actool` that fails on one is a result, not a failure of the run. As in R7, the run keeps `actool`'s files, its exit code and message, and the `assetutil` dumps. The numbers go on from the list above:

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 36 | H's levels as an 8-bit palette PNG | H, byte for byte | whether a palette with only grey colours is stored as `GA8 ` |
| 37 | H's levels as an 8-bit RGBA PNG, every pixel solid | H, byte for byte | the same, for an alpha channel that no pixel uses |
| 38 | H's levels as a 16-bit RGB PNG, every sample an 8-bit value × 257 (case (b)) | H, byte for byte | the same, at 16 bits |
| 39 | T1's pixels as an 8-bit RGBA PNG, with a colour in its fully clear pixels and nowhere else | T1, byte for byte, and the pixel format | whether clear pixels decide between `GA8 ` and `ARGB` |
| 40 | K with a PNG of 2,048 × 2,048 pixels | K | whether `actool` stops, stores the image as it is or scales it |
| 41 | K with a PNG of 1,023 × 1,023 pixels | K | the same, one pixel short |
| 42 | A with an image set whose only named file is not there | A, byte for byte | whether `actool` stops, and whether the set leaves anything in the files |
| 43 | A with a single-size app icon set whose named file is not there, compiled as the app's | A, and 6 (the same with an entry that names no file) | whether `actool` stops, and what the partial `Info.plist` holds |

**Added on 2026-12-24** (the maintainer). Each is one small catalog, or two where a second form is named:

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 44 | A with a red of `"33"` and a green of `"0x21"`, which is 33 too | A, and the stored numbers | which of the two rules for a whole number holds, and whether a hexadecimal one follows it (section 10) |
| 45 | A with a red of `"128"`, a green of `"0xC4"` and a blue of `"196"` | the same | the same, with other numbers. The two rules differ for 196 and not for 128 |
| 46, 47 | A with an alpha of `"0.300"`, and of `"0.700"` | A, and the stored numbers | whether an alpha is rounded to float32 |
| 48 | K with two more app icon sets that are not asked for, one of them per size | K, byte for byte | whether 15 holds for several, and for another kind |
| 49 | K with a second app icon set that names no file | K, byte for byte | the same, for an empty one |
| 50 | K with a second app icon set whose PNG is 512 × 512 | K, byte for byte | whether `actool` stops, as it does when it is the asked one (34) |
| 51 | N with a second app icon set named `Image`, as its image set | N, byte for byte | whether a set that is not asked for takes part in 7's question |
| 52 | C, compiled as the app's, with an app icon set that names no file | C, byte for byte | whether 6 holds beside an image set |
| 53 | N with an image set `Empty` whose three entries name no file | N, byte for byte | whether such a set leaves anything beside sets that are stored |
| 54 | N, its image set's `Contents.json` with a comma after the last entry | N | whether `actool` reads it, or stops as in 25 |
| 55 | N, its image set's `Contents.json` an empty file | N | the same |
| 56 | K with its file named `icon-1024.PNG` | K | whether 32 holds for an app icon |
| 57 | C with `unnamed.PNG` in the set folder, which no `Contents.json` names | C, byte for byte | whether 3 holds for that suffix |
| 58 | C with an empty folder in the catalog folder | C, byte for byte | whether the folder counts |
| 59 | C with its image set two folders down | C, byte for byte | whether 5 holds for nested folders |
| 60 | 5 with a `Contents.json` in the folder that holds only `info` | C, byte for byte | whether that changes the set's name or place |
| 61 | A with its colour set in a folder | A, byte for byte | whether 5 holds for a colour set |
| 62 | 5 with a text file in the folder | C, byte for byte | whether the file counts |
| 63 | 5 with the folder named `Group.v2` | C, byte for byte | whether a point makes it another kind of folder |
| 64 | 5 with the folder named `Größe` | C, byte for byte | whether its name matters |
| 65 | C with an entry before its own, at 1x too, that names no file | C, byte for byte | whether the entry without a file takes the place (29 had a file in both) |
| 66 | H's levels as an 8-bit RGB PNG with a `tRNS` colour that some pixels have, and as an 8-bit grey PNG with the same level | each other, byte for byte | whether a colour PNG with only grey pixels and a `tRNS` is stored as `GA8 ` |
| 67 | H's levels as an 8-bit RGB PNG with `sRGB` and `gAMA` 45,455 (case (c)) | H, byte for byte | the same, with a colour chunk beside `sRGB` |
| 68 | N at a deployment target written `15`, and `15.0.1` | N | the text that `actool` stores for it, and whether it stops |

Three more were asked for and are not in the list, because 36 to 38 cover them: grey pixels in a palette PNG, in an RGBA PNG with every pixel solid, and in a 16-bit PNG.

What a result can change:
- **36 to 39, 66 and 67:** a case moves into scope by the standing rule (section 14, "The decision after R7").
- **40, 41 and 43:** where `actool` exits 1 with an error, the compiler may stop the user as well (section 1).
- **42 and 43:** otherwise they stay probable mistakes, unless the maintainer decides again.
- **44 to 47:** where one rule is left that explains every value seen, the whole range of that form moves into scope (decision 1 after R7).
- **54 and 55:** where `actool` exits 1 with an error, the compiler may stop the user as well.
- **The others:** a case moves into scope by the standing rule.

### The third observation run

**Made on 2026-12-24 as R9** (oracle workflow run 51633664849: 44 seconds of job time, 23 compiles; the answers are in section 14, "Questions answered by the third observation run"). It ran `actool` and `assetutil` alone, with R5's recipe, and compiled nothing of winCode's. As in the runs before, it kept `actool`'s files, its exit code and its messages, the partial `Info.plist` and the `assetutil` dumps. The numbers go on from the lists above. 69 to 74 were first planned for the compare run of step 9 (ADR-0018, section 8), and were made here instead.

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 69 | K with a PNG that is not square, 1,024 × 512 pixels | K, and 34 | whether `actool` stops, as at a square one of a wrong size |
| 70 | A with an alpha of `"0.3"` | 46, which has `"0.300"`, byte for byte | whether an alpha with one digit after the point is read like one with three |
| 71 | A with an alpha of `"0.25"` | A, and the stored number | the same, with two digits |
| 72 | K with three app icon sets that are not asked for | K, byte for byte | whether 48 holds for more than two (accepted without this, decision 6 after R8) |
| 73 | C with its image set three folders down | C, byte for byte | whether 59 holds for a third level (accepted without this, decision 6 after R8) |
| 74 | K with its app icon set in a group folder | K, byte for byte | whether 5 holds for an app icon set |
| 75 | 60 with `{}` as the group folder's `Contents.json` | C, byte for byte | whether an `info` is needed there |

**The per-size sets.** M was compiled again as the control. A, C, K, 34 and 46 were compared as they were recorded. The faults of 86 to 88 are all in the phone's `60x60` 2x icon, so that they can be compared with each other. No other entry names its file, and the loose PNG for the phone comes from it.

| | Catalog | Compared with | Answers |
| ---: | --- | --- | --- |
| 76, 77 | M for `iphone` alone, and for `ipad` alone | M, L and 16 | which renditions, size lists, loose PNGs and keys stay, the marketing icon and the 180 px copy among them |
| 78, 79 | M at the deployment targets 13.0 and 26.5 | M | whether more than the version text changes, in the files and in the messages |
| 80 | The 25 entries of flutter_launcher_icons, as the package writes them | M | the icons of 57, 50 and 72 points: their indexes, the size lists and the messages |
| 81, 82 | 80 for `iphone` alone, and for `ipad` alone | 80, 76 and 77 | the same as 76 and 77 |
| 83, 84 | 80 at 13.0 and at 26.5 | 80 | the same as 78 and 79 |
| 85 | M with its 19 entries in the reverse order | M, byte for byte | whether the order of the entries matters |
| 86 | M with a `60x60` 2x file of 119 × 119 pixels | M | whether `actool` stops at a wrong size, and what it stores without that icon |
| 87 | M with a `60x60` 2x entry that names no file | M, 86 | the same, for an empty entry |
| 88 | M with a `60x60` 2x entry whose file is not there | M, 87 | the same, for a missing file |
| 89 | M with a phone's `40x40` 3x entry that names the `60x60` 2x file, both 120 pixels | M | whether one file can serve entries of another size and scale |
| 90 | M with every icon in RGBA, with clear, partly clear and solid pixels | M, K2 and 8 | whether colour icons with transparency have M's structure |

What a result could change: a case moves into scope by the standing rule (section 14, "The decision after R7"). Where `actool` exits 1 with an error, the compiler may stop the user as well (section 1).

**No catalog answers these:** a tree without entries, because none is known to give one; and the version numbers of another Xcode, which the format-watch run shows.
