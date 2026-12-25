#!/usr/bin/env python3
"""compare_simulator.py: compare mode's second part (docs/adr/0018-clean-room-catalog-compiler.md, section 3): rung 2.

  compare_simulator.py run --prepared PREPARED --out OUT [--actool "CMD"] [--xcrun "CMD"]      # on a Mac
  compare_simulator.py judge --prepared PREPARED --saved OUT --out AGAIN     # anywhere: the saved answers, by the rules as they are now
  compare_simulator.py --self-test                                           # anywhere, with stand-ins for Apple's tools

`run` has Apple's own loader read winCode's Assets.car files: a test app in the Simulator (catalog_loader.swift) loads every
image and colour by name, from winCode's file and from actool's file of the same catalog. Each is compared with the source that
both were made from. README.md says more.
"""
import argparse
import contextlib
import functools
import hashlib
import json
import plistlib
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compare  # noqa: E402
import compile as ac  # noqa: E402
from compare import expect  # noqa: E402


def premultiplied(straight):
    """RGBA as the spec stores it (docs/formats/assets-car.md, section 10): (colour x alpha + 127) / 255, without the remainder."""
    pixels = bytearray(straight)
    for i in range(3, len(pixels), 4):
        alpha = pixels[i]
        if alpha != 255:
            pixels[i - 3:i] = bytes((colour * alpha + 127) // 255 for colour in pixels[i - 3:i])
    return bytes(pixels)


def png_chunks(data):
    """The (type, content) pairs of a PNG. ValueError for what is not one, down to the last CRC."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("no PNG signature")
    chunks, at = [], 8
    while at < len(data):
        length, kind = int.from_bytes(data[at:at + 4], "big"), data[at + 4:at + 8]
        content, crc = data[at + 8:at + 8 + length], data[at + 8 + length:at + 12 + length]
        if len(crc) != 4 or zlib.crc32(kind + content) != int.from_bytes(crc, "big"):
            raise ValueError(f"the chunk {kind.decode('latin-1')} is damaged")
        chunks.append((kind.decode("latin-1"), content))
        at += 12 + length
    if [kind for kind, _ in chunks if kind in ("IHDR", "IEND")] != ["IHDR", "IEND"] or (chunks[0][0], chunks[-1][0]) != ("IHDR", "IEND"):
        raise ValueError("it does not go from IHDR to IEND")
    return chunks


def png_rows(data):
    """A PNG's (width, height, depth, colour type), its rows without their filters, and its chunks by type."""
    chunks = png_chunks(data)
    by_type = dict(reversed(chunks))
    width, height, depth, colour, _, _, interlaced = struct.unpack(">IIBBBBB", by_type["IHDR"])
    if interlaced:
        raise ValueError("it is interlaced")
    bits = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colour] * depth
    length, step = (width * bits + 7) // 8, max(1, bits // 8)
    raw = zlib.decompress(b"".join(content for kind, content in chunks if kind == "IDAT"))
    if len(raw) != height * (1 + length):
        raise ValueError(f"{len(raw)} bytes of pixels, not {height * (1 + length)}")
    rows, above = [], bytearray(length)
    for y in range(height):
        kind, row = raw[y * (1 + length)], bytearray(raw[y * (1 + length) + 1:(y + 1) * (1 + length)])
        if kind == 2:
            row = bytearray((a + b) & 255 for a, b in zip(row, above))
        elif kind:
            for x in range(length):
                left, corner = (row[x - step], above[x - step]) if x >= step else (0, 0)
                guess = left + above[x] - corner
                row[x] = (row[x] + (left if kind == 1 else (left + above[x]) // 2 if kind == 3 else min(
                    (left, above[x], corner), key=lambda value: abs(guess - value)))) & 255
        rows.append(row)
        above = row
    return (width, height, depth, colour), rows, by_type


