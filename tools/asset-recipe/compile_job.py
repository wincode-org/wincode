#!/usr/bin/env python3
"""compile_job.py: the `compile` step of the asset catalog job (docs/adr/0016-asset-catalog-cloud-job.md, section 6).

  compile_job.py --plan plan.json --inputs DIR --out DIR [--reference DIR] [--determinism] [--recipe FILE]
                 [--actool PATH] [--assetutil "CMD"] [--xcodebuild PATH]
  compile_job.py --self-test
  compile_job.py --write-sample DIR

--plan is plan.json of the job's `plan` step, --inputs the plan folder, which holds inputs/<name>/<folder> (the checked catalogs), --out the folder that
becomes resources/<inputs_sha256>/. The step:

  1. asserts that the selected Xcode (version and build) and actool (bundle version) are the ones the plan and the recipe
     name, and stops with status 3 when they are not;
  2. runs actool with the recipe of each catalog's kind (compile.py) and saves the command, the output and the status;
  3. with --determinism, compiles every catalog a second time and compares the files;
  4. runs `assetutil --info` on every Assets.car and, when --reference holds a catalog of the same name, compares the
     two dumps without Timestamp;
  5. writes manifest.json: the SHA-256 of every file, the versions, the checks, and no path or identifier of the user.

A failing actool stops the job with its status. A difference with the reference or between two compiles is reported,
not enforced. Exit status: 0 done, 2 usage, 3 wrong Xcode or actool.
"""
import hashlib
import json
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compile as ac  # noqa: E402
from proof import AssetUtil  # noqa: E402

CONTRACT = 1
# Rows of docs/producer-matrix.md that these files stand for.
ROW_BUNDLE_CAR, ROW_APP_CAR, ROW_APP_PNG = 7, 8, 9


def sha256_of(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def run_text(command):
    done = subprocess.run(command, capture_output=True, text=True)
    return (done.stdout + done.stderr).strip()


def selected_versions(xcodebuild, actool):
    """(xcode version, xcode build, actool bundle version) of the tools that will run."""
    text = run_text([xcodebuild, "-version"])
    version = re.search(r"Xcode (\S+)", text)
    build = re.search(r"Build version (\S+)", text)
    bundle = re.search(r"<key>bundle-version</key>\s*<string>([^<]+)</string>",
                       run_text([actool, "--version", "--output-format", "xml1"]))
    return (version and version.group(1), build and build.group(1), bundle and bundle.group(1))


def placeholder_line(recipe, kind):
    """The recipe's line with placeholders, for the manifest (no path, no identifier of the user)."""
    tokens = recipe["kinds"][kind]
    return " ".join("<" + t[1:-1] + ">" if t.startswith("{") else t for t in tokens)


def delivered(kind, name, out_dir, scratch, install):
    """(file in the result folder, install path or None, matrix row or None) for each file that this kind delivers."""
    folder = str(Path(install).parent) if str(Path(install).parent) != "." else ""
    join = lambda base, leaf: (base + "/" + leaf) if base else leaf
    files = [(Path(out_dir) / "Assets.car", f"{name}/Assets.car", install,
              ROW_APP_CAR if kind == "app" else ROW_BUNDLE_CAR)]
    if kind == "app":
        for png in sorted(Path(out_dir).glob("*.png")):
            files.append((png, f"{name}/{png.name}", join(folder, png.name), ROW_APP_PNG))
        files.append((Path(scratch) / "partial-Info.plist", f"{name}/partial-Info.plist", None, None))
    return files


def compile_all(plan, inputs, out, recipe, actool, util, reference, determinism):
    checks = Path(out) / "checks"
    checks.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="wincode-assets-"))
    manifest_catalogs, manifest_files, warnings, results = [], [], [], {}
    for entry in plan["catalogs"]:
        name, kind = entry["name"], entry["kind"]
        catalog = Path(inputs) / entry["folder"]  # plan.json: "inputs/<name>/<folder>", relative to the plan folder
        minimum = entry.get("minimum_deployment_target") or plan["minimum_deployment_target"]
        settings = ac.settings_for(catalog, work / name, work / f"{name}.scratch", entry.get("app_icon") or "AppIcon",
                                   plan["development_region"], minimum, plan["target_devices"])
        args = ac.build_args(recipe, kind, settings)
        status = ac.run_actool(actool, args, work / f"{name}.scratch", label=f"actool-{name}")
        for part in ("command", "output", "status"):
            shutil.copy(work / f"{name}.scratch" / f"actool-{name}-{part}.txt", checks / f"actool-{name}-{part}.txt")
        output = (work / f"{name}.scratch" / f"actool-{name}-output.txt").read_text()
        warnings += [f"{name}: {line.strip()}" for line in output.splitlines() if "warning:" in line]
        if status != 0:
            print(f"actool failed for {name} with status {status}:\n{output}", file=sys.stderr)
            return None, status
        if not (work / name / "Assets.car").is_file():
            print(f"actool wrote no Assets.car for {name}", file=sys.stderr)
            return None, 1
        files = delivered(kind, name, work / name, work / f"{name}.scratch", entry["install"])
        (Path(out) / name).mkdir(parents=True, exist_ok=True)
        for source, relative, install, row in files:
            shutil.copy(source, Path(out) / relative)
            manifest_files.append({"path": relative, "size": source.stat().st_size, "sha256": sha256_of(source),
                                   "install": install, "row": row})
        dump = util.run(work / name / "Assets.car")
        (checks / f"assetutil-{name}.json").write_text(dump, encoding="utf-8")
        results[name] = {"status": status}
        if determinism:
            second = ac.settings_for(catalog, work / f"{name}-2", work / f"{name}-2.scratch",
                                     entry.get("app_icon") or "AppIcon", plan["development_region"], minimum,
                                     plan["target_devices"])
            ac.run_actool(actool, ac.build_args(recipe, kind, second), work / f"{name}-2.scratch", label="actool")
            again = delivered(kind, name, work / f"{name}-2", work / f"{name}-2.scratch", entry["install"])
            results[name]["determinism"] = {
                relative: (source.is_file() and again_source.is_file() and sha256_of(source) == sha256_of(again_source))
                for (source, relative, _, _), (again_source, _, _, _) in zip(files, again)}
        if reference and (Path(reference) / name / "Assets.car").is_file():
            results[name]["reference"] = util.compare(work / name / "Assets.car", Path(reference) / name / "Assets.car")
        manifest_catalogs.append({
            "name": name, "kind": kind, "tree_id": entry["tree_id"], "source": entry["source"],
            "install": entry["install"], "minimum_deployment_target": minimum,
            "actool": placeholder_line(recipe, kind),
        })
    return {"catalogs": manifest_catalogs, "files": manifest_files, "warnings": warnings, "results": results}, 0


