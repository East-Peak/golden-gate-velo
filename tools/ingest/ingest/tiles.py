"""The tiled place format (format 1): 768 m tiles on one city-wide grid, each holding its own height, cover, roads,
buildings and trees, plus a coarse `far/` layer. See tools/ingest/README.md for the schema.

Edge rule: a tile's height grid is 257 x 257 nodes and its cover grid 513 x 513, both cut from one city mosaic, so
the shared row and column are the same bytes in both neighbors.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import shapely
from shapely import box
from shapely.ops import unary_union
from shapely.geometry import LineString, Polygon

from . import footprints, geo, ramps
from .roadnet import ease_into_portal

FORMAT = 1
CELLS = 256                  # height cells per tile side
SPACING_M = 3.0
SIZE_M = CELLS * SPACING_M   # 768
COVER_PER = 512              # cover cells per tile side (1.5 m)
FAR_STEP = 16                # far grid: every 16th height node, 48 m
WATER_LEVEL_M = 0.3
BUILDING_COLUMNS = ["id", "kind", "use", "base_y", "height_m", "year_built", "stories", "footprint"]


@dataclass(frozen=True)
class TileScheme:
    x0: float
    z0: float
    cols: int
    rows: int

    def origin(self, tx: int, tz: int):
        return self.x0 + tx * SIZE_M, self.z0 + tz * SIZE_M

    def tile_of(self, x: float, z: float):
        return int(np.floor((x - self.x0) / SIZE_M)), int(np.floor((z - self.z0) / SIZE_M))

    def tile_box(self, tx: int, tz: int):
        x, z = self.origin(tx, tz)
        return box(x, z, x + SIZE_M, z + SIZE_M)

    def cut(self, mosaic: np.ndarray, tx: int, tz: int, per: int = CELLS) -> np.ndarray:
        """The (per+1, per+1) nodes of a tile out of a city mosaic of (rows*per+1, cols*per+1) nodes."""
        return mosaic[tz * per: tz * per + per + 1, tx * per: tx * per + per + 1]

    def far_heights(self, mosaic: np.ndarray) -> np.ndarray:
        return mosaic[::FAR_STEP, ::FAR_STEP]

    def massing(self, buildings: list) -> np.ndarray:
        """uint8 (2, rows*16, cols*16): per 48 m cell the tallest building (m) and the covered share (0 to 255)."""
        n = CELLS // FAR_STEP
        cell = SPACING_M * FAR_STEP
        height = np.zeros((self.rows * n, self.cols * n), np.uint8)
        cover = np.zeros(height.shape, float)
        for b in buildings:
            poly = Polygon(b["footprint"])
            if poly.is_empty or not poly.is_valid:
                continue
            x0, z0, x1, z1 = poly.bounds
            c0, c1 = int((x0 - self.x0) // cell), int((x1 - self.x0) // cell)
            r0, r1 = int((z0 - self.z0) // cell), int((z1 - self.z0) // cell)
            for r in range(max(r0, 0), min(r1, height.shape[0] - 1) + 1):
                for c in range(max(c0, 0), min(c1, height.shape[1] - 1) + 1):
                    share = poly.intersection(box(self.x0 + c * cell, self.z0 + r * cell,
                                                  self.x0 + (c + 1) * cell, self.z0 + (r + 1) * cell)).area / cell ** 2
                    if share > 0:
                        cover[r, c] += share
                        height[r, c] = max(height[r, c], min(int(round(b["height_m"])), 255))
        return np.stack([height, np.minimum(np.round(cover * 255), 255).astype(np.uint8)])


def tiles_of_road(scheme: TileScheme, road: dict) -> set:
    """Every tile the road's width touches."""
    pts = np.array(road["points"])
    shape = LineString(pts[:, [0, 2]]).buffer(road["width_m"] / 2)
    x0, z0, x1, z1 = shape.bounds
    ax, az = scheme.tile_of(x0, z0)
    bx, bz = scheme.tile_of(x1, z1)
    return {(tx, tz) for tx in range(ax, bx + 1) for tz in range(az, bz + 1) if shape.intersects(scheme.tile_box(tx, tz))}


