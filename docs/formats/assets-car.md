# Assets.car: the format spec of the catalog compiler

Status: draft 0, 2026-12-20. Written by the A side for ADR-0018. **Not complete for milestone 1:** the observation run (ADR-0018, section 7) has not been made, and the B side does not start until "Blocking open questions" (section 14) is empty.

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
- **Open:** not known; section 14 says which observation answers it.

Offsets count from 0. Each structure says its byte order. "LE" is little-endian, "BE" big-endian.

## 1. What the compiler reads (milestone 1)

The closed list of ADR-0018, section 1. Anything not on it makes the whole catalog out of scope.

**The catalog folder:** `<name>.xcassets` with a `Contents.json` holding only `info` (`author`, `version` 1) [S1 input].

**Set types:** `<name>.appiconset`, `<name>.imageset` and `<name>.colorset`, directly in the catalog folder. Other folders are out of scope until an observation covers them: group folders, namespaces, any other suffix.

**`Contents.json` keys, as seen so far** (to be completed from A2 and the observation run):

| Set | Keys and values seen | Source |
| --- | --- | --- |
| App icon, single size | `images`: one entry with `filename`, `idiom` `universal`, `platform` `ios`, `size` `1024x1024`; `info` | S1 input, R1 |
| App icon, per size | The entry list that `flutter create` writes. **Open:** not yet written down from the Flutter template's file and confirmed by an observation | — |
| Image set | `images`: entries with `filename`, `idiom` `universal`, `scale` `1x`, `2x` or `3x`; `info` | S1 input (2x), R2 (1x, 2x, 3x) |
| Colour set | `colors`: one entry with `idiom` `universal` and `color`, holding `color-space` `srgb` and `components` (`red`, `green`, `blue`, `alpha`) as decimal strings such as `"0.200"`; `info` | S1 input, R2 |

