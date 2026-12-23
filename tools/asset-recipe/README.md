# asset-recipe

The scripts of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md): they compile `Assets.car` files with Apple's `actool` on a macOS runner, from a recipe that Xcode's own command lines gave (docs/formats/assets-car-recipe.md).

| File | Runs on | Does |
| --- | --- | --- |
| `recipe.json` | | The `actool` argument list of each kind of catalog (`app`, `bundle`), with placeholders. Its canonical-JSON SHA-256 is part of the hash of the inputs |
| `compile.py` | macOS (or anywhere, for the tests) | Fills the placeholders, runs `actool`, saves the command, the output and the exit status |
| `compile_job.py` | macOS | The job's `compile` step: checks the Xcode and `actool` versions, compiles each catalog, optionally twice (`--determinism`), runs `assetutil --info`, compares with a reference, and writes `manifest.json` with the SHA-256 of every file |
| `wincode_compile.dart` | anywhere | Compare mode, winCode's side: gives every catalog of a prepared folder to winCode's catalog compiler and writes its answer |
| `compare.py` | macOS (or anywhere, for the tests) | Compare mode (docs/adr/0018-clean-room-catalog-compiler.md, section 3), rung 1 and thinning: runs `actool` on the same catalogs, compares both files through `assetutil`, and reports every difference |
| `proof.py`, `rich_catalog.py` | macOS | The proof run of ADR-0016, section 12: replay the recipe next to Xcode's own files |

The job's `plan` step is Dart, in `packages/wincode_core` (`lib/src/asset_inputs.dart`, `tool/assets_plan.dart`), because the hash of the inputs is made once and must be the same on the PC and in the job. The assembler side is Dart too (`lib/src/asset_resources.dart`): it reads the job's `manifest.json`, refuses output made for other inputs, checks every SHA-256 and puts each file at `Runner.app/<install>`. Its tests read `packages/wincode_core/test/fixtures/assets_resources/`, which `compile_job.py --write-sample` writes (made-up files). The reference workflow is `packages/wincode_cli/templates/wincode-assets.yml`.

Each Python script has a `--self-test` that uses stand-ins for Apple's tools, so it runs on Linux and Windows' WSL2 and needs no Mac:

```
python3 tools/asset-recipe/compile.py --self-test
python3 tools/asset-recipe/compile_job.py --self-test
python3 tools/asset-recipe/proof.py --self-test
python3 tools/asset-recipe/rich_catalog.py --self-test
python3 tools/asset-recipe/compare.py --self-test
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
- **Allowed, and listed in the report:** an atlas (`PackedImage`) that only `actool`'s file has, and the number of removed renditions in a thinned file, when it is true of its own file. An atlas in winCode's file is a difference.
- **The controls** are comparisons whose answer is known: `actool`'s file against itself, and changed or damaged copies of winCode's file. The base catalog must be one for which `actool` makes an atlas. If one goes unnoticed, the run is reported as broken, whatever else it found.
- **Exit status:** 0 no difference, 1 at least one, 3 nothing compiled (another `actool`, or a folder that is not as it was sealed), 4 broken.
- `actool`'s files are Apple's output. Run it in a private repository, and keep the results there.

The Simulator's part (rung 2) and a workflow for users are not written yet. `wincode_compile.dart --self-test` runs the real compiler.

What a self-test cannot show is that Apple's tools behave as the stand-ins do. Only a run does; the first one is the proof run, and the first `compile` on real inputs is the next.