def present_tiles(scheme: TileScheme, heights: np.ndarray, roads_by_tile: dict) -> set:
    """A tile is present if it holds land (a node above the water line) or any road or structure."""
    present = {t for t, rs in roads_by_tile.items() if rs}
    for tz in range(scheme.rows):
        for tx in range(scheme.cols):
            if scheme.cut(heights, tx, tz).max() > WATER_LEVEL_M:
                present.add((tx, tz))
    return present


def assign_buildings(scheme: TileScheme, buildings: list) -> dict:
    """Each building lives in the one tile that holds its representative point."""
    out: dict = {}
    for b in buildings:
        stored = [(round(x, 1), round(z, 1)) for x, z in b["footprint"]]      # the tile must hold what is written
        p = Polygon(stored).representative_point()
        out.setdefault(scheme.tile_of(p.x, p.y), []).append(b)
    return out


BAY_SURFACE_M = -1.07      # the DEM's bay surface; a building's base is the lowest ground in its footprint, which a pier
                           # shed or a dock on the water finds in the bay floor


def settle_on_bay(buildings: list) -> int:
    """Raise bases below the bay surface to it (a building stands on a pier or the shore, not the bay floor).
    Returns how many were raised."""
    n = 0
    for b in buildings:
        if b["base_y"] < BAY_SURFACE_M - 1e-9:
            b["base_y"] = BAY_SURFACE_M
            n += 1
    return n


def encode_buildings(buildings: list) -> dict:
    kinds = sorted({b["kind"] for b in buildings})
    uses = sorted({b["use"] for b in buildings if b.get("use")})
    rows = []
    for b in buildings:
        flat = [round(v, 1) for p in b["footprint"] for v in p]
        rows.append([str(b["id"]), kinds.index(b["kind"]), uses.index(b["use"]) if b.get("use") else -1,
                     round(b["base_y"], 2), round(b["height_m"], 1), int(b.get("year_built") or 0),
                     int(b.get("stories") or 0), flat])
    return {"columns": BUILDING_COLUMNS, "kinds": kinds, "uses": uses, "buildings": rows}


def decode_buildings(data: dict) -> list:
    """The buildings an encode_buildings table holds, as building dicts (footprints as stored, to 0.1 m)."""
    col = {c: i for i, c in enumerate(data["columns"])}
    out = []
    for r in data["buildings"]:
        flat = r[col["footprint"]]
        b = {"id": r[col["id"]], "kind": data["kinds"][r[col["kind"]]], "base_y": r[col["base_y"]],
             "height_m": r[col["height_m"]], "year_built": r[col["year_built"]], "stories": r[col["stories"]],
             "footprint": [(flat[k], flat[k + 1]) for k in range(0, len(flat) - 1, 2)]}
        if r[col["use"]] >= 0:
            b["use"] = data["uses"][r[col["use"]]]
        out.append(b)
    return out


def assign_trees(scheme: TileScheme, rows: list) -> dict:
    out: dict = {}
    for r in rows:
        out.setdefault(scheme.tile_of(r[0], r[1]), []).append(r)
    return out


def encode_trees(rows: list, table: dict) -> dict:
    used = sorted({r[6] for r in rows if r[6] >= 0})
    remap = {old: new for new, old in enumerate(used)}
    out = [list(r[:6]) + [remap.get(r[6], -1)] for r in rows]
    return {"columns": table["columns"], "kinds": table["kinds"], "sources": table["sources"],
            "species": [table["species"][i] for i in used], "trees": out}


def _dump(path: Path, obj) -> None:
    path.write_text(json.dumps(obj, separators=(",", ":")))


