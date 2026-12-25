# asset-recipe

The scripts of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md): they compile `Assets.car` files with Apple's `actool` on a macOS runner, from a recipe that Xcode's own command lines gave (docs/formats/assets-car-recipe.md).

| File | Runs on | Does |
| --- | --- | --- |
| `recipe.json` | | The `actool` argument list of each kind of catalog (`app`, `bundle`), with placeholders. Its canonical-JSON SHA-256 is part of the hash of the inputs |
| `compile.py` | macOS (or anywhere, for the tests) | Fills the placeholders, runs `actool`, saves the command, the output and the exit status |
| `compile_job.py` | macOS | The job's `compile` step: checks the Xcode and `actool` versions, compiles each catalog, optionally twice (`--determinism`), runs `assetutil --info`, compares with a reference, and writes `manifest.json` with the SHA-256 of every file |
| `wincode_compile.dart` | anywhere | Compare mode, winCode's side: gives every catalog of a prepared folder to winCode's catalog compiler and writes its answer |
| `compare.py` | macOS (or anywhere, for the tests) | Compare mode (docs/adr/0018-clean-room-catalog-compiler.md, section 3), rung 1 and thinning: runs `actool` on the same catalogs, compares both files through `assetutil`, and reports every difference |
| `compare_simulator.py`, `catalog_loader.swift` | macOS (or anywhere, for the tests) | Compare mode, rung 2: a small app in the iOS Simulator loads every image and colour by name from both files, and the script compares what it gets with the source pictures |
| `proof.py`, `rich_catalog.py` | macOS | The proof run of ADR-0016, section 12: replay the recipe next to Xcode's own files |

The job's `plan` step is Dart, in `packages/wincode_core` (`lib/src/asset_inputs.dart`, `tool/assets_plan.dart`), because the hash of the inputs is made once and must be the same on the PC and in the job. The assembler side is Dart too (`lib/src/asset_resources.dart`): it reads the job's `manifest.json`, refuses output made for other inputs, checks every SHA-256 and puts each file at `Runner.app/<install>`. Its tests read `packages/wincode_core/test/fixtures/assets_resources/`, which `compile_job.py --write-sample` writes (made-up files). The reference workflow is `packages/wincode_cli/templates/wincode-assets.yml`.

Each Python script has a `--self-test` that uses stand-ins for Apple's tools, so it runs on Linux and Windows' WSL2 and needs no Mac:

```
python3 tools/asset-recipe/compile.py --self-test
python3 tools/asset-recipe/compile_job.py --self-test
python3 tools/asset-recipe/proof.py --self-test
python3 tools/asset-recipe/rich_catalog.py --self-test
python3 tools/asset-recipe/compare.py --self-test
python3 tools/asset-recipe/compare_simulator.py --self-test
```

## Compare mode

It takes a **prepared folder**: `catalogs.json`, which lists the catalogs with their settings, and `catalogs/<folder>/Assets.xcassets`. The self-test of `compare.py` writes a small one (`World`), which shows every field. Two steps need no Mac, and the third does:

```
(cd packages/wincode_core && dart pub get)
dart --packages=packages/wincode_core/.dart_tool/package_config.json tools/asset-recipe/wincode_compile.dart PREPARED
python3 tools/asset-recipe/compare.py seal PREPARED
python3 tools/asset-recipe/compare.py run --prepared PREPARED --out OUT
```

After a change of the rules, saved results can be judged again anywhere, without Apple's tools:

```
python3 tools/asset-recipe/compare.py judge --prepared PREPARED --saved OUT --out AGAIN
```

