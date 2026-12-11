# asset-recipe

The scripts of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md): they compile `Assets.car` files with Apple's `actool` on a macOS runner, from a recipe that Xcode's own command lines gave (docs/formats/assets-car-recipe.md).

| File | Runs on | Does |
| --- | --- | --- |
| `recipe.json` | | The `actool` argument list of each kind of catalog (`app`, `bundle`), with placeholders. Its canonical-JSON SHA-256 is part of the hash of the inputs |
| `compile.py` | macOS (or anywhere, for the tests) | Fills the placeholders, runs `actool`, saves the command, the output and the exit status |
| `compile_job.py` | macOS | The job's `compile` step: checks the Xcode and `actool` versions, compiles each catalog, optionally twice (`--determinism`), runs `assetutil --info`, compares with a reference, and writes `manifest.json` with the SHA-256 of every file |
| `proof.py`, `rich_catalog.py` | macOS | The proof run of ADR-0016, section 12: replay the recipe next to Xcode's own files |

The job's `plan` step is Dart, in `packages/wincode_core` (`lib/src/asset_inputs.dart`, `tool/assets_plan.dart`), because the hash of the inputs is made once and must be the same on the PC and in the job. The assembler side is Dart too (`lib/src/asset_resources.dart`): it reads the job's `manifest.json`, refuses output made for other inputs, checks every SHA-256 and puts each file at `Runner.app/<install>`. Its tests read `packages/wincode_core/test/fixtures/assets_resources/`, which `compile_job.py --write-sample` writes (made-up files). The reference workflow is `packages/wincode_cli/templates/wincode-assets.yml`.

Each Python script has a `--self-test` that uses stand-ins for Apple's tools, so it runs on Linux and Windows' WSL2 and needs no Mac:

```
python3 tools/asset-recipe/compile.py --self-test
python3 tools/asset-recipe/compile_job.py --self-test
python3 tools/asset-recipe/proof.py --self-test
python3 tools/asset-recipe/rich_catalog.py --self-test
```

What a self-test cannot show is that Apple's tools behave as the stand-ins do. Only a run does; the first one is the proof run, and the first `compile` on real inputs is the next.
