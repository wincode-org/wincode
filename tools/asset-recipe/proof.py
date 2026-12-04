#!/usr/bin/env python3
"""proof.py: replay the actool recipe next to Xcode's own build of the same catalogs, and report (ADR-0016, section 12).

  proof.py --temp DIR --out DIR [--actool PATH] [--assetutil "CMD"] [--recipe FILE]
  proof.py --self-test

--temp is the runner's temporary folder, where the oracle workflow left Xcode's builds of the template app (the
`build` action and the archive), the probes and the rich catalog's package. The script runs the recipe (compile.py) on
the same catalogs, compares the files byte for byte with Xcode's own, runs four ablations and a determinism check, and
writes replay-report.txt and replay.json in --out, with every replayed folder and its assetutil dump.

It reports; it does not fail on a difference. A difference is a result. The exit status is 1 only when no replay made an
Assets.car (actool could not run), and 2 on a usage error.

It reads files and runs actool and assetutil; it looks inside no Apple tool.
"""
import hashlib
import json
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compile as ac  # noqa: E402  (the recipe runner of this folder)

PNGS = ["AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"]
BUNDLE_DIR = "Release-iphoneos"


def sha(path):
    p = Path(path) if path else None
    return hashlib.sha256(p.read_bytes()).hexdigest() if p and p.is_file() else None


def describe(path):
    digest = sha(path)
    return "missing" if digest is None else f"{Path(path).stat().st_size} bytes, {digest[:12]}"


def is_cgbi(path):
    p = Path(path)
    return p.read_bytes()[12:16] == b"CgBI" if p.is_file() else None


def thinned_of(log_path):
    """From a build log: the folder and the partial-plist file of the `CompileAssetCatalogVariant thinned` task of the
    app's catalog (the line `actool .../Runner/Assets.xcassets --compile <folder> ... --output-partial-info-plist <file>`)."""
    p = Path(log_path)
    if not p.is_file():
        return None, None
    lines = p.read_text(errors="replace").splitlines()
    for i, line in enumerate(lines):
        if line.strip().startswith("CompileAssetCatalogVariant thinned") and "Runner/Assets.xcassets" in line:
            for follow in lines[i + 1:i + 5]:
                if "/actool " in follow:
                    words = shlex.split(follow)
                    folder = words[words.index("--compile") + 1] if "--compile" in words else None
                    plist = (words[words.index("--output-partial-info-plist") + 1]
                             if "--output-partial-info-plist" in words else None)
                    return (Path(folder) if folder else None), (Path(plist) if plist else None)
    return None, None


class AssetUtil:
    def __init__(self, command):
        self.command = shlex.split(command)

    def run(self, car):
        done = subprocess.run(self.command + ["--info", str(car)], capture_output=True, text=True, timeout=180)
        return done.stdout

    def entries(self, car):
        try:
            data = json.loads(self.run(car))
            assert isinstance(data, list) and data
        except Exception as error:  # a dump that cannot be made is a fact to report, not a crash
            return None, type(error).__name__
        return [{k: v for k, v in data[0].items() if k != "Timestamp"}] + data[1:], None

    def compare(self, a, b):
        left, why_left = self.entries(a)
        right, why_right = self.entries(b)
        if left is None or right is None:
            return f"assetutil: no dump to compare ({why_left or why_right})"
        if left == right:
            return f"assetutil: the header and all {len(left) - 1} entries are equal (Timestamp aside)"
        differing = sum(1 for x, y in zip(left, right) if x != y) + abs(len(left) - len(right))
        header = sorted(k for k in set(left[0]) | set(right[0]) if left[0].get(k) != right[0].get(k))
        return (f"assetutil: {differing} of {max(len(left), len(right))} items differ (header counts as one)"
                + (f"; header fields: {', '.join(header)}" if header else ""))