def drop_not_buildings_from_place(root: Path) -> list:
    """Drop the footprints footprints.NOT_BUILDINGS names from a written place without rebuilding it: each tile's
    buildings.json that held one is rewritten, and far/massing.bin is recomputed in the cells they covered (only
    there, so the rest keeps the unrounded footprints it was built from). Returns the ids dropped."""
    meta = json.loads((root / "meta.json").read_text())
    t = meta["tiles"]
    scheme = TileScheme(t["x0"], t["z0"], t["cols"], t["rows"])
    every, gone = [], []
    for tx, tz in map(tuple, t["present"]):
        path = root / "tiles" / f"{tx}_{tz}" / "buildings.json"
        held = decode_buildings(json.loads(path.read_text()))
        kept, ids = footprints.drop_not_buildings(held)
        if ids:
            _dump(path, encode_buildings(kept))
            gone += [b for b in held if str(b["id"]) in ids]
        every += kept
    if gone:
        path = root / "far" / "massing.bin"
        massing = np.fromfile(path, np.uint8).reshape(scheme.massing([]).shape)
        fresh = scheme.massing(every)
        covered = scheme.massing([dict(b, height_m=1.0) for b in gone])[1] > 0
        massing[:, covered] = fresh[:, covered]
        massing.tofile(path)
    return [str(b["id"]) for b in gone]


def drop_garage_ramps_from_place(root: Path) -> list:
    """Drop the garage ramps (ramps.garage_ramps, judged on every tile's roads and buildings) from a written place
    without rebuilding it: each tile's roads.json that held one, or a join only one held with another road, is
    rewritten. Returns the ids dropped."""
    present = json.loads((root / "meta.json").read_text())["tiles"]["present"]
    folders = [root / "tiles" / f"{tx}_{tz}" for tx, tz in present]
    roads = {str(r["id"]): r for d in folders for r in json.loads((d / "roads.json").read_text())}
    buildings = [b for d in folders for b in decode_buildings(json.loads((d / "buildings.json").read_text()))]
    kept, gone = ramps.drop_garage_ramps(list(roads.values()), buildings)
    after = {str(r["id"]): r for r in kept}
    for d in folders:
        held = json.loads((d / "roads.json").read_text())
        fresh = [after[str(r["id"])] for r in held if str(r["id"]) in after]
        if fresh != held:
            _dump(d / "roads.json", fresh)
    return gone


ABUTMENT_TOL_M = 0.2   # a ground road that ends this near its deck's height is already joined to it