def source_pixels(path):
    """(width, height, pixels) that the loader has to give for a source PNG: premultiplied RGBA, from the file alone, by the
    spec's rules. It knows the PNGs that the compiler accepts, but for interlaced ones."""
    (width, height, depth, colour), rows, chunks = png_rows(Path(path).read_bytes())
    channels, clear = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[colour], chunks.get("tRNS")
    if depth < 8:
        samples = bytes(row[x * depth // 8] >> (8 - depth - x * depth % 8) & (1 << depth) - 1 for row in rows for x in range(width))
    else:
        samples = b"".join(bytes(row[::depth // 8]) for row in rows)
    planes = [samples[i::channels] for i in range(channels)]
    if colour == 3:
        table = chunks["PLTE"]
        alphas = (clear or b"") + bytes([255] * 256)
        planes = [bytes(table[3 * v + i] for v in samples) for i in range(3)] + [bytes(alphas[v] for v in samples)]
    elif clear and colour in (0, 2):
        level = clear[1::2] if depth <= 8 else clear[::2]
        planes.append(bytes(0 if pixel == tuple(level) else 255 for pixel in zip(*planes)))
    if colour in (0, 4):
        scale = 255 // ((1 << min(depth, 8)) - 1)
        planes = [bytes(v * scale for v in planes[0])] * 3 + planes[1:]
    pixels = bytearray(b"\xff" * (4 * width * height))
    for i, plane in enumerate(planes):
        pixels[i::4] = plane
    return width, height, premultiplied(pixels)


def bitmap_pixels(answer, data):
    """The pixels of a CGImage's own bytes as premultiplied RGBA. None for a form that this does not know, so that it is never
    read wrongly. The numbers are those of CGBitmapInfo and CGImageAlphaInfo."""
    width, height, bits, info = (answer[key] for key in ("width", "height", "bits_per_pixel", "bitmap_info"))
    alpha, order, rest, row, size = info & 0x1F, info >> 12 & 7, info & ~0x701F, answer["bytes_per_row"], bits // 8
    orders = {(1, 24, 0): "RGB", (0, 8, 0): "G",
              **{(model, bits, a): form for model, bits, last, first in ((1, 32, "RGBA", "ARGB"), (0, 16, "GA", "AG"))
                 for a, form in ((1, last), (3, last), (5, last), (2, first), (4, first), (6, first))}}
    form = orders.get((answer["colour_model"], bits, alpha))
    if answer["bits_per_component"] != 8 or rest or form is None or len(form) != size or len(data) < row * (height - 1) + width * size:
        return None
    if (order, bits) in ((1, 16), (2, 32)):         # little-endian: the pixel's bytes are the other way round
        form = form[::-1]
    elif order not in (0, 3, 4):
        return None
    packed = b"".join(data[y * row:y * row + width * size] for y in range(height))
    pixels = bytearray(b"\xff" * (4 * width * height))
    for i, channel in enumerate("RGBA"):
        source = form.find("G") if channel in "RGB" and "R" not in form else form.find(channel)
        if source >= 0 and not (channel == "A" and alpha in (5, 6)):
            pixels[i::4] = packed[source::size]
    return premultiplied(pixels) if alpha in (3, 4) else bytes(pixels)


def component(text):
    """The number that the spec's section 10 stores for the text of a red, green or blue."""
    if "." in text:
        return struct.unpack("<f", struct.pack("<f", float(text)))[0]
    return int(text, 0) / 255


def loads_of(prepared, catalog):
    """What the app loads for one catalog, by its own sources: each image at each scale whose file is there, and each colour."""
    root, loads = Path(prepared) / "catalogs" / catalog["folder"] / "Assets.xcassets", []
    for path in sorted(root.rglob("Contents.json")):
        name, _, kind = path.parent.name.rpartition(".")
        if kind == "colorset":
            parts = json.loads(path.read_text(encoding="utf-8"))["colors"][0]["color"]["components"]
            loads.append({"entry": f"colour {name}", "kind": "colour", "name": name, "scale": 1,
                          "source": [component(parts[key]) for key in ("red", "green", "blue")] + [float(parts["alpha"])]})
        for image in json.loads(path.read_text(encoding="utf-8"))["images"] if kind == "imageset" else ():
            if "filename" in image and (path.parent / image["filename"]).is_file():
                loads.append({"entry": f"image {name} {image['scale']}", "kind": "image", "name": name,
                              "scale": int(image["scale"][0]), "source": str(path.parent / image["filename"])})
    return loads


def icon_pngs(folder):
    return sorted(path.name for path in Path(folder).glob("*.png"))


# What a run asks of the Mac.

RUNTIMES = ("iOS-26-5", "iOS-26-4")     # the one of the recipe's SDK, then the one to fall back to
LOADER, ICON = "org.wincode.loader", "org.wincode.icon"
TOOL_LIMIT, LAUNCH_LIMIT, BOOT_LIMIT = 120, 180, 360        # seconds


class Stop(Exception):
    """The Simulator's part cannot go on. The run is then broken, and says why."""


class Collector:
    """Has actool, the Simulator and the test app answer, and keeps every answer in OUT. It judges nothing."""

    def __init__(self, prepared, out, actool, xcrun, recipe, start, pause):
        self.prepared, self.out, self.xcrun, self.start, self.pause = Path(prepared).resolve(), Path(out).resolve(), xcrun, start, pause
        self.tool = compare.Run(self.prepared, self.out, actool, xcrun + ["assetutil"], recipe, TOOL_LIMIT, start)
        self.saved = {"format": 1, "actool": {}, "answers": {}, "simulator": None, "stopped": None, "home_screens": {}}

    def call(self, *command, limit=TOOL_LIMIT):
        return self.start(self.xcrun + list(command), limit)

    def must(self, what, *command, limit=TOOL_LIMIT):
        status, text, error = self.call(*command, limit=limit)
        if status != 0:
            raise Stop(f"{what}: {status} {(error or text).strip()[-600:]}")
        return text

    def go(self):
        """Returns False when nothing was asked, because this is not the recipe's actool."""
        known = self.tool.versions()
        self.saved["versions"] = self.tool.results["versions"]
        if known:
            catalogs = [c for c in self.tool.plan["catalogs"] if self.outcome(c["id"]) == "compiled"]
            with tempfile.TemporaryDirectory(dir=self.out.parent) as work:
                self.work = Path(work).resolve()
                try:
                    phones = self.phones()
                    self.call("simctl", "boot", phones[0]["udid"])     # it goes on booting while actool and swiftc work
                    for catalog in catalogs:
                        _, status, message = self.tool.compile(catalog)
                        self.saved["actool"][catalog["id"]] = {"status": status, "message": message}
                    self.build()
                    self.boot(phones)
                    self.load(catalogs)
                    self.home_screens(catalogs)
                except Stop as stop:
                    self.saved["stopped"] = str(stop)
                except Exception as error:              # what was collected until then is still kept and judged
                    self.saved["stopped"] = f"{type(error).__name__}: {error}"
                if self.saved["simulator"]:
                    self.call("simctl", "shutdown", self.device)
        self.save()
        return known

    def save(self):
        compare.write_text(self.out / "saved.json", json.dumps(self.saved, indent=1, sort_keys=True) + "\n")

    def outcome(self, id):
        return json.loads((self.prepared / "wincode" / id / "result.json").read_text(encoding="utf-8"))["outcome"]

    def phones(self):
        """The iPhones to try, one for each runtime of RUNTIMES that this Mac has, in that order."""
        listing = json.loads(self.must("simctl list", "simctl", "list", "-j", "devices", "available"))["devices"]
        phones = [{**next(d for d in devices if d["name"].startswith("iPhone")), "runtime": runtime} for wanted in RUNTIMES
                  for runtime, devices in listing.items() if runtime.endswith(wanted) and any(
                      d["name"].startswith("iPhone") for d in devices)]
        if not phones:
            raise Stop(f"no iPhone with {' or '.join(RUNTIMES)} on this Mac, which has {', '.join(sorted(listing))}")
        return phones

    def boot(self, phones):
        why = []
        for phone in phones:
            status, text, error = self.call("simctl", "bootstatus", phone["udid"], "-b", limit=BOOT_LIMIT)      # -b boots it if need be
            if status == 0:
                self.device = phone["udid"]
                self.saved["simulator"] = {"runtime": phone["runtime"], "name": phone["name"], "not_booted": why}
                return
            why.append(f"{phone['runtime']}: {status} {(error or text).strip()[-300:]}")
        raise Stop(f"no Simulator booted: {'; '.join(why)}")

    def build(self):
        self.must("swiftc", "--sdk", "iphonesimulator", "swiftc", "-target", "arm64-apple-ios15.0-simulator", "-o",
                  str(self.work / "CatalogLoader"), str(HERE / "catalog_loader.swift"), limit=300)

    def install(self, id, title, files=None):
        """Make the app's bundle, with a side's app catalog when `files` is its (folder, partial Info.plist), and install it."""
        app = self.work / f"{id}.app"
        app.mkdir()
        shutil.copy2(self.work / "CatalogLoader", app)
        plist = {"CFBundleIdentifier": id, "CFBundleExecutable": "CatalogLoader", "CFBundleName": title, "CFBundleDisplayName": title,
                 "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1", "LSRequiresIPhoneOS": True,
                 "MinimumOSVersion": "15.0", "UIDeviceFamily": [1, 2], "CFBundleSupportedPlatforms": ["iPhoneSimulator"],
                 "UILaunchScreen": {}}
        if files:
            plist.update(plistlib.loads(files[1].read_bytes()))
            for name in ["Assets.car"] + icon_pngs(files[0]):
                shutil.copyfile(files[0] / name, app / name)
        (app / "Info.plist").write_bytes(plistlib.dumps(plist))
        self.must("codesign", "codesign", "--force", "--sign", "-", str(app))
        self.must("simctl install", "simctl", "install", self.device, str(app))

    def bundle(self, group, id, car):
        """A resource bundle around one Assets.car, as an app holds a package's."""
        folder = self.work / "bundles" / group / f"{id}.bundle"
        folder.mkdir(parents=True)
        shutil.copyfile(car, folder / "Assets.car")
        (folder / "Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": f"org.wincode.catalog.{group}.{len(list(folder.parent.iterdir()))}", "CFBundlePackageType": "BNDL",
            "CFBundleName": "Catalog", "CFBundleInfoDictionaryVersion": "6.0"}))
        return folder

    def load(self, catalogs):
        self.install(LOADER, "loader")
        for group, folder in (("wincode", lambda id: self.prepared / "wincode" / id), ("actool", lambda id: self.out / id / "actool/compiled")):
            loads = []
            for catalog in catalogs:
                where = {"catalog": catalog["id"]}
                if (folder(catalog["id"]) / "Assets.car").is_file():
                    bundle = str(self.bundle(group, catalog["id"], folder(catalog["id"]) / "Assets.car"))
                    loads += [{**load, **where, "path": bundle} for load in loads_of(self.prepared, catalog)]
                loads += [{**where, "entry": f"loose {name}", "kind": "file", "name": name, "scale": 1,
                           "path": str(folder(catalog["id"]) / name)} for name in icon_pngs(folder(catalog["id"]))]
            self.ask(group, loads)
        controls = self.tool.plan["controls"]
        base = next(c for c in catalogs if c["id"] == controls["base"])
        cars = [(c["id"], self.prepared / "wincode" / c["id"] / "Assets.car") for c in controls["changed"]]
        for kind in compare.KINDS:
            if chosen := block_to_damage(self.prepared, base, kind):        # without one, the judgement says that the control failed
                cars.append((f"damaged-{kind}", self.work / f"damaged-{kind}.car"))
                cars[-1][1].write_bytes(damaged((self.prepared / "wincode" / base["id"] / "Assets.car").read_bytes(), chosen[1]))
        for id, car in cars:
            bundle = str(self.bundle("control", id, car))
            self.ask(f"control-{id}", [{**load, "catalog": base["id"], "path": bundle} for load in loads_of(self.prepared, base)])

    def ask(self, group, loads):
        """Have the app answer `loads`. Where it stops, that is the load's answer, and it is started again for the rest."""
        folder, todo, answers, attempt = self.out / "loaded" / group, dict(enumerate(loads)), {}, 0
        folder.mkdir(parents=True)
        while todo:
            attempt += 1
            request, said = folder / f"request-{attempt}.json", folder / f"answers-{attempt}.jsonl"
            compare.write_text(request, json.dumps({"answers": str(said), "bitmaps": str(folder), "loads": [
                {"number": n, **{key: load[key] for key in ("kind", "path", "name", "scale")}} for n, load in todo.items()]}, indent=1))
            status, text, error = self.call("simctl", "launch", "--console", "--terminate-running-process", self.device, LOADER,
                                            str(request), limit=LAUNCH_LIMIT)
            why = f"{status} {(text + error).strip()[-300:]}".strip()
            given = {}
            for text in said.read_text(encoding="utf-8").splitlines() if said.is_file() else ():
                with contextlib.suppress(ValueError):               # the last line, when the app stopped while it wrote it
                    line = json.loads(text)
                    given[line.pop("number")] = line
            for n, answer in given.items():
                answers[n] = answer if answer["state"] != "begun" else {"state": "the app stopped", "why": why}
            if not given and attempt == 1:
                raise Stop(f"the test app gave no answer: {why}")
            if not given:
                answers.update({n: {"state": "no answer", "why": why} for n in todo})
            todo = {n: load for n, load in todo.items() if n not in answers}
        self.saved["answers"][group] = [{"catalog": load["catalog"], "entry": load["entry"], "number": n, **answers[n]}
                                        for n, load in enumerate(loads)]
        self.save()

    def home_screens(self, catalogs):
        """The real icon of each side on the home screen, for a person to look at. Nothing that fails here fails the run."""
        base = next(c for c in catalogs if c["id"] == self.tool.plan["controls"]["base"])
        for side, title in (("wincode", "winCode"), ("actool", "actool")):
            theirs = self.out / base["id"] / "actool"
            files = (theirs / "compiled", theirs / "partial-Info.plist") if side == "actool" else (
                self.prepared / "wincode" / base["id"], self.prepared / "wincode" / base["id"] / "partial-Info.plist")
            try:
                self.install(f"{ICON}.{side}", title, files)
                self.must("simctl launch", "simctl", "launch", self.device, f"{ICON}.{side}")
                time.sleep(self.pause)
                self.must("simctl terminate", "simctl", "terminate", self.device, f"{ICON}.{side}")
                time.sleep(self.pause)
                self.must("simctl screenshot", "simctl", "io", self.device, "screenshot", str(self.out / f"home-screen-{side}.png"))
                self.saved["home_screens"][side] = f"home-screen-{side}.png"
            except (Stop, OSError, ValueError) as error:
                self.saved["home_screens"][side] = f"none: {error}"


def bitmaps_loaded(prepared, catalog):
    """The bitmap in winCode's file behind each image that the app loads from a catalog, by the load's entry. It is the one of an image
    set with the source's file name and scale. An image that more than one fits is left out, and never guessed."""
    bitmaps = compare.bitmaps_of((Path(prepared) / "wincode" / catalog["id"] / "Assets.car").read_bytes())
    found = {}
    for load in loads_of(prepared, catalog):
        if load["kind"] == "image":
            name = Path(load["source"]).name.encode()[:127]         # as much as a rendition's header holds
            fitting = [b for b in bitmaps if b["in_set"] and (b["file"], b["scale"]) == (name, load["scale"])]
            if len(fitting) == 1:
                found[load["entry"]] = fitting[0]
    return found


# What the images that the app loads from winCode's files must have between them (docs/formats/assets-car.md, section 12). A pass says
# nothing about a kind of stream that no loaded image had.
SEVERAL, MIXED, ALONE = "a stream of more than one block", "an image with blocks of different kinds", "an image in one stream, without chunks"
TO_LOAD = [f"{kind}, {form}" for kind in compare.KINDS for form in (
    "colour, opaque", "colour, with transparency", "grey, opaque", "grey, with transparency")] + [SEVERAL, MIXED, ALONE]


def kinds_in(bitmap):
    """Which of TO_LOAD one bitmap has."""
    kinds = {block[0] for stream in bitmap["streams"] for block in stream}
    return [f"{kind}, {bitmap['form']}" for kind in kinds] + [SEVERAL] * any(len(stream) > 1 for stream in bitmap["streams"]) + [
        MIXED] * (len(kinds) > 1) + [ALONE] * (not bitmap["chunked"])


def block_to_damage(prepared, base, kind):
    """The longest block of one kind in the images that the app loads from the base catalog, as (the load's entry, the block), or
    None. The longest, because in a block of a few bytes a changed bit can be one that no pixel depends on."""
    blocks = [(entry, block) for entry, bitmap in bitmaps_loaded(prepared, base).items() for stream in bitmap["streams"]
              for block in stream if block[0] == kind]
    return max(blocks, key=lambda found: found[1][3] - found[1][2], default=None)


def damaged(data, block):
    """winCode's file with one bit changed: in a block that is not compressed, a bit of its first pixel, and in a compressed one the
    bit in the middle of its content."""
    kind, _, content, end = block
    data = bytearray(data)
    data[content if kind == "bvx-" else (content + end) // 2] ^= 1
    return bytes(data)


# The judgement. It needs what a run saved, and no Mac.

UNSEEN = {"(answer)", "scale", "(form)"}        # with one of these, the loader showed nothing of the rendition that was asked for


def differs(field, source, got, same=None):
    return {"field": field, "source": source, "found": got, "same": same or str(got)}


@functools.lru_cache(maxsize=None)
def expected(path):
    return source_pixels(path)


def against_source(load, answer, folder):
    """How one answer of the app differs from the load's source, as {field, source, found}."""
    if answer["state"] != "loaded":
        return [differs("(answer)", "loaded", " ".join(filter(None, (answer["state"], answer.get("why")))), answer["state"])]
    if load["kind"] == "colour":
        got = [float(text) for text in answer["components"]]
        return [differs("components", load["source"], got)] if got != load["source"] else []
    if answer["scale"] != load["scale"]:
        return [differs("scale", load["scale"], answer["scale"])]
    width, height, want = expected(load["source"])
    if (answer["width"], answer["height"]) != (width, height):
        return [differs("size", f"{width} x {height}", f"{answer['width']} x {answer['height']}")]
    got = loaded_pixels(answer, folder)
    if got is None:
        return [differs("(form)", "a bitmap that this can read", {k: v for k, v in answer.items() if k != "number"})]
    if got == want:
        return []
    wrong = [i for i in range(0, len(want), 4) if got[i:i + 4] != want[i:i + 4]]
    first = wrong[0] // 4
    return [differs("pixels", list(want[4 * first:4 * first + 4]), f"{list(got[4 * first:4 * first + 4])} at {first % width}, "
                    f"{first // width} (premultiplied r, g, b, a), the first of {len(wrong)} of {width * height} pixels",
                    hashlib.sha256(got).hexdigest())]


def loaded_pixels(answer, folder):
    """The bitmap's own pixels. Where its form is unknown, those that the app drew, but only when drawing converts no colour."""
    raw, drawn = (folder / f"{answer['number']}.{kind}" for kind in ("raw", "drawn"))
    pixels = bitmap_pixels(answer, raw.read_bytes()) if raw.is_file() else None
    if pixels is None and drawn.is_file() and answer["colour_space"] == "kCGColorSpaceSRGB":
        return drawn.read_bytes()
    return pixels


def judge_load(load, ours, theirs, folders):
    """One load's differences: (those that count against winCode, those set aside, whether neither file showed it). A difference
    from the source that actool's file has too, the very same, does not count. Neither does one that only actool's file has."""
    mine, its = against_source(load, ours, folders[0]), against_source(load, theirs, folders[1])
    same = {(d["field"], d["same"]) for d in mine} & {(d["field"], d["same"]) for d in its}
    actools = {d["field"]: d["found"] for d in its}

    def line(d, wincode, actool, **more):
        return {"entry": load["entry"], "field": d["field"], "source": d["source"], "wincode": wincode, "actool": actool, **more}
    counted = [line(d, d["found"], actools.get(d["field"], "as the source")) for d in mine if (d["field"], d["same"]) not in same]
    aside = [line(d, d["found"], d["found"], why="both files, in the same way") for d in mine if (d["field"], d["same"]) in same]
    aside += [line(d, next((m["found"] for m in mine if m["field"] == d["field"]), "as the source"), d["found"], why="actool's file")
              for d in its if (d["field"], d["same"]) not in same]
    if ours["state"] == theirs["state"] == "loaded" and ours["colour_space"] != theirs["colour_space"]:
        counted.append({"entry": load["entry"], "field": "colour space", "source": None, "wincode": ours["colour_space"],
                        "actool": theirs["colour_space"]})
    unseen = all(any(d["field"] in UNSEEN for d in side) for side in (mine, its))
    return counted, aside, unseen


def loose_problems(name, data):
    """What is wrong with a loose icon PNG of winCode's: it has to be a whole, standard PNG of the size that its name says."""
    try:
        (width, height, *_), _, _ = png_rows(data)
    except (ValueError, KeyError, struct.error, zlib.error) as error:
        return [differs("a sound PNG", "yes", str(error))]
    points, scale = re.search(r"([\d.]+)x[\d.]+@(\d)x", name).groups()
    size = round(float(points) * int(scale))
    return [] if (width, height) == (size, size) else [differs("size", f"{size} x {size}", f"{width} x {height}")]


class Judge:
    def __init__(self, prepared, out):
        self.prepared, self.out = Path(prepared).resolve(), Path(out).resolve()
        self.plan = json.loads((self.prepared / "catalogs.json").read_text(encoding="utf-8"))
        self.saved = json.loads((self.out / "saved.json").read_text(encoding="utf-8"))
        self.answers = {group: {(a["catalog"], a["entry"]): a for a in answers} for group, answers in self.saved["answers"].items()}
        self.results = {"format": 1, "controls": [], "catalogs": [], "loaded": {kind: [] for kind in TO_LOAD},
                        **{key: self.saved[key] for key in ("versions", "simulator", "stopped", "home_screens")}}

    def catalog(self, catalog, group="wincode"):
        """The judgement of one catalog's loads, with the answers of `group` in winCode's place."""
        record = {"id": catalog["id"], "what": catalog["what"], "loads": [], "counted": [], "aside": [], "unseen": []}
        for load in loads_of(self.prepared, catalog):
            ours, theirs = (self.answers.get(g, {}).get((catalog["id"], load["entry"]), {"state": "not asked"}) for g in (group, "actool"))
            record["loads"].append(load["entry"])
            if ours["state"] == theirs["state"] == "not asked":         # the run stopped before it
                record["unseen"].append(load["entry"])
                continue
            counted, aside, unseen = judge_load(load, ours, theirs, [self.out / "loaded" / g for g in (group, "actool")])
            record["counted"] += counted
            record["aside"] += aside
            record["unseen"] += [load["entry"]] if unseen else []
        return record

    def count(self, catalog, record):
        """Count the kinds of stream in the images that the app got from winCode's file of one catalog."""
        if not (self.wincode(catalog["id"]) / "Assets.car").is_file():
            return
        try:
            bitmaps = bitmaps_loaded(self.prepared, catalog)
        except ValueError as error:
            record["counted"].append({"entry": "Assets.car", "field": "(streams)", "source": "bitmaps as the spec has them",
                                      "wincode": str(error), "actool": None})
            return
        for load in loads_of(self.prepared, catalog):
            answer = self.answers.get("wincode", {}).get((catalog["id"], load["entry"]), {})
            if load["entry"] in bitmaps and (answer.get("state"), answer.get("scale")) == ("loaded", load["scale"]):
                for kind in kinds_in(bitmaps[load["entry"]]):
                    self.results["loaded"][kind].append(f"{catalog['id']} | {load['entry']}")

    def loose(self, catalog, record):
        """The loose icon PNGs of one catalog: winCode's are checked, and how far the drawn pixels are from actool's is told."""
        record["loose"] = {}
        for path in map(self.wincode(catalog["id"]).joinpath, icon_pngs(self.wincode(catalog["id"]))):
            entry, problems = f"loose {path.name}", loose_problems(path.name, path.read_bytes())
            answers = [self.answers.get(group, {}).get((catalog["id"], entry), {"state": "not asked"}) for group in ("wincode", "actool")]
            if answers[0]["state"] == "not asked":
                record["unseen"].append(entry)
            elif answers[0]["state"] != "loaded":
                problems.append(differs("(answer)", "loaded", answers[0]["state"]))
            record["counted"] += [{"entry": entry, "field": d["field"], "source": d["source"], "wincode": d["found"], "actool": None}
                                  for d in problems]
            record["loose"][path.name] = None
            if all(a["state"] == "loaded" for a in answers) and len({(a["width"], a["height"]) for a in answers}) == 1:
                ours, theirs = ((self.out / "loaded" / group / f"{a['number']}.drawn").read_bytes()
                                for group, a in zip(("wincode", "actool"), answers))
                record["loose"][path.name] = round(sum(abs(a - b) for a, b in zip(ours, theirs)) / len(ours), 3)

    def wincode(self, id):
        return self.prepared / "wincode" / id

    def go(self):
        for catalog in self.plan["catalogs"]:
            if json.loads((self.wincode(catalog["id"]) / "result.json").read_text(encoding="utf-8"))["outcome"] == "compiled":
                record = self.catalog(catalog)
                self.count(catalog, record)
                self.loose(catalog, record)
                self.results["catalogs"].append({**record, "actool_status": self.saved["actool"].get(catalog["id"], {}).get("status")})
        self.controls()
        catalogs, controls = self.results["catalogs"], self.results["controls"]
        if self.saved["stopped"] or not all(c["noticed"] for c in controls) or not controls or any(
                c["unseen"] for c in catalogs) or not all(self.results["loaded"].values()):
            self.results["verdict"] = "broken"
        else:
            self.results["verdict"] = "different" if any(c["counted"] for c in catalogs) else "passed"
        compare.write_text(self.out / "results.json", json.dumps(self.results, indent=1, sort_keys=True) + "\n")
        compare.write_text(self.out / "report.txt", report(self.results))
        return compare.EXIT[self.results["verdict"]]

    def controls(self):
        """Files that are wrong on purpose, in the place of winCode's file of the base catalog. Each must be noticed as what it
        is, and as nothing else."""
        base = next(c for c in self.plan["catalogs"] if c["id"] == self.plan["controls"]["base"])
        for control in self.plan["controls"]["changed"]:
            got = sorted([d["entry"], d["field"]] for d in self.catalog(base, f"control-{control['id']}")["counted"])
            self.results["controls"].append({"id": control["id"], "what": control["what"], "noticed": got == sorted(control["notice"]),
                                             "must_show": control["notice"], "found": got})
        for kind in compare.KINDS:
            try:
                chosen = block_to_damage(self.prepared, base, kind)
            except ValueError:              # count() has said why
                chosen = None
            # Pixels that are not compressed are stored as they are, so one bit is one pixel. In a compressed block it can be one pixel,
            # or many, or the loader can refuse the image. So that image must differ in its pixels or not load, and no other may.
            fields = ["pixels"] if kind == "bvx-" else ["pixels", "(answer)"]
            got = [[d["entry"], d["field"]] for d in self.catalog(base, f"control-damaged-{kind}")["counted"]]
            self.results["controls"].append({
                "id": f"damaged-{kind}", "what": f"winCode's file with one bit of a {kind} block changed" + (
                    ", which is one pixel" if kind == "bvx-" else ", which can be any number of pixels"),
                "must_show": [[chosen[0], " or ".join(fields)]] if chosen else [],
                "noticed": bool(chosen) and got in [[[chosen[0], field]] for field in fields],
                "found": got if chosen else f"no image of the base has a {kind} block"})
        names = icon_pngs(self.wincode(base["id"]))
        files = [(self.wincode(base["id"]) / name).read_bytes() for name in names]
        theirs, half = self.out / base["id"] / "actool/compiled" / names[0], len(files[0]) // 2
        for id, what, data, field in [
                ("another size", "another icon's file under its name", files[1], "size"),
                ("damaged", "one byte of the file changed", files[0][:half] + bytes([files[0][half] ^ 1]) + files[0][half + 1:], "a sound PNG"),
                ("actool's own", "actool's file, which is not a standard PNG", theirs.read_bytes() if theirs.is_file() else None, "a sound PNG")]:
            got = [d["field"] for d in loose_problems(names[0], data)] if data else ["actool made none"]
            self.results["controls"].append({"id": f"loose, {id}", "what": f"{names[0]}: {what}", "must_show": [field],
                                             "noticed": got == [field], "found": got})


VERDICTS = {
    "passed": "PASSED: Apple's loader gives the source's pixels and colours from every one of winCode's files",
    "different": "DIFFERENT: from at least one of winCode's files, Apple's loader gives something else (below)",
    "broken": "BROKEN: this run proves nothing, because a control was not noticed, a rendition was seen from neither file, a kind of "
              "stream was not loaded, or the Simulator's part stopped (below)",
}


def report(results):
    def differences(side):
        return [f"  {c['id']} | {d['entry']} | {d['field']} | source {short(d['source'])} | winCode {short(d['wincode'])} | "
                f"actool {short(d['actool'])}" + (f" | {d['why']}" if "why" in d else "") for c in catalogs for d in c[side]] or ["  none"]
    catalogs, short, simulator = results["catalogs"], compare.short, results["simulator"]
    lines = [f"Verdict: {VERDICTS[results['verdict']]}"]
    lines += [f"Stopped: {results['stopped']}"] if results["stopped"] else []
    lines += ["", "Simulator: " + (f"{simulator['name']}, {simulator['runtime']}" if simulator else "none")]
    lines += [f"  did not boot: {why}" for why in simulator["not_booted"]] if simulator else []
    lines += ["", "Controls (files that are wrong on purpose; each must be noticed, as what it is and as nothing else):"]
    lines += [f"  {'noticed      ' if c['noticed'] else 'NOT NOTICED  '}{c['id']}: {c['what']}"
              + ("" if c["noticed"] else f" | must show {short(c['must_show'])} | found {short(c['found'])}") for c in results["controls"]]
    lines += ["", "What was loaded from winCode's files, by the kind of stream (images, and the first of them). None may be missing:"]
    lines += [f"  {kind}: {len(images)}, such as {images[0]}" if images else f"  MISSING  {kind}" for kind, images in results["loaded"].items()]
    lines += ["", "Differences that count (catalog | what was loaded | field | each side's value):"] + differences("counted")
    lines += ["", "Not counted against winCode, for the maintainer (the same columns, and whose it is):"] + differences("aside")
    lines += ["", "Seen from neither file (catalog | what was loaded):"]
    lines += [f"  {c['id']} | {entry}" for c in catalogs for entry in c["unseen"]] or ["  none"]
    lines += ["", "Loose icon PNGs: the mean difference of a drawn sample from actool's, of 255. Never judged:"]
    lines += [f"  {c['id']} | {name} | {'not compared' if mean is None else mean}" for c in catalogs for name, mean in c["loose"].items()]
    lines += ["", "The real icon on the home screen, for a person to look at. Never judged:"]
    lines += [f"  {side}: {what}" for side, what in sorted(results["home_screens"].items())] or ["  none"]
    lines += ["", "Catalogs (name, actool's exit code, loads, differences that count, not counted):"]
    lines += [f"  {c['id']:<28} {c['actool_status']!s:<5} {len(c['loads']):<4} {len(c['counted']):<4} {len(c['aside'])}" for c in catalogs]
    lines += ["", "Versions:"] + [f"  {name}: {value}" for name, value in results["versions"].items()]
    return "\n".join(lines) + "\n"


def judge(prepared, saved, out):
    """Judge what run() saved in the folder `saved` by the rules as they are now, into the new folder `out`."""
    if not compare.as_sealed(prepared):
        return 3
    if saved != out:
        shutil.copytree(saved, out)
    return Judge(prepared, out).go()


def run(prepared, out, actool, xcrun, recipe_path=ac.DEFAULT_RECIPE, start=compare.call, pause=3):
    """Collect every answer, then judge. `actool` and `xcrun` are command lists, and `start` runs one (compare.call(), or the
    tests' in-process stand-in). Returns the exit status."""
    if not compare.as_sealed(prepared):
        return 3
    Path(out).mkdir(parents=True, exist_ok=True)
    if not Collector(prepared, out, actool, xcrun, ac.load_recipe(recipe_path), start, pause).go():
        print("actool is not the recipe's build: nothing compiled", file=sys.stderr)
        return 3
    return judge(prepared, out, out)


# ---------------------------------------------------------------------------------------------------------------
# Self-test. Seams: source_pixels(), bitmap_pixels(), bitmaps_loaded(), damaged(), and run() and judge() with stand-ins for Apple's
# tools. No Apple tool is needed.

def png(width, height, depth, colour, rows, *chunks, filters=None):
    """A PNG from its rows, given as bytes without their filter byte. `filters` gives each row's; the rows are then as filtered."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    body = b"".join(bytes([f]) + row for f, row in zip(filters or [0] * len(rows), rows))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, depth, colour, 0, 0, 0)) + b"".join(
        chunk(*c) for c in chunks) + chunk(b"IDAT", zlib.compress(body)) + chunk(b"IEND", b"")


def test_the_pixels_of_a_source():
    # Every expected value is worked out by hand: a sample to 8 bits, then (colour x alpha + 127) / 255 without a remainder.
    solid = bytes([10, 20, 30, 255, 40, 50, 60, 255])
    trns = (b"tRNS", bytes([0, 40, 0, 50, 0, 60]))
    for name, data, want in [
        ("RGB", png(2, 1, 8, 2, [bytes([10, 20, 30, 40, 50, 60])]), solid),
        ("RGB with a tRNS colour: that pixel is clear, and its colour 0", png(2, 1, 8, 2, [bytes([10, 20, 30, 40, 50, 60])], trns),
         bytes([10, 20, 30, 255, 0, 0, 0, 0])),
        ("RGBA: 200, 100, 1 at alpha 128 are 100, 50, 1", png(1, 1, 8, 6, [bytes([200, 100, 1, 128])]), bytes([100, 50, 1, 128])),
        ("grey with alpha: 255 at 77 is 77", png(1, 1, 8, 4, [bytes([255, 77])]), bytes([77, 77, 77, 77])),
        ("grey with a tRNS level", png(2, 1, 8, 0, [bytes([9, 8])], (b"tRNS", bytes([0, 8]))), bytes([9, 9, 9, 255, 0, 0, 0, 0])),
        ("4-bit grey: 1 is 17, and a row fills whole bytes", png(3, 2, 4, 0, [b"\x1f\x00", b"\x20\x30"]),
         bytes([17, 17, 17, 255, 255, 255, 255, 255, 0, 0, 0, 255, 34, 34, 34, 255, 0, 0, 0, 255, 51, 51, 51, 255])),
        ("a 2-bit palette with a tRNS", png(2, 1, 2, 3, [b"\x40"], (b"PLTE", bytes([200, 100, 50, 1, 2, 3])), (b"tRNS", b"\x80")),
         bytes([1, 2, 3, 255, 100, 50, 25, 128])),
        ("16-bit RGB: the high byte", png(1, 1, 16, 2, [bytes([10, 10, 20, 20, 30, 30])]), bytes([10, 20, 30, 255])),
        ("the filters: Sub, Up, Average, Paeth", png(2, 5, 8, 0, [b"\x05\x05", b"\x05\x05", b"\x01\x01", b"\x01\x01", b"\x01\x01"],
                                                    filters=[0, 1, 2, 3, 4]),
         bytes(v for g in [5, 5, 5, 10, 6, 11, 4, 8, 5, 9] for v in (g, g, g, 255))),
        ("Paeth where left and corner are as near: left", png(2, 2, 8, 0, [b"\x0a\x04", b"\x0c\x01"], filters=[0, 4]),
         bytes(v for g in [10, 4, 22, 23] for v in (g, g, g, 255)))]:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.png"
            path.write_bytes(data)
            width, height = struct.unpack(">II", data[16:24])
            got = source_pixels(path)
            expect(f"source, {name}", got == (width, height, want), got)


RGB, GREY = 1, 0            # CGColorSpaceModel's numbers


def test_the_pixels_of_a_loaded_bitmap():
    def pixels(data, info, bits=32, model=RGB, width=1, height=1, row=None, component=8):
        return bitmap_pixels({"width": width, "height": height, "bits_per_component": component, "bits_per_pixel": bits,
                              "bytes_per_row": row or width * bits // 8, "bitmap_info": info, "colour_model": model}, bytes(data))
    little = 2 << 12
    for name, got, want in [
        ("B, G, R, A premultiplied, as a catalog's bitmap is stored", pixels([3, 2, 1, 9], little | 2), [1, 2, 3, 9]),
        ("B, G, R and a byte to skip: solid", pixels([3, 2, 1, 0], little | 6), [1, 2, 3, 255]),
        ("R, G, B, A premultiplied", pixels([1, 2, 3, 9], 1), [1, 2, 3, 9]),
        ("R, G, B, A, big-endian by name", pixels([1, 2, 3, 9], 4 << 12 | 1), [1, 2, 3, 9]),
        ("R, G, B, A straight: 200 at 128 is 100", pixels([200, 100, 1, 128], 3), [100, 50, 1, 128]),
        ("R, G, B", pixels([1, 2, 3], 0, bits=24), [1, 2, 3, 255]),
        ("grey and alpha", pixels([7, 9], 1, bits=16, model=GREY), [7, 7, 7, 9]),
        ("grey and a byte to skip", pixels([7, 0], 5, bits=16, model=GREY), [7, 7, 7, 255]),
        ("alpha and grey, a little-endian pair", pixels([9, 7], 1 << 12 | 1, bits=16, model=GREY), [7, 7, 7, 9]),
        ("grey alone", pixels([7], 0, bits=8, model=GREY), [7, 7, 7, 255]),
        ("a row's padding is left out", pixels([7, 8, 0, 0, 5, 6], 0, bits=8, model=GREY, width=2, height=2, row=4),
         [7, 7, 7, 255, 8, 8, 8, 255, 5, 5, 5, 255, 6, 6, 6, 255])]:
        expect(f"bitmap, {name}", got == bytes(want), got and list(got))
    for name, got in [("16 bits a component", pixels([0] * 8, 1, bits=64, component=16)), ("floating point", pixels([0] * 4, 1 << 8 | 1)),
                      ("a packed format", pixels([0] * 4, 2 << 16 | 1)), ("another colour model", pixels([0] * 4, 1, model=2)),
                      ("too few bytes", pixels([0] * 3, 1))]:
        expect(f"bitmap, {name}: not read, instead of read wrongly", got is None, got)


# Stand-ins, run as compare.py's are. A made-up Assets.car is one line of JSON, which says what the loader gives for each name and
# where the image's bitmap is, then the bitmaps as a real file holds them. The loader sees one that is not as it was made.
STUB_XCRUN = r"""import json, os, sys, zlib
mode, args = sys.argv[1], sys.argv[2:]
here = os.path.dirname(sys.argv[0])
with open(os.path.join(here, "calls.txt"), "a") as calls:
    calls.write(" ".join(args) + "\n")
def write(path, data):
    with open(path, "wb") as file:
        file.write(data)
if args[0] == "--sdk":
    if mode == "no swiftc":
        sys.exit("stub swiftc: it does not compile")
    write(args[args.index("-o") + 1], b"app")
    sys.exit(0)
if args[0] != "simctl":
    sys.exit(0)
if args[1] == "list":
    phone = lambda id: [{"name": "iPad 7", "udid": "PAD", "isAvailable": True}, {"name": "iPhone 17", "udid": id, "isAvailable": True},
                        {"name": "iPhone 17 Pro", "udid": "OTHER", "isAvailable": True}]
    runtimes = {"26-2": phone("P262"), "26-4": phone("P264"), "26-5": phone("P265")}
    for gone in {"no 26.5": ["26-5"], "no runtime": ["26-5", "26-4"]}.get(mode, []):
        del runtimes[gone]
    print(json.dumps({"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-" + k: v for k, v in runtimes.items()}}))
if args[1] == "bootstatus" and mode == "26.5 does not boot" and args[2] == "P265":
    sys.exit("stub simctl: it does not boot")
if args[1] == "io":
    if mode == "no screenshot":
        sys.exit("stub simctl: no screenshot")
    write(args[4], b"a screenshot")
if args[1] != "launch" or "--console" not in args:
    sys.exit(0)
if mode == "no app":
    sys.exit("stub simctl: the app does not start")
with open(args[-1]) as text:
    request = json.load(text)
def bitmap(number, answer, raw, drawn):
    for kind, data in (("raw", raw), ("drawn", drawn)):
        if data is not None:
            write(os.path.join(request["bitmaps"], "%d.%s" % (number, kind)), data)
    return dict(answer, state="loaded")
def load(one):
    if one["kind"] == "file":
        with open(one["path"], "rb") as file:
            data = file.read()
        width, height = (int.from_bytes(data[data.index(b"IHDR") + at:][:4], "big") for at in (4, 8))
        value = data[data.index(b"tEXt") + 4]              # the made-up picture has one level, named in a tEXt
        return bitmap(one["number"], {"scale": 2.0, "width": width, "height": height}, None, bytes([value]) * (4 * width * height))
    with open(os.path.join(one["path"], "Assets.car"), "rb") as file:
        line, _, tail = file.read().partition(b"\n")
    car = json.loads(line)
    damaged = [(name, scale) for name, scale, start, end, crc in car["bitmaps"] if zlib.crc32(tail[start:end]) != crc and mode != "sees no damage"]
    if damaged and mode == "a damaged file gives nothing":
        return {"state": "nothing"}
    if one["kind"] == "colour":
        colour = car["colours"].get(one["name"])
        return dict(colour, state="loaded") if colour else {"state": "nothing"}
    scales = car["images"].get(one["name"])
    if not scales:
        return {"state": "nothing"}
    scale = str(int(one["scale"]))
    if scale not in scales:
        scale = max(scales)
    answer = dict(scales[scale])
    raw = bytearray.fromhex(answer.pop("raw"))
    if (one["name"], int(scale)) in damaged:
        if mode == "a damaged image does not load":
            return {"state": "nothing"}
        raw[0] ^= 1
    if mode == "blind":
        raw = bytearray(len(raw))
    drawn = answer.pop("drawn", None)
    return bitmap(one["number"], dict(answer, scale=float(scale)), None if drawn else raw, bytes.fromhex(drawn) if drawn else None)
with open(request["answers"], "w") as answers:
    for one in request["loads"]:
        answers.write(json.dumps({"number": one["number"], "state": "begun"}) + "\n")
        answers.flush()
        if one["name"] == "Stops":
            sys.exit("stub app: stopped")
        answers.write(json.dumps(dict(load(one), number=one["number"])) + "\n")
"""
STUB_ACTOOL = compare.STUB_ACTOOL.replace("""    bitmaps = bytes.fromhex(stub["bitmaps"])
    with open(os.path.join(value("--compile"), "Assets.car"), "wb") as car:
        line = json.dumps({"header": stub["header"], "entries": stub["entries"], "tail": zlib.crc32(bitmaps)})
        car.write(line.encode() + b"\\n" + bitmaps)
""", """    with open(os.path.join(value("--compile"), "Assets.car"), "wb") as car:
        car.write(bytes.fromhex(stub["entries"]))
""").replace("""png.write(b"stub png")""", """png.write(bytes.fromhex(stub["png"]))""")
SRGB, TINT = "kCGColorSpaceSRGB", {"components": ["0.20000000298023224", "0.4000000059604645", "0.6000000238418579", "1.0"],
                                   "colour_space": "kCGColorSpaceExtendedSRGB"}


def photo(scale, first=0):
    """The made-up opaque picture for one scale, as RGB rows. `first` changes its first level."""
    size = 2 * scale
    rows = [bytes(v for x in range(size) for v in (40 * x, 50 * y, 7 + scale)) for y in range(size)]
    return [bytes([first]) + rows[0][1:]] + rows[1:]


def loaded(rows, **more):
    """What the loader gives for a picture of RGB rows, as a catalog stores it: B, G, R, 255."""
    raw = b"".join(bytes([row[i + 2], row[i + 1], row[i], 255]) for row in rows for i in range(0, len(row), 3))
    width = len(rows[0]) // 3
    return {"width": width, "height": len(rows), "bits_per_component": 8, "bits_per_pixel": 32, "bytes_per_row": 4 * width,
            "bitmap_info": 2 << 12 | 2, "colour_model": RGB, "colour_space": SRGB, "raw": raw.hex(), **more}


# The chunks of the base's images and of the catalog `kinds`, by name and scale: every kind of stream that a run has to load.
STREAMS = {("Photo", 1): [["bvx2"]], ("Photo", 2): [["bvxn", "bvxn"], ["bvx-"]],
           **{(name, scale): [[kind]] for name in ("Fog", "Glass", "Stone") for scale, kind in ((1, "bvx2"), (2, "bvxn"), (3, "bvx-"))}}
FORMS = {"Fog": {"pixels": b" 8AG", "opaque": False}, "Glass": {"opaque": False}, "Stone": {"pixels": b" 8AG"}}      # of the others: colour, opaque


def car(images, colours, streams=STREAMS):
    """`streams` gives an image's chunks (compare.rendition()) by its name and scale; the others are one bvx2 block. An app icon with
    a file of the same name comes first: it has every kind of block, and no app can load it by its name."""
    tail, bitmaps = compare.rendition("Photo@1x.png", 1, ["bvx2"], ["bvxn"], ["bvx-"], flags=0), []
    for name, scales in images.items():
        for scale in scales:
            one = compare.rendition(f"{name}@{scale}x.png", scale, *streams.get((name, scale), [["bvx2"]]), **FORMS.get(name, {}))
            bitmaps.append((name, scale, len(tail), len(tail) + len(one), zlib.crc32(one)))
            tail += one
    return json.dumps({"images": images, "colours": colours, "bitmaps": bitmaps}).encode() + b"\n" + tail


def loose(size, level, *first):
    """A made-up loose icon PNG of one level."""
    return png(size, size, 8, 6, [bytes([level, level, level, 255]) * size] * size, *first, (b"tEXt", bytes([level])))


def cgbi(data):
    """The same with the chunk before IHDR that actool's files have."""
    return data[:8] + struct.pack(">I4s4sI", 4, b"CgBI", b"\x50\0\x20\x06", zlib.crc32(b"CgBI\x50\0\x20\x06")) + data[8:]


LOOSE = {"AppIcon60x60@2x.png": 120, "AppIcon76x76@2x~ipad.png": 152}


class World:
    """A prepared folder in a temporary place, with the stand-ins: add() a catalog, go() for a run."""

    def __init__(self, tmp):
        self.tmp, self.prepared, self.out = Path(tmp), Path(tmp) / "prepared", Path(tmp) / "out"
        self.catalogs, self.controls, self.tools = [], None, {}
        for name, text in (("actool", STUB_ACTOOL), ("xcrun", STUB_XCRUN)):
            (self.tmp / f"stub_{name}.py").write_text(text, encoding="utf-8")
            self.tools[name] = [sys.executable, "-I", str(self.tmp / f"stub_{name}.py")]

    def sources(self, folder, images, colours, actools, kind, status=0):
        """A catalog's own files, and beside them what the stand-in actool makes of them."""
        root = self.prepared / "catalogs" / folder / "Assets.xcassets"
        for name, scales in images.items():
            write(root / f"{name}.imageset/Contents.json", {"images": [{"idiom": "universal", "scale": "3x"}] + [
                {"filename": f"{name}@{scale}x.png", "idiom": "universal", "scale": f"{scale}x"} for scale in scales]})
            for scale, rows in scales.items():
                (root / f"{name}.imageset/{name}@{scale}x.png").write_bytes(png(len(rows[0]) // 3, len(rows), 8, 2, rows))
        for name, parts in colours.items():
            write(root / f"{name}.colorset/Contents.json", {"colors": [{"idiom": "universal", "color": {
                "color-space": "srgb", "components": dict(zip(("red", "green", "blue", "alpha"), parts))}}]})
        write(root / "stub.json", {"entries": actools.hex(), "status": status, "png": "", "plist": {}, "pngs": [],
                                   **({"pngs": list(LOOSE), "png": cgbi(loose(120, 13)).hex()} if kind == "app" else {})})

    def add(self, id, images=None, colours=None, wincode=None, actool=None, kind="bundle", outcome="compiled", status=0, streams=STREAMS):
        """One catalog of `images` ({name: {scale: rows}}) and `colours` (their texts). `wincode` and `actool` are what the
        loader gives for each side's file: what the sources say, unless given."""
        images, colours = images or {}, colours or {}
        right = car({name: {scale: loaded(rows) for scale, rows in scales.items()} for name, scales in images.items()},
                    {name: TINT for name in colours}, streams)
        self.sources(id, images, colours, actool or right, kind, status)
        self.catalogs.append({"id": id, "kind": kind, "what": f"what {id} is", "base": None, "devices": ["iphone", "ipad"],
                              "minimum": "15.0", "region": "en", "app_icon": "AppIcon" if kind == "app" else None,
                              "folder": id, "expect": "compiled"})
        self.wincode(id, wincode or right, kind, outcome)

    def wincode(self, id, data, kind="bundle", outcome="compiled"):
        write(self.prepared / "wincode" / id / "result.json", {"outcome": outcome})
        if outcome == "compiled":
            (self.prepared / "wincode" / id / "Assets.car").write_bytes(data)
            (self.prepared / "wincode" / id / "partial-Info.plist").write_bytes(plistlib.dumps({"CFBundleIcons": {}}))
            for name, size in LOOSE.items() if kind == "app" else ():
                (self.prepared / "wincode" / id / name).write_bytes(loose(size, 10))

    def add_base(self, streams={}):
        """The catalog that the controls change, with winCode's files for the changed copies. `streams` changes some of STREAMS."""
        images = {"Photo": {1: photo(1), 2: photo(2)}}
        self.add("base", images, {"Tint": ("0.200", "0.400", "0.600", "1.000")}, kind="app", streams={**STREAMS, **streams})
        self.add("kinds", {name: {scale: photo(scale) for scale in (1, 2, 3)} for name in FORMS})
        tint = {"Tint": TINT}
        self.wincode("one-pixel", car({"Photo": {1: loaded(photo(1)), 2: loaded(photo(2, first=1))}}, tint))
        self.wincode("no-2x", car({"Photo": {1: loaded(photo(1))}}, tint))
        self.wincode("no-colour", car({"Photo": {1: loaded(photo(1)), 2: loaded(photo(2))}}, {}))
        self.controls = {"base": "base", "changed": [
            {"id": "one-pixel", "folder": "x", "what": "one level of one pixel", "notice": [["image Photo 2x", "pixels"]]},
            {"id": "no-2x", "folder": "x", "what": "the 2x image is missing", "notice": [["image Photo 2x", "scale"]]},
            {"id": "no-colour", "folder": "x", "what": "the colour is missing", "notice": [["colour Tint", "(answer)"]]}]}

    def go(self, mode="", actool="", start=compare.in_process):
        if not self.controls:
            self.add_base()
        write(self.prepared / "catalogs.json", {"format": 1, "controls": self.controls, "catalogs": self.catalogs})
        compare.seal(self.prepared)
        self.status = run(self.prepared, self.out, self.tools["actool"] + [actool], self.tools["xcrun"] + [mode], start=start, pause=0)
        return self.read(self.out)

    def read(self, out):
        if (out / "results.json").is_file():
            self.results = json.loads((out / "results.json").read_text(encoding="utf-8"))
            self.report = (out / "report.txt").read_text(encoding="utf-8")
            self.by_id = {c["id"]: c for c in self.results["catalogs"]}
        return self

    def calls(self, *words):
        """The calls of the stand-in xcrun that hold every one of `words`."""
        return [line for line in (self.tmp / "calls.txt").read_text().splitlines() if all(word in line for word in words)]


def write(path, data):
    compare.write_text(path, json.dumps(data))


def world(function):
    def test():
        with tempfile.TemporaryDirectory() as tmp:
            function(World(tmp))
    test.__name__ = function.__name__
    return test


def found(record, side="counted"):
    return [(d["entry"], d["field"]) for d in record[side]]


@world
def test_equal_files_pass_and_everything_was_loaded_from_both(w):
    w.add("two", {"Photo": {3: photo(3)}}, {"Tint": ("0.200", "0.400", "0.600", "1.000")})
    w.add("refused", outcome="out_of_scope")
    w.add("empty")
    (w.prepared / "wincode/empty/Assets.car").unlink()          # as for a catalog whose sets name no file
    w.go()
    expect("exit 0 and the verdict passed", (w.status, w.results["verdict"]) == (0, "passed"), w.report)
    expect("every image at each scale it has, and every colour", {id: c["loads"] for id, c in w.by_id.items()} == {
        "base": ["image Photo 1x", "image Photo 2x", "colour Tint"], "kinds": [f"image {n} {s}x" for n in FORMS for s in (1, 2, 3)],
        "empty": [], "two": ["image Photo 3x", "colour Tint"]}, w.by_id)
    expect("nothing differs on any side", not any(c[side] for c in w.results["catalogs"] for side in ("counted", "aside", "unseen")))
    expect("the app is built once, for the Simulator", len(w.calls("swiftc", "-target arm64-apple-ios15.0-simulator")) == 1)
    expect("it ran on the runtime of the recipe's SDK", w.results["simulator"]["runtime"].endswith("iOS-26-5")
           and w.results["simulator"]["name"] == "iPhone 17", w.results["simulator"])


@world
def test_whose_difference_it_is(w):
    right, wrong, worse = (loaded(rows) for rows in (photo(1), photo(1, first=9), photo(1, first=99)))
    one = {"Photo": {1: photo(1)}}
    w.add("ours", one, wincode=car({"Photo": {1: wrong}}, {}))
    w.add("theirs", one, actool=car({"Photo": {1: wrong}}, {}))
    w.add("both the same", one, wincode=car({"Photo": {1: wrong}}, {}), actool=car({"Photo": {1: wrong}}, {}))
    w.add("both, each its own", one, wincode=car({"Photo": {1: wrong}}, {}), actool=car({"Photo": {1: worse}}, {}))
    w.go()
    ours = w.by_id["ours"]["counted"]
    expect("winCode's own difference counts, with the source's pixel and winCode's", found(w.by_id["ours"]) == [("image Photo 1x", "pixels")]
           and ours[0]["source"] == [0, 0, 8, 255] and ours[0]["wincode"].startswith("[9, 0, 8, 255] at 0, 0 ")
           and ours[0]["actool"] == "as the source" and "of 1 of 4 pixels" in ours[0]["wincode"], ours)
    expect("one that only actool has is set aside, on its own", (found(w.by_id["theirs"]), found(w.by_id["theirs"], "aside")) == (
        [], [("image Photo 1x", "pixels")]) and w.by_id["theirs"]["aside"][0]["wincode"] == "as the source", w.by_id["theirs"])
    expect("the very same one in both files does not count", (found(w.by_id["both the same"]), found(w.by_id["both the same"], "aside")) == (
        [], [("image Photo 1x", "pixels")]), w.by_id["both the same"])
    expect("a different one in each file counts", found(w.by_id["both, each its own"]) == [("image Photo 1x", "pixels")],
           w.by_id["both, each its own"])
    expect("exit 1 and the verdict different", (w.status, w.results["verdict"]) == (1, "different"))
    counted, aside = w.report.index("Differences that count"), w.report.index("Not counted against")
    expect("the report keeps the two apart", counted < w.report.index("ours | image Photo 1x | pixels") < aside
           < w.report.index("theirs | image Photo 1x | pixels"), w.report)


@world
def test_what_only_actools_file_has_wrong_does_not_fail_the_run(w):
    w.add("theirs", {"Photo": {1: photo(1)}}, actool=car({"Photo": {1: loaded(photo(1, first=9))}}, {}))
    w.add("no file", {"Photo": {1: photo(1)}}, status=1)
    w.go()
    expect("exit 0", w.status == 0, w.report)
    expect("a catalog that actool refuses is compared with its source alone", found(w.by_id["no file"], "aside") == [
        ("image Photo 1x", "(answer)")] and w.by_id["no file"]["actool_status"] == 1, w.by_id["no file"])
    expect("the report says it for the maintainer", "theirs | image Photo 1x | pixels" in w.report)


@world
def test_every_kind_of_difference_is_named(w):
    rows, tint = photo(1), {"Tint": ("0.200", "0.400", "0.600", "1.000")}
    for id, given in {
        "nothing": {}, "size": {1: loaded([row + row[:3] for row in rows])}, "scale": {2: loaded(rows)},
            "form": {1: loaded(rows, bits_per_component=16, colour_space="another")},
            "space": {1: loaded(rows, colour_space="kCGColorSpaceDisplayP3")}}.items():
        w.add(id, {"Photo": {1: rows}}, wincode=car({"Photo": given}, {}))
    w.add("colour", colours=tint, wincode=car({}, {"Tint": {**TINT, "components": ["0.2"] + TINT["components"][1:]}}))
    w.go()
    got = {id: [d["field"] for d in c["counted"]] for id, c in w.by_id.items()}
    expect("each by its name", got == {"nothing": ["(answer)"], "size": ["size"], "scale": ["scale"], "form": ["(form)", "colour space"],
                                       "space": ["colour space"], "colour": ["components"], "base": [], "kinds": []}, got)
    expect("a colour with both values, to the last digit", w.by_id["colour"]["counted"][0]["wincode"][0] == 0.2
           and w.by_id["colour"]["counted"][0]["source"][0] == 0.20000000298023224, w.by_id["colour"]["counted"])


@world
def test_a_bitmap_of_an_unknown_form_is_read_as_it_was_drawn(w):
    rows = photo(1)
    pixels = b"".join(row[i:i + 3] + b"\xff" for row in rows for i in (0, 3))
    w.add("drawn", {"Photo": {1: rows}}, actool=car({"Photo": {1: loaded(rows, bits_per_component=16, drawn=pixels.hex())}}, {}))
    w.go()
    expect("no difference", w.status == 0 and w.by_id["drawn"]["aside"] == [], w.by_id["drawn"])


@world
def test_a_rendition_seen_from_neither_file_makes_the_run_broken(w):
    nothing = car({}, {})
    w.add("unseen", {"Photo": {1: photo(1)}}, wincode=nothing, actool=nothing)
    w.go()
    expect("exit 4, and it is named", w.status == 4 and w.by_id["unseen"]["unseen"] == ["image Photo 1x"]
           and "unseen | image Photo 1x" in w.report, w.report)


@world
def test_an_app_that_stops_at_one_load_answers_the_others(w):
    rows = {"Photo": {1: photo(1)}, "Stops": {1: photo(1)}, "Then": {1: photo(1)}}
    w.add("stops", rows)
    w.go()
    answers = {(a["catalog"], a["entry"]): a["state"] for a in json.loads((w.out / "saved.json").read_text())["answers"]["wincode"]}
    expect("the load where it stopped has that as its answer", answers[("stops", "image Stops 1x")] == "the app stopped", answers)
    expect("the loads after it are answered", answers[("stops", "image Then 1x")] == "loaded")
    expect("it was started again for the rest only", json.loads((w.out / "loaded/wincode/request-2.json").read_text())["loads"][0]["name"] == "Then")


@world
def test_the_controls_are_noticed_and_reported(w):
    w.go()
    got = {c["id"]: (c["noticed"], c["found"]) for c in w.results["controls"]}
    expect("each as what it is", got == {
        "one-pixel": (True, [["image Photo 2x", "pixels"]]), "no-2x": (True, [["image Photo 2x", "scale"]]),
        "no-colour": (True, [["colour Tint", "(answer)"]]), "damaged-bvx2": (True, [["image Photo 1x", "pixels"]]),
        "damaged-bvxn": (True, [["image Photo 2x", "pixels"]]), "damaged-bvx-": (True, [["image Photo 2x", "pixels"]]),
        "loose, another size": (True, ["size"]), "loose, damaged": (True, ["a sound PNG"]),
        "loose, actool's own": (True, ["a sound PNG"])}, got)
    expect("the report lists them", all(f"noticed      {id}: " in w.report for id in got), w.report)


@world
def test_a_control_that_is_not_noticed_makes_the_run_broken(w):
    w.add_base()
    w.controls["changed"][0]["notice"] = [["image Photo 1x", "pixels"]]
    w.go()
    expect("noticed as something else: exit 4", (w.status, w.results["verdict"]) == (4, "broken")
           and "NOT NOTICED  one-pixel" in w.report, w.report)


@world
def test_what_a_damaged_block_must_show(w):
    def noticed(mode):
        shutil.rmtree(w.out, ignore_errors=True)
        w.go(mode)
        return {c["id"]: c["noticed"] for c in w.results["controls"] if c["id"].startswith("damaged")}
    got = noticed("a damaged image does not load")
    expect("an image that does not load is what a bit in a compressed block may do, but not a bit of a pixel", (w.status, got) == (
        4, {"damaged-bvx2": True, "damaged-bvxn": True, "damaged-bvx-": False}), w.report)
    for mode in "sees no damage", "a damaged file gives nothing":
        got = noticed(mode)
        expect(f"a loader that {mode}: exit 4, and each is named", w.status == 4 and got == {
            f"damaged-{kind}": False for kind in ("bvx2", "bvxn", "bvx-")} and w.report.count("NOT NOTICED  damaged-") == 3, w.report)


def test_a_kind_that_no_image_of_the_base_has_makes_the_run_broken():
    for kind, chunks in (("bvxn", [["bvx-"]]), ("bvx-", [["bvxn"]])):
        with tempfile.TemporaryDirectory() as tmp:
            w = World(tmp)
            w.add_base({("Photo", 2): chunks})
            w.go()
            expect(f"no image with a {kind} block, though the app icon has one: exit 4, and the control says so", w.status == 4 and [
                line.split(" | found ")[1] for line in w.report.splitlines() if "NOT NOTICED" in line] == [
                    f"no image of the base has a {kind} block"], w.report)


@world
def test_every_kind_of_stream_has_to_be_loaded(w):
    w.go()
    lines = w.report.split("What was loaded from winCode's files")[1].split("\n\n")[0].splitlines()[1:]
    expect("the report counts the images of each kind, with one of them", w.status == 0 and len(lines) == 15 and {
        "  bvx2, colour, opaque: 1, such as base | image Photo 1x", "  bvx-, grey, opaque: 1, such as kinds | image Stone 3x",
        "  a stream of more than one block: 1, such as base | image Photo 2x",
        "  an image in one stream, without chunks: 10, such as base | image Photo 1x"} <= set(lines), w.report)
    images = {"base": {"Photo": (1, 2)}, "kinds": {name: (1, 2, 3) for name in FORMS}}

    def missing(changes, twice=None, answer=None):
        """The kinds that the same answers lack, with the chunks of some images changed, one bitmap there twice, or an answer changed."""
        for id, scales in images.items():
            path = w.prepared / "wincode" / id / "Assets.car"
            path.write_bytes(car({name: dict.fromkeys(s) for name, s in scales.items()}, {}, {**STREAMS, **changes}) + (twice or b""))
        compare.seal(w.prepared)
        saved = json.loads((w.out / "saved.json").read_text(encoding="utf-8"))
        for one in saved["answers"]["wincode"]:
            one.update(answer.get((one["catalog"], one["entry"]), {}) if answer else {})
        with tempfile.TemporaryDirectory() as tmp:
            shutil.copytree(w.out, Path(tmp) / "saved")
            write(Path(tmp) / "saved/saved.json", saved)
            status = judge(w.prepared, Path(tmp) / "saved", Path(tmp) / "again")
            w.read(Path(tmp) / "again")
        expect("a missing kind makes the run broken, and none does not", (status == 4) == ("MISSING" in w.report), w.report)
        return [line.split("MISSING  ")[1] for line in w.report.splitlines() if "MISSING  " in line]
    expect("none, with every kind there", missing({}) == [], w.report)
    several, mixed, alone = "a stream of more than one block", "an image with blocks of different kinds", "an image in one stream, without chunks"
    form = {"Fog": "grey, with transparency", "Glass": "colour, with transparency", "Stone": "grey, opaque"}
    for changes, want in [
            ({("Photo", 1): [["bvxn"]]}, ["bvx2, colour, opaque"]), ({("Photo", 2): [["bvx-", "bvx-"], ["bvx2"]]}, ["bvxn, colour, opaque"]),
            ({("Photo", 2): [["bvxn", "bvxn"], ["bvx2"]]}, ["bvx-, colour, opaque"]), ({("Photo", 2): [["bvxn"], ["bvx-"]]}, [several]),
            ({("Photo", 2): [["bvxn", "bvxn"], ["bvxn"]]}, ["bvx-, colour, opaque", mixed]),
            ({key: chunks * 2 for key, chunks in STREAMS.items()}, [alone]),
            *(({(name, scale): [[other]]}, [f"{kind}, {form[name]}"]) for name in form for scale, kind, other in (
                (1, "bvx2", "bvxn"), (2, "bvxn", "bvx-"), (3, "bvx-", "bvx2")))]:
        got = missing(changes)
        expect(f"without it, missing: {'; '.join(want)}", got == want, got)
    got = missing({}, answer={("kinds", "image Stone 3x"): {"state": "nothing"}, ("kinds", "image Fog 2x"): {"scale": 3.0}})
    expect("an image that did not load, or came at another scale, does not count", got == ["bvxn, grey, with transparency", "bvx-, grey, opaque"], got)
    got = missing({}, twice=compare.rendition("Stone@3x.png", 3, ["bvx-"], **FORMS["Stone"]))
    expect("an image that two bitmaps fit is not guessed", got == ["bvx-, grey, opaque"], got)
    got = missing({("Glass", 1): [["bvx2"]]}, twice=compare.rendition("x.png", 1, ["bvx-"])[:-4])
    expect("a file whose streams are not sound counts against winCode, and nothing of it is counted as loaded", len(got) == 15 and [
        (d["entry"], d["field"]) for d in w.by_id["kinds"]["counted"]] == [("Assets.car", "(streams)")], w.report)


@world
def test_the_block_that_is_damaged(w):
    w.add_base({("Photo", 1): [["bvx2"], ["bvxn", "bvxn"], ["bvx-"]], ("Photo", 2): [["bvxn"], ["long bvx-"]]})
    w.go()
    got = {c["id"]: c["must_show"] for c in w.results["controls"] if c["id"].startswith("damaged")}
    expect("the longest one of its kind, and the first of two as long", w.status == 0 and got == {
        "damaged-bvx2": [["image Photo 1x", "pixels or (answer)"]], "damaged-bvxn": [["image Photo 1x", "pixels or (answer)"]],
        "damaged-bvx-": [["image Photo 2x", "pixels"]]}, w.report)


@world
def test_an_image_is_found_by_its_scale_and_as_much_of_its_files_name_as_the_header_holds(w):
    name = "n" * 127 + ".png"
    root = w.prepared / "catalogs/long/Assets.xcassets/A.imageset"
    write(root / "Contents.json", {"images": [{"filename": name, "idiom": "universal", "scale": scale} for scale in ("1x", "2x")]})
    (root / name).write_bytes(b"")
    write(w.prepared / "wincode/long/result.json", {})
    (w.prepared / "wincode/long/Assets.car").write_bytes(compare.rendition(name, 1, ["bvxn"]) + compare.rendition(name, 2, ["bvx-"]))
    got = bitmaps_loaded(w.prepared, {"id": "long", "folder": "long"})
    expect("its first 127 bytes, and each of two scales of one file", {entry: b["streams"][0][0][0] for entry, b in got.items()} == {
        "image A 1x": "bvxn", "image A 2x": "bvx-"}, got)


def test_the_bit_that_is_changed():
    data = compare.rendition("a.png", 1, ["bvx2"], ["bvxn"], ["bvx-"])
    for block in (stream[0] for stream in compare.bitmaps_of(data)[0]["streams"]):
        kind, _, content, end = block
        wrong = [(i, a ^ b) for i, (a, b) in enumerate(zip(data, damaged(data, block))) if a != b]
        expect(f"{kind}: one bit, behind the block's header" + (", in its first pixel" if kind == "bvx-" else ""), wrong[0][1] == 1 and len(
            wrong) == 1 and content <= wrong[0][0] < (content + 4 if kind == "bvx-" else end), wrong)


@world
def test_a_control_without_a_file_makes_the_run_broken(w):
    w.add_base()
    (w.prepared / "wincode/no-2x/Assets.car").unlink()
    w.go()
    expect("exit 4, with the reason, and everything before it is judged", w.status == 4 and "FileNotFoundError" in w.report
           and w.results["controls"][0]["noticed"] and w.by_id["base"]["counted"] == [], w.report)


@world
def test_an_app_that_sees_nothing_right_makes_the_run_broken(w):
    w.go("blind")
    expect("exit 4", w.status == 4 and not w.results["controls"][0]["noticed"], w.report)


@world
def test_the_older_runtime_is_used_when_the_first_is_missing(w):
    w.go("no 26.5")
    expect("the run passes on iOS 26.4", w.status == 0 and w.results["simulator"]["runtime"].endswith("iOS-26-4"), w.results["simulator"])
    expect("and the report says so", "iOS-26-4" in w.report)


@world
def test_the_older_runtime_is_used_when_the_first_does_not_boot(w):
    w.go("26.5 does not boot")
    expect("the run passes on iOS 26.4, and says why", w.status == 0 and w.results["simulator"]["runtime"].endswith("iOS-26-4")
           and "it does not boot" in w.results["simulator"]["not_booted"][0], w.results["simulator"])


def test_a_simulators_part_that_cannot_run_makes_the_run_broken():
    for mode, why in (("no runtime", "no iPhone with iOS-26-5 or iOS-26-4"), ("no swiftc", "it does not compile"), ("no app", "does not start")):
        with tempfile.TemporaryDirectory() as tmp:
            w = World(tmp).go(mode)
            expect(f"{mode}: exit 4, with the reason in the report", w.status == 4 and why in w.report, w.report)
            expect(f"{mode}: what was never asked is unseen, not a difference", w.by_id["base"]["counted"] == [] and {
                "image Photo 1x", "loose AppIcon60x60@2x.png"} <= set(w.by_id["base"]["unseen"]), w.by_id["base"])


@world
def test_the_loose_icon_pngs(w):
    for id in "sound", "wrong":
        w.add(id, {"Photo": {1: photo(1)}}, kind="app")
    small, large = LOOSE
    path = w.prepared / "wincode/wrong"
    (path / small).write_bytes(loose(119, 10))
    (path / large).write_bytes(loose(152, 10)[:-20])
    w.go()
    got = {id: [(d["entry"], d["field"]) for d in w.by_id[id]["counted"]] for id in ("sound", "wrong")}
    expect("size, and being a whole standard PNG, count", got == {"sound": [], "wrong": [(f"loose {small}", "size"), (
        f"loose {large}", "a sound PNG")]}, got)
    expect("how far it is from actool's is only reported", w.by_id["sound"]["loose"] == {small: 3.0, large: None},
           w.by_id["sound"]["loose"])
    expect("in the report too", f"sound | {small} | 3.0" in w.report, w.report)


@world
def test_the_home_screens_are_kept_and_never_judged(w):
    w.go()
    expect("one of each side's icon", all((w.out / f"home-screen-{side}.png").is_file() for side in ("wincode", "actool")))
    expect("each app was installed", len(w.calls("simctl install", "org.wincode.icon")) == 2)
    with tempfile.TemporaryDirectory() as tmp:
        without = World(tmp).go("no screenshot")
        expect("a run without them passes, and says so", without.status == 0 and "none: simctl screenshot" in without.report, without.report)


@world
def test_saved_answers_are_judged_again_without_apples_tools(w):
    w.add("ours", {"Photo": {1: photo(1)}}, wincode=car({"Photo": {1: loaded(photo(1, first=9))}}, {}))
    first = w.go().results
    status = judge(w.prepared, w.out, w.tmp / "again")
    expect("the same status and the same results", status == w.status == 1 and w.read(w.tmp / "again").results == first)


@world
def test_nothing_is_compiled_with_another_actool_or_another_folder(w):
    expect("another build of actool: exit 3", w.go(actool="other build").status == 3)
    (w.prepared / "wincode/base/Assets.car").write_bytes(b"other")
    expect("a folder that is not as it was sealed: exit 3", judge(w.prepared, w.out, w.out) == 3)


@world
def test_the_command_line(w):
    w.go()
    done = subprocess.run([sys.executable, "-B", str(HERE / "compare_simulator.py"), "judge", "--prepared", str(w.prepared), "--saved",
                           str(w.out), "--out", str(w.tmp / "again")], capture_output=True, encoding="utf-8")
    expect("judge prints the report and gives the status", done.returncode == 0 and done.stdout.startswith("Verdict: PASSED"),
           done.stdout + done.stderr)


TESTS = [test_the_pixels_of_a_source, test_the_pixels_of_a_loaded_bitmap,
         test_equal_files_pass_and_everything_was_loaded_from_both, test_whose_difference_it_is,
         test_what_only_actools_file_has_wrong_does_not_fail_the_run, test_every_kind_of_difference_is_named,
         test_a_bitmap_of_an_unknown_form_is_read_as_it_was_drawn, test_a_rendition_seen_from_neither_file_makes_the_run_broken,
         test_an_app_that_stops_at_one_load_answers_the_others, test_the_controls_are_noticed_and_reported,
         test_a_control_that_is_not_noticed_makes_the_run_broken, test_what_a_damaged_block_must_show,
         test_a_kind_that_no_image_of_the_base_has_makes_the_run_broken, test_every_kind_of_stream_has_to_be_loaded,
         test_the_block_that_is_damaged,
         test_an_image_is_found_by_its_scale_and_as_much_of_its_files_name_as_the_header_holds,
         test_the_bit_that_is_changed,
         test_a_control_without_a_file_makes_the_run_broken, test_an_app_that_sees_nothing_right_makes_the_run_broken,
         test_the_older_runtime_is_used_when_the_first_is_missing, test_the_older_runtime_is_used_when_the_first_does_not_boot,
         test_a_simulators_part_that_cannot_run_makes_the_run_broken, test_the_loose_icon_pngs,
         test_the_home_screens_are_kept_and_never_judged, test_saved_answers_are_judged_again_without_apples_tools,
         test_nothing_is_compiled_with_another_actool_or_another_folder, test_the_command_line]


def self_test():
    for test in TESTS:
        try:
            test()
        except Exception as error:  # a test that cannot run is a failure, not a stop of the others
            expect(f"{test.__name__} runs", False, f"{type(error).__name__}: {error}")
    print("self-test:", "FAILED" if compare.FAILURES else "passed")
    return 1 if compare.FAILURES else 0


def main(argv):
    sys.stdout.reconfigure(encoding="utf-8")        # a catalog's name need not be ASCII, and Windows' console default is not UTF-8
    if argv == ["--self-test"]:
        return self_test()
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    collect, again = commands.add_parser("run"), commands.add_parser("judge")
    collect.add_argument("--actool", help="default: the selected Xcode's actool")
    collect.add_argument("--xcrun", default="xcrun")
    again.add_argument("--saved", required=True)
    for command in collect, again:
        command.add_argument("--prepared", required=True)
        command.add_argument("--out", required=True)
    opts = parser.parse_args(argv)
    status = judge(opts.prepared, opts.saved, opts.out) if opts.command == "judge" else run(
        opts.prepared, opts.out, shlex.split(opts.actool) if opts.actool else [ac.default_actool()], shlex.split(opts.xcrun))
    if (Path(opts.out) / "report.txt").is_file():
        print((Path(opts.out) / "report.txt").read_text(encoding="utf-8"))
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