class Proof:
    def __init__(self, temp, out, actool, assetutil, recipe_path):
        self.t, self.out = Path(temp), Path(out)
        self.work = self.out / "replay"
        self.actool, self.util = actool, AssetUtil(assetutil)
        self.recipe = ac.load_recipe(recipe_path)
        self.lines, self.rows, self.replays = [], [], {}

    # -- reporting ----------------------------------------------------------------------------------------------
    def add(self, text=""):
        self.lines.append(text)

    def section(self, title, function):
        self.add("")
        self.add(f"== {title}")
        try:
            function()
        except Exception as error:  # one section failing must not hide the others
            self.add(f"ERROR      {title}: {type(error).__name__}: {error}")
            self.rows.append({"name": title, "result": "ERROR"})

    def compare(self, name, a_label, a, b_label, b, car=False):
        digest_a, digest_b = sha(a), sha(b)
        if digest_a is None or digest_b is None:
            missing = [label for label, d in ((a_label, digest_a), (b_label, digest_b)) if d is None]
            self.add(f"MISSING    {name}: no file for {' and '.join(missing)}")
            self.rows.append({"name": name, "result": "MISSING"})
            return "MISSING"
        result = "EQUAL" if digest_a == digest_b else "DIFFERENT"
        self.add(f"{result:<10} {name}: {a_label} ({describe(a)}) {'=' if result == 'EQUAL' else 'vs'} {b_label} ({describe(b)})")
        if result == "DIFFERENT" and car:
            self.add("           " + self.util.compare(a, b))
        self.rows.append({"name": name, "result": result, "left": digest_a, "right": digest_b})
        return result

    # -- the replays ----------------------------------------------------------------------------------------------
    def replay(self, label, kind, catalog, modify=None, before=None):
        out, scratch = self.work / label, self.work / f"{label}.scratch"
        try:
            args = ac.build_args(self.recipe, kind, ac.settings_for(catalog, out, scratch))
            if before:
                before(scratch, catalog)
            if modify:
                args = modify(args, scratch)
            status = ac.run_actool(self.actool, args, scratch)
        except (OSError, KeyError) as error:
            self.add(f"replay {label}: could not run actool ({type(error).__name__}: {error})")
            self.replays[label] = (out, None)
            return out
        wrote = ", ".join(f"{p.name} ({p.stat().st_size})" for p in sorted(out.iterdir())) if out.is_dir() else ""
        self.add(f"replay {label}: actool exit {status}; wrote {wrote or 'nothing'}")
        if (out / "Assets.car").is_file():
            (self.out / f"assetutil-{label}.json").write_text(self._dump(out / "Assets.car"), encoding="utf-8")
        self.replays[label] = (out, status)
        return out

    def _dump(self, car):
        try:
            return self.util.run(car)
        except Exception as error:
            return f"no dump: {type(error).__name__}\n"

    def tag_pass(self, scratch, catalog):
        ac.run_actool(self.actool, ["--print-asset-tag-combinations", "--output-format", "xml1", str(catalog)], scratch,
                      label="tags")

    @staticmethod
    def without_compress(args, scratch):
        return [a for a in args if a != "--compress-pngs"]

    @staticmethod
    def with_odr_no(args, scratch):
        """The app line with the package kind's value of --enable-on-demand-resources."""
        i = args.index("--enable-on-demand-resources")
        return args[:i + 1] + ["NO"] + args[i + 2:]

    @staticmethod
    def with_symbols(args, scratch):
        return args + ["--bundle-identifier", "dev.wincode.spike.counter",
                       "--generate-swift-asset-symbols", str(scratch / "symbols.swift"),
                       "--generate-objc-asset-symbols", str(scratch / "symbols.h"),
                       "--generate-asset-symbol-index", str(scratch / "symbols-index.plist")]

    # -- the whole proof ------------------------------------------------------------------------------------------
    def run(self):
        t = self.t
        self.out.mkdir(parents=True, exist_ok=True)
        app_catalog = t / "apps/counter/ios/Runner/Assets.xcassets"
        probe_catalog = t / "probe-catalog/Assets.xcassets"
        rich_catalog = t / "probe-rich/Sources/ProbeRich/Assets.xcassets"
        build_app = t / "app-counter/Runner.app"
        archive_app = t / "apps/counter/build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app"
        probe_a = t / "probe/probe_app/build/ios/iphoneos/Runner.app/probe_assets_probe_assets.bundle/Assets.car"
        probe_b = t / f"probe-package/dd/Build/Products/{BUNDLE_DIR}/ProbePackage_ProbePackage.bundle/Assets.car"
        rich_car = t / f"probe-rich/dd/Build/Products/{BUNDLE_DIR}/ProbeRich_ProbeRich.bundle/Assets.car"
        build_thinned, build_plist = thinned_of(t / "dumps/build-counter.log")
        archive_thinned, _ = thinned_of(t / "dumps/proof/archive-build.log")

        self.add("proof run: the recipe replayed next to Xcode's own build of the same catalogs")
        self.add(f"recipe sha256 {ac.recipe_sha256(self.recipe)[:16]}; actool {self.actool}")

        def versions():
            try:
                done = subprocess.run([self.actool, "--version", "--output-format", "xml1"], capture_output=True, text=True)
                self.add(" ".join(done.stdout.split()) or "actool --version printed nothing")
            except OSError as error:
                self.add(f"actool --version could not run ({type(error).__name__})")
        self.section("versions", versions)

        def replays():
            self.replay("app-1", "app", app_catalog)
            self.replay("app-2", "app", app_catalog)
            self.replay("bundle-probe-1", "bundle", probe_catalog)
            self.replay("bundle-probe-2", "bundle", probe_catalog)
            self.replay("bundle-rich", "bundle", rich_catalog)
            self.replay("app-tags-first", "app", app_catalog, before=self.tag_pass)
            self.replay("app-no-compress-pngs", "app", app_catalog, modify=self.without_compress)
            self.replay("app-symbol-flags", "app", app_catalog, modify=self.with_symbols)
            self.replay("app-odr-no", "app", app_catalog, modify=self.with_odr_no)
        self.section("the replays (ablations: tag pass first; no --compress-pngs; the symbol pass's flags added; the package kind's on-demand-resources value)", replays)

        def r(label, name="Assets.car"):
            return self.replays.get(label, (self.work / label, None))[0] / name

        def files(group, left_label, left_dir, right_label, right_dir, plist=None):
            self.compare(f"{group} Assets.car", left_label, r(left_label), right_label, right_dir / "Assets.car", car=True)
            for png in PNGS:
                self.compare(f"{group} {png}", left_label, r(left_label, png), right_label, right_dir / png)
            if plist is not None:
                self.compare(f"{group} partial Info.plist", left_label,
                             self.work / f"{left_label}.scratch/partial-Info.plist", right_label, plist)

        self.section("app catalog, the build action: replay against Xcode's own files",
                     lambda: (files("replay", "app-1", None, "Xcode Runner.app", build_app, build_plist),
                              self.add("-- does LinkAssetCatalog copy Xcode's own thinned files unchanged?"),
                              [self.compare(f"thinned {n}", "Xcode thinned", (build_thinned or Path("-")) / n,
                                            "Xcode Runner.app", build_app / n, car=n == "Assets.car")
                               for n in ["Assets.car"] + PNGS]))

        self.section("app catalog, the archive action (flutter build ipa --no-codesign)",
                     lambda: (files("replay", "app-1", None, "Xcode archive Runner.app", archive_app),
                              self.add("-- does the archive give other files than the build action?"),
                              [self.compare(f"archive vs build {n}", "Xcode archive", archive_app / n, "Xcode build",
                                            build_app / n, car=n == "Assets.car") for n in ["Assets.car"] + PNGS],
                              self.add("-- does LinkAssetCatalog copy the archive's thinned files unchanged?"),
                              [self.compare(f"archive thinned {n}", "Xcode thinned", (archive_thinned or Path("-")) / n,
                                            "Xcode archive Runner.app", archive_app / n, car=n == "Assets.car")
                               for n in ["Assets.car"] + PNGS]))

        self.section("package catalogs: replay against Xcode's own bundles", lambda: (
            self.compare("probe catalog", "bundle-probe-1", r("bundle-probe-1"), "Xcode probe A (in an app)", probe_a, car=True),
            self.compare("probe catalog", "bundle-probe-1", r("bundle-probe-1"), "Xcode probe B (package alone)", probe_b, car=True),
            self.compare("rich catalog", "bundle-rich", r("bundle-rich"), "Xcode (package alone)", rich_car, car=True)))

        def determinism():
            for n in ["Assets.car"] + PNGS:
                self.compare(f"app run 1 vs run 2 {n}", "app-1", r("app-1", n), "app-2", r("app-2", n), car=n == "Assets.car")
            self.compare("bundle run 1 vs run 2 Assets.car", "bundle-probe-1", r("bundle-probe-1"), "bundle-probe-2",
                         r("bundle-probe-2"), car=True)
        self.section("determinism: the same recipe run twice", determinism)

        def ablations():
            for label in ["app-tags-first", "app-no-compress-pngs", "app-symbol-flags", "app-odr-no"]:
                for n in ["Assets.car"] + PNGS:
                    self.compare(f"{label} {n}", label, r(label, n), "Xcode Runner.app", build_app / n, car=n == "Assets.car")
                    self.compare(f"{label} {n}", label, r(label, n), "replay app-1", r("app-1", n), car=n == "Assets.car")
        self.section("ablations on the app catalog", ablations)

        def cgbi():
            for label, path in [("replay app-1", r("app-1", PNGS[0])), ("replay app-1", r("app-1", PNGS[1])),
                                ("replay without --compress-pngs", r("app-no-compress-pngs", PNGS[0])),
                                ("Xcode build action", build_app / PNGS[0]), ("Xcode build action", build_app / PNGS[1]),
                                ("Xcode archive", archive_app / PNGS[0]), ("Xcode archive", archive_app / PNGS[1])]:
                state = is_cgbi(path)
                self.add(f"{'missing' if state is None else ('CgBI' if state else 'plain PNG'):<10} {label}: {Path(path).name}")
        self.section("is the loose PNG the CgBI variant (the chunk at offset 12)?", cgbi)

        equal = sum(1 for row in self.rows if row["result"] == "EQUAL")
        different = sum(1 for row in self.rows if row["result"] == "DIFFERENT")
        missing = sum(1 for row in self.rows if row["result"] in ("MISSING", "ERROR"))
        made = [label for label, (folder, status) in self.replays.items() if (folder / "Assets.car").is_file()]
        self.add("")
        self.add(f"== summary: {equal} equal, {different} different, {missing} missing or failed; "
                 f"{len(made)} of {len(self.replays)} replays made an Assets.car")
        (self.out / "replay-report.txt").write_text("\n".join(self.lines) + "\n", encoding="utf-8")
        (self.out / "replay.json").write_text(json.dumps(self.rows, indent=1) + "\n", encoding="utf-8")
        print("\n".join(self.lines))
        return 0 if made else 1


