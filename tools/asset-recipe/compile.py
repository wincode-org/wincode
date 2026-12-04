#!/usr/bin/env python3
"""compile.py: run Apple's actool with the recipe of one kind of catalog.

  compile.py --kind app|bundle --catalog DIR --out DIR [--scratch DIR] [--app-icon NAME]
             [--region en] [--minimum 15.0] [--devices iphone,ipad] [--recipe FILE] [--actool PATH]
  compile.py --self-test

The recipe (recipe.json, next to this file) is the actool invocation that Xcode makes to produce the files, flag for flag
and in Xcode's order (docs/formats/assets-car-recipe.md). This script fills in the placeholders, runs actool, and saves
the command line, the output and the exit status in the scratch folder. It reads no Apple file and looks inside no
Apple tool; it needs a Mac only to run actool. The exit status is actool's.

ADR-0016: the job's compile step and the proof run use this same file.
"""
import hashlib
import json
import os
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_RECIPE = HERE / "recipe.json"


def load_recipe(path=DEFAULT_RECIPE):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def recipe_sha256(recipe):
    """SHA-256 of the recipe's canonical JSON: the value that goes into the hash of ADR-0016, section 4."""
    return hashlib.sha256(json.dumps(recipe, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def build_args(recipe, kind, settings):
    """The argument list (without the program) of one kind, placeholders filled from `settings`."""
    args = []
    for token in recipe["kinds"][kind]:
        if token == "{target_devices}":
            for device in settings["target_devices"]:
                args += ["--target-device", device]
        else:
            args.append(token.format(**settings) if "{" in token else token)
    return args


def default_actool():
    developer = subprocess.run(["xcode-select", "-p"], capture_output=True, text=True, check=True).stdout.strip()
    return str(Path(developer) / "usr" / "bin" / "actool")


def run_actool(actool, args, scratch, label="actool"):
    """Run actool; save <label>-command.txt, <label>-output.txt and <label>-status.txt in `scratch`. Returns the status."""
    scratch = Path(scratch)
    scratch.mkdir(parents=True, exist_ok=True)
    (scratch / f"{label}-command.txt").write_text(shlex.join([actool] + args) + "\n", encoding="utf-8")
    done = subprocess.run([actool] + args, capture_output=True, text=True)
    (scratch / f"{label}-output.txt").write_text(done.stdout + done.stderr, encoding="utf-8")
    (scratch / f"{label}-status.txt").write_text(f"{done.returncode}\n", encoding="utf-8")
    return done.returncode


def settings_for(catalog, out, scratch, app_icon="AppIcon", region="en", minimum="15.0", devices=("iphone", "ipad")):
    """The placeholders of one run. The files that actool writes only for Xcode's own bookkeeping (the dependency
    info and the partial Info.plist) go to `scratch`."""
    out, scratch = Path(out), Path(scratch)
    out.mkdir(parents=True, exist_ok=True)
    scratch.mkdir(parents=True, exist_ok=True)
    return {
        "catalog": str(catalog), "out": str(out),
        "dependencies": str(scratch / "dependencies"),
        "partial_info_plist": str(scratch / "partial-Info.plist"),
        "app_icon": app_icon, "development_region": region, "minimum_deployment_target": minimum,
        "target_devices": list(devices),
    }


def compile_catalog(actool, recipe, kind, catalog, out, scratch, **settings):
    """Compile `catalog` into `out`; returns (status, args)."""
    args = build_args(recipe, kind, settings_for(catalog, out, scratch, **settings))
    return run_actool(actool, args, scratch), args


# ---------------------------------------------------------------------------------------------------------------
# Self-test: the recipe equals the observed lines; the plumbing writes what it says. No Apple tool is needed.

def _expect(name, got, want):
    if got != want:
        print(f"FAIL {name}\n  got:  {got}\n  want: {want}")
        return 1
    print(f"ok   {name}")
    return 0


def self_test():
    failures = 0
    recipe = load_recipe()
    settings = {
        "catalog": "<catalog>", "out": "<thinned>", "dependencies": "<dependencies-thinned>",
        "partial_info_plist": "<info-plist-thinned>", "app_icon": "AppIcon", "development_region": "en",
        "minimum_deployment_target": "15.0", "target_devices": ["iphone", "ipad"],
    }
    # The two lines of docs/formats/assets-car-recipe.md, "The invocation that makes the files".
    app = ("<catalog> --compile <thinned> --output-format human-readable-text --notices --warnings"
           " --export-dependency-info <dependencies-thinned> --output-partial-info-plist <info-plist-thinned>"
           " --app-icon AppIcon --compress-pngs --enable-on-demand-resources YES --development-region en"
           " --target-device iphone --target-device ipad --minimum-deployment-target 15.0 --platform iphoneos")
    bundle = ("<catalog> --compile <thinned> --output-format human-readable-text --notices --warnings"
              " --export-dependency-info <dependencies-thinned> --output-partial-info-plist <info-plist-thinned>"
              " --compress-pngs --enable-on-demand-resources NO --development-region en"
              " --target-device iphone --target-device ipad --minimum-deployment-target 15.0 --platform iphoneos")
    failures += _expect("app line", " ".join(build_args(recipe, "app", settings)), app)
    failures += _expect("bundle line", " ".join(build_args(recipe, "bundle", settings)), bundle)
    failures += _expect("one device", " ".join(build_args(recipe, "bundle", {**settings, "target_devices": ["iphone"]}))
                        .count("--target-device"), 1)
    failures += _expect("recipe hash is stable", recipe_sha256(recipe), recipe_sha256(json.loads(json.dumps(recipe))))
    # The same value as packages/wincode_core/test/asset_inputs_test.dart: plan (Dart) and compile (Python) both name it.
    failures += _expect("recipe hash equals the Dart one", recipe_sha256(recipe), "698cd797b8e247ae1cae3ea6732a5d9a571a73fe9c9765d245dd7140f4759006")

    if os.name == "posix":
        with tempfile.TemporaryDirectory() as tmp:
            stub = Path(tmp) / "actool"
            # A stand-in that writes Assets.car where --compile says, and exits with the status in $STUB_STATUS.
            stub.write_text('#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = --compile ] && out="$2"; shift; done\n'
                            'echo made >"$out/Assets.car"\necho "stub output"\nexit "${STUB_STATUS:-0}"\n')
            stub.chmod(0o755)
            status, _ = compile_catalog(str(stub), recipe, "bundle", Path(tmp) / "Assets.xcassets", Path(tmp) / "out",
                                        Path(tmp) / "scratch")
            failures += _expect("stub status", status, 0)
            failures += _expect("stub wrote Assets.car", (Path(tmp) / "out" / "Assets.car").exists(), True)
            saved = sorted(p.name for p in (Path(tmp) / "scratch").iterdir())
            failures += _expect("saved files", saved, ["actool-command.txt", "actool-output.txt", "actool-status.txt"])
            os.environ["STUB_STATUS"] = "3"
            status, _ = compile_catalog(str(stub), recipe, "app", Path(tmp) / "Assets.xcassets", Path(tmp) / "out2",
                                        Path(tmp) / "scratch2")
            failures += _expect("a failing actool's status is kept", status, 3)
            del os.environ["STUB_STATUS"]
    print("self-test:", "FAILED" if failures else "passed")
    return 1 if failures else 0


def main(argv):
    import argparse
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--kind", choices=["app", "bundle"])
    parser.add_argument("--catalog")
    parser.add_argument("--out")
    parser.add_argument("--scratch")
    parser.add_argument("--app-icon", default="AppIcon")
    parser.add_argument("--region", default="en")
    parser.add_argument("--minimum", default="15.0")
    parser.add_argument("--devices", default="iphone,ipad")
    parser.add_argument("--recipe", default=str(DEFAULT_RECIPE))
    parser.add_argument("--actool")
    opts = parser.parse_args(argv)
    if opts.self_test:
        return self_test()
    if not (opts.kind and opts.catalog and opts.out):
        parser.error("--kind, --catalog and --out are required")
    status, args = compile_catalog(opts.actool or default_actool(), load_recipe(opts.recipe), opts.kind, opts.catalog,
                                   opts.out, opts.scratch or opts.out + ".scratch", app_icon=opts.app_icon,
                                   region=opts.region, minimum=opts.minimum, devices=opts.devices.split(","))
    print(shlex.join(args))
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
