#!/usr/bin/env python3
"""compare.py: compare mode's first part (docs/adr/0018-clean-room-catalog-compiler.md, section 3): rung 1 and thinning.

  compare.py seal PREPARED                    # anywhere, after wincode_compile.dart
  compare.py run --prepared PREPARED --out OUT [--actool "CMD"] [--assetutil "CMD"]        # on a Mac
  compare.py judge --prepared PREPARED --saved OUT --out AGAIN      # anywhere: the saved results, by the rules as they are now
  compare.py --self-test                      # anywhere, with stand-ins for Apple's tools

`run` compiles every catalog of the prepared folder with actool, by the cloud job's recipe, and compares the result with
what winCode's catalog compiler made of the same catalog: as `assetutil --info` prints both files, whole and thinned for each
device class. OUT then holds report.txt, results.json, and actool's files, messages and dumps. README.md says more.
"""
import argparse
import base64
import contextlib
import hashlib
import io
import json
import os
import plistlib
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import zlib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compile as ac  # noqa: E402

MAY_DIFFER = {"Compression", "Encoding", "SizeOnDisk", "SHA1Digest", "NameIdentifier",
              "MainVersion", "AssetStorageVersion", "Authoring Tool", "Timestamp"}

# The device classes that a file is thinned for: the report's name, assetutil's idiom and scale, and actool's device.
CLASSES = [("iPhone 2x", "phone", 2, "iphone"), ("iPhone 3x", "phone", 3, "iphone"), ("iPad 2x", "pad", 2, "ipad")]


BITMAP, CHUNKS, OPAQUE = 12, 1, 2         # a rendition's layout, and the flags of its payload (docs/formats/assets-car.md, section 10)


def entry_name(entry):
    """How the report names one entry of a dump."""
    name = f"{entry.get('AssetType')} {entry.get('Name')}, {entry.get('Idiom')}, {entry.get('Scale')}x"
    extra = [f"{field} {entry[field]}" for field in ("Appearance", "DisplayGamut", "Subtype", "Icon Index") if field in entry]
    return ", ".join([name] + extra)


# actool packs small images into atlases, and winCode never does. That explains three differences, and only these three. The fourth
# reason is assetutil's: has_hidden_flag() says when it holds.
ATLAS_ALLOWED = "actool packs images into atlases and winCode does not; every image of one has an entry of its own, which is compared"
REMOVED_ALLOWED = "each count is true of its own file, so the files' other entries say whether it matters"
NUMBERS_ALLOWED = "the attribute only numbers actool's atlases of one scale and idiom, and winCode has none"
OPAQUE_ALLOWED = "assetutil never shows the opaque flag of a bitmap without compression, and actool's file has it"
REMOVED = re.compile(r"<removed (\d+|none)>")
NUMBER = "kCRThemeDimension1Name"       # in the header's "Key Format"; an entry that is not number 0 has it as "Dimension1"


def is_atlas(entry):
    return entry.get("AssetType") == "PackedImage"


def counting(differences):
    """The differences that count: all but those that a rule allows."""
    return [d for d in differences if "allowed" not in d]


def only_numbers_atlases(actool, wincode):
    """Whether the key formats of two dumps differ by the attribute that numbers atlases and by nothing else, and it does only
    that: actool's atlases of each scale and idiom are numbered from 0 up, one scale and idiom has at least two, and no other
    entry of either file has a number."""
    theirs, ours = (dump[0].get("Key Format", []) for dump in (actool, wincode))
    numbers = {}
    for atlas in filter(is_atlas, actool[1:]):
        numbers.setdefault((atlas.get("Scale"), atlas.get("Idiom")), []).append(atlas.get("Dimension1", 0))
    return (NUMBER in theirs and [name for name in theirs if name != NUMBER] == ours and any(len(n) > 1 for n in numbers.values())
            and all(sorted(n) == list(range(len(n))) for n in numbers.values())
            and not any("Dimension1" in e for e in actool[1:] + wincode[1:] if not is_atlas(e)))


def compare_removed(actool, wincode, whole):
    """The thinning parameters of two thinned files without the number of removed renditions, and what is to be said about
    that number. It is allowed to differ when it is what each file lost: `whole` has each side's number of entries before."""
    said = [REMOVED.search(dump[0].get("ThinningParameters", "")) for dump in (actool, wincode)]
    if not all(said):
        return actool[0], wincode[0], []
    headers = [{**dump[0], "ThinningParameters": REMOVED.sub("", dump[0]["ThinningParameters"])} for dump in (actool, wincode)]
    counts = [0 if found[1] == "none" else int(found[1]) for found in said]
    if counts[0] == counts[1]:
        return *headers, []
    found = difference("header", "ThinningParameters, removed", *counts)
    if whole and counts == [before - (len(dump) - 1) for before, dump in zip(whole, (actool, wincode))]:
        found["allowed"] = REMOVED_ALLOWED
    return *headers, [found]


def renditions_of(data):
    """The renditions of an Assets.car, actool's or winCode's, in the file's order (docs/formats/assets-car.md, section 10): what is used
    here of each header, and where its payload starts. struct.error when the file ends inside of one."""
    at = data.find(b"ISTC")
    while at >= 0:
        flags, width, height, scale, pixels, _, _, layout = struct.unpack_from("<4I4s3I", data, at + 8)
        tlvs, _, _, length = struct.unpack_from("<4I", data, at + 168)
        body = at + 184 + tlvs
        yield {"file": bytes(data[at + 40:at + 168]).split(b"\0")[0], "scale": scale // 100, "size": (width, height), "flags": flags,
               "pixels": pixels, "layout": layout, "body": body}
        at = data.find(b"ISTC", body + length)


def payloads_for(entry, car):
    """Where the payload starts of each bitmap in actool's file `car` that `entry` of its dump can stand for: one with the same file's
    name, scale and size."""
    looked_for = (entry.get("RenditionName", "").encode()[:127], entry.get("Scale"), (entry.get("PixelWidth"), entry.get("PixelHeight")))
    return [r["body"] for r in renditions_of(car) if r["layout"] == BITMAP and (r["file"], r["scale"], r["size"]) == looked_for]


def has_hidden_flag(entry, car):
    """Whether the bitmap that `entry` of actool's dump stands for has no compression, and has the opaque flag in actool's file `car`.
    assetutil prints `Opaque` false for every bitmap without compression, so only the file can say (docs/formats/assets-car.md, section 10).
    When more than one bitmap fits the entry, all of them must be so: none is guessed."""
    try:
        heads = [struct.unpack_from("<4s2I", car, at) for at in payloads_for(entry, car)]
    except struct.error:
        return False
    return "Compression" not in entry and bool(heads) and all(
        magic == b"MLEC" and form & OPAQUE and compression == 0 for magic, form, compression in heads)


def compare_dumps(actool, wincode, whole=None, car=b""):
    """Rung 1: the differences between two `assetutil --info` dumps, as {entry, field, actool, wincode}. Every field counts
    but those of MAY_DIFFER, so one that no dump has shown before counts too. The order of the entries does not. What has no
    equal is paired with the entry most like it, so that a wrong field is reported as that field; an entry with nothing
    like it on the other side is reported whole, as the field "(entry)".

    An atlas is reported as the field "(atlas)", also when both files have the same one. One of actool's is allowed: it has
    the key "allowed", with the reason. So has the number of removed renditions of two thinned files (compare_removed), the
    attribute that numbers atlases, when nothing else in the header counts (only_numbers_atlases), and an opaque flag that assetutil
    does not show (has_hidden_flag), when `car`, the bytes of actool's file, has it."""
    def seen(entry):
        return {field: json.dumps(value, sort_keys=True) for field, value in entry.items() if field not in MAY_DIFFER}

    def fields(name, a, b):
        x, y = seen(a), seen(b)
        return [{"entry": name, "field": field, "actool": a.get(field), "wincode": b.get(field)}
                for field in sorted(x.keys() | y.keys()) if x.get(field) != y.get(field)]
    theirs, ours, removed = compare_removed(actool, wincode, whole)
    differences, left, right = fields("header", theirs, ours) + removed, [], [e for e in wincode[1:] if not is_atlas(e)]
    if [d["field"] for d in counting(differences)] == ["Key Format"] and only_numbers_atlases(actool, wincode):
        counting(differences)[0]["allowed"] = NUMBERS_ALLOWED
    differences += [{**difference(entry_name(e), "(atlas)", e, None), "allowed": ATLAS_ALLOWED} for e in actool[1:] if is_atlas(e)]
    differences += [difference(entry_name(e), "(atlas)", None, e) for e in wincode[1:] if is_atlas(e)]
    for entry in actool[1:]:
        if is_atlas(entry):
            continue
        equal = next((other for other in right if seen(other) == seen(entry)), None)
        if equal is None:
            left.append(entry)
        else:
            right.remove(equal)
    pairs = sorted(((len(fields("", a, b)), i, j) for i, a in enumerate(left) for j, b in enumerate(right)))
    paired_left, paired_right = set(), set()
    for count, i, j in pairs:
        if i not in paired_left and j not in paired_right and 2 * count <= len(seen(left[i])):
            paired_left.add(i)
            paired_right.add(j)
            found = fields(entry_name(left[i]), left[i], right[j])
            for d in found:
                if (d["field"], d["actool"], d["wincode"]) == ("Opaque", False, True) and has_hidden_flag(left[i], car):
                    d["allowed"] = OPAQUE_ALLOWED
            differences += found
    differences += [{"entry": entry_name(e), "field": "(entry)", "actool": e, "wincode": None}
                    for i, e in enumerate(left) if i not in paired_left]
    differences += [{"entry": entry_name(e), "field": "(entry)", "actool": None, "wincode": e}
                    for j, e in enumerate(right) if j not in paired_right]
    return differences


def entries_of(text):
    """The entries of a dump as `assetutil --info` prints it. 1 and 1.0 are one number: a value counts, not how it is written."""
    return json.loads(text, parse_float=lambda digits: int(float(digits)) if float(digits).is_integer() else float(digits))


KINDS = ("bvx2", "bvxn", "bvx-")         # the lzfse blocks that winCode writes
DAMAGED = {"cut in half": "cut.car", **{f"broken {kind}": f"broken-{kind}.car" for kind in KINDS}}     # what --validate-file has to refuse


def blocks_of(data, at, end):
    """The blocks of the lzfse stream from `at` to `end`: each as (kind, its start, the start of its content, its end). The headers
    are those of Apple's reference implementation (github.com/lzfse/lzfse, src/lzfse_internal.h)."""
    blocks = []
    while data[at:at + 4] != b"bvx$":
        start, kind = at, bytes(data[at:at + 4]).decode("latin-1")
        raw, packed = struct.unpack_from("<2I", data, at + 4)
        header, length = {"bvx-": (8, raw), "bvxn": (12, packed)}.get(kind, (0, 0))
        if kind == "bvx2":
            fields = struct.unpack_from("<3Q", data, at + 8)
            header, length = fields[2] & 0xFFFFFFFF, (fields[0] >> 20 & 0xFFFFF) + (fields[1] >> 40 & 0xFFFFF)
        if not header:
            raise ValueError(f"no lzfse block that winCode writes at byte {start}: {kind!r}")
        at += header + length
        blocks.append((kind, start, start + header, at))
    if at + 4 != end or not blocks:
        raise ValueError(f"the lzfse stream does not end at byte {end}")
    return blocks


def bitmaps_of(data):
    """The bitmaps of an Assets.car that winCode wrote, in the file's order, each with the blocks of its streams
    (docs/formats/assets-car.md, section 10). ValueError for one that is not as the spec says."""
    bitmaps = []
    try:
        for r in renditions_of(data):
            if r["layout"] == BITMAP:
                magic, form, compression, count = struct.unpack_from("<4s3I", data, r["body"])
                if (magic, compression) != (b"MLEC", 4):
                    raise ValueError(f"the bitmap {r['file'].decode('utf-8', 'replace')} is not in lzfse")
                body, streams = r["body"] + 16, []
                for _ in range(count if form & CHUNKS else 1):
                    size = struct.unpack_from("<I", data, body + 16)[0] if form & CHUNKS else count
                    body += 20 if form & CHUNKS else 0
                    streams.append(blocks_of(data, body, body + size))
                    body += size
                bitmaps.append({"file": r["file"], "scale": r["scale"], "in_set": r["flags"] == 16, "chunked": bool(form & CHUNKS), "streams": streams,
                                "form": f"{'grey' if r['pixels'] == b' 8AG' else 'colour'}, {'opaque' if form & OPAQUE else 'with transparency'}"})
    except struct.error as error:
        raise ValueError(f"the file ends too soon: {error}") from None
    return bitmaps