def write_manifest(out, plan, recipe, built, versions):
    results = built["results"]
    lines = ["rung 1: assetutil --info of each result against the reference's, without Timestamp"]
    for name, result in results.items():
        lines.append(f"  {name}: {result.get('reference', 'no reference given')}")
    (Path(out) / "checks" / "rung1.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    manifest = {
        "format": CONTRACT,
        "inputs_sha256": plan["inputs_sha256"],
        "recipe_sha256": plan["recipe_sha256"],
        "xcode": {"version": versions[0], "build": versions[1]},
        "actool": {"bundle_version": versions[2]},
        "catalogs": built["catalogs"],
        "files": built["files"],
        "warnings": built["warnings"],
        "checks": {name: {k: v for k, v in result.items() if k != "status"} for name, result in results.items()},
    }
    (Path(out) / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def run_job(plan_path, inputs, out, recipe_path, actool, assetutil, xcodebuild, reference, determinism):
    plan = json.loads(Path(plan_path).read_text())
    recipe = ac.load_recipe(recipe_path)
    if plan["recipe_sha256"] != ac.recipe_sha256(recipe):
        print("the plan was made for another recipe than this one", file=sys.stderr)
        return 3
    versions = selected_versions(xcodebuild, actool)
    wanted = (plan["xcode"]["version"], plan["xcode"]["build"], recipe["actool"]["bundle_version"])
    if versions != wanted:
        print(f"wrong tools: selected Xcode/build/actool {versions}, the plan and the recipe name {wanted}",
              file=sys.stderr)
        return 3
    Path(out).mkdir(parents=True, exist_ok=True)
    (Path(out) / "checks").mkdir(exist_ok=True)
    (Path(out) / "checks" / "versions.txt").write_text(
        f"{run_text([xcodebuild, '-version'])}\nactool bundle-version {versions[2]}\n", encoding="utf-8")
    built, status = compile_all(plan, inputs, out, recipe, actool, AssetUtil(assetutil), reference, determinism)
    if built is None:
        return status
    write_manifest(out, plan, recipe, built, versions)
    print(f"done: {len(built['files'])} files, inputs_sha256 {plan['inputs_sha256']}")
    return 0


# ---------------------------------------------------------------------------------------------------------------
# Self-test: stand-ins for xcodebuild, actool and assetutil; the pipeline writes a manifest that checks out.

STUB_XCODEBUILD = '#!/bin/sh\necho "Xcode 26.6"\necho "Build version 17F113"\n'


def stub_world(tmp):
    """In `tmp`: stand-ins for xcodebuild, actool and assetutil, two checked catalogs under inputs/, and plan.json for
    them (an app catalog and a package's bundle, with made-up hashes). Returns (tools, recipe, plan)."""
    from proof import STUB_ACTOOL, STUB_ASSETUTIL
    tools = {}
    actool_text = STUB_ACTOOL.replace(
        'print("<plist>stub actool</plist>")',
        'print("<plist><dict><key>bundle-version</key><string>24765</string></dict></plist>")')
    for name, text in (("xcodebuild", STUB_XCODEBUILD), ("actool", actool_text), ("assetutil", STUB_ASSETUTIL)):
        tools[name] = tmp / name
        tools[name].write_text(text)
        tools[name].chmod(0o755)
    recipe = ac.load_recipe()
    for folder, text in (("inputs/app/Assets.xcassets", "app"), ("inputs/pkg/Media.xcassets", "pkg")):
        (tmp / folder).mkdir(parents=True)
        (tmp / folder / "Contents.json").write_text(text)
    plan = {
        "format": 1, "inputs_sha256": "a" * 64, "recipe_sha256": ac.recipe_sha256(recipe),
        "xcode": {"version": "26.6", "build": "17F113"}, "platform": "iphoneos",
        "minimum_deployment_target": "15.0", "target_devices": ["iphone", "ipad"], "development_region": "en",
        "catalogs": [
            {"name": "app", "kind": "app", "app_icon": "AppIcon", "minimum_deployment_target": None,
             "install": "Assets.car", "tree_id": "1" * 40, "folder": "inputs/app/Assets.xcassets",
             "source": {"repo": "ios/Runner/Assets.xcassets"}},
            {"name": "pkg", "kind": "bundle", "app_icon": None, "minimum_deployment_target": "16.0",
             "install": "Pkg_Target.bundle/Assets.car", "tree_id": "2" * 40, "folder": "inputs/pkg/Media.xcassets",
             "source": {"git": "https://example.com/o/p.git", "commit": "3" * 40, "path": "S/Media.xcassets"}},
        ]}
    (tmp / "plan.json").write_text(json.dumps(plan))
    return tools, recipe, plan


def write_sample(dest):
    """Writes the job's output for the stand-ins' catalogs (made-up files and hashes) to `dest`, as a fixture for the
    assembler's tests: packages/wincode_core/test/fixtures/assets_resources/."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        tools, _, plan = stub_world(tmp)
        status = run_job(tmp / "plan.json", tmp, dest, ac.DEFAULT_RECIPE, str(tools["actool"]), str(tools["assetutil"]),
                         str(tools["xcodebuild"]), None, True)
        # The stand-in assetutil prints a new Timestamp at every call, so its dumps are not part of a fixture.
        for dump in Path(dest).glob("checks/assetutil-*.json"):
            dump.unlink()
    return status


def self_test():
    import os
    if os.name != "posix":
        print("self-test: skipped (needs a POSIX shell for the stand-ins)")
        return 0
    failures = 0

    def expect(name, condition):
        nonlocal failures
        print(("ok   " if condition else "FAIL ") + name)
        failures += 0 if condition else 1

    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        tools, recipe, plan = stub_world(tmp)
        inputs = tmp  # the plan folder: it holds inputs/<name>/<folder>
        reference = tmp / "reference"
        (reference / "pkg").mkdir(parents=True)
        out = tmp / "out"
        status = run_job(tmp / "plan.json", inputs, out, ac.DEFAULT_RECIPE, str(tools["actool"]), str(tools["assetutil"]),
                         str(tools["xcodebuild"]), None, True)
        expect("the job runs and exits 0", status == 0)
        manifest = json.loads((out / "manifest.json").read_text())
        paths = sorted(f["path"] for f in manifest["files"])
        expect("the files are the car of each catalog, the app's PNGs and the partial plist",
               paths == sorted(["app/Assets.car", "app/AppIcon60x60@2x.png", "app/AppIcon76x76@2x~ipad.png",
                                "app/partial-Info.plist", "pkg/Assets.car"]))
        expect("every file's SHA-256 and size are those of the file",
               all(sha256_of(out / f["path"]) == f["sha256"] and (out / f["path"]).stat().st_size == f["size"]
                   for f in manifest["files"]))
        by_path = {f["path"]: f for f in manifest["files"]}
        expect("install paths and matrix rows",
               by_path["app/Assets.car"]["install"] == "Assets.car" and by_path["app/Assets.car"]["row"] == 8
               and by_path["pkg/Assets.car"]["install"] == "Pkg_Target.bundle/Assets.car"
               and by_path["pkg/Assets.car"]["row"] == 7 and by_path["app/AppIcon60x60@2x.png"]["row"] == 9
               and by_path["app/AppIcon60x60@2x.png"]["install"] == "AppIcon60x60@2x.png"
               and by_path["app/partial-Info.plist"]["install"] is None)
        expect("the inputs hash and the recipe hash are carried through",
               manifest["inputs_sha256"] == "a" * 64 and manifest["recipe_sha256"] == plan["recipe_sha256"])
        expect("a catalog's own minimum is used (16.0 for pkg)",
               "--minimum-deployment-target 16.0" in (out / "checks/actool-pkg-command.txt").read_text()
               and "--minimum-deployment-target 15.0" in (out / "checks/actool-app-command.txt").read_text())
        expect("the determinism check ran and every file was equal",
               all(all(c["determinism"].values()) for c in manifest["checks"].values()))
        expect("the manifest holds no path of the machine", str(tmp) not in (out / "manifest.json").read_text())
        expect("the saved checks exist", (out / "checks/versions.txt").is_file() and (out / "checks/rung1.txt").is_file()
               and (out / "checks/assetutil-app.json").is_file())
        # A wrong Xcode build stops the job before anything is compiled.
        plan["xcode"]["build"] = "99Z999"
        (tmp / "plan.json").write_text(json.dumps(plan))
        expect("a wrong Xcode build stops with status 3 and writes no manifest",
               run_job(tmp / "plan.json", inputs, tmp / "out2", ac.DEFAULT_RECIPE, str(tools["actool"]),
                       str(tools["assetutil"]), str(tools["xcodebuild"]), None, False) == 3
               and not (tmp / "out2/manifest.json").exists())
        plan["xcode"]["build"] = "17F113"
        plan["recipe_sha256"] = "0" * 64
        (tmp / "plan.json").write_text(json.dumps(plan))
        expect("a plan made for another recipe is refused",
               run_job(tmp / "plan.json", inputs, tmp / "out3", ac.DEFAULT_RECIPE, str(tools["actool"]),
                       str(tools["assetutil"]), str(tools["xcodebuild"]), None, False) == 3)
        # A failing actool stops the job with its status.
        plan["recipe_sha256"] = ac.recipe_sha256(recipe)
        (tmp / "plan.json").write_text(json.dumps(plan))
        broken = tmp / "broken-actool"
        broken.write_text(tools["actool"].read_text().replace("import hashlib, os, sys",
                                                              "import hashlib, os, sys\nif '--compile' in sys.argv: sys.exit(5)"))
        broken.chmod(0o755)
        expect("a failing actool gives the job its status and no manifest",
               run_job(tmp / "plan.json", inputs, tmp / "out4", ac.DEFAULT_RECIPE, str(broken),
                       str(tools["assetutil"]), str(tools["xcodebuild"]), None, False) == 5
               and not (tmp / "out4/manifest.json").exists())
    print("self-test:", "FAILED" if failures else "passed")
    return 1 if failures else 0


def main(argv):
    import argparse
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--write-sample", metavar="DIR", help="write the job's output for stand-in tools to DIR (a test fixture)")
    parser.add_argument("--plan")
    parser.add_argument("--inputs")
    parser.add_argument("--out")
    parser.add_argument("--reference")
    parser.add_argument("--determinism", action="store_true")
    parser.add_argument("--recipe", default=str(ac.DEFAULT_RECIPE))
    parser.add_argument("--actool")
    parser.add_argument("--assetutil", default="xcrun assetutil")
    parser.add_argument("--xcodebuild", default="xcodebuild")
    opts = parser.parse_args(argv)
    if opts.self_test:
        return self_test()
    if opts.write_sample:
        return write_sample(opts.write_sample)
    if not (opts.plan and opts.inputs and opts.out):
        parser.error("--plan, --inputs and --out are required")
    return run_job(opts.plan, opts.inputs, opts.out, opts.recipe, opts.actool or ac.default_actool(), opts.assetutil,
                   opts.xcodebuild, opts.reference, opts.determinism)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
