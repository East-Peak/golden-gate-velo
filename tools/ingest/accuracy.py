"""Accuracy side-by-sides at fixed spots on the commute: the NAIP aerial (public domain, reference
only, never shipped) next to the game's straight-down view of the same square, north up.

    uv run python accuracy.py spots <dir>      # <dir>/spots.json and naip_<name>.png
    uv run python accuracy.py pairs <dir>      # pair_<name>.png and contact.png from the game's top_ and eye_ shots
scripts/accuracy runs both around the windowed game run."""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from ingest import fetch, geo, naip

SIZE_M = 400.0
PX = 800
# name, lon, lat, rider heading (degrees, 0 north) for the eye-level view
SPOTS = [
    ("01_bridge_plaza", -122.4760, 37.8058, 200.0),
    ("02_lincoln_north", -122.4733, 37.8017, 150.0),
    ("03_lincoln_merchant", -122.4700, 37.7985, 120.0),
    ("04_crissy_field_ave", -122.4612, 37.8020, 60.0),
    ("05_mason_west", -122.4630, 37.8045, 90.0),
    ("06_mason_crissy_mid", -122.4555, 37.8044, 90.0),
    ("07_crissy_east_lawn", -122.4500, 37.8040, 90.0),
    ("08_marina_gate", -122.4473, 37.8032, 90.0),
    ("09_marina_blvd_green_west", -122.4415, 37.8056, 280.0),
    ("10_marina_green_east", -122.4372, 37.8063, 280.0),
]


def spots(out: Path):
    out.mkdir(parents=True, exist_ok=True)
    proj = geo.LocalProjection(*geo.box_center())
    mosaic = naip.Mosaic(fetch.fetch_naip())
    rows = []
    for name, lon, lat, heading in SPOTS:
        x, z = (float(v) for v in proj.to_local(lon, lat))
        rows.append({"name": name, "x": round(x, 1), "z": round(z, 1), "size_m": SIZE_M, "heading_deg": heading})
        step = SIZE_M / PX
        xs = x - SIZE_M / 2 + (np.arange(PX) + 0.5) * step
        zs = z - SIZE_M / 2 + (np.arange(PX) + 0.5) * step
        X, Z = np.meshgrid(xs, zs)
        rgb = mosaic.sample(proj, X, Z)[..., :3]
        Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).save(out / f"naip_{name}.png")
    (out / "spots.json").write_text(json.dumps(rows, indent=1))


def _square(path: Path) -> Image.Image:
    img = Image.open(path).convert("RGB")
    s = min(img.size)
    left, top = (img.width - s) // 2, (img.height - s) // 2
    return img.crop((left, top, left + s, top + s)).resize((PX, PX), Image.LANCZOS)


def pairs(out: Path):
    tiles = []
    for name, *_ in SPOTS:
        a, b = out / f"naip_{name}.png", out / f"top_{name}.png"
        if not (a.exists() and b.exists()):
            continue
        pair = Image.new("RGB", (2 * PX + 10, PX + 24), (20, 20, 24))
        pair.paste(Image.open(a).convert("RGB"), (0, 24))
        pair.paste(_square(b), (PX + 10, 24))
        d = ImageDraw.Draw(pair)
        d.text((6, 6), f"{name}  NAIP 2023 (USDA, public domain)  |  game, same 400 m square, north up", fill=(255, 255, 255))
        pair.save(out / f"pair_{name}.png")
        tiles.append(pair)
    if tiles:
        tw = 900
        th = int(tw * tiles[0].height / tiles[0].width)
        cols = 2
        sheet = Image.new("RGB", (cols * tw, ((len(tiles) + 1) // cols) * th), (20, 20, 24))
        for i, t in enumerate(tiles):
            sheet.paste(t.resize((tw, th), Image.LANCZOS), ((i % cols) * tw, (i // cols) * th))
        sheet.save(out / "contact.png")
        print("contact sheet:", out / "contact.png")


if __name__ == "__main__":
    {"spots": spots, "pairs": pairs}[sys.argv[1]](Path(sys.argv[2]).resolve())