- **`seal`** lists every file with its SHA-256, and `run` compiles nothing if one of them differs.
- **A difference** is reported with the catalog, the entry, the field and both values, in `report.txt` and `results.json`. A field of an `assetutil` entry that is not on the list of what may differ (`MAY_DIFFER`) counts, also one that nobody has seen yet.
- **Allowed, and listed in the report:**
  - an atlas (`PackedImage`) that only `actool`'s file has. An atlas in winCode's file is a difference;
  - the number of removed renditions in a thinned file, when it is true of its own file;
  - the attribute `kCRThemeDimension1Name` in the header's `Key Format`, which `actool` adds to number its atlases. It is allowed only when `actool` has at least two atlases of one scale and idiom, numbered from 0 up, no other entry uses it, and nothing else in the header differs;
  - `Opaque` `false` for `actool`'s bitmap and `true` for winCode's, when `actool`'s is stored without compression and has the opaque flag in the file. `assetutil` prints `false` for every bitmap without compression, so the flag is read from `actool`'s `Assets.car`. The bitmap is found by its file's name, scale and size, and when several fit, all of them must have the flag. Without the flag, as for an icon with transparency, it is a difference.
- **The controls** are comparisons whose answer is known: `actool`'s file against itself, and changed or damaged copies of winCode's file. Each rule for what is allowed has controls that it must not allow. One copy for each kind of lzfse block (`bvx2`, `bvxn`, `bvx-`) has that block broken. The base catalog must be one for which `actool` makes an atlas and stores an opaque image outside of it, and winCode's file of it must have a block of each kind: a kind that is not there is a control that failed. If one goes unnoticed, the run is reported as broken, whatever else it found.
- **Exit status:** 0 no difference, 1 at least one, 3 nothing compiled (another `actool`, or a folder that is not as it was sealed), 4 broken.
- `actool`'s files are Apple's output. Run it in a private repository, and keep the results there.

### The Simulator's part (rung 2)

It answers whether Apple's own loader reads winCode's `Assets.car`. It takes a prepared folder of the same form, sealed in the same way, and needs a Simulator runtime (iOS 26.5, or else 26.4):

```
python3 tools/asset-recipe/compare_simulator.py run --prepared PREPARED --out OUT
python3 tools/asset-recipe/compare_simulator.py judge --prepared PREPARED --saved OUT --out AGAIN
```

- **Two comparisons, kept apart.** Each load from winCode's file is compared with the source PNG or colour, and so is each load from `actool`'s. A difference that `actool`'s file has too, the very same, does not count against winCode. One that only `actool`'s file has is listed for the maintainer. The names of the colour spaces are compared between the two files.
- **The controls** are changed copies of the base catalog, each with the list of what it must show (`notice` in `catalogs.json`), three copies of winCode's file with one bit changed, and three wrong loose icons. A control counts as noticed only when it shows exactly its list.
- **The changed bit** is in the longest block of one kind (`bvx2`, `bvxn`, `bvx-`) among the images that the app loads from the base catalog, one copy for each kind. In a `bvx-` block it is one pixel, so that image's pixels must differ. In a compressed block it can be one pixel or many, or the loader can refuse the image. So that image must differ in its pixels or not load, and no other image or colour may differ. When no such image has a block of the kind, the control failed.
- **What was loaded** is counted, by the blocks in winCode's files of the images that the app got: each kind of block in colour and in grey, opaque and with transparency; a stream of more than one block; an image with blocks of different kinds; and an image in one stream, without chunks. The report lists the 15 counts. A prepared folder has to have them all in its image sets, because an app icon is not loaded.
- **The loose icon PNGs** must be whole, standard PNGs of the size that their name says. How far their pixels are from `actool`'s is reported and never judged.
- **The app icon** is not loaded by its name. An app with each side's real icon is installed, and a screenshot of the home screen is kept for a person to look at. It is never judged, and a failure there fails nothing.
- **Exit status** as `compare.py`. Broken also means that a rendition was seen from neither file, that one of the 15 kinds of stream was not loaded, or that the Simulator, the app or its compilation stopped the run.

A workflow for users is not written yet. `wincode_compile.dart --self-test` runs the real compiler.

What a self-test cannot show is that Apple's tools behave as the stand-ins do. Only a run does; the first one is the proof run, and the first `compile` on real inputs is the next.
