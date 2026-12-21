"""Bake the English Terrain Detail lettering with Pillow and Friz Quadrata."""

import argparse
import csv
import json
import re
import struct
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

PAGE_SIZE = 1024
SCALE = 1.5
PADDING = 4
GENERATED = "\n-- Generated terrain label atlas. Regenerate with bake_terrain_labels.py.\n"
ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "BetterMap/Data/Forever"
TEXTURES = ROOT / "BetterMap/Media/Textures/Forever/MapTerrainLabels"


def label_names(area_table):
    districts = (DATA / "TerrainLabels.lua").read_text(encoding="utf-8").split(GENERATED)[0]
    explore = (DATA / "Explore.lua").read_text(encoding="utf-8")
    gaps = (DATA / "GapPlaces.lua").read_text(encoding="utf-8")
    district_names = re.findall(r'^\s*\{\s*"([^"]+)",', districts, re.MULTILINE)
    outdoor = re.findall(r'^\s*\[\d+\] = \{ [^\n]+? \},\s*-- (.+)$', districts, re.MULTILINE)
    pieces = re.findall(r'^\s*\["[\d:]+"\] = \{ [^\n]+? \},\s*-- (.+)$', explore, re.MULTILINE)
    gap_names = re.findall(r'^\s*\{\s*\d+,\s*"([^"]+)"', gaps, re.MULTILINE)
    names = set(district_names + outdoor + pieces + gap_names)
    if area_table:
        ids = set(re.findall(r'^\s*\[(\d+)\] = \{ [^\n]+? \},\s*--', districts, re.MULTILINE))
        ids.update(re.findall(r'\{\s*"[^"]+",\s*[\d.]+,\s*[\d.]+,\s*(\d+)\s*\}', districts))
        ids.update(re.findall(r'^\s*\["[\d:]+"\] = \{ \d+, \{ (\d+)', explore, re.MULTILINE))
        ids.update(re.findall(r'^\s*\{\s*(\d+),\s*"[^"]+"', gaps, re.MULTILINE))
        with area_table.open(encoding="utf-8-sig") as stream:
            names.update(row["AreaName_lang"] for row in csv.DictReader(stream) if row["ID"] in ids)
    return sorted(name for name in names if name)


def render(text, font):
    left, top, right, bottom = font.getbbox(text, stroke_width=2)
    # Keep the glyphs centered inside padding that protects linear filtering.
    width, height = right - left + PADDING * 2, bottom - top + PADDING * 2
    label = Image.new("RGBA", (width, height))
    shadow = Image.new("RGBA", label.size)
    x, y = PADDING - left - 1, PADDING - top - 1
    ImageDraw.Draw(shadow).text((x + 2, y + 2), text, font=font, fill=(0, 0, 0, 190),
                               stroke_width=2, stroke_fill=(0, 0, 0, 190))
    ImageDraw.Draw(label).text((x, y), text, font=font, fill=(255, 232, 179, 255),
                             stroke_width=2, stroke_fill=(23, 17, 8, 255))
    return Image.alpha_composite(shadow, label)


def bake(names, font):
    pages, entries = [], {}
    x, y, row_height = 0, PAGE_SIZE, 0
    sprites = [(name, render(name, font)) for name in names]
    for name, sprite in sorted(sprites, key=lambda entry: -entry[1].height):
        w, h = sprite.size
        if max(w, h) > PAGE_SIZE:
            raise ValueError(f"Label cannot fit on an atlas page: {name}")
        if x + w > PAGE_SIZE:
            x, y, row_height = 0, y + row_height, 0
        if y + h > PAGE_SIZE:
            x, y, row_height = 0, 0, 0
            pages.append(Image.new("RGBA", (PAGE_SIZE, PAGE_SIZE)))
        pages[-1].paste(sprite, (x, y))
        entries[name] = len(pages), x, y, w, h
        x += w
        row_height = max(row_height, h)
    return pages, entries


def save_blp(page, path):
    # BLP2 stores the same DXT5 blocks as DDS, after a different header.
    dds = BytesIO()
    page.save(dds, format="DDS", pixel_format="DXT5")
    content = dds.getvalue()
    assert content[:4] == b"DDS " and content[84:88] == b"DXT5"
    blocks = content[128:]
    assert len(blocks) == page.width * page.height
    header = struct.pack("<4sIBBBBII", b"BLP2", 1, 2, 8, 7, 0, *page.size)
    offset = len(header) + 16 * 8 + 1024
    offsets = struct.pack("<16I", offset, *([0] * 15))
    sizes = struct.pack("<16I", len(blocks), *([0] * 15))
    path.write_bytes(header + offsets + sizes + bytes(1024) + blocks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("font", type=Path, help="Path to the local WoW frizqt__.ttf")
    parser.add_argument("--area-table", type=Path, help="Add matching spellings from an English AreaTable CSV")
    args = parser.parse_args()
    font = ImageFont.truetype(args.font, round(14 * SCALE))
    if font.getname() != ("Friz Quadrata TT", "Regular"):
        parser.error("Expected Friz Quadrata TT Regular, the WoW map font")
    pages, entries = bake(label_names(args.area_table), font)
    TEXTURES.mkdir(parents=True, exist_ok=True)
    for number, page in enumerate(pages, 1):
        save_blp(page, TEXTURES / f"Friz-{number}.blp")
    lines = [GENERATED, f"ns.MapTerrainLabelAtlas = {{ size = {PAGE_SIZE}, scale = {SCALE}, labels = {{\n"]
    for name, rect in sorted(entries.items()):
        lines.append(f"    [{json.dumps(name, ensure_ascii=False)}] = {{ {', '.join(map(str, rect))} }},\n")
    lines.append("} }\n")
    manifest = DATA / "TerrainLabels.lua"
    source = manifest.read_bytes().decode("utf-8").split(GENERATED)[0]
    manifest.write_bytes((source.rstrip() + "\n" + "".join(lines)).encode("utf-8"))
    print(f"Baked {len(entries)} labels into {len(pages)} atlas pages.")


if __name__ == "__main__":
    main()