# ---------------------------------------------------------------------------------------------------------------
# Self-test: a fake runner folder and stand-ins for actool and assetutil. It tests this script's plumbing (paths,
# comparisons, the report), not Apple's tools.

STUB_ACTOOL = '''#!/usr/bin/env python3
import hashlib, os, sys
a = sys.argv[1:]
def arg(flag):
    return a[a.index(flag) + 1] if flag in a else None
if "--version" in a:
    print("<plist>stub actool</plist>"); sys.exit(0)
if "--print-asset-tag-combinations" in a:
    print("<tags/>"); sys.exit(0)
h = hashlib.sha256()
for root, _, names in sorted(os.walk(a[0])):
    for name in sorted(names):
        h.update(open(os.path.join(root, name), "rb").read())
out = arg("--compile"); os.makedirs(out, exist_ok=True)
icon = arg("--app-icon") or ""
open(os.path.join(out, "Assets.car"), "wb").write(b"CAR" + h.digest() + icon.encode() + arg("--enable-on-demand-resources").encode())
if icon:
    for name in ("AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"):
        open(os.path.join(out, name), "wb").write(b"\\x89PNG\\r\\n\\x1a\\n\\0\\0\\0\\rIHDR" + (b"c" if "--compress-pngs" in a else b"p"))
open(arg("--output-partial-info-plist"), "w").write("plist-" + icon)
open(arg("--export-dependency-info"), "w").write("dependencies")
'''

