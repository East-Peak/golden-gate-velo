"""Read a tiled place and draw it: the whole city top-down, or a close-up of a hard-case area with bridge, tunnel
and layer coloring.

    uv run python -m ingest.placeview city data/sf out.png
    uv run python -m ingest.placeview area data/sf out.png X Z HALF_M
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import shapely
from matplotlib.collections import LineCollection, PolyCollection
from matplotlib.colors import LightSource

from . import tiles

LEVEL_COLOR = {"ground": "#f4f4f4", "bridge": "#ff8c00", "tunnel": "#d81b60"}
COVER_COLOR = {0: "#b9b4a8", 1: "#9ccc7a", 2: "#cdd58b", 3: "#8fae6a", 4: "#4f8a4b", 5: "#ecd9a0", 6: "#9a9a9a",
               7: "#7fae9a", 8: "#c2a584", 9: "#7fb3e0"}


class Reader:
    def __init__(self, root: Path):
        self.root = Path(root)
        self.meta = json.loads((self.root / "meta.json").read_text())
        t = self.meta["tiles"]
        self.scheme = tiles.TileScheme(t["x0"], t["z0"], t["cols"], t["rows"])
        self.present = [tuple(p) for p in t["present"]]

    def tile_dir(self, tx, tz) -> Path:
        return self.root / "tiles" / f"{tx}_{tz}"

    def tiles_in(self, x0, z0, x1, z1):
        return [t for t in self.present if self.scheme.tile_box(*t).intersects(shapely.box(x0, z0, x1, z1))]

    def height(self, tx, tz) -> np.ndarray:
        n = tiles.CELLS + 1
        return np.fromfile(self.tile_dir(tx, tz) / "height.bin", "<f4").reshape(n, n)

    def cover(self, tx, tz) -> np.ndarray:
        n = tiles.COVER_PER + 1
        return np.fromfile(self.tile_dir(tx, tz) / "cover.bin", np.uint8).reshape(n, n)

    def json(self, tx, tz, name):
        return json.loads((self.tile_dir(tx, tz) / name).read_text())


def _mosaic(r: Reader, tl, per, getter, fill, dtype):
    tx0, tx1 = min(t[0] for t in tl), max(t[0] for t in tl)
    tz0, tz1 = min(t[1] for t in tl), max(t[1] for t in tl)
    out = np.full(((tz1 - tz0 + 1) * per + 1, (tx1 - tx0 + 1) * per + 1), fill, dtype)
    for tx, tz in tl:
        out[(tz - tz0) * per:(tz - tz0) * per + per + 1, (tx - tx0) * per:(tx - tx0) * per + per + 1] = getter(tx, tz)
    ox, oz = r.scheme.origin(tx0, tz0)
    return out, ox, oz


def draw(root, out_png, bbox=None, dpi=100, building_alpha=0.9, road_scale=1.0, stride=1, label_roads=False,
         title=""):
    r = Reader(root)
    if bbox is None:
        x0, z0 = r.scheme.origin(min(t[0] for t in r.present), min(t[1] for t in r.present))
        x1, z1 = r.scheme.origin(max(t[0] for t in r.present) + 1, max(t[1] for t in r.present) + 1)
        bbox = (x0, z0, x1, z1)
    tl = r.tiles_in(*bbox)
    h, ox, oz = _mosaic(r, tl, tiles.CELLS, lambda a, b: r.height(a, b), -5.0, np.float32)
    c, _, _ = _mosaic(r, tl, tiles.COVER_PER, lambda a, b: r.cover(a, b), 9, np.uint8)
    h, c = h[::stride, ::stride], c[::stride, ::stride]
    sp = tiles.SPACING_M * stride
    extent = [ox, ox + (h.shape[1] - 1) * sp, oz + (h.shape[0] - 1) * sp, oz]
    w_in = min(40.0, max(8.0, (bbox[2] - bbox[0]) / 400 * dpi / 100))
    fig, ax = plt.subplots(figsize=(w_in, w_in * (bbox[3] - bbox[1]) / (bbox[2] - bbox[0])), dpi=dpi)
    lut = np.array([matplotlib.colors.to_rgb(COVER_COLOR[i]) for i in range(10)])
    shade = LightSource(315, 40).hillshade(h, vert_exag=4, dx=sp, dy=sp)
    rgb = lut[c[::2, ::2][:h.shape[0], :h.shape[1]]]
    rgb = rgb * (0.55 + 0.45 * shade[:rgb.shape[0], :rgb.shape[1], None])
    ax.imshow(np.clip(rgb, 0, 1), extent=extent, interpolation="bilinear")
    seen_r, seen_b = set(), set()
    polys, cols = [], []
    trees = []
    for t in tl:
        for b in r.json(*t, "buildings.json")["buildings"]:
            if b[0] in seen_b:
                continue
            seen_b.add(b[0])
            fp = np.array(b[7]).reshape(-1, 2)
            polys.append(fp)
            cols.append(min(b[4] / 60.0, 1.0))
        for q in r.json(*t, "trees.json")["trees"]:
            trees.append(q[:2])
    if trees and bbox[2] - bbox[0] < 3000:
        tr = np.array(trees)
        ax.scatter(tr[:, 0], tr[:, 1], s=1.5, c="#2e6b2e", alpha=0.6, linewidths=0)
    ax.add_collection(PolyCollection(polys, array=np.array(cols), cmap="YlOrBr", clim=(0, 1.3), edgecolors="#4a4440",
                                     linewidths=0.15, alpha=building_alpha))
    segs, widths, colors, styles = [], [], [], []
    labels = []
    for t in tl:
        for rd in r.json(*t, "roads.json"):
            if rd["id"] in seen_r:
                continue
            seen_r.add(rd["id"])
            p = np.array(rd["points"])
            segs.append(p[:, [0, 2]])
            widths.append(max(0.5, rd["width_m"] / 4.5) * road_scale)
            colors.append("#7a7a7a" if (not rd["rideable"] and rd["level"] == "ground") else LEVEL_COLOR[rd["level"]])
            styles.append("--" if rd["level"] == "tunnel" else "-")
            if label_roads and rd["level"] != "ground":
                labels.append((p[len(p) // 2, 0], p[len(p) // 2, 2], f"{rd['level'][0]}{rd['layer']}"))
    order = np.argsort([0 if s == "-" and c == "#f4f4f4" else 1 for s, c in zip(styles, colors)], kind="stable")
    ax.add_collection(LineCollection([segs[i] for i in order], linewidths=[widths[i] for i in order],
                                     colors=[colors[i] for i in order], linestyles=[styles[i] for i in order],
                                     capstyle="round"))
    for x, z, s in labels:
        if bbox[0] <= x <= bbox[2] and bbox[1] <= z <= bbox[3]:        # a label off the picture would stretch the page
            ax.text(x, z, s, fontsize=6, color="black", clip_on=True)
    ax.set_xlim(bbox[0], bbox[2])
    ax.set_ylim(bbox[3], bbox[1])
    ax.set_aspect("equal")
    ax.set_title(title or f"{Path(root).name}: {len(tl)} tiles, {len(seen_b)} buildings, {len(seen_r)} roads")
    fig.savefig(out_png, bbox_inches="tight", dpi=dpi)
    plt.close(fig)
    return out_png


if __name__ == "__main__":
    mode, root, out = sys.argv[1:4]
    if mode == "city":
        draw(root, out, dpi=60, stride=2, road_scale=0.8)
    else:
        x, z, half = map(float, sys.argv[4:7])
        draw(root, out, (x - half, z - half, x + half, z + half), dpi=100, label_roads=True)