def redeck_from_place(root: Path, published) -> list:
    """Lay the decks `published` covers on their published elevations in a written place without rebuilding it, as
    the build does: a ground road that ends at a deck rises to the deck's height over PORTAL_EASE_M, the terrain under
    the change is cut to it (far/ is left as it is), every ground road in the cut takes the new terrain's height, and
    the deck's vertex at a join with a ground road has that road's height. Every tile's copy of a road is rewritten
    alike. Returns the ids of the roads that changed."""
    from . import flatten
    meta = json.loads((root / "meta.json").read_text())["tiles"]
    folders = {(tx, tz): root / "tiles" / f"{tx}_{tz}" for tx, tz in meta["present"]}
    held = {d: json.loads((d / "roads.json").read_text()) for d in folders.values()}
    deck_at: dict = {}
    for roads in held.values():
        for r in roads:
            if published.covers(r):
                laid = published.lay_on_curve(np.array(r["points"], float))
                deck_at.update({n: float(laid[i, 1]) for i, n in r["joins"]})
    ramps_by_id: dict = {}
    for roads in held.values():
        for r in roads:
            pts = np.array(r["points"], float)
            for i, n in r["joins"]:
                if r["level"] == "ground" and n in deck_at and i in (0, len(pts) - 1) \
                        and abs(pts[i, 1] - deck_at[n]) > ABUTMENT_TOL_M:
                    pts[:, 1] = ease_into_portal(pts[:, [0, 2]], pts[:, 1], i != 0, deck_at[n])
                    ramps_by_id[str(r["id"])] = (r, pts)
    cut = []
    for road, pts in ramps_by_id.values():
        before = np.array(road["points"], float)
        moved = np.flatnonzero(np.abs(pts[:, 1] - before[:, 1]) > 0.005)
        if len(moved):
            lo, hi = max(moved[0] - 1, 0), min(moved[-1] + 2, len(pts))
            core = max(road["width_m"] / 2 + flatten.CORE_EXTRA_M, flatten.MIN_CORE_HALF_M)
            cut.append((pts[lo:hi], core + flatten.SHOULDER_M))
            _cut_terrain(meta, folders, pts[lo:hi], core)
    tile_heights: dict = {}
    n, sp = meta["cells"] + 1, meta["spacing_m"]

    def terrain(x: float, z: float) -> float:
        tx, tz = int(np.floor((x - meta["x0"]) / meta["size_m"])), int(np.floor((z - meta["z0"]) / meta["size_m"]))
        if (tx, tz) not in tile_heights:
            tile_heights[(tx, tz)] = np.fromfile(folders[(tx, tz)] / "height.bin", "<f4").reshape(n, n)
        h = tile_heights[(tx, tz)]
        c, r = (x - meta["x0"] - tx * meta["size_m"]) / sp, (z - meta["z0"] - tz * meta["size_m"]) / sp
        c0, r0 = min(int(c), n - 2), min(int(r), n - 2)
        fc, fr = c - c0, r - r0
        return float(h[r0, c0] * (1 - fc) * (1 - fr) + h[r0, c0 + 1] * fc * (1 - fr)
                     + h[r0 + 1, c0] * (1 - fc) * fr + h[r0 + 1, c0 + 1] * fc * fr)

    region = unary_union([LineString(seg[:, [0, 2]]).buffer(reach) for seg, reach in cut]) if cut else None

    def in_cut(pts: np.ndarray) -> np.ndarray:
        return shapely.contains_xy(region, pts[:, 0], pts[:, 2]) if cut else np.zeros(len(pts), bool)

    # The eased roads keep the ramp they were given (it is built from the deck's height and the road's own far end, so
    # a second run finds the join already met and changes nothing); the terrain was cut to it. Every other ground road
    # in the cut takes the new terrain's height, except at a node it shares with a ramp, where it takes the ramp's.
    ramp_y: dict = {}
    for road, pts in ramps_by_id.values():
        ramp_y.update({node: round(float(pts[i, 1]), 2) for i, node in road["joins"]})
    ground_y = dict(ramp_y)
    for roads in held.values():
        for r in roads:
            if r["level"] == "ground" and str(r["id"]) not in ramps_by_id:
                pts = np.array(r["points"], float)
                near = in_cut(pts)
                if near.any():
                    pts[near, 1] = [terrain(p[0], p[2]) for p in pts[near]]
                for i, node in r["joins"]:
                    ground_y.setdefault(node, round(float(pts[i, 1]), 2))
    ids: list = []
    for d, roads in held.items():
        fresh = []
        for r in roads:
            pts = np.array(r["points"], float)
            if published.covers(r):
                pts = published.lay_on_curve(pts)
                for i, node in r["joins"]:
                    if node in ground_y:
                        pts[i, 1] = ground_y[node]
            elif str(r["id"]) in ramps_by_id:
                pts = ramps_by_id[str(r["id"])][1]
            elif r["level"] == "ground" and cut:
                near = in_cut(pts)
                if near.any():
                    pts[near, 1] = [terrain(p[0], p[2]) for p in pts[near]]
                for i, node in r["joins"]:
                    if node in ground_y and near[i]:
                        pts[i, 1] = ground_y[node]
            else:
                fresh.append(r)
                continue
            pts = np.round(pts, 2).tolist()
            if pts != r["points"]:
                ids.append(str(r["id"]))
                r = dict(r, points=pts)
            fresh.append(r)
        if fresh != roads:
            _dump(d / "roads.json", fresh)
    return list(dict.fromkeys(ids))