The `appearances` key (seen in the S1 plugin catalog's input) is milestone 2.

**PNG files:** 8 bits per channel, any colour type, interlaced or not, with no colour chunk or only `sRGB` (ADR-0018, section 1).

**Settings:** the platform (`iphoneos`), the minimum deployment target, the target devices (`iphone`, `ipad`), the app icon name and the development region: the values of the cloud job's recipe [R3].

## 2. What the compiler writes

| File | In S1 | Notes |
| --- | --- | --- |
| `Assets.car` | 170,456 bytes | Sections 3 to 10 |
| `AppIcon60x60@2x.png` | 35,530 bytes, 120 × 120 | `actool` writes CgBI (section 11). winCode writes a plain PNG in milestone 1 (section 13) |
| `AppIcon76x76@2x~ipad.png` | 57,321 bytes, 152 × 152 | The same |
| `partial-Info.plist` | 713 bytes, an XML property list | `CFBundleIcons` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`], `CFBundleIconName` `AppIcon`; `CFBundleIcons~ipad` → `CFBundlePrimaryIcon` → `CFBundleIconFiles` [`AppIcon60x60`, `AppIcon76x76`], `CFBundleIconName` `AppIcon`. No other key. The same 713 bytes as R1's |

The image set and the colour set produce no loose file and no key in the partial `Info.plist` [R2]. **Open:** what an app with only `--target-device iphone` gets.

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

**The block table:** a u32 count (256 in both), then that many pairs (u32 offset, u32 length). That is 2,052 bytes; the region's other 20 bytes are zero. Observed in both files:
- Pair 0 is (0, 0).
- Pairs 1 to 29 (1 to 22 in the plugin file) are non-empty, with no gap in the numbering.
- Blocks never overlap, and the first one starts at 512.
- Every block starts at a multiple of 16, and every byte between blocks is zero.
- Neither the table nor the variables appear as a pair.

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
| 4 | 4 | 1 | Open |
| 8 | 4 | a block number | Observed: the tree's node |
| 12 | 4 | 4,096, or 1,024 for `BITMAPKEYS` | Inferred: the node size (section 3, node) |
| 16 | 4 | the number of entries | Checked against `assetutil`: `RENDITIONS` 5 and 2 (its entries after the header), `FACETKEYS` 2 and 1 (the asset names), `APPEARANCEKEYS` 1 and 2 (its `Appearances`) |
| 20 | 1 | 1 for `BITMAPKEYS`, else 0 | Inferred: 1 when an entry's key is a number held in the node itself (section 8) |
| 21 | 4 | the key length, or `FFFFFFFF` | Inferred: the length of every key when all keys have one length (`RENDITIONS` 18 and 16; `APPEARANCEKEYS` 15, the length of `UIAppearanceAny`; `FACETKEYS` of the plugin file 9, `DemoImage`). `FFFFFFFF` where lengths differ (`AppIcon` 7 and `LaunchBackground` 16; `UIAppearanceAny` 15 and `UIAppearanceDark` 16). 0 for `BITMAPKEYS` |
| 25 | 4 | 0 | Open |

**A node** is a block of its own:
- **Layout:** a u16 1, a u16 entry count, a u32 0, a u32 0, then per entry a u32 value block and a u32 key block (all BE). In `BITMAPKEYS` the second u32 is the number itself, not a block (section 8). Every tree of S1 has a single node.
- **Keys of one length:** the node holds them a second time, in entry order, starting 4 bytes after the last entry. The node block's length is then the node size plus the count times the key length: 4,186 = 4,096 + 5 × 18, 4,111 = 4,096 + 15, 4,105 = 4,096 + 9, 4,128 = 4,096 + 2 × 16. Otherwise it is exactly the node size. This rule was hinted by H1 (two lines seen while checking its provenance statement) and confirmed in S1 as shown.
- **Entry order:** inferred to be ascending by key. `FACETKEYS` and `APPEARANCEKEYS` keys are in byte order, and `RENDITIONS` keys in the order of their attribute values (section 9). **Open:** whether readers need it.

**Block numbering varies between compiles.** The plugin catalog of S1 (the job) and of S2 (Xcode) have the same size and differ in 16 bytes, and all 16 are about `APPEARANCEKEYS`:
- The `UIAppearanceDark` name and its value got the lower block numbers in S2, the `UIAppearanceAny` ones in S1.
- So in the node the two entries' block numbers differ, two name blocks and two value blocks hold each other's bytes, and the block table's two length fields (15 and 16) are swapped.
- The node's entries keep the same order (Any, then Dark) with the same keys and values.

No `assetutil` dump of S2's file was made. Inferred: `actool` itself writes both numberings, so readers find blocks through the table, and the compiler may number blocks in any fixed order. Compare mode confirms it (section 14, question 13).

## 4. `CARHEADER` and `EXTENDED_METADATA`

**`CARHEADER`** (436 bytes, **LE**), observed in both files:

| Offset | Size | Value | Meaning, and the check |
| --- | --- | --- | --- |
| 0 | 4 | `RATC` | Observed |
| 4 | 4 | 975 | `assetutil`'s `CoreUIVersion` |
| 8 | 4 | 17 | `assetutil`'s `StorageVersion` |
| 12 | 4 | 0 | Open |
| 16 | 4 | 5 / 2 | Inferred: the number of renditions (`RENDITIONS` entries) |
| 20 | 128 | `@(#)PROGRAM:CoreUI  PROJECT:CoreUI-975`, NUL-padded | `assetutil`'s `MainVersion`. Zero from the string's end to 148 |
| 148 | 256 | `Xcode 26.6 (17F113) via AssetCatalogSimulatorAgent`, NUL-padded | `assetutil`'s `AssetStorageVersion`. Zero from its end to 424 |
| 424 | 4 | 2 | Open: `assetutil`'s `SchemaVersion` is 2 |
| 428 | 4 | 1 | Open |
| 432 | 4 | 2 | Open |

`Timestamp`, which `assetutil` prints, is not in the bytes: files with the same SHA-256 showed different values [R3].

**`EXTENDED_METADATA`** (1,028 bytes): `META`, then four fields of 256 bytes, each a NUL-padded ASCII string (zero after each string, checked):

| Offset | Value | Meaning |
| --- | --- | --- |
| 4 | empty | Open |
| 260 | `15.0` | `assetutil`'s `PlatformVersion` (the `--minimum-deployment-target`) |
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
| 12 | scale | 1 (1x), 2 (2x) |
| 15 | idiom | 0 `universal`, 1 phone, 2 pad |
| 16 | subtype | 0 |
| 9 | dimension2 | 0, 1 (the icon's `Icon Index` 1) |
| 17 | identifier | the `NameIdentifier` |
| 1 | element | 85 |
| 2 | part | 181, 217, 218, 220 (by kind, section 9) |

**Open:** which contents make `actool` include dimension2. Here only the catalog with an app icon has it.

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

So each name names its element, its part and its identifier. **Open:** the two leading zeros.

**`NameIdentifier`:** the same name has had the same value in every catalog seen: `AppIcon` 6849 (R1, R2, S1), `LaunchBackground` 995 (R2, S1), `LaunchImage` 36251 (R2), `ProbeImage` 25482 (R3), `DemoImage` 24344 (S1). **Open:** how it is derived, and whether a reader needs that value or only a unique number (section 14).

## 8. `BITMAPKEYS`

A tree with the flag 1 at offset 20 and node size 1,024. Each entry's second u32 is a `NameIdentifier` itself (995, 6849, 24344). Each value is a list of LE i32: 1, 0, 4 + 4n, n, then n numbers, where n is the `KEYFORMAT` count (52 and 48 bytes):

| Identifier | The n numbers (in `KEYFORMAT` order) |
| --- | --- |
| 995 `LaunchBackground` | −1, 1, 2, 1, 1, 1, −1, −1, −1 |
| 6849 `AppIcon` | −1, 1, 2, 6, 1, 3, −1, −1, −1 |
| 24344 `DemoImage` | −1, 1, 4, 1, 1, −1, −1, −1 |

**Inferred:** each number is a bit mask of the values that the name's renditions use for that attribute (bit v set for value v), and −1 for appearance, identifier, element and part. The check covers all 26 numbers above:
- `AppIcon` uses idioms 1 and 2, so the mask is 6; scale 1 gives 2; dimension2 0 and 1 give 3.
- `LaunchBackground` uses idiom 0 (mask 1) and dimension2 0 (mask 1).
- `DemoImage` uses scale 2, so the mask is 4.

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

## 10. A rendition

**LE.** A 184-byte header, then the TLVs, then the payload. **Checked:** 184 + the TLVs' length + the payload's length equals the value's length for all seven renditions of S1.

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

**The TLVs** are a u32 type, a u32 length, then that many bytes. Bitmaps have five:

| Type | Length | Icon Image (1,024 px) | Image (96 px) | Meaning |
| ---: | ---: | --- | --- | --- |
| 1001 | 20 | u32 1, 0, 0, 1,024, 1,024 | u32 1, 0, 0, 96, 96 | Open: one rectangle, x 0, y 0, the full size? |
| 1003 | 28 | u32 1, 0, 0, 0, 0, 1,024, 1,024 | u32 1, 0, 0, 0, 0, 96, 96 | Open |
| 1004 | 8 | u32 0, then the float32 1.0 | the same | Open |
| 1006 | 4 | 1 | 1 | Open |
| 1007 | 4 | 4,096 | 384 | Inferred: bytes per row of ARGB pixels (width × 4) |

Colours and MultiSized Images have two: 1004 (8 zero bytes) and 1006 (u32 1).

**The colour payload** (48 bytes, LE):
- `RLOC`, a u32 1, a u32 1, a u32 4 (the number of components), then four float64: 0.20000000298023224, 0.4000000059604645, 0.6000000238418579 and 1.0.
- These are the input's decimal strings rounded to float32 and stored as float64, which answers R2's question about the stored form.
- **Open:** the second 1 (the colour space?).

**The MultiSized payload** (24 bytes, LE):
- `SISM`, a u32 1, a u32 1 (the number of sizes, as `assetutil`'s `Sizes` has one), then per size a u32 width (1,024), a u32 height (1,024) and a u32 index (1). That is `assetutil`'s `1024x1024 index:1`.
- The idiom shown there comes from the key.

**Bitmap payloads** start with `MLEC`, then three u32:

| | Icon Image (lzfse) | Image (deepmap2) |
| --- | --- | --- |
| First u32 | 3 | 2 |
| Second u32 | 4 (`assetutil`: `Compression` lzfse) | 11 (`assetutil`: deepmap2) |
| Third u32 | 4 | 271, the payload's length minus these 16 bytes |
| Then | `KCBC`, u32 0, u32 0, u32 341, then four lzfse streams | deepmap2 data, which also contains lzfse block magics |

- **In the icon's payload,** the lzfse block magics [L] come in this order: `bvx2` three times then `bvx$`, twice more the same, then `bvx2` and `bvx$`. That makes four lzfse streams, each ending with the end-of-stream magic.
- **Open:** whether the streams are chunks of 341 rows (1,024 = 3 × 341 + 1), and the meaning of `KCBC`'s fields.
- **Open:** whether the pixels are premultiplied and in which byte order. A decode against the source icon answers both.
- winCode does not write deepmap2 (ADR-0018).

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
- **Premultiplication:** not observable here, because alpha is 255 everywhere. **Open**, but it matters only if winCode writes CgBI later, and then only for an icon with transparency.

**What Apple's own public documents say** [A3, A4]. Each point agrees with the observations above, or is not observable in them:
- A critical chunk named `CgBI` comes before `IHDR`. Observed.
- `IDAT` carries no compression header and no check value. Observed: raw deflate.
- The components are in another order, B, G, R, A in the patent's example. Observed.
- The colours are premultiplied by alpha. Not observable here.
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

**Open:**
- What the four `CgBI` bytes mean. `50 00 20 06` is seen for an opaque icon. Their bits are not taken from any source.
- What `actool` writes for an icon with transparency.
- Which of `gAMA`, `sRGB`, `cHRM`, `eXIf` and `iDOT` a reader needs, and whether a single `IDAT` without `iDOT` is accepted.

## 12. lzfse

The stream format is that of Apple's reference implementation [L]. The B side reads it there and ports it (ADR-0018, section 2).

Facts the compiler relies on, read in [L] (`src/lzfse_internal.h`):
- The block magics are `bvx$` (end of stream), `bvx-` (uncompressed), `bvx1`, `bvx2` (lzfse compressed) and `bvxn` (lzvn compressed).
- An uncompressed block's header is the magic, then a u32 holding the number of raw bytes in the block.

Step A writes streams made of `bvx-` blocks and a `bvx$`; build 21 carries it. Step B writes what the ported encoder makes; build 22 carries it (ADR-0018, section 4). **Open (blocking):** whether a rendition payload may carry such a stream in the wrapper of section 10, and with or without `KCBC` chunks.

## 13. Where winCode departs from `actool` on purpose (ADR-0018)

| What | `actool` (S1) | winCode |
| --- | --- | --- |
| Tool strings (`CARHEADER` 20 and 148, `EXTENDED_METADATA` 772) | Apple's tools | winCode and its version |
| Bitmap compression | lzfse for icons, deepmap2 for image sets | lzfse for every bitmap: uncompressed `bvx-` blocks in build 21 (step A), the ported encoder from build 22 (step B) |
| Image packing | packs some images (R3: six `PackedImage` entries in the template's app catalog) | none |
| Loose icon PNGs: the form | CgBI for a full-colour icon (S1, section 11); plain palette PNGs for the template's flat placeholder (R3) | a plain PNG [P]: `IHDR` (8 bits, colour type 6, no interlace), `sRGB` (intent 0, as `actool`'s files carry), zlib-compressed `IDAT`, `IEND`. No `CgBI`, `iDOT` or other chunk. Pixels in R, G, B, A order, not premultiplied, as the PNG specification defines |
| Loose icon PNGs: the pixels, from a single-size set | its own downscale | an area-average downscale, so the pixels differ |
| Block numbering | an order that can vary between compiles (section 3) | one fixed order |

## 14. Open questions

**Blocking for milestone 1** (the B side waits for these):

1. The per-size app icon set: its `Contents.json` keys, and what `actool` stores (R3 shows 20 Icon Images, 4 MultiSized Images and 6 packed images for Flutter's template). Does it use the given 120 and 152 px files for the loose PNGs as they are?
2. The bitmap payload: the `MLEC` fields, `KCBC`'s fields and chunking, the pixel layout (byte order, premultiplication, row padding) and whether one unchunked lzfse stream is accepted.
3. The meaning of the open header fields that differ by kind: offset 8 (flags), 28, 36 (12, 1,009, 1,010), 172; and the TLVs 1001, 1003, 1004, 1006.
4. `NameIdentifier`: how it is derived, or whether any unique number works (compare mode).
5. The `SHA1Digest` that `assetutil` prints (64 hex digits): what it covers and whether it is stored in the file. The same colour gave the same digest in R2 and S1.
6. Image sets at 1x and 3x and with three scales together, an image set with an empty slot, and an opaque image against one with alpha: which header fields and TLVs change.
7. When `KEYFORMAT` has dimension2, and in which order `actool` lists attributes for an image set alone, a colour set alone and both together.
8. `CARHEADER` 12, 424, 428 and 432, and `EXTENDED_METADATA`'s first field.
9. The tree fields at 4 and 25, the node's two zero u32, and what the trees look like when they need more than one node.
10. `--target-device iphone` alone: which renditions and loose files change.

**Not blocking** (answered by compare mode, a Proven build, or a later milestone):

11. `actool`'s CgBI form, for the later option only (section 11): what `CgBI`'s bytes are for an icon with transparency, premultiplication, which ancillary chunks a reader needs, and whether one `IDAT` without `iDOT` is accepted.
12. Dark appearances: keys, `APPEARANCEKEYS`, `BITMAPKEYS` (S1's plugin catalog already shows a dark image set).
13. Whether readers need the tree entries sorted, the 16-byte block alignment, a particular block numbering, or Apple's tool strings.
14. Whether lzfse where `actool` writes deepmap2 is accepted by `assetutil`, the Simulator and thinning (compare mode).
15. Whether App Store Connect and iOS accept plain loose icon PNGs where `actool` writes CgBI. Build 21 answers it (ADR-0018, section 4).

## 15. The observation run

One run of the oracle workflow in the private test repository (`RUN`, about 3 to 4 macOS minutes; ADR-0018, section 7). It compiles generated catalogs with the cloud job's recipe [R3], each differing from another in one thing, and keeps every output with its `assetutil --info` dump. No input is art of an app; all are generated. The artifact stays private, and this file records what it shows.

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
| K2 (optional, for the later CgBI option): K with an RGBA icon that has transparent pixels, as an observation only, since App Store Connect refuses such a 1,024 px icon | K | the `CgBI` bytes and premultiplication of `actool`'s loose PNGs (question 11) |
| L: K with `--target-device iphone` only | K | question 10 |
| M: the per-size app icon set of Flutter's template (generated pixels, the template's `Contents.json`) | K | question 1 |
| N: A + C + K in one catalog | A, C, K | attribute order, dimension2, block order |
| O: C with an empty 2x and 3x slot in `Contents.json` | C | empty slots |
| P: N compiled twice | N | determinism for catalogs without appearances |
| Q: 600 colour sets named `c000` to `c599`, with generated values | — | trees bigger than one node (question 9), and enough `NameIdentifier` values to test how they are derived (question 4) |
| S: C with an `sRGB` chunk (rendering intent 0) | C | whether an `sRGB` chunk changes `actool`'s output: the closed list lets one in (section 1), and it was never observed |

Inputs that the closed list does not include (16-bit, ICC profiles, `gAMA` without `sRGB`) are in a second, optional part of the same run. They are kept out of scope until it shows that `actool` ignores the chunk.
