#!/usr/bin/env python3
"""rich_catalog.py: write a generic asset catalog with what real packages' catalogs have and the capture's probe lacks.

  rich_catalog.py DEST          writes DEST/Assets.xcassets
  rich_catalog.py --self-test

Contents (ADR-0016, section 12): an SVG image set and a PDF image set that preserve their vectors, an image set at
1x, 2x and 3x, and a colour set with a dark variant. Everything is generated here: no art, no text, no one's files.
"""
import json
import struct
import sys
import tempfile
import zlib
from pathlib import Path

INFO = {"author": "xcode", "version": 1}


def write_json(path, data):
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def png(path, size, rgba):
    """A plain size x size RGBA PNG of one colour."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + bytes(rgba) * size for _ in range(size))
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
                           + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def pdf(path):
    """A one-page 24 x 24 PDF with one filled rectangle; the cross-reference table is computed, not written by hand."""
    content = b"0.2 0.4 0.6 rg 2 2 20 20 re f\n"
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 24 24] /Contents 4 0 R /Resources << >> >>",
        b"<< /Length %d >>\nstream\n" % len(content) + content + b"endstream",
    ]
    out = b"%PDF-1.4\n"
    offsets = []
    for number, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    out += b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, xref)
    Path(path).write_bytes(out)


def write_catalog(dest):
    catalog = Path(dest) / "Assets.xcassets"
    write_json(catalog / "Contents.json", {"info": INFO})

    svg = catalog / "VectorSvg.imageset"
    write_json(svg / "Contents.json", {"images": [{"filename": "vector.svg", "idiom": "universal"}], "info": INFO,
                                       "properties": {"preserves-vector-representation": True}})
    (svg / "vector.svg").write_text('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
                                    '<circle cx="12" cy="12" r="10" fill="#336699"/></svg>\n', encoding="utf-8")

    vector_pdf = catalog / "VectorPdf.imageset"
    write_json(vector_pdf / "Contents.json", {"images": [{"filename": "vector.pdf", "idiom": "universal"}], "info": INFO,
                                              "properties": {"preserves-vector-representation": True}})
    pdf(vector_pdf / "vector.pdf")

    photo = catalog / "Photo.imageset"
    write_json(photo / "Contents.json", {"images": [{"filename": f"photo@{s}x.png", "idiom": "universal", "scale": f"{s}x"}
                                                    for s in (1, 2, 3)], "info": INFO})
    for scale in (1, 2, 3):
        png(photo / f"photo@{scale}x.png", 12 * scale, (200, 120, 40, 255))

    tint = catalog / "Tint.colorset"

    def colour(red, green, blue):
        return {"color-space": "srgb", "components": {"red": red, "green": green, "blue": blue, "alpha": "1.000"}}
    write_json(tint / "Contents.json", {"colors": [
        {"color": colour("0.200", "0.400", "0.600"), "idiom": "universal"},
        {"appearances": [{"appearance": "luminosity", "value": "dark"}], "color": colour("0.800", "0.900", "1.000"),
         "idiom": "universal"},
    ], "info": INFO})
    return catalog


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        catalog = write_catalog(tmp)
        files = sorted(str(p.relative_to(catalog)).replace("\\", "/") for p in catalog.rglob("*") if p.is_file())
        want = ["Contents.json", "Photo.imageset/Contents.json", "Photo.imageset/photo@1x.png",
                "Photo.imageset/photo@2x.png", "Photo.imageset/photo@3x.png", "Tint.colorset/Contents.json",
                "VectorPdf.imageset/Contents.json", "VectorPdf.imageset/vector.pdf",
                "VectorSvg.imageset/Contents.json", "VectorSvg.imageset/vector.svg"]
        assert files == want, files
        for p in catalog.rglob("Contents.json"):
            json.loads(p.read_text())
        data = (catalog / "VectorPdf.imageset" / "vector.pdf").read_bytes()
        # Every entry of the cross-reference table points at "N 0 obj", and startxref points at the table.
        start = int(data.rsplit(b"startxref\n", 1)[1].split(b"\n")[0])
        assert data[start:start + 4] == b"xref", "startxref"
        table = data[start:].split(b"\n")[3:7]
        for number, line in enumerate(table, start=1):
            offset = int(line[:10])
            assert data[offset:offset + len(b"%d 0 obj" % number)] == b"%d 0 obj" % number, (number, offset)
        for scale in (1, 2, 3):
            head = (catalog / "Photo.imageset" / f"photo@{scale}x.png").read_bytes()
            assert head[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", head[16:24]) == (12 * scale,) * 2
    print("self-test: passed")
    return 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        sys.exit(self_test())
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    print(write_catalog(sys.argv[1]))
