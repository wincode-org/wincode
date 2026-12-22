# Reads every .png file of a folder with Pillow (libpng) and writes its pixels beside it, as 8-bit RGBA, in
# <name>.png.rgba: the independent reader of test/png_pillow_test.dart. Pillow is a test tool only: nothing that winCode
# ships uses it.
#
#   python tool/png_read_with_pillow.py <folder>
import pathlib
import sys

from PIL import Image

for path in sorted(pathlib.Path(sys.argv[1]).glob("*.png")):
    try:
        with Image.open(path) as image:
            pixels = image.convert("RGBA").tobytes()
    except Exception as error:
        sys.exit(f"{path.name}: {type(error).__name__}: {error}")
    path.with_name(path.name + ".rgba").write_bytes(pixels)