def call(command, limit):
    """(status, stdout, stderr). The status is the exit code, or words when there is none."""
    try:
        done = subprocess.run(command, capture_output=True, encoding="utf-8", errors="replace", timeout=limit)
        return done.returncode, done.stdout, done.stderr
    except subprocess.TimeoutExpired:
        return f"no answer in {limit} s", "", ""
    except OSError as error:
        return f"could not start: {error}", "", ""


def write_text(path, text):
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_bytes(text.encode("utf-8"))


def difference(entry, field, actool, wincode):
    return {"entry": entry, "field": field, "actool": actool, "wincode": wincode}


class Run:
    """One run over a prepared folder. Everything it learns is in self.results, and save() writes that after each catalog."""

    def __init__(self, prepared, out, actool, assetutil, recipe, limit, start):
        self.prepared, self.out, self.recipe, self.limit, self.start = Path(prepared), Path(out), recipe, limit, start
        self.actool, self.assetutil = actool, assetutil
        self.plan = json.loads((self.prepared / "catalogs.json").read_text(encoding="utf-8"))
        self.results = {"format": 1, "verdict": "not finished", "controls": [], "catalogs": [],
                        "validate_file": {"available": False, "relied_on": False, "error": "the controls did not run"}}

    def versions(self):
        """What ran this: the runner image and the tools. One that this machine lacks is said to be missing. Returns
        whether actool is the build that the recipe names."""
        def said(*command):
            status, text, error = self.start(list(command), self.limit)
            return " ".join((text + error).split()) if status == 0 else f"not found ({status})"
        text = self.start(self.actool + ["--version", "--output-format", "xml1"], self.limit)[1]
        found = re.search(r"<key>bundle-version</key>\s*<string>([^<]+)</string>", text)
        with tempfile.TemporaryDirectory(dir=self.out) as tmp:
            (Path(tmp) / "a").write_bytes(b"")
            ignores_case = (Path(tmp) / "A").exists()
        self.results["versions"] = {
            "runner image": " ".join(os.environ.get(name, "") for name in ("ImageOS", "ImageVersion")).strip()
            or "not a GitHub runner",
            "macOS": said("sw_vers"), "Xcode": said("xcodebuild", "-version"),
            "iphoneos SDK": said("xcrun", "--sdk", "iphoneos", "--show-sdk-version"),
            "actool": found.group(1) if found else "no answer", "assetutil": said(*self.assetutil, "--version"),
            "disk ignores case": ignores_case}
        return self.results["versions"]["actool"] == self.recipe["actool"]["bundle_version"]

    def dump(self, car, keep):
        """(the entries that `assetutil --info` prints for `car`, None), or (None, why there are none). Kept at `keep`."""
        status, text, error = self.start(self.assetutil + ["--info", str(car)], self.limit)
        write_text(keep, text)
        if status != 0:
            return None, f"assetutil: {status} {error.strip()[-200:]}".strip()
        return self.read_dump(text)

    def read_dump(self, text):
        try:
            entries = entries_of(text)
            return (entries, None) if isinstance(entries, list) and entries else (None, "assetutil printed no entry")
        except ValueError:
            return None, "assetutil printed no JSON"

    def compile(self, catalog):
        """Run actool on one catalog with the cloud job's recipe. Returns its folder, its status and what it printed."""
        folder = self.out / catalog["id"] / "actool"
        source = self.prepared / "catalogs" / catalog["folder"] / "Assets.xcassets"
        settings = ac.settings_for(source, folder / "compiled", folder, catalog["app_icon"] or "AppIcon", catalog["region"],
                                   catalog["minimum"], catalog["devices"])
        command = self.actool + ac.build_args(self.recipe, catalog["kind"], settings)
        status, text, error = self.start(command, self.limit)
        for name, content in (("command", shlex.join(command)), ("output", text + error), ("status", str(status))):
            write_text(folder / f"{name}.txt", content.rstrip("\n") + "\n")
        return folder, status, text + error

    def compare(self, catalog, theirs, status, ours):
        """What compare_dumps() says of actool's files (the folder `theirs`) and winCode's (`ours`) for one catalog, and any
        difference in the other files."""
        if status != 0:
            return [difference(catalog["id"], "(actool)", status, "compiled")]
        made = {side: {p.name for p in folder.iterdir() if p.name == "Assets.car" or p.suffix == ".png"}
                for side, folder in (("actool", theirs / "compiled"), ("wincode", ours))}
        found = [difference(name, "(file)", name in made["actool"], name in made["wincode"])
                 for name in sorted(made["actool"] ^ made["wincode"])]
        plists = [plistlib.loads((folder / "partial-Info.plist").read_bytes()) for folder in (theirs, ours)]
        found += [difference("partial-Info.plist", key, plists[0].get(key), plists[1].get(key))
                  for key in sorted(plists[0].keys() | plists[1].keys()) if plists[0].get(key) != plists[1].get(key)]
        if "Assets.car" in made["actool"] & made["wincode"]:
            found += self.compare_cars(self.out / catalog["id"], theirs / "compiled" / "Assets.car", ours / "Assets.car")
        return found

    def compare_cars(self, keep, theirs, ours):
        left, why_left = self.dump(theirs, keep / "actool" / "assetutil-info.json")
        right, why_right = self.dump(ours, keep / "wincode" / "assetutil-info.json")
        if left is None or right is None:
            return [difference("Assets.car", "(dump)", why_left or "read", why_right or "read")]
        return compare_dumps(left, right, car=theirs.read_bytes())

    def kept_dumps(self, folder, name="{}/assetutil-info.json"):
        """actool's and winCode's dump, as dump() kept them in `folder`."""
        return [entries_of((folder / name.format(side)).read_text(encoding="utf-8")) for side in ("actool", "wincode")]

    def stored_as(self, dumps):
        """How each side stores its bitmaps. It may differ, but a differing encoding is worth knowing."""
        return {side: sorted({f"{e['Encoding']} {e.get('Compression')}" for e in dump if "Encoding" in e})
                for side, dump in zip(("actool", "wincode"), dumps)}

    def thin(self, car, target, idiom, scale):
        """Thin `car` into `target` for one device class and read the result back, as dump() does."""
        target.parent.mkdir(parents=True, exist_ok=True)
        status, _, error = self.start(self.assetutil + ["-i", idiom, "-s", str(scale), "-o", str(target), str(car)], self.limit)
        if status != 0 or not target.is_file():
            return None, f"assetutil: {status} {error.strip()[-200:]}".strip()
        return self.dump(target, target.with_suffix(".json"))

    def compare_thinned(self, keep, theirs, ours, classes, whole=None):
        """What compare_dumps() says of both files, each thinned for each device class. `whole` is how many entries each file
        has before that. A thinned file stays only if a difference counts."""
        jobs = [(car, keep / name / f"{side}.car", idiom, scale) for name, idiom, scale, _ in classes
                for side, car in (("actool", theirs), ("wincode", ours))]
        with ThreadPoolExecutor(3) as pool:
            done = list(pool.map(lambda job: self.thin(*job), jobs))
        found = []
        for i, (name, *_) in enumerate(classes):
            (left, why_left), (right, why_right) = done[2 * i:2 * i + 2]
            if left is None or right is None:
                here = [difference("Assets.car", "(thinning)", why_left or "thinned", why_right or "thinned")]
            else:
                here = compare_dumps(left, right, whole)
            found += [{**d, "entry": f"thinned for {name}: {d['entry']}"} for d in here]
            if not counting(here):
                for car in (keep / name).glob("*.car"):
                    car.unlink()
        return found

    def validate(self, car):
        """The exit status of `assetutil --validate-file` on a copy of `car`: 0 is a good file, by its manual page."""
        with tempfile.TemporaryDirectory() as tmp:
            return self.start(self.assetutil + ["--validate-file", str(shutil.copy(car, Path(tmp) / "copy.car"))], self.limit)[0]

    def cars(self, catalog):
        return (self.out / catalog["id"] / "actool/compiled/Assets.car", self.prepared / "wincode" / catalog["id"] / "Assets.car")

    def one(self, catalog, record):
        folder, record["actool_status"], record["message"] = self.compile(catalog)
        theirs, ours = self.cars(catalog)
        record["wincode"] = json.loads((ours.parent / "result.json").read_text(encoding="utf-8"))
        got, answer = scope(record["wincode"])
        if got != catalog["expect"]:
            record["differences"].append(difference(catalog["id"], "(scope)", f"by the spec: {catalog['expect']}", answer))
        if got != "compiled":
            if theirs.is_file():
                self.dump(theirs, folder / "assetutil-info.json")
            return
        found = self.compare(catalog, folder, record["actool_status"], ours.parent)
        if theirs.is_file() and ours.is_file():
            classes, before = [c for c in CLASSES if c[3] in catalog["devices"]], None
            record["thinned"] = [c[0] for c in classes]
            if not any(d["field"] == "(dump)" for d in found):
                dumps = self.kept_dumps(self.out / catalog["id"])
                record["stored_as"], before = self.stored_as(dumps), [len(dump) - 1 for dump in dumps]
            # What the whole file already showed is not said again. A thinned file keeps the whole file's key format, also when
            # the atlases that it numbers are gone, so the whole file is what says whether that is allowed.
            whole = [(f"thinned for {c[0]}: {d['entry']}", d["field"], d["actool"], d["wincode"]) for c in classes for d in found]
            found += [d for d in self.compare_thinned(self.out / catalog["id"] / "thinned", theirs, ours, classes, before)
                      if (d["entry"], d["field"], d["actool"], d["wincode"]) not in whole]
        record["differences"] += counting(found)
        record["allowed"] = [d for d in found if "allowed" in d]

    def validate_one(self, catalog, record):
        """`--validate-file` on both files, once the controls have said what it is worth."""
        theirs, ours = self.cars(catalog)
        if self.results["validate_file"]["available"] and record.get("thinned"):
            got = record["validate_file"] = {"actool": self.validate(theirs), "wincode": self.validate(ours)}
            if self.results["validate_file"]["relied_on"] and got["actool"] == 0 != got["wincode"]:
                record["differences"].append(difference("Assets.car", "(validate-file)", 0, got["wincode"]))

    def run_controls(self, base):
        """Comparisons whose answer is known, on the base catalog: actool's file against itself must be equal, but for its
        atlases, which must be noticed where winCode's file should be. Every changed or damaged copy of winCode's file must be
        noticed, for the reason it was made. One that is not makes the run broken: its other comparisons then prove nothing.
        The base must be a catalog for which actool makes an atlas."""
        theirs, ours = self.cars(base)
        work = self.out / "controls"
        work.mkdir(parents=True, exist_ok=True)

        def control(id, what, check):
            try:
                noticed, found = check()
            except Exception as error:
                noticed, found = False, f"could not run: {type(error).__name__}: {error}"
            self.results["controls"].append({"id": id, "what": what, "noticed": noticed, "found": found})

        def equal(found):
            others = [d for d in counting(found) if d["field"] != "(atlas)"]
            return others == [], others

        def noticed(found, *fields):
            # A dump that failed counts only when actool's own file was read: otherwise assetutil is what failed.
            hits = [d for d in counting(found) if d["field"] in fields and (d["field"] != "(dump)" or d["actool"] == "read")]
            return bool(hits), hits[:1] or found

        def copy(name, change):
            (work / f"{name}.car").write_bytes(change(ours.read_bytes()))
            return work / f"{name}.car"

        def each_image(change, field):
            """Whether the change of one image in winCode's dump is noticed as that, for each image in turn."""
            left, right = self.kept_dumps(self.out / base["id"])
            images = [i for i, entry in enumerate(right) if "PixelWidth" in entry]
            missed = [entry_name(right[i]) for i in images if (entry_name(right[i]), field) not in [
                (d["entry"], d["field"]) for d in counting(compare_dumps(left, right[:i] + change(right[i]) + right[i + 1:]))]]
            return bool(images) and not missed, missed or f"noticed for each of {len(images)} images"

        def wrong_count():
            whole, found = [len(dump) - 1 for dump in self.kept_dumps(self.out / base["id"])], []
            for name in (c[0] for c in CLASSES if c[3] in base["devices"]):
                left, right = self.kept_dumps(self.out / base["id"] / "thinned" / name, "{}.json")
                wrong = f"<removed {max(whole) + 1}>"          # more than either file ever had
                right[0]["ThinningParameters"] = REMOVED.sub(wrong, right[0]["ThinningParameters"])
                found.append(noticed(compare_dumps(left, right, whole), "ThinningParameters, removed"))
            return all(hit for hit, _ in found), [d for _, ds in found for d in ds]

        def numbering():
            """The attribute that numbers atlases, in a copy of actool's dump where it does that, which is allowed, and in
            copies where it does something else, each of which must be noticed."""
            left, right = self.kept_dumps(self.out / base["id"])
            header = {**left[0], "Key Format": [n for n in left[0]["Key Format"] if n != NUMBER] + [NUMBER]}
            plain = [{field: value for field, value in e.items() if field != "Dimension1"} for e in left[1:]]
            atlas, others = next(filter(is_atlas, plain)), [e for e in plain if not is_atlas(e)]
            second = {**atlas, "Dimension1": 1}

            def counts(*dump):
                return "Key Format" in [d["field"] for d in counting(compare_dumps(list(dump), right))]
            missed = [what for what, noticed in {
                "two atlases, numbered: must be allowed": not counts(header, *others, atlas, second),
                "one atlas": counts(header, *others, atlas), "two of one number": counts(header, *others, atlas, atlas),
                "an image that uses it too": counts(header, {**others[0], "Dimension1": 1}, *others[1:], atlas, second),
                "another header field that differs": counts({**header, "Platform": "another"}, *others, atlas, second)}.items() if not noticed]
            return not missed, missed or "noticed in each of 4 copies, and allowed in the one where it numbers two atlases"

        def hidden_flag():
            """An image that is opaque in both files, in copies where actool's dump and file have it without compression. Where the file keeps
            the flag, the difference is allowed. In each of the others it must be noticed."""
            left, right = self.kept_dumps(self.out / base["id"])
            data = theirs.read_bytes()
            i = next(i for i, e in enumerate(left) if e.get("Opaque") is True and not is_atlas(e) and payloads_for(e, data))
            bare = {**{field: value for field, value in left[i].items() if field != "Compression"}, "Opaque": False}

            def counts(entry, flags, compression):
                car = bytearray(data)
                for at in payloads_for(entry, data):
                    struct.pack_into("<2I", car, at + 4, flags, compression)
                return "Opaque" in [d["field"] for d in counting(compare_dumps(left[:i] + [entry] + left[i + 1:], right, car=bytes(car)))]
            missed = [what for what, noticed in {
                "the flag in the file: must be allowed": not counts(bare, OPAQUE, 0),
                "no flag in the file, as for an icon with transparency": counts(bare, 0, 0),
                "a compression in the file": counts(bare, OPAQUE, 4),
                "a compression in the dump": counts({**bare, "Compression": "lzfse"}, OPAQUE, 0)}.items() if not noticed]
            return not missed, missed or "noticed in each of 3 copies, and allowed in the one whose file has the flag"

        def one_letter(data):
            name = json.loads((self.out / base["id"] / "actool/assetutil-info.json").read_text(encoding="utf-8"))[1]["Name"]
            changed = name[:-1] + ("Y" if name.endswith("X") else "X")
            return data.replace(name.encode(), changed.encode())

        def broken_blocks():
            """A copy of winCode's file for each kind of block, with the magic of the first one broken. A kind that no image of the file
            has is a failure of the control: then nothing was broken."""
            blocks = [block for bitmap in bitmaps_of(ours.read_bytes()) for stream in bitmap["streams"] for block in stream]
            first = {kind: start for kind, start, *_ in reversed(blocks)}
            for kind in KINDS:
                if kind in first:
                    copy(f"broken-{kind}", lambda data: data[:first[kind] + 3] + b"X" + data[first[kind] + 4:])
            missing = [f"no {kind} block" for kind in KINDS if kind not in first]
            return not missing, missing or "one of each"
        control("same file", "actool's file against itself must be equal, but for its atlases",
                lambda: equal(self.compare_cars(work / "same-file", theirs, theirs)))
        control("an atlas in winCode's file", "actool's file, which has one, in place of winCode's",
                lambda: noticed(compare_dumps(*self.kept_dumps(work / "same-file")), "(atlas)"))
        control("an image missing", "each image in turn left out of winCode's dump, those of actool's atlases too",
                lambda: each_image(lambda entry: [], "(entry)"))
        control("an image that differs", "each image in turn one pixel wider in winCode's dump",
                lambda: each_image(lambda entry: [{**entry, "PixelWidth": entry["PixelWidth"] + 1}], "PixelWidth"))
        control("a wrong count of removed renditions", "more than the file ever had, in winCode's thinned dumps",
                wrong_count)
        control("an attribute that numbers no atlases", "actool's key format with the atlases' number, which does something else",
                numbering)
        control("an opaque flag that is not hidden", "an opaque image that actool's dump calls not opaque, where its file does not explain it", hidden_flag)
        for changed in self.plan["controls"]["changed"]:
            car = self.prepared / "wincode" / changed["id"] / "Assets.car"
            control(changed["id"], changed["what"],
                    lambda: noticed(self.compare_cars(work / changed["id"], theirs, car), changed["field"]))
        control("cut in half", "the first half of winCode's file", lambda: noticed(
            self.compare_cars(work / "cut", theirs, copy("cut", lambda data: data[:len(data) // 2])), "(dump)", "(entry)"))
        control("one letter changed", "one letter of a name, everywhere in winCode's file", lambda: noticed(
            self.compare_cars(work / "letter", theirs, copy("letter", one_letter)), "Name"))
        control("a block of each kind to break", "winCode's file must have them, for --validate-file to be asked about", broken_blocks)
        for name, idiom, scale, device in CLASSES:
            if device not in base["devices"]:
                continue
            control(f"same file, thinned for {name}", "actool's file, thinned twice, must be equal, but for its atlases", lambda: equal(
                self.compare_thinned(work / "thinned", theirs, theirs, [(name, idiom, scale, device)])))

            def not_thinned():
                left, why = self.thin(theirs, work / "not-thinned" / name / "actool.car", idiom, scale)
                right, why_right = self.dump(ours, work / "not-thinned" / name / "wincode.json")
                assert left and right, why or why_right
                return noticed(compare_dumps(left, right), "(entry)")
            control(f"not thinned for {name}", "winCode's whole file in place of its thinned one", not_thinned)

        def worth():
            damaged = {name: self.validate(work / file) for name, file in DAMAGED.items()}
            good = self.validate(theirs)
            return {"available": good == 0, "on_actools_file": good, "damaged": damaged,
                    "one letter changed": self.validate(work / "letter.car"),
                    "relied_on": good == 0 and all(isinstance(s, int) and s != 0 for s in damaged.values())}
        try:
            self.results["validate_file"] = worth()
        except Exception as error:
            self.results["validate_file"] = {"available": False, "relied_on": False, "error": f"{type(error).__name__}: {error}"}

    def same_as_base(self, record):
        """Whether actool made byte-identical files of a catalog and of the one it is compared with (None: not both have
        an Assets.car)."""
        files = [{p.name: p.read_bytes() for p in [*(self.out / id / "actool/compiled").glob("*"),
                                                    self.out / id / "actool/partial-Info.plist"] if p.is_file()}
                 for id in (record["id"], record["base"])]
        return files[0] == files[1] if all("Assets.car" in f for f in files) else None

    def go(self):
        if not self.versions():
            print(f"actool is build {self.results['versions']['actool']}, the recipe's is "
                  f"{self.recipe['actool']['bundle_version']}: nothing compiled", file=sys.stderr)
            self.save()
            return 3
        base = self.plan["controls"]["base"]
        for catalog in sorted(self.plan["catalogs"], key=lambda c: c["id"] != base):   # the base first: the controls need it
            record = {**catalog, "differences": []}
            self.results["catalogs"].append(record)
            try:
                self.one(catalog, record)
                if catalog["id"] == base:
                    self.run_controls(catalog)
                self.validate_one(catalog, record)
            except Exception as error:  # one catalog that cannot be judged never stops the others
                record["differences"].append(difference(catalog["id"], "(stopped)", None, f"{type(error).__name__}: {error}"))
            self.save()
        for record in self.results["catalogs"]:
            if record.get("base"):
                record["same_as_base"] = self.same_as_base(record)
        controls = self.results["controls"]
        if not controls or not all(c["noticed"] for c in controls):
            self.results["verdict"] = "broken"
        else:
            self.results["verdict"] = "different" if any(c["differences"] for c in self.results["catalogs"]) else "passed"
        self.save()
        return EXIT[self.results["verdict"]]

    def save(self):
        write_text(self.out / "results.json", json.dumps(self.results, indent=1, sort_keys=True) + "\n")
        write_text(self.out / "report.txt", report(self.results))


class Again(Run):
    """The same judgement of what a run saved: what Run asks of Apple's tools is read from the kept answers instead. It works
    in a copy of the saved folder, which is left as it is."""

    def __init__(self, prepared, saved, out):
        super().__init__(prepared, out, None, None, None, None, None)
        shutil.copytree(saved, out)
        self.saved = json.loads((self.out / "results.json").read_text(encoding="utf-8"))
        self.results["judged_again"] = True
        self.statuses, said, controls = {}, self.saved["validate_file"], self.out / "controls"
        for record in self.saved["catalogs"]:
            if "validate_file" in record:
                self.statuses.update(zip(self.cars(record), (record["validate_file"][side] for side in ("actool", "wincode"))))
        if "damaged" in said:
            self.statuses.update({self.cars({"id": self.plan["controls"]["base"]})[0]: said["on_actools_file"],
                                  **{controls / file: said["damaged"].get(name) for name, file in DAMAGED.items()},
                                  controls / "letter.car": said["one letter changed"]})

    def versions(self):
        self.results["versions"] = self.saved["versions"]
        return True

    def compile(self, catalog):
        record = next(r for r in self.saved["catalogs"] if r["id"] == catalog["id"])
        folder = self.out / catalog["id"] / "actool"
        (folder / "compiled").mkdir(parents=True, exist_ok=True)        # an artifact leaves an empty folder out
        return folder, record["actool_status"], record["message"]

    def dump(self, car, keep):
        return self.read_dump(Path(keep).read_text(encoding="utf-8")) if Path(keep).is_file() else (None, "the run kept no dump")

    def thin(self, car, target, idiom, scale):
        return self.dump(target, target.with_suffix(".json"))

    def validate(self, car):
        return self.statuses[car]


def scope(result):
    """winCode's answer to one catalog (the driver's result.json), as the spec's word for it and as the report's text."""
    outcome = result["outcome"]
    if outcome == "compiled":
        return outcome, outcome
    word = outcome + ("+mistake" if result.get("probable_mistakes") else "")
    return word, f"{outcome}: {result.get('reason') or result.get('problem') or result.get('error')}"


EXIT = {"passed": 0, "different": 1, "broken": 4}


def short(value):
    text = value if isinstance(value, str) else json.dumps(value, sort_keys=True)
    return text if len(text) <= 300 else text[:300] + "... (all of it is in results.json)"


VERDICTS = {
    "passed": "PASSED: Apple's assetutil sees the same assets in winCode's files as in actool's, thinned or not (what is allowed is listed)",
    "different": "DIFFERENT: at least one of winCode's files is not what actool's is (the differences are below)",
    "broken": "BROKEN: a control was not noticed, so the comparisons of this run prove nothing",
    "not finished": "NOT FINISHED: the run was stopped before its last catalog, so nothing is proven",
}


def report(results):
    lines = [f"Verdict: {VERDICTS[results['verdict']]}"]
    lines += ["Judged again from what a run had saved: none of Apple's tools ran for this report."] if "judged_again" in results else []
    lines += ["", "Controls (each must be noticed):"]
    lines += [f"  {'noticed      ' if c['noticed'] else 'NOT NOTICED  '}{c['id']}: {c['what']}"
              + ("" if c["noticed"] else f" | found: {short(c['found'])}") for c in results["controls"]] or ["  none ran"]
    lines += ["", "assetutil --validate-file:", f"  {validate_line(results['validate_file'])}"]
    lines += ["", "Differences (catalog | entry | field | actool's value | winCode's value):"]
    lines += [f"  {c['id']} | {d['entry']} | {d['field']} | actool {short(d['actool'])} | winCode {short(d['wincode'])}"
              for c in results["catalogs"] for d in c["differences"]] or ["  none"]
    allowed = [(c["id"], d) for c in results["catalogs"] for d in c.get("allowed", [])]
    lines += ["", "Differences that are allowed, because actool packs images into atlases, or stores a bitmap without compression, whose opaque flag",
              "assetutil does not show (the same columns, without an atlas's fields):"]
    lines += [f"  {id} | {d['entry']} | {d['field']} | actool {'has it' if d['field'] == '(atlas)' else short(d['actool'])} | "
              f"winCode {'has none' if d['field'] == '(atlas)' else short(d['wincode'])}" for id, d in allowed] or ["  none"]
    lines += ["", "Bitmaps whose encoding differs, which is allowed (catalog | actool's | winCode's):"]
    lines += [f"  {c['id']} | actool {', '.join(c['stored_as']['actool'])} | winCode {', '.join(c['stored_as']['wincode'])}"
              for c in results["catalogs"] if "stored_as" in c and len({tuple(sorted({s.split()[0] for s in side}))
                                                                       for side in c["stored_as"].values()}) > 1] or ["  none"]
    lines += ["", "Catalogs (number in the spec's section 15, name, actool's exit code, whether actool's files are those of the",
              "catalog it is compared with, winCode's answer, differences, actool's first message):"]
    for c in results["catalogs"]:
        same = {True: "yes", False: "no"}.get(c.get("same_as_base"), "-")
        message = re.search(r"(?:error|warning|notice): .*", c.get("message", ""))
        lines.append(f"  {c.get('number') or '-':>3} {c['id']:<28} {c.get('actool_status', '?')!s:<5} {same:<4}"
                     f"{scope(c['wincode'])[0] if 'wincode' in c else '?':<22} {len(c['differences']):<3} "
                     f"{short(message.group(0)) if message else ''}".rstrip())
    lines += ["", "Versions:"] + [f"  {name}: {value}" for name, value in results.get("versions", {}).items()]
    return "\n".join(lines) + "\n"


def validate_line(v):
    if "error" in v:
        return f"not tried ({v['error']})"
    if not v["available"]:
        return f"this assetutil has no --validate-file that accepts actool's own file (its status: {v['on_actools_file']}): not used"
    letter = f"The copy with one letter changed, which is a whole file with a wrong name: status {v['one letter changed']}."
    if v["relied_on"]:
        return f"it refused every damaged file ({v['damaged']}), so a file of winCode's that it refuses counts as a difference. {letter}"
    accepted = ", ".join(name for name, status in v["damaged"].items() if status == 0) or "none, but it gave no clear answer"
    return f"it accepted a damaged file: {accepted}. So it is NOT relied on, and its answers are only listed. {letter}"


def files_of(prepared):
    return {p.relative_to(prepared).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted(Path(prepared).rglob("*")) if p.is_file() and p != Path(prepared) / "sealed.json"}


def seal(prepared):
    """List every file of the folder with its SHA-256, so that run() knows it has exactly what was prepared: every name,
    letter for letter, and every byte, after an archive and another machine's disk."""
    write_text(Path(prepared) / "sealed.json", json.dumps(files_of(prepared), indent=1) + "\n")


def as_sealed(prepared):
    sealed, there = json.loads((Path(prepared) / "sealed.json").read_text(encoding="utf-8")), files_of(prepared)
    wrong = sorted(name for name in sealed.keys() | there.keys() if sealed.get(name) != there.get(name))
    if wrong:
        print(f"the prepared folder is not as it was sealed ({len(wrong)} files, such as {wrong[0]}): nothing compared",
              file=sys.stderr)
    return not wrong


def judge(prepared, saved, out):
    """Judge what run() saved in the folder `saved` by the rules as they are now, into the new folder `out`. Returns the exit
    status."""
    return Again(prepared, saved, out).go() if as_sealed(prepared) else 3


def run(prepared, out, actool, assetutil, recipe_path=ac.DEFAULT_RECIPE, limit=60, start=call):
    """Compare every catalog of the folder `prepared`. `actool` and `assetutil` are command lists, and `start` runs one
    (call(), or the tests' in-process stand-in). Returns the exit status."""
    if not as_sealed(prepared):
        return 3
    Path(out).mkdir(parents=True, exist_ok=True)
    return Run(prepared, out, actool, assetutil, ac.load_recipe(recipe_path), limit, start).go()


# ---------------------------------------------------------------------------------------------------------------
# Self-test. Seam 1 is compare_dumps(), seam 2 is run() with stand-ins for Apple's tools, seam 3 is bitmaps_of(). No Apple tool is needed.

FAILURES = []


def expect(name, condition, detail=""):
    print(("ok   " if condition else "FAIL ") + name + ("" if condition or not detail else f"\n     {detail}"))
    if not condition:
        FAILURES.append(name)


# Entries as assetutil printed them for generated catalogs (the fields and spellings of Xcode 26.6; made-up values).
HEADER = {"Appearances": {"UIAppearanceAny": 0}, "AssetStorageVersion": "Xcode 26.6", "Authoring Tool": "apple",
          "CoreUIVersion": 975, "Key Format": ["kCRThemeScaleName"], "MainVersion": "CoreUI-975", "Platform": "ios",
          "PlatformVersion": "15.0", "SchemaVersion": 2, "StorageVersion": 17, "Timestamp": 1}
COLOUR = {"AssetType": "Color", "Color components": [0.2, 0.4, 0.6, 1], "Colorspace": "srgb", "Idiom": "universal",
          "Name": "Tint", "NameIdentifier": 5976, "Scale": 1, "SHA1Digest": "AA", "SizeOnDisk": 260}
IMAGE = {"AssetType": "Image", "BitsPerComponent": 8, "ColorModel": "RGB", "Colorspace": "srgb", "Compression": "deepmap2",
         "Encoding": "ARGB", "Idiom": "universal", "Name": "Photo", "NameIdentifier": 36218, "Opaque": True,
         "PixelHeight": 48, "PixelWidth": 48, "RenditionName": "photo.png", "Scale": 1, "SHA1Digest": "BB",
         "SizeOnDisk": 947, "Template Mode": "automatic"}
IMAGE_2X = {**IMAGE, "PixelHeight": 96, "PixelWidth": 96, "RenditionName": "photo@2x.png", "Scale": 2}
ATLAS = {**{field: value for field, value in IMAGE.items() if field not in ("NameIdentifier", "Template Mode")},
         "AssetType": "PackedImage", "Name": "ZZZZPackedAsset-1.0.1-gamut0", "RenditionName": "ZZZZPackedAsset-1.0.1-gamut0"}
ATLASES = [{**ATLAS, "Name": f"ZZZZPackedAsset-{scale}.0.1-gamut0", "Scale": scale} for scale in (1, 2, 3)]


def test_only_the_named_fields_may_differ():
    ours = [{**HEADER, "AssetStorageVersion": "winCode", "Authoring Tool": "winCode", "MainVersion": "winCode", "Timestamp": 2},
            {**IMAGE_2X, "Compression": "lzfse", "NameIdentifier": 2, "SHA1Digest": "CC", "SizeOnDisk": 9000},
            {**COLOUR, "NameIdentifier": 1}, {**IMAGE, "Encoding": "other"}]
    expect("the ADR's may-differ fields, the Timestamp and the entries' order do not count",
           compare_dumps([HEADER, COLOUR, IMAGE, IMAGE_2X], ours) == [])


def test_every_other_field_counts_and_is_reported_with_both_values():
    theirs = [HEADER, COLOUR, IMAGE, IMAGE_2X]
    wrong = {"Name": "Phot0", "AssetType": "Icon Image", "Idiom": "phone", "Scale": 3, "PixelWidth": 47, "PixelHeight": 47,
             "Opaque": False, "Template Mode": "template", "Colorspace": "gray gamma 22", "RenditionName": "x.png",
             "A field never seen before": 1}
    for field, value in wrong.items():
        got = compare_dumps(theirs, [HEADER, COLOUR, {**IMAGE, field: value}, IMAGE_2X])
        expect(f"a wrong {field} is one difference, with the entry, the field and both values",
               got == [{"entry": "Image Photo, universal, 1x", "field": field, "actool": IMAGE.get(field), "wincode": value}],
               got)
    got = compare_dumps(theirs, [HEADER, {**COLOUR, "Color components": [0.204, 0.4, 0.6, 1]}, IMAGE, IMAGE_2X])
    expect("a wrong colour is one difference, with both colours",
           got == [{"entry": "Color Tint, universal, 1x", "field": "Color components", "actool": [0.2, 0.4, 0.6, 1],
                    "wincode": [0.204, 0.4, 0.6, 1]}], got)
    got = compare_dumps(theirs, [{**HEADER, "PlatformVersion": "16.0"}, COLOUR, IMAGE, IMAGE_2X])
    expect("a header field counts too", got == [{"entry": "header", "field": "PlatformVersion", "actool": "15.0",
                                                 "wincode": "16.0"}], got)


def test_a_missing_or_an_extra_entry_is_named():
    got = compare_dumps([HEADER, IMAGE, IMAGE_2X], [HEADER, IMAGE])
    expect("a missing entry", [(d["entry"], d["field"], d["wincode"]) for d in got]
           == [("Image Photo, universal, 2x", "(entry)", None)] and got[0]["actool"]["PixelWidth"] == 96, got)
    got = compare_dumps([HEADER, IMAGE], [HEADER, IMAGE, IMAGE])
    expect("an entry that is there twice", [(d["entry"], d["field"], d["actool"]) for d in got]
           == [("Image Photo, universal, 1x", "(entry)", None)], got)


def test_an_atlas_that_only_actool_has_is_allowed_and_listed():
    got = compare_dumps([HEADER, IMAGE, ATLAS], [HEADER, IMAGE])
    expect("an atlas that only actool has is listed as allowed, with the reason", [(d["entry"], d["field"], d["actool"],
           d["wincode"], bool(d.get("allowed"))) for d in got] == [(f"PackedImage {ATLAS['Name']}, universal, 1x", "(atlas)",
           ATLAS, None, True)], got)
    for name, theirs in (("that only winCode has", [HEADER, IMAGE]), ("that actool has too", [HEADER, IMAGE, ATLAS])):
        got = counting(compare_dumps(theirs, [HEADER, IMAGE, ATLAS]))
        expect(f"an atlas in winCode's file {name} is a difference", [(d["field"], d["actool"], d["wincode"]) for d in got]
               == [("(atlas)", None, ATLAS)], got)
    got = counting(compare_dumps([HEADER, IMAGE, IMAGE_2X, ATLAS], [HEADER, IMAGE]))
    expect("a missing image is a difference beside an atlas", [(d["entry"], d["field"]) for d in got]
           == [("Image Photo, universal, 2x", "(entry)")], got)
    got = counting(compare_dumps([HEADER, IMAGE, ATLAS], [HEADER, {**IMAGE, "Opaque": False}]))
    expect("an image that differs is a difference beside an atlas", [(d["entry"], d["field"], d["actool"], d["wincode"])
           for d in got] == [("Image Photo, universal, 1x", "Opaque", True, False)], got)


def test_the_count_of_removed_renditions_is_allowed_only_when_it_is_true_of_each_file():
    def thinned(removed, scale=2):
        return {**HEADER, "ThinningParameters": f"carutil 975.2, thinned <idiom 1> <scale {scale}> <removed {removed}>"}
    got = compare_dumps([thinned(2), IMAGE], [thinned("none"), IMAGE], whole=(3, 1))
    expect("counts that differ and are true are listed as allowed", [(d["entry"], d["field"], d["actool"], d["wincode"],
           bool(d.get("allowed"))) for d in got] == [("header", "ThinningParameters, removed", 2, 0, True)], got)
    for name, wrong in (("a count that is false of winCode's file", compare_dumps([thinned(2), IMAGE], [thinned(1), IMAGE], (3, 1))),
                        ("a count that is false of actool's", compare_dumps([thinned(3), IMAGE], [thinned("none"), IMAGE], (3, 1))),
                        ("counts with nothing to check them by", compare_dumps([thinned(2), IMAGE], [thinned("none"), IMAGE]))):
        expect(f"{name} is a difference", [d["field"] for d in counting(wrong)] == ["ThinningParameters, removed"], wrong)
    got = counting(compare_dumps([thinned(2), IMAGE], [thinned("none", scale=3), IMAGE], (3, 1)))
    expect("another thinning parameter is a difference", [d["field"] for d in got] == ["ThinningParameters"], got)


def test_the_attribute_that_numbers_atlases_is_allowed_only_for_that():
    theirs = {**HEADER, "Key Format": ["kCRThemeScaleName", "kCRThemeDimension1Name"]}
    second, pad = {**ATLAS, "Dimension1": 1}, {**ATLAS, "Idiom": "pad"}
    got = [d for d in compare_dumps([theirs, IMAGE, ATLAS, second], [HEADER, IMAGE]) if d["field"] != "(atlas)"]
    expect("two atlases of one scale and idiom, numbered 0 and 1: listed as allowed, with both lists", [(d["entry"], d["field"],
           d["actool"], d["wincode"], bool(d.get("allowed"))) for d in got] == [("header", "Key Format", theirs["Key Format"],
           HEADER["Key Format"], True)], got)
    got = counting(compare_dumps([theirs, IMAGE, pad, {**second, "Name": "another"}, ATLAS], [HEADER, IMAGE]))
    expect("each scale and idiom counts for itself, and the name does not matter", got == [], got)
    ours, more = [HEADER, IMAGE], ["kCRThemeScaleName", "kCRThemeSubtypeName", "kCRThemeDimension1Name"]
    for name, left, right, want in [
            ("no atlas", [theirs, IMAGE], ours, []), ("one atlas alone", [theirs, IMAGE, ATLAS], ours, []),
            ("one atlas for each scale", [theirs, IMAGE, *ATLASES], ours, []),
            ("two atlases of one number", [theirs, IMAGE, ATLAS, ATLAS], ours, []),
            ("a number left out", [theirs, IMAGE, ATLAS, {**ATLAS, "Dimension1": 2}], ours, []),
            ("an image that uses it as well", [theirs, {**IMAGE, "Dimension1": 1}, ATLAS, second], ours, ["Dimension1"]),
            ("such an image in both files", [theirs, {**IMAGE, "Dimension1": 1}, ATLAS, second], [HEADER, {**IMAGE, "Dimension1": 1}], []),
            ("another attribute that only actool's file has", [{**theirs, "Key Format": more}, IMAGE, ATLAS, second], ours, []),
            ("another header field that differs", [{**theirs, "PlatformVersion": "16.0"}, IMAGE, ATLAS, second], ours, ["PlatformVersion"]),
            ("the attribute in winCode's file alone", [HEADER, IMAGE, ATLAS, second], [theirs, IMAGE], [])]:
        got = counting(compare_dumps(left, right))
        expect(f"{name}: a difference", sorted(d["field"] for d in got) == sorted(["Key Format"] + want), got)


# Three lzfse streams of made-up bytes, one of each kind, as Apple's reference implementation (github.com/lzfse/lzfse) encodes them.
# Without the last 4 bytes, the end of the stream, each is one block.
STREAMS = {kind: base64.b64decode(text) for kind, text in {
    "bvx2": "YnZ4MgAQAACAANACAFkAUI/kkssuhwAglgAAACrMkADPwMVeqigAAgKHhwfTNYkgeHHUHr8AL8AjcD8nAAAAfR6AAgAAAAAAAADAI/J4PCSPx+PxgDwWAAAAAA"
            "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAZunPjpBnhLfLhypyfp0O+GJPxsWuwnd22YFZxa"
            "74ZLGO5Df5ogP+WroJAAAAAAAAAAAAoL0FWB3//3v9PXzTr3/ZyuKqVMv6+Xzier1+lwhEmx/qHpVhSX20yyk2H0oSDvnYTHSfemmZ2s9JShtlyV3ZEFU5Ua"
            "PISRyD922qW73AT7QShNH/IS77EswEMNSwS+JOaRGH6Bm0qpWmzSMr+YWzD1vBZumzJTFy7BKk+noHYnZ4JA==",
    "bvxn": "YnZ4bngAAAA6AAAA4BgAAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyAhIiMkJSYnOCjwM+MlJicGAAAAAAAAAGJ2eCQ=",
    "bvx-": "YnZ4LRAAAAAAAQIDBAUGBwgJCgsMDQ4PYnZ4JA=="}.items()}
STREAMS["long bvx-"] = b"bvx-" + struct.pack("<I", 64) + bytes(range(64)) + b"bvx$"


def stored(file, scale, form, compression, count, body, pixels=b"BGRA", flags=16, layout=12, size=(2, 2)):
    """One bitmap as an Assets.car holds it (docs/formats/assets-car.md, section 10)."""
    payload = b"MLEC" + struct.pack("<3I", form, compression, count) + body
    return b"ISTC" + struct.pack("<5I4s3I", 1, flags, *size, 100 * scale, pixels, 1, 0, layout) + file.encode()[:127].ljust(
        128, b"\0") + struct.pack("<4I", 12, 1, 0, len(payload)) + struct.pack("<3I", 1006, 4, 1) + payload


def uncompressed(file="icon-29.png", opaque=True, scale=1, size=(29, 29), compression=0):
    """A grey bitmap without compression, as actool writes a lone small icon: rows of 64 bytes, and `opaque` is the flag alone."""
    body = (b"\x80\xff" * size[0]).ljust(64, b"\0") * size[1]
    return stored(file, scale, 2 * opaque, compression, len(body), body, pixels=b" 8AG", flags=0, size=size)


def rendition(file, scale, *chunks, opaque=True, **header):
    """One bitmap as winCode's files hold it. Each chunk is the kinds of its stream's blocks; one alone stands without the wrapper
    of a chunk."""
    streams = [b"".join(STREAMS[kind][:-4] for kind in chunk) + b"bvx$" for chunk in chunks]
    body = streams[0] if len(streams) == 1 else b"".join(b"KCBC" + struct.pack("<4I", 0, 0, 1, len(s)) + s for s in streams)
    return stored(file, scale, (len(streams) > 1) + 2 * opaque, 4, len(streams) if len(streams) > 1 else len(body), body, **header)


# A lone grey icon of 29 x 29 pixels, all of them solid, as assetutil prints it from actool's file, where it has no compression, and from winCode's.
PLAIN = {**{field: value for field, value in IMAGE.items() if field != "Compression"}, "AssetType": "Icon Image", "Encoding": "Gray", "Icon Index": 2,
         "Idiom": "phone", "Name": "AppIcon", "Opaque": False, "PixelHeight": 29, "PixelWidth": 29, "RenditionName": "icon-29.png"}
PACKED = {**PLAIN, "Compression": "lzfse", "Opaque": True}


def test_an_opaque_flag_that_assetutil_does_not_show_is_allowed_only_when_actools_file_has_it():
    got = compare_dumps([HEADER, PLAIN], [HEADER, PACKED], car=uncompressed())
    expect("actool's bitmap has no compression and its file holds the flag: listed as allowed, with both values", [
        (d["entry"], d["field"], d["actool"], d["wincode"], bool(d.get("allowed"))) for d in got] == [
        ("Icon Image AppIcon, phone, 1x, Icon Index 2", "Opaque", False, True, True)], got)
    got = counting(compare_dumps([HEADER, PLAIN, {**PLAIN, "Idiom": "pad"}], [HEADER, PACKED, {**PACKED, "Idiom": "pad"}], car=uncompressed() * 2))
    expect("the phone's and the pad's, each with a bitmap of its own", got == [], got)
    long = {"RenditionName": "n" * 130 + ".png"}
    got = counting(compare_dumps([HEADER, {**PLAIN, **long}], [HEADER, {**PACKED, **long}], car=uncompressed(long["RenditionName"])))
    expect("a name that is longer than the file's header holds", got == [], got)
    for name, theirs, ours, car in [
            ("winCode's flag is wrong: the icon has transparency, and actool's file has no flag", PLAIN, PACKED, uncompressed(opaque=False)),
            ("the same, for one of the two bitmaps that it can be", PLAIN, PACKED, uncompressed() + uncompressed(opaque=False)),
            ("actool's bitmap has a compression, by the dump", {**PLAIN, "Compression": "lzfse"}, PACKED, uncompressed()),
            ("actool's bitmap has a compression, by the file", PLAIN, PACKED, uncompressed(compression=4)),
            ("the flag is that of another file's bitmap", PLAIN, PACKED, uncompressed("another.png")),
            ("the flag is that of another scale's", PLAIN, PACKED, uncompressed(scale=2)),
            ("the flag is that of another size's", PLAIN, PACKED, uncompressed(size=(29, 28))),
            ("actool's file has no bitmap", PLAIN, PACKED, b"BOMStore"),
            ("actool's file ends inside the bitmap's header", PLAIN, PACKED, uncompressed()[:100]),
            ("winCode's bitmap lacks the flag, not actool's", {**PLAIN, "Opaque": True}, {**PACKED, "Opaque": False}, uncompressed())]:
        got = counting(compare_dumps([HEADER, theirs], [HEADER, ours], car=car))
        expect(f"{name}: a difference", [d["field"] for d in got] == ["Opaque"], got)
    got = counting(compare_dumps([HEADER, PLAIN], [HEADER, PACKED]))
    expect("without actool's file nothing is allowed", [d["field"] for d in got] == ["Opaque"], got)
    got = counting(compare_dumps([HEADER, PLAIN], [HEADER, {**PACKED, "PixelWidth": 28, "Template Mode": "template"}], car=uncompressed()))
    expect("another field that differs still counts beside it", [d["field"] for d in got] == ["PixelWidth", "Template Mode"], got)


def test_the_blocks_of_each_bitmap_are_found_by_the_files_own_structure():
    long = "n" * 130 + ".png"
    colour = b"ISTC" + struct.pack("<9I", 1, 0, 0, 0, 0, 0, 0, 0, 1009) + b"bvx-".ljust(128, b"\0") + struct.pack("<4I", 0, 1, 0, 8) + b"RLOCbvx-"
    data = b"BOMStore, and a bvx- that is no block" + rendition("a.png", 2, ["bvx2", "bvx2"], ["bvxn"], ["bvx-"]) + colour + rendition(
        long, 1, ["bvx-"], pixels=b" 8AG", opaque=False) + rendition("icon.png", 1, ["bvxn"], flags=0)
    got = bitmaps_of(data)
    expect("each bitmap, with its file's name as far as the header holds it, its scale, and whether it is an image set's", [
        (b["file"], b["scale"], b["in_set"]) for b in got] == [(b"a.png", 2, True), (b"n" * 127, 1, True), (b"icon.png", 1, False)], got)
    expect("its form", [b["form"] for b in got] == ["colour, opaque", "grey, with transparency", "colour, opaque"], got)
    expect("the kinds of its blocks, stream by stream, each as long as the encoder made it", [[[(kind, end - start) for kind, start, _, end in stream]
           for stream in b["streams"]] for b in got] == [[[("bvx2", 330)] * 2, [("bvxn", 70)], [("bvx-", 24)]], [[("bvx-", 24)]], [[("bvxn", 70)]]], got)
    expect("where a block's content starts, behind its header", [data[got[0]["streams"][n][0][2]:][:6] for n in (1, 2)] == [
        b"\xe0\x18\0\x01\x02\x03", bytes(range(6))], got)
    expect("whether it is in chunks", [b["chunked"] for b in got] == [True, False, False], got)
    whole = rendition("a.png", 1, ["bvx2"], ["bvxn", "bvx-"])
    early = struct.pack("<I", 4) + bytes(4) + b"bvx$" + bytes(8)         # as long as the length and the 16 bytes that it replaces
    for name, wrong in (("a kind that winCode never writes", whole[:-28] + b"bvx1" + whole[-24:]), ("a stream without its end", whole[:-4] + b"bvx-"),
                        ("a block that is longer than its stream", whole[:-24] + b"\xff" + whole[-23:]), ("a file that is cut off", whole[:-90]),
                        ("a stream that ends before its length", whole[:-24] + early + whole[-4:]), ("a stream without a block", rendition("a.png", 1, [])),
                        ("another compression", whole.replace(b"MLEC" + struct.pack("<2I", 3, 4), b"MLEC" + struct.pack("<2I", 3, 11)))):
        try:
            got = bitmaps_of(wrong)
        except ValueError as error:
            got = str(error)
        expect(f"{name}: said, not passed over", isinstance(got, str) and got, got)


# Stand-ins for Apple's tools, run as [python, script] so that they need no shell and run on Windows too. A made-up catalog
# is a stub.json that says what actool makes of it; a made-up Assets.car is one line of JSON: a header, the entries, and the CRC of
# what follows the line. That is bitmaps as a real file holds them: in winCode's one whose file's name would mislead a search for blocks.
STUB_ACTOOL = r'''import json, os, plistlib, sys, time, zlib
mode, args = sys.argv[1], sys.argv[2:]
if args[:1] == ["--version"]:
    print("<plist><dict><key>bundle-version</key><string>%s</string></dict></plist>" % ("99999" if mode == "other build" else "24765"))
    sys.exit(0)
value = lambda flag: args[args.index(flag) + 1]
with open(os.path.join(args[0], "stub.json"), encoding="utf-8") as text:
    stub = json.load(text)
if stub.get("copy_results"):                 # what the run had saved when this catalog started
    results = os.path.join(value("--compile"), "..", "..", "..", "results.json")
    with open(stub["copy_results"], "w") as seen, open(results) as saved:
        seen.write(saved.read())
time.sleep(stub.get("sleep", 0))
print(stub.get("message", "stub actool: done"))
if stub.get("status"):
    sys.exit(stub["status"])
if stub["entries"]:
    bitmaps = bytes.fromhex(stub["bitmaps"])
    with open(os.path.join(value("--compile"), "Assets.car"), "wb") as car:
        line = json.dumps({"header": stub["header"], "entries": stub["entries"], "tail": zlib.crc32(bitmaps)})
        car.write(line.encode() + b"\n" + bitmaps)
for name in stub["pngs"]:
    with open(os.path.join(value("--compile"), name), "wb") as png:
        png.write(b"stub png")
with open(value("--output-partial-info-plist"), "wb") as plist:
    plistlib.dump(stub["plist"], plist)
'''
STUB_ASSETUTIL = r'''import json, os, sys, zlib
mode, args = sys.argv[1], sys.argv[2:]
if args == ["--version"]:
    print("stub assetutil 975.2", file=sys.stderr)
    sys.exit(0)
if "--validate-file" in args and mode == "no validate":
    sys.exit("usage: assetutil")
try:
    with open(args[-1], "rb") as file:
        line, _, tail = file.read().partition(b"\n")
    car = json.loads(line)
except ValueError:
    sys.exit(1 if "--validate-file" not in args else 0 if mode == "validate accepts all" else 2)
if "--validate-file" in args:
    sys.exit(0 if car["tail"] == zlib.crc32(tail) or mode == "validate accepts all" else 2)
if args[0] == "--info":
    for entry in car["entries"]:
        if mode == "colour blind" and "Color components" in entry:
            entry["Color components"] = [0, 0, 0, 1]
        if mode == "name blind":
            entry["Name"] = "same"
    print(json.dumps([car["header"]] + car["entries"]))
    sys.exit(0)
idiom, scale, out = args[args.index("-i") + 1], int(args[args.index("-s") + 1]), args[args.index("-o") + 1]
if car.get("unthinnable"):
    sys.exit("stub assetutil: cannot thin this file")
if mode != "thins nothing":
    kept = [e for e in car["entries"] if e["Idiom"] in ("universal", idiom)]
    name = lambda e: "an atlas" if e["AssetType"] == "PackedImage" else e["Name"]
    same = lambda a, b: all(a.get(k) == b.get(k) for k in ("AssetType", "Idiom")) and name(a) == name(b)
    before = len(car["entries"])
    car["entries"] = [e for e in kept if e["Scale"] == scale or not any(same(e, o) and o["Scale"] == scale for o in kept)]
    removed = before - len(car["entries"]) + (mode == "miscounts" and "winCode" in car["header"]["MainVersion"])
    car["header"]["ThinningParameters"] = "carutil 975.2, thinned <idiom %s> <scale %d> <removed %s>" % (idiom, scale, removed or "none")
with open(out, "w") as thinned:
    json.dump(car, thinned)
'''
ICON = {**IMAGE, "AssetType": "Icon Image", "Compression": "lzfse", "Icon Index": 1, "Idiom": "phone", "Name": "AppIcon",
        "PixelHeight": 1024, "PixelWidth": 1024, "RenditionName": "icon-1024.png"}
ICONS = [ICON, {**ICON, "Idiom": "pad"}]
PNGS = ["AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"]
PLIST = {"CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}}}
DECOY = "bvx2 bvxn bvx-.png"


ONE_AT_A_TIME = threading.Lock()


def in_process(command, limit):
    """call() for the stand-ins without a new process: most of the self-test's time would be Python starting up."""
    if command[0] != sys.executable:
        return call(command, limit)
    with ONE_AT_A_TIME:
        script, before, out, err, status = command[2], sys.argv, io.StringIO(), io.StringIO(), 0
        sys.argv = command[2:]
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                exec(Path(script).read_text(encoding="utf-8"), {"__name__": "__main__"})
        except SystemExit as stop:
            status = stop.code if isinstance(stop.code, int) else 1 if stop.code else 0
            err.write(stop.code if isinstance(stop.code, str) else "")
        finally:
            sys.argv = before
    return status, out.getvalue(), err.getvalue()


class World:
    """A prepared folder in a temporary place, with the stand-ins: add() a catalog, go() for a run."""

    def __init__(self, tmp):
        self.tmp, self.prepared, self.out = Path(tmp), Path(tmp) / "prepared", Path(tmp) / "out"
        self.catalogs, self.controls, self.tools, self.after_seal = [], None, {}, None
        for name, text in (("actool", STUB_ACTOOL), ("assetutil", STUB_ASSETUTIL)):
            path = self.tmp / f"stub_{name}.py"
            path.write_text(text, encoding="utf-8")
            self.tools[name] = [sys.executable, "-I", str(path)]

    def catalog(self, folder, **stub):
        path = self.prepared / "catalogs" / folder / "Assets.xcassets" / "stub.json"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps(stub), encoding="utf-8")

    def wincode(self, id, entries=None, pngs=(), plist=None, **result):
        """winCode's side as the driver writes it: result.json and, for a compiled catalog, the files."""
        folder = self.prepared / "wincode" / id
        folder.mkdir(parents=True)
        (folder / "result.json").write_text(json.dumps(result or {"outcome": "compiled"}), encoding="utf-8")
        if entries:
            ours = [{**e, "Compression": "lzfse", "NameIdentifier": n, "SizeOnDisk": 9} for n, e in enumerate(entries, 1)]
            self.car(id, rendition(DECOY, 1, ["bvx2"], ["bvxn"], ["bvx-"]), header={**HEADER, "MainVersion": "winCode"}, entries=ours)
        if not result:
            for name in pngs:
                (folder / name).write_bytes(b"winCode png")
            (folder / "partial-Info.plist").write_bytes(plistlib.dumps(plist or {}))

    def car(self, id, bitmaps=None, **more):
        """Write winCode's Assets.car of a catalog, or change the one that is there: its bitmaps, or fields of its line."""
        path = self.prepared / "wincode" / id / "Assets.car"
        line, _, old = path.read_bytes().partition(b"\n") if path.is_file() else (b"{}", b"", b"")
        bitmaps = old if bitmaps is None else bitmaps
        path.write_bytes(json.dumps({**json.loads(line), "tail": zlib.crc32(bitmaps), **more}).encode() + b"\n" + bitmaps)

    def add(self, id, entries, wincode=None, kind="bundle", expect="compiled", outcome=None, base=None, stub=None, bitmaps=b"", **entry):
        """One catalog that actool compiles to `entries` and winCode to `wincode` (the same, unless given). `bitmaps` are those of
        actool's file."""
        files = {"pngs": PNGS, "plist": PLIST} if kind == "app" else {"pngs": [], "plist": {}}
        self.catalog(id, **{"entries": entries, "header": HEADER, "bitmaps": bitmaps.hex(), **files, **(stub or {})})
        self.wincode(id, **(outcome or {"entries": entries if wincode is None else wincode, **files}))
        self.catalogs.append({"id": id, "kind": kind, "what": f"what {id} is", "base": base, "devices": ["iphone", "ipad"],
                              "minimum": "15.0", "region": "en", "app_icon": "AppIcon" if kind == "app" else None,
                              "folder": id, "expect": expect, **entry})

    def add_base(self):
        """The catalog that the controls change, with winCode's files for its two changed copies."""
        entries = [COLOUR, IMAGE, IMAGE_2X] + ICONS
        self.add("base", entries + ATLASES, wincode=entries, kind="app", bitmaps=rendition("photo.png", 1, ["bvx2"], size=(48, 48)))
        self.wincode("wrong-colour", [{**COLOUR, "Color components": [0.204, 0.4, 0.6, 1]}] + entries[1:], PNGS, PLIST)
        self.wincode("missing", [COLOUR, IMAGE] + ICONS, PNGS, PLIST)
        self.controls = {"base": "base", "changed": [
            {"id": "wrong-colour", "folder": "its-own-folder", "field": "Color components", "what": "red 0.204, not 0.200"},
            {"id": "missing", "folder": "missing", "field": "(entry)", "what": "one rendition is missing"}]}

    def go(self, mode="", limit=20, start=in_process):
        if not self.controls:
            self.add_base()
        (self.prepared / "catalogs.json").write_text(json.dumps({"format": 1, "controls": self.controls,
                                                                 "catalogs": self.catalogs}), encoding="utf-8")
        seal(self.prepared)
        if self.after_seal:
            self.after_seal()
        self.status = run(self.prepared, self.out, self.tools["actool"] + [mode], self.tools["assetutil"] + [mode], limit=limit,
                          start=start)
        if not (self.out / "results.json").is_file():
            return self
        self.results = json.loads((self.out / "results.json").read_text(encoding="utf-8"))
        self.report = (self.out / "report.txt").read_text(encoding="utf-8")
        self.by_id = {c["id"]: c for c in self.results["catalogs"]}
        return self


def world(function):
    def test():
        with tempfile.TemporaryDirectory() as tmp:
            function(World(tmp))
    test.__name__ = function.__name__
    return test


@world
def test_a_run_whose_catalogs_are_equal_passes_and_keeps_actools_files(w):
    w.add_base()
    w.add("tint", [COLOUR])
    w.go()
    expect("equal catalogs: exit 0 and the verdict passed", (w.status, w.results["verdict"]) == (0, "passed"), w.report)
    expect("no difference is recorded", all(c["differences"] == [] for c in w.results["catalogs"]), w.report)
    kept = {p.relative_to(w.out / "base").as_posix() for p in (w.out / "base").rglob("*") if p.is_file()}
    want = {"actool/compiled/Assets.car", *(f"actool/compiled/{n}" for n in PNGS), "actool/partial-Info.plist",
            "actool/command.txt", "actool/output.txt", "actool/status.txt", "actool/assetutil-info.json",
            "wincode/assetutil-info.json"}
    expect("actool's files, command, output, status and both dumps are kept", want <= kept, f"missing {want - kept}")
    line = (w.out / "base/actool/command.txt").read_text(encoding="utf-8")
    expect("actool ran with the recipe of the app kind", "--app-icon AppIcon" in line
           and "--enable-on-demand-resources YES" in line and "--development-region en" in line)


@world
def test_what_the_atlases_explain_is_listed_and_is_no_failure(w):
    w.go()
    got = [(d["entry"], d["field"], d["actool"] if "removed" in d["field"] else None, d["wincode"]) for d in w.by_id["base"]["allowed"]]
    expect("the run passes, and lists the atlases and the counts of removed renditions", w.status == 0 and got == [
        *((f"PackedImage ZZZZPackedAsset-{s}.0.1-gamut0, universal, {s}x", "(atlas)", None, None) for s in (1, 2, 3)),
        ("thinned for iPhone 2x: header", "ThinningParameters, removed", 4, 2),
        ("thinned for iPhone 3x: header", "ThinningParameters, removed", 3, 1),
        ("thinned for iPad 2x: header", "ThinningParameters, removed", 4, 2)], w.report)
    after = w.report.split("Differences that are allowed")[1].split("\n\n")[0]
    expect("report.txt lists them, with the reason", after.count("base |") == 6 and "atlas" in after and "| actool 4 | winCode 2" in after,
           w.report)
    w.go(mode="miscounts")
    got = [(d["entry"], d["field"], d["actool"], d["wincode"]) for d in w.by_id["base"]["differences"]]
    expect("a count that is not what the file lost is a failure", w.status == 1 and got == [
        ("thinned for iPhone 2x: header", "ThinningParameters, removed", 4, 3),
        ("thinned for iPhone 3x: header", "ThinningParameters, removed", 3, 2),
        ("thinned for iPad 2x: header", "ThinningParameters, removed", 4, 3)], w.report)


@world
def test_the_attribute_stays_allowed_in_a_thinned_file_that_has_lost_its_second_atlas(w):
    header = {**HEADER, "Key Format": HEADER["Key Format"] + ["kCRThemeDimension1Name"]}
    w.add("numbered", [IMAGE, IMAGE_2X, ATLAS, {**ATLAS, "Dimension1": 1}, {**ATLAS, "Scale": 2}], wincode=[IMAGE, IMAGE_2X],
          stub={"header": header})
    w.go()
    got = [d["entry"] for d in w.by_id["numbered"]["allowed"] if d["field"] == "Key Format"]
    expect("it is said once, of the whole file, and the run passes", w.status == 0 and got == ["header"], w.report)


@world
def test_an_opaque_flag_that_assetutil_does_not_show_is_listed_and_a_wrong_one_is_a_failure(w):
    both = [PLAIN, {**PLAIN, "Idiom": "pad"}], [PACKED, {**PACKED, "Idiom": "pad"}]
    w.add_base()
    w.add("hidden", both[0], wincode=both[1], bitmaps=uncompressed() * 2)
    w.go()
    got = [(d["entry"], d["field"], d["actool"], d["wincode"]) for d in w.by_id["hidden"]["allowed"] if d["field"] == "Opaque"]
    expect("actool's file has the flag: the run passes, and each icon is listed once, not again for each thinned file", w.status == 0 and got == [
        (f"Icon Image AppIcon, {idiom}, 1x, Icon Index 2", "Opaque", False, True) for idiom in ("phone", "pad")], w.report)
    after = w.report.split("Differences that are allowed")[1].split("\n\n")[0]
    expect("report.txt lists them, with the reason", after.count("hidden | Icon Image") == 2 and "without compression" in after
           and "| Opaque | actool false | winCode true" in after, after)
    judge(w.prepared, w.out, w.tmp / "again")
    again = json.loads((w.tmp / "again/results.json").read_text(encoding="utf-8"))
    expect("judged again, it is read from actool's saved file", (again["verdict"], again["catalogs"]) == ("passed", w.results["catalogs"]), again)
    w.add("transparent", both[0], wincode=both[1], bitmaps=uncompressed(opaque=False) * 2)
    w.go()
    got = [(d["entry"], d["field"], d["actool"], d["wincode"]) for d in w.by_id["transparent"]["differences"]]
    expect("an icon with transparency that winCode says is opaque: a difference, and the run says so", w.status == 1 and got == [
        (f"Icon Image AppIcon, {idiom}, 1x, Icon Index 2", "Opaque", False, True) for idiom in ("phone", "pad")]
        and w.by_id["hidden"]["differences"] == [], w.report)


@world
def test_a_difference_is_reported_with_the_catalog_the_entry_the_field_and_both_values(w):
    w.add_base()
    w.add("off", [COLOUR, IMAGE], wincode=[COLOUR, {**IMAGE, "PixelWidth": 47}])
    w.go()
    expect("a difference: exit 1 and the verdict different", (w.status, w.results["verdict"]) == (1, "different"))
    got = w.by_id["off"]["differences"]
    expect("results.json has it, for that catalog alone", w.by_id["base"]["differences"] == [] and [
        (d["entry"], d["field"], d["actool"], d["wincode"]) for d in got] == [("Image Photo, universal, 1x", "PixelWidth", 48, 47)],
        got)
    lines = [l for l in w.report.splitlines() if "PixelWidth" in l]
    expect("report.txt has it on one line", len(lines) == 1 and all(
        part in lines[0] for part in ("off", "Image Photo, universal, 1x", "actool 48", "winCode 47")), lines)


@world
def test_one_number_written_in_two_ways_is_one_number(w):
    w.add_base()
    w.add("tint", [COLOUR], wincode=[{**COLOUR, "Color components": [float(c) for c in COLOUR["Color components"]]}])
    w.go()
    expect("1 and 1.0 are equal", w.by_id["tint"]["differences"] == [], w.by_id["tint"]["differences"])


@world
def test_other_files_and_the_partial_plist_count(w):
    w.add("png", ICONS, kind="app", outcome={"entries": ICONS, "pngs": PNGS[:1], "plist": PLIST})
    w.add("plist", ICONS, kind="app", outcome={"entries": ICONS, "pngs": PNGS, "plist": {"CFBundleIcons": {}}})
    w.add("nothing", [])
    w.add("extra-car", [], wincode=[COLOUR])
    w.go()
    got = {id: [(d["entry"], d["field"], d["actool"], d["wincode"]) for d in c["differences"]] for id, c in w.by_id.items()}
    expect("a loose PNG that only actool made", got["png"] == [(PNGS[1], "(file)", True, False)], got["png"])
    expect("a partial Info.plist with another value", got["plist"] == [("partial-Info.plist", "CFBundleIcons",
           PLIST["CFBundleIcons"], {})], got["plist"])
    expect("a catalog that gives no Assets.car on both sides is equal", got["nothing"] == [], got["nothing"])
    expect("an Assets.car that only winCode made", got["extra-car"] == [("Assets.car", "(file)", False, True)], got["extra-car"])


@world
def test_one_failing_catalog_never_hides_the_others(w):
    w.add("refused", [COLOUR], stub={"status": 3, "message": "error: refused"})
    w.add("hangs", [COLOUR], stub={"sleep": 30})
    w.add("unreadable", [COLOUR])
    (w.prepared / "wincode/unreadable/Assets.car").write_text("not a car", encoding="utf-8")
    w.add("no-result", [COLOUR])
    shutil.rmtree(w.prepared / "wincode/no-result")
    w.add("last", [COLOUR])
    w.go(limit=8, start=call)
    got = {id: [(d["field"], d["actool"], d["wincode"]) for d in c["differences"]] for id, c in w.by_id.items()}
    expect("every catalog has a result, and the last one is equal", list(got) == ["base", "refused", "hangs", "unreadable",
           "no-result", "last"] and got["last"] == [], got)
    expect("a refusal of a catalog that winCode compiled is a difference", got["refused"] == [("(actool)", 3, "compiled")]
           and "error: refused" in w.by_id["refused"]["message"], got["refused"])
    expect("a tool that gives no answer is stopped and said so", got["hangs"] == [("(actool)", "no answer in 8 s", "compiled")],
           got["hangs"])
    expect("a file of winCode's that assetutil cannot read is a difference", got["unreadable"][:1]
           == [("(dump)", "read", "assetutil: 1")],
           got["unreadable"])
    expect("a catalog that cannot be judged is a difference, not a stop", [d[0] for d in got["no-result"]] == ["(stopped)"],
           got["no-result"])
    expect("the run ends with the verdict different", w.status == 1)


@world
def test_every_control_is_noticed_and_reported(w):
    w.go()
    got = {c["id"]: c["noticed"] for c in w.results["controls"]}
    expect("each control ran and was noticed", got == {
        "same file": True, "an atlas in winCode's file": True, "an image missing": True, "an image that differs": True,
        "a wrong count of removed renditions": True, "an attribute that numbers no atlases": True, "an opaque flag that is not hidden": True, "wrong-colour": True, "missing": True,
        "cut in half": True, "one letter changed": True, "a block of each kind to break": True,
        "same file, thinned for iPhone 2x": True, "same file, thinned for iPhone 3x": True, "same file, thinned for iPad 2x": True,
        "not thinned for iPhone 2x": True, "not thinned for iPhone 3x": True, "not thinned for iPad 2x": True}, got)
    lines = [l for l in w.report.splitlines() if l.startswith("  noticed")]
    expect("the report lists them", len(lines) == len(got), lines)


@world
def test_a_control_that_passes_makes_the_run_broken(w):
    for mode, control in (("colour blind", "wrong-colour"), ("name blind", "one letter changed"),
                          ("thins nothing", "not thinned for iPhone 3x")):
        w.go(mode=mode)
        noticed = {c["id"]: c["noticed"] for c in w.results["controls"]}
        expect(f"assetutil that is '{mode}': exit 4, the verdict broken, and the control named", w.status == 4
               and w.results["verdict"] == "broken" and noticed[control] is False
               and "BROKEN" in w.report.splitlines()[0] and f"NOT NOTICED  {control}" in w.report, (w.status, noticed))


@world
def test_a_rule_that_is_too_wide_or_too_narrow_makes_the_run_broken(w):
    for rule, control, first in (("only_numbers_atlases", "an attribute that numbers", "one atlas"),
                                 ("has_hidden_flag", "an opaque flag that is not hidden", "no flag in the file, as for an icon with transparency")):
        real = globals()[rule]
        try:
            for name, answer, missed in (("allows everything", True, first), ("allows nothing", False, "must be allowed")):
                globals()[rule] = lambda *asked: answer
                w.go()
                line = next((l for l in w.report.splitlines() if f"NOT NOTICED  {control}" in l), "")
                expect(f"{rule} that {name}: broken, and the control says which copy", w.status == 4 and missed in line, w.report)
        finally:
            globals()[rule] = real


@world
def test_a_base_without_an_opaque_image_of_its_own_makes_the_run_broken(w):
    w.add_base()
    stub = w.prepared / "catalogs/base/Assets.xcassets/stub.json"
    stub.write_text(json.dumps({**json.loads(stub.read_text(encoding="utf-8")), "bitmaps": ""}), encoding="utf-8")
    w.go()
    expect("then the rule for the opaque flag is not proven: broken, and the control named", w.status == 4
           and "NOT NOTICED  an opaque flag that is not hidden" in w.report and w.report.count("NOT NOTICED") == 1, w.report)


@world
def test_controls_that_cannot_run_make_the_run_broken(w):
    w.add_base()
    stub = w.prepared / "catalogs/base/Assets.xcassets/stub.json"
    stub.write_text(json.dumps({**json.loads(stub.read_text()), "status": 3}))
    w.add("tint", [COLOUR])
    w.go()
    expect("the base catalog refused: broken, and the other catalog is still judged", w.status == 4
           and w.by_id["tint"]["differences"] == [], w.report)


@world
def test_a_base_that_cannot_be_judged_does_not_spoil_the_others(w):
    w.add_base()
    shutil.rmtree(w.prepared / "wincode/base")
    w.add("tint", [COLOUR])
    w.go()
    expect("no answer of winCode's for the base: broken, and the other catalog is judged and equal", w.status == 4
           and w.by_id["tint"]["differences"] == [] and "the controls did not run" in w.report, w.report)


@world
def test_an_encoding_that_differs_is_recorded_and_is_no_difference(w):
    w.add_base()
    w.add("same", [IMAGE])
    w.add("other", [{**IMAGE, "Encoding": "Gray"}], wincode=[IMAGE])
    w.go()
    expect("how each side stores its bitmaps is in the results", w.by_id["other"]["stored_as"] == {
        "actool": ["Gray deepmap2"], "wincode": ["ARGB lzfse"]}, w.by_id["other"].get("stored_as"))
    lines = [l for l in w.report.splitlines() if "Gray deepmap2" in l]
    expect("the report names the catalog whose encodings differ, and only that one", len(lines) == 1 and "other" in lines[0]
           and "winCode ARGB lzfse" in lines[0] and w.report.count("ARGB deepmap2") == 0, lines)
    expect("it is allowed", w.status == 0)


@world
def test_a_broken_run_still_says_what_differs(w):
    w.add_base()
    w.add("off", [IMAGE], wincode=[{**IMAGE, "Opaque": False}])
    w.go(mode="colour blind")
    expect("broken wins over different, and the difference is still listed", w.status == 4 and "| Opaque |" in w.report)


@world
def test_thinning_compares_both_thinned_files_for_each_device(w):
    w.add_base()
    w.add("phone-only", [IMAGE, IMAGE_2X], devices=["iphone"])
    w.add("bad", [IMAGE])
    w.car("bad", unthinnable=True)
    w.go()
    expect("each device class of the catalog is thinned", w.by_id["base"]["thinned"] == ["iPhone 2x", "iPhone 3x", "iPad 2x"]
           and w.by_id["phone-only"]["thinned"] == ["iPhone 2x", "iPhone 3x"], w.by_id["base"].get("thinned"))
    dump = json.loads((w.out / "base/thinned/iPhone 2x/wincode.json").read_text(encoding="utf-8"))
    expect("the thinned dumps are kept", [(e["Name"], e["Idiom"], e["Scale"]) for e in dump[1:]] == [
        ("Tint", "universal", 1), ("Photo", "universal", 2), ("AppIcon", "phone", 1)], dump[1:])
    got = [(d["entry"], d["field"], d["actool"]) for d in w.by_id["bad"]["differences"]]
    expect("a file of winCode's that cannot be thinned is a difference for each class", got == [
        (f"thinned for {c}: Assets.car", "(thinning)", "thinned") for c in ("iPhone 2x", "iPhone 3x", "iPad 2x")], got)
    expect("the thinned files are not kept when they are equal", not list((w.out / "base").rglob("thinned/*/*.car")))


@world
def test_validate_file_is_relied_on_only_when_it_refuses_the_damaged_files(w):
    w.add_base()
    w.add("stream", [IMAGE])
    w.car("stream", tail=0)
    w.go()
    v = w.results["validate_file"]
    expect("it refuses every damaged file, so it counts", (v["available"], v["relied_on"]) == (True, True), v)
    expect("a file of winCode's that it refuses is a difference", w.by_id["stream"]["validate_file"] == {"actool": 0, "wincode": 2}
           and [d["field"] for d in w.by_id["stream"]["differences"]] == ["(validate-file)"], w.by_id["stream"])
    w.go(mode="validate accepts all")
    v = w.results["validate_file"]
    expect("it accepts a damaged file: said so, not relied on, and the run is not broken", (v["available"], v["relied_on"])
           == (True, False) and w.status == 0 and "accepted a damaged file: cut in half" in w.report, w.report)
    w.go(mode="no validate")
    expect("an assetutil without the option: said so, and the run is not broken", w.status == 0
           and w.results["validate_file"]["available"] is False and "this assetutil has no --validate-file" in w.report, w.report)


@world
def test_a_block_of_each_kind_is_broken_and_none_is_passed_over(w):
    w.go()
    v, sound = w.results["validate_file"], (w.prepared / "wincode/base/Assets.car").read_bytes()
    expect("--validate-file was asked about the file cut in half, and about one with a broken block of each kind", v["damaged"] == {
        "cut in half": 2, "broken bvx2": 2, "broken bvxn": 2, "broken bvx-": 2}, v)
    for kind in ("bvx2", "bvxn", "bvx-"):
        broken = (w.out / f"controls/broken-{kind}.car").read_bytes()
        expect(f"the {kind} copy differs in that block's magic alone, not where its file's name looks like one", len(broken) == len(sound) and [
            i for i, (a, b) in enumerate(zip(sound, broken)) if a != b] == [sound.rindex(kind.encode()) + 3], broken)
    for kind in ("bvx2", "bvxn", "bvx-"):
        w.car("base", rendition(DECOY, 1, *([other] for other in KINDS if other != kind)))
        w.go()
        expect(f"a base without a {kind} block: exit 4, and the control says so", w.status == 4 and any(
            "NOT NOTICED  a block of each kind to break" in line and f"no {kind} block" in line for line in w.report.splitlines()), w.report)


@world
def test_the_results_name_the_runner_and_the_tools(w):
    os.environ["ImageOS"], os.environ["ImageVersion"] = "macos26", "20261215.0569.1"      # as GitHub's runners set them
    w.go()
    v = w.results["versions"]
    expect("the runner image, actool and assetutil", (v["runner image"], v["actool"], v["assetutil"]) == (
        "macos26 20261215.0569.1", "24765", "stub assetutil 975.2"), v)
    expect("a tool that this machine lacks is said to be missing, not left out", {"macOS", "Xcode", "iphoneos SDK"} <= v.keys(), v)
    expect("the report lists them", "actool: 24765" in w.report and "runner image: macos26 20261215.0569.1" in w.report)
    expect("whether the disk ignores case is recorded", v["disk ignores case"] in (True, False))


@world
def test_another_actool_stops_the_run_before_anything_is_compiled(w):
    w.go(mode="other build")
    expect("exit 3, and no catalog was compiled", w.status == 3 and not (w.out / "base").exists())


@world
def test_a_folder_that_is_not_as_it_was_sealed_stops_the_run(w):
    changes = {"a changed file": lambda: (w.prepared / "wincode/base/Assets.car").write_bytes(b"other"),
               "a missing file": lambda: (w.prepared / "wincode/base/Assets.car").unlink(),
               "one more file": lambda: (w.prepared / "catalogs/base/Assets.xcassets/new").write_bytes(b"")}
    for name, change in changes.items():
        w.after_seal = change
        w.go()
        expect(f"{name}: exit 3, and nothing was compiled", w.status == 3 and not w.out.exists())


@world
def test_the_results_are_saved_after_each_catalog(w):
    w.add_base()
    w.add("late", [COLOUR], stub={"copy_results": str(w.tmp / "seen.json")})
    w.go()
    seen = json.loads((w.tmp / "seen.json").read_text(encoding="utf-8"))
    expect("the base catalog and the controls were saved when the next one started, as a run that is not finished",
           [c["id"] for c in seen.get("catalogs", [])] == ["base"] and seen["controls"] and seen["verdict"] == "not finished", seen)


@world
def test_a_catalog_out_of_scope_is_observed_and_not_compared(w):
    out = {"outcome": "out_of_scope", "reason": "grey", "probable_mistakes": []}
    w.add_base()
    w.add("plain", [IMAGE], number=None)
    w.add("same", [IMAGE], base="plain", outcome=out, expect="out_of_scope", number=3)
    w.add("other", [IMAGE_2X], base="plain", outcome=out, expect="out_of_scope", number=4)
    w.add("stops", [IMAGE], base="plain", outcome={**out, "probable_mistakes": ["x.png is missing"]}, number=24,
          expect="out_of_scope+mistake", stub={"status": 1, "message": "/a: error: no such file"})
    w.go()
    expect("nothing of these is a difference, so the run passes", w.status == 0, w.report)
    expect("actool's status and message are kept", w.by_id["stops"]["actool_status"] == 1
           and "error: no such file" in w.by_id["stops"]["message"])
    expect("its dump is kept too", (w.out / "same/actool/assetutil-info.json").is_file())
    expect("whether actool's file equals its base catalog's is recorded", (w.by_id["same"]["same_as_base"],
           w.by_id["other"]["same_as_base"], w.by_id["stops"]["same_as_base"]) == (True, False, None), w.by_id["same"])
    rows = [l.split() for l in w.report.splitlines()]
    expect("the report has a row for each: number, id, exit code, same bytes as its base", all(
        row in [r[:4] for r in rows] for row in (["3", "same", "0", "yes"], ["4", "other", "0", "no"], ["24", "stops", "1", "-"])),
        w.report)
    expect("and the first error or warning", any("stops" in l and "error: no such file" in l for l in w.report.splitlines()))


@world
def test_a_scope_that_is_not_the_specs_is_reported(w):
    w.add_base()
    w.add("too-strict", [IMAGE], outcome={"outcome": "out_of_scope", "reason": "why", "probable_mistakes": []})
    w.add("too-loose", [IMAGE], expect="out_of_scope")
    w.add("no-warning", [IMAGE], outcome={"outcome": "out_of_scope", "reason": "why", "probable_mistakes": []},
          expect="out_of_scope+mistake")
    w.go()
    got = {id: [(d["field"], d["actool"], d["wincode"]) for d in w.by_id[id]["differences"]] for id in list(w.by_id)[1:]}
    expect("each is a difference that gives the spec's answer and winCode's", w.status == 1 and got == {
        "too-strict": [("(scope)", "by the spec: compiled", "out_of_scope: why")],
        "too-loose": [("(scope)", "by the spec: out_of_scope", "compiled")],
        "no-warning": [("(scope)", "by the spec: out_of_scope+mistake", "out_of_scope: why")]}, got)


@world
def test_a_base_without_an_atlas_makes_the_run_broken(w):
    w.add_base()
    stub = w.prepared / "catalogs/base/Assets.xcassets/stub.json"
    made = json.loads(stub.read_text(encoding="utf-8"))
    stub.write_text(json.dumps({**made, "entries": [e for e in made["entries"] if not is_atlas(e)]}), encoding="utf-8")
    w.go()
    expect("without one, the rule for atlases is not proven: broken, and the control named", w.status == 4
           and "NOT NOTICED  an atlas in winCode's file" in w.report and "NOT NOTICED  an attribute that numbers" in w.report
           and w.report.count("NOT NOTICED") == 2, w.report)


@world
def test_saved_results_are_judged_again_without_apples_tools(w):
    w.add_base()
    w.add("off", [COLOUR, IMAGE, ATLAS], wincode=[COLOUR, {**IMAGE, "PixelWidth": 47}])
    w.add("refused", [COLOUR], stub={"status": 3, "message": "error: refused"})
    w.add("nothing", [])
    w.add("grey", [IMAGE], base="off", outcome={"outcome": "out_of_scope", "reason": "why", "probable_mistakes": []},
          expect="out_of_scope")
    w.go()
    first, before = w.results, files_of(w.out)
    saved = w.out / "results.json"          # as a run with another rule would have left them
    saved.write_text(json.dumps({**first, "verdict": "passed", "controls": [],
                                 "catalogs": [{**c, "differences": [], "allowed": []} for c in first["catalogs"]]}), encoding="utf-8")
    kept = files_of(w.out)
    (w.out / "nothing/actool/compiled").rmdir()          # an artifact of GitHub's holds no empty folder
    status = judge(w.prepared, w.out, w.tmp / "again")
    again = json.loads((w.tmp / "again/results.json").read_text(encoding="utf-8"))
    report_again = (w.tmp / "again/report.txt").read_text(encoding="utf-8")
    expect("the same catalogs, differences, allowed ones, --validate-file answers, versions and verdict", status == 1 and all(
        again[key] == first[key] for key in ("catalogs", "verdict", "versions", "validate_file")), report_again)
    expect("every control is judged again too", [(c["id"], c["noticed"]) for c in again["controls"]]
           == [(c["id"], c["noticed"]) for c in first["controls"]], again["controls"])
    expect("the report says that no tool ran", "Judged again" in report_again and "Judged again" not in w.report)
    expect("the saved results are left as they were", files_of(w.out) == kept and before.keys() == kept.keys())
    (w.prepared / "wincode/off/Assets.car").write_bytes(b"other")
    expect("a prepared folder that is not as it was sealed: exit 3, and nothing is judged", judge(
        w.prepared, w.out, w.tmp / "third") == 3 and not (w.tmp / "third").exists())


@world
def test_the_command_line(w):
    w.go()
    quote = lambda command: shlex.join([part.replace(os.sep, "/") for part in command])
    shutil.rmtree(w.out)
    me = [sys.executable, str(Path(__file__).resolve())]
    status, text, error = call(me + ["run", "--prepared", str(w.prepared), "--out", str(w.out), "--actool",
                                     quote(w.tools["actool"] + [""]), "--assetutil", quote(w.tools["assetutil"] + [""])], 60)
    expect("run: the exit status, and the report on the screen", status == 0 and "Verdict: PASSED" in text, text + error)
    status, text, error = call(me + ["judge", "--prepared", str(w.prepared), "--saved", str(w.out), "--out", str(w.tmp / "again")], 60)
    expect("judge: the exit status, and the report on the screen", status == 0 and "Verdict: PASSED" in text, text + error)
    (w.prepared / "sealed.json").unlink()
    status, text, error = call(me + ["seal", str(w.prepared)], 60)
    expect("seal writes the list of files", status == 0 and (w.prepared / "sealed.json").is_file(), text + error)


TESTS = [test_an_atlas_that_only_actool_has_is_allowed_and_listed, test_the_attribute_that_numbers_atlases_is_allowed_only_for_that,
         test_the_count_of_removed_renditions_is_allowed_only_when_it_is_true_of_each_file, test_only_the_named_fields_may_differ, test_every_other_field_counts_and_is_reported_with_both_values,
         test_a_missing_or_an_extra_entry_is_named,
         test_an_opaque_flag_that_assetutil_does_not_show_is_allowed_only_when_actools_file_has_it,
         test_the_blocks_of_each_bitmap_are_found_by_the_files_own_structure, test_a_run_whose_catalogs_are_equal_passes_and_keeps_actools_files,
         test_what_the_atlases_explain_is_listed_and_is_no_failure,
         test_the_attribute_stays_allowed_in_a_thinned_file_that_has_lost_its_second_atlas,
         test_an_opaque_flag_that_assetutil_does_not_show_is_listed_and_a_wrong_one_is_a_failure,
         test_a_difference_is_reported_with_the_catalog_the_entry_the_field_and_both_values,
         test_one_number_written_in_two_ways_is_one_number,
         test_other_files_and_the_partial_plist_count, test_one_failing_catalog_never_hides_the_others,
         test_every_control_is_noticed_and_reported, test_a_control_that_passes_makes_the_run_broken,
         test_a_rule_that_is_too_wide_or_too_narrow_makes_the_run_broken, test_a_base_without_an_opaque_image_of_its_own_makes_the_run_broken,
         test_controls_that_cannot_run_make_the_run_broken, test_a_base_that_cannot_be_judged_does_not_spoil_the_others,
         test_an_encoding_that_differs_is_recorded_and_is_no_difference, test_a_broken_run_still_says_what_differs,
         test_thinning_compares_both_thinned_files_for_each_device,
         test_validate_file_is_relied_on_only_when_it_refuses_the_damaged_files,
         test_a_block_of_each_kind_is_broken_and_none_is_passed_over,
         test_the_results_name_the_runner_and_the_tools, test_another_actool_stops_the_run_before_anything_is_compiled,
         test_a_folder_that_is_not_as_it_was_sealed_stops_the_run, test_the_results_are_saved_after_each_catalog,
         test_a_catalog_out_of_scope_is_observed_and_not_compared, test_a_scope_that_is_not_the_specs_is_reported,
         test_a_base_without_an_atlas_makes_the_run_broken, test_saved_results_are_judged_again_without_apples_tools,
         test_the_command_line]


def self_test():
    def one(test):
        try:
            test()
        except Exception as error:  # a test that cannot run is a failure, not a stop of the others
            expect(f"{test.__name__} runs", False, f"{type(error).__name__}: {error}")
    for test in TESTS:
        one(test)
    print("self-test:", "FAILED" if FAILURES else "passed")
    return 1 if FAILURES else 0


def main(argv):
    sys.stdout.reconfigure(encoding="utf-8")        # a catalog's name need not be ASCII, and Windows' console default is not UTF-8
    if argv == ["--self-test"]:
        return self_test()
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("seal").add_argument("prepared")
    compare_all = commands.add_parser("run")
    compare_all.add_argument("--prepared", required=True)
    compare_all.add_argument("--out", required=True)
    compare_all.add_argument("--actool", help="default: the selected Xcode's actool")
    compare_all.add_argument("--assetutil", default="xcrun assetutil")
    judge_saved = commands.add_parser("judge")
    for name in ("--prepared", "--saved", "--out"):
        judge_saved.add_argument(name, required=True)
    opts = parser.parse_args(argv)
    if opts.command == "seal":
        seal(opts.prepared)
        return 0
    status = judge(opts.prepared, opts.saved, opts.out) if opts.command == "judge" else run(
        opts.prepared, opts.out, shlex.split(opts.actool) if opts.actool else [ac.default_actool()], shlex.split(opts.assetutil))
    if (Path(opts.out) / "report.txt").is_file():
        print((Path(opts.out) / "report.txt").read_text(encoding="utf-8"))
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