STUB_ASSETUTIL = '''#!/usr/bin/env python3
import hashlib, json, sys, time
data = open(sys.argv[2], "rb").read()
print(json.dumps([{"Platform": "ios", "Timestamp": time.time()}, {"AssetType": "Image", "Name": "stub", "Digest": hashlib.sha256(data).hexdigest()}]))
'''


def self_test():
    import os
    import shutil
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
        actool, util = tmp / "actool", tmp / "assetutil"
        actool.write_text(STUB_ACTOOL)
        util.write_text(STUB_ASSETUTIL)
        actool.chmod(0o755)
        util.chmod(0o755)
        recipe = ac.load_recipe()
        t = tmp / "runner"

        def catalog(path, text):
            path.mkdir(parents=True, exist_ok=True)
            (path / "Contents.json").write_text(text)
            return path
        app_cat = catalog(t / "apps/counter/ios/Runner/Assets.xcassets", "app")
        probe_cat = catalog(t / "probe-catalog/Assets.xcassets", "probe")
        rich_cat = catalog(t / "probe-rich/Sources/ProbeRich/Assets.xcassets", "rich")

        def xcode(kind, cat, out, scratch):  # "Xcode's own" output: the stand-in run with the recipe's line
            ac.compile_catalog(str(actool), recipe, kind, cat, out, scratch)

        xcode("app", app_cat, t / "app-counter/Runner.app", tmp / "x1")
        xcode("bundle", probe_cat, t / "probe/probe_app/build/ios/iphoneos/Runner.app/probe_assets_probe_assets.bundle", tmp / "x2")
        xcode("bundle", rich_cat, t / f"probe-rich/dd/Build/Products/{BUNDLE_DIR}/ProbeRich_ProbeRich.bundle", tmp / "x3")
        # probe B is absent on purpose (-> MISSING). The archive differs on purpose (-> DIFFERENT, entries differ).
        archive = t / "apps/counter/build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app"
        shutil.copytree(t / "app-counter/Runner.app", archive)
        (archive / "Assets.car").write_bytes(b"other")
        # A build log, in Xcode's shape, that names the thinned folder (a copy of the build's files).
        thinned = tmp / "thinned"
        shutil.copytree(t / "app-counter/Runner.app", thinned)
        (thinned / "info.plist_thinned").write_text("plist-AppIcon")
        log = t / "dumps/build-counter.log"
        log.parent.mkdir(parents=True)
        log.write_text("            CompileAssetCatalogVariant thinned /x/Runner.app /x/ios/Runner/Assets.xcassets (in target 'Runner')\n"
                       "                cd /x/ios\n"
                       f"                /Xcode/usr/bin/actool /x/ios/Runner/Assets.xcassets --compile {thinned} --notices "
                       f"--output-partial-info-plist {thinned}/info.plist_thinned --app-icon AppIcon\n")

        status = Proof(t, tmp / "out", str(actool), str(util), ac.DEFAULT_RECIPE).run()
        report = (tmp / "out/replay-report.txt").read_text()
        expect("exit status 0 when the replays ran", status == 0)
        expect("replay equals Xcode's build, car", "EQUAL      replay Assets.car: app-1" in report)
        expect("partial plist compared with the thinned file", "EQUAL      replay partial Info.plist" in report)
        expect("LinkAssetCatalog copy check", "EQUAL      thinned Assets.car" in report)
        expect("a different archive car is reported with its entries", "DIFFERENT  replay Assets.car: app-1" in report
               and "assetutil: 1 of 2 items differ" in report)
        expect("a missing file is reported as missing, not as a failure", "MISSING    probe catalog: no file for Xcode probe B" in report)
        same = AssetUtil(str(util)).compare(t / "app-counter/Runner.app/Assets.car", thinned / "Assets.car")
        expect("Timestamp is ignored (the stand-in prints a new one at every call)", "all 1 entries are equal" in same)
        expect("determinism lines", "EQUAL      app run 1 vs run 2 Assets.car" in report)
        expect("the on-demand-resources ablation changes the car (the stand-in hashes the value)",
               "DIFFERENT  app-odr-no Assets.car: app-odr-no" in report)
        expect("the no-compress ablation changes the PNGs", "DIFFERENT  app-no-compress-pngs AppIcon60x60@2x.png" in report)
        expect("CgBI test", "plain PNG  replay app-1: AppIcon60x60@2x.png" in report)
        expect("report and json written", (tmp / "out/replay.json").is_file() and (tmp / "out/assetutil-app-1.json").is_file())

        status = Proof(t, tmp / "out2", str(tmp / "no-such-actool"), str(util), ac.DEFAULT_RECIPE).run()
        expect("exit status 1 when actool cannot run", status == 1)
        expect("the report says it could not run", "could not run actool" in (tmp / "out2/replay-report.txt").read_text())
    print("self-test:", "FAILED" if failures else "passed")
    return 1 if failures else 0


def main(argv):
    import argparse
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--temp")
    parser.add_argument("--out")
    parser.add_argument("--actool")
    parser.add_argument("--assetutil", default="xcrun assetutil")
    parser.add_argument("--recipe", default=str(ac.DEFAULT_RECIPE))
    opts = parser.parse_args(argv)
    if opts.self_test:
        return self_test()
    if not (opts.temp and opts.out):
        parser.error("--temp and --out are required")
    return Proof(opts.temp, opts.out, opts.actool or ac.default_actool(), opts.assetutil, opts.recipe).run()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
