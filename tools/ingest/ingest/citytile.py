"""Per-tile work of the city build: trees and ground cover of one tile, computed on the tile plus a margin so
neighbors agree, by the same methods as the Presidio (ingest.trees, ingest.build.build_cover)."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from . import species, tiles, trees as trees_mod


def region_slice(city: np.ndarray, g_city, g, fill: float) -> np.ndarray:
    """The rows and columns of a city mosaic under region grid `g` (same node spacing), `fill` off its edge."""
    r0 = int(round((g.z0 - g_city.z0) / g_city.spacing_m))
    c0 = int(round((g.x0 - g_city.x0) / g_city.spacing_m))
    out = np.full((g.rows, g.cols), fill, city.dtype)
    ra, rb = max(r0, 0), min(r0 + g.rows, city.shape[0])
    ca, cb = max(c0, 0), min(c0 + g.cols, city.shape[1])
    if ra < rb and ca < cb:
        out[ra - r0: rb - r0, ca - c0: cb - c0] = city[ra:rb, ca:cb]
    return out


def tree_rows(trees: list, names: list, origin: tuple) -> list:
    """Rows [x, z, height, crown, kind, source, species name] for the trees inside the tile at `origin`."""
    ox, oz = origin
    return [[t["x"], t["z"], t["height_m"], t["crown_m"], t["kind"], t["source"],
             names[t["species"]] if t["species"] >= 0 else None]
            for t in trees if ox <= t["x"] < ox + tiles.SIZE_M and oz <= t["z"] < oz + tiles.SIZE_M]


def global_trees(rows: list):
    """Index the names of tree rows: returns (table, rows with kind, source and species as indexes)."""
    sources = sorted({r[5] for r in rows})
    names = sorted({r[6] for r in rows if r[6]})
    table = {"columns": ["x", "z", "height_m", "crown_m", "kind", "source", "species"], "kinds": list(species.KINDS),
             "sources": sources, "species": names}
    out = [[r[0], r[1], r[2], r[3], species.KINDS.index(r[4]), sources.index(r[5]),
            names.index(r[6]) if r[6] else -1] for r in rows]
    return table, out


def roof_heights(g1, top: np.ndarray, ground: np.ndarray, buildings: list) -> None:
    """For OSM-only buildings with no tagged height: the median of the lidar's highest return over the ground,
    inside the footprint (1 m cells). Footprints with no lidar keep their default height."""
    from shapely.geometry import Polygon
    surface = top - ground
    for b in buildings:
        if b.get("source") != "osm" or b.get("height_known", True):
            continue
        core = Polygon(b["footprint"]).buffer(-0.5)
        if core.is_empty:
            continue
        mask = trees_mod.rasterize_polygons(g1, [core])
        vals = surface[mask & np.isfinite(surface)]
        if len(vals) >= 4 and np.median(vals) >= 2.5:
            b["height_m"] = round(float(np.median(vals)), 1)


def work_list(scheme, heights: np.ndarray, roads: list) -> list:
    """Tiles to build, north row first: those with land or a road (tiles of open water are left out)."""
    by_tile: dict = {}
    for r in roads:
        for t in tiles.tiles_of_road(scheme, r):
            by_tile.setdefault(t, []).append(r)
    present = tiles.present_tiles(scheme, heights, by_tile)
    return sorted(present, key=lambda t: (t[1], t[0]))


def read_built(root: Path, scheme):
    """What a finished tiled place holds that a roads-only rebuild keeps: (cover mosaic, tree table, tree rows with
    indexes, {building id: height_m}). Shared cover edges agree, so the order the tiles are read in does not matter."""
    meta = json.loads((root / "meta.json").read_text())
    per = tiles.COVER_PER
    cover = np.full((scheme.rows * per + 1, scheme.cols * per + 1), 9, np.uint8)
    rows, roofs = [], {}
    for tx, tz in sorted(map(tuple, meta["tiles"]["present"]), key=lambda t: (t[1], t[0])):
        d = root / "tiles" / f"{tx}_{tz}"
        cover[tz * per: tz * per + per + 1, tx * per: tx * per + per + 1] = \
            np.fromfile(d / "cover.bin", np.uint8).reshape(per + 1, per + 1)
        t = json.loads((d / "trees.json").read_text())
        for r in t["trees"]:
            rows.append([r[0], r[1], r[2], r[3], t["kinds"][r[4]], t["sources"][r[5]],
                         t["species"][r[6]] if r[6] >= 0 else None])
        roofs.update({b[0]: b[4] for b in json.loads((d / "buildings.json").read_text())["buildings"]})
    table, indexed = global_trees(rows)
    return cover, table, indexed, roofs