def _cut_terrain(meta: dict, folders: dict, pts: np.ndarray, core: float) -> None:
    """Blend the terrain of every tile the stretch `pts` (x, y, z) of a ground road touches toward the road's heights,
    with the weights flatten used for the road's core and shoulder."""
    from . import flatten
    xz, y = pts[:, [0, 2]], pts[:, 1]
    n, sp = meta["cells"] + 1, meta["spacing_m"]
    for (tx, tz), d in folders.items():
        grid = geo.Grid(cols=n, rows=n, spacing_m=sp, x0=meta["x0"] + tx * meta["size_m"], z0=meta["z0"] + tz * meta["size_m"])
        idx, dist, yy = flatten._road_cells(grid, xz, y, core + flatten.SHOULDER_M)
        if not len(idx):
            continue
        w = np.clip(1.0 - (dist - core) / flatten.SHOULDER_M, 0.0, 1.0)
        h = np.fromfile(d / "height.bin", "<f4").astype(np.float64)
        h[idx] = h[idx] * (1 - w) + yy * w
        h.astype("<f4").tofile(d / "height.bin")


def write_place(out: Path, scheme: TileScheme, heights: np.ndarray, cover: np.ndarray, roads: list,
                buildings: list, trees: list, tree_table: dict | None, meta_extra: dict) -> dict:
    """Write the whole place: tiles/<tx>_<tz>/ for every present tile, far/, and meta.json."""
    out.mkdir(parents=True, exist_ok=True)
    roads_by_tile: dict = {}
    for r in roads:
        for t in tiles_of_road(scheme, r):
            if 0 <= t[0] < scheme.cols and 0 <= t[1] < scheme.rows:
                roads_by_tile.setdefault(t, []).append(r)
    b_by_tile = assign_buildings(scheme, buildings)
    t_by_tile = assign_trees(scheme, trees)
    present = sorted(present_tiles(scheme, heights, roads_by_tile))
    for tx, tz in present:
        d = out / "tiles" / f"{tx}_{tz}"
        d.mkdir(parents=True, exist_ok=True)
        scheme.cut(heights, tx, tz).astype("<f4").tofile(d / "height.bin")
        scheme.cut(cover, tx, tz, COVER_PER).astype(np.uint8).tofile(d / "cover.bin")
        _dump(d / "roads.json", roads_by_tile.get((tx, tz), []))
        _dump(d / "buildings.json", encode_buildings(b_by_tile.get((tx, tz), [])))
        _dump(d / "trees.json", encode_trees(t_by_tile.get((tx, tz), []), tree_table or
                                             {"columns": [], "kinds": [], "sources": [], "species": []}))
    far = out / "far"
    far.mkdir(exist_ok=True)
    fh = scheme.far_heights(heights)
    fh.astype("<f4").tofile(far / "height.bin")
    massing = scheme.massing(buildings)
    massing.tofile(far / "massing.bin")
    meta = {
        "format": FORMAT, **meta_extra,
        "tiles": {"size_m": SIZE_M, "cells": CELLS, "spacing_m": SPACING_M, "x0": scheme.x0, "z0": scheme.z0,
                  "cols": scheme.cols, "rows": scheme.rows, "present": [list(t) for t in present]},
        "cover": {"cells": COVER_PER, "spacing_m": SPACING_M / 2},
        "far": {"height": {"file": "far/height.bin", "cols": fh.shape[1], "rows": fh.shape[0],
                           "spacing_m": SPACING_M * FAR_STEP, "x0": scheme.x0, "z0": scheme.z0},
                "massing": {"file": "far/massing.bin", "planes": ["height_m", "coverage_255"],
                            "cols": massing.shape[2], "rows": massing.shape[1],
                            "cell_m": SPACING_M * FAR_STEP, "x0": scheme.x0, "z0": scheme.z0}},
        "height_min": float(heights.min()), "height_max": float(heights.max()),
    }
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    return meta
