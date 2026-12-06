"""USGS 3DEP lidar from the public Entwine (EPT) bucket: only the octree nodes that overlap the box,
down to a chosen depth, cached on disk. EPT keys are "depth-x-y-z"; a node at depth d spans
cube_width / 2**d and holds points spaced about that width / span apart."""
from __future__ import annotations

import io
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import requests

from .fetch import CACHE, UA

EPT_ROOT = "https://s3-us-west-2.amazonaws.com/usgs-lidar-public/CA_SanFrancisco_1_B23/"
COLLECTION = "CA_SanFrancisco_1_B23"


def node_bounds(key: str, cube) -> tuple:
    """(xmin, ymin, xmax, ymax) of a node, cube = ept.json "bounds" [xmin, ymin, zmin, xmax, ymax, zmax]."""
    d, x, y, _ = map(int, key.split("-"))
    w = (cube[3] - cube[0]) / 2 ** d
    return cube[0] + x * w, cube[1] + y * w, cube[0] + (x + 1) * w, cube[1] + (y + 1) * w


def overlaps(a, b) -> bool:
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def select_nodes(hierarchy: dict, cube, box, max_depth: int) -> list[str]:
    """Keys with points, at or above max_depth, whose square overlaps box (xmin, ymin, xmax, ymax)."""
    return sorted(k for k, n in hierarchy.items()
                  if n > 0 and int(k.split("-")[0]) <= max_depth and overlaps(node_bounds(k, cube), box))


def _get(url: str) -> bytes:
    for _ in range(4):
        try:
            r = requests.get(url, headers={"User-Agent": UA}, timeout=120)
            if r.status_code == 200:
                return r.content
        except requests.RequestException:
            pass
    raise RuntimeError(f"fetch failed: {url}")


def _cached(name: str, url: str) -> bytes:
    path = CACHE / "ept" / name
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(f"{path.name}.{os.getpid()}.part")
        tmp.write_bytes(_get(url))
        tmp.rename(path)
    return path.read_bytes()


def load_hierarchy(cube, box, max_depth: int) -> dict:
    """The point counts of every node overlapping box down to max_depth (sub-hierarchies fetched as needed)."""
    out = {}

    def walk(key):
        h = json.loads(_cached(f"h-{key}.json", f"{EPT_ROOT}ept-hierarchy/{key}.json"))
        for k, n in h.items():
            if int(k.split("-")[0]) > max_depth or not overlaps(node_bounds(k, cube), box):
                continue
            if n == -1:
                walk(k)
            else:
                out[k] = n

    walk("0-0-0-0")
    return out


def info() -> dict:
    return json.loads(_cached("ept.json", EPT_ROOT + "ept.json"))


def fetch_nodes(keys: list[str], workers: int = 12) -> list[Path]:
    def one(k):
        _cached(f"{k}.laz", f"{EPT_ROOT}ept-data/{k}.laz")
        return CACHE / "ept" / f"{k}.laz"

    with ThreadPoolExecutor(workers) as ex:
        return list(ex.map(one, keys))


ABOVE_GROUND = (1, 3, 4, 5)   # unclassified and (if ever present) vegetation; never noise, water, wires, bridge
GROUND = 2


def rasters(grid, proj, max_depth: int = 8, box=None) -> dict:
    """Per-cell rasters on `grid` (local meters) from every node down to max_depth: `top` the highest
    above-ground return (NaN if none) and `ground` the mean ground return (NaN if none). Cached."""
    corner = "" if box is None else f"_{grid.x0:g}_{grid.z0:g}"
    path = CACHE / f"lidar_{grid.cols}x{grid.rows}_{grid.spacing_m:g}m_d{max_depth}{corner}.npz"
    if path.exists():
        z = np.load(path)
        return {"top": z["top"], "ground": z["ground"]}
    from pyproj import Transformer

    from .fetch import box_3857
    cube = info()["bounds"]
    box = box or box_3857()
    keys = select_nodes(load_hierarchy(cube, box, max_depth), cube, box, max_depth)
    to_ll = Transformer.from_crs("EPSG:3857", "EPSG:4326", always_xy=True)
    shape = (grid.rows, grid.cols)
    top = np.full(shape, np.nan, np.float32)
    gsum = np.zeros(shape, np.float64)
    gcnt = np.zeros(shape, np.int32)
    for p in fetch_nodes(keys):
        pts = read_points(p)
        lon, lat = to_ll.transform(pts["x"], pts["y"])
        x, z = proj.to_local(lon, lat)
        ix = np.round((x - grid.x0) / grid.spacing_m).astype(np.int64)
        iz = np.round((z - grid.z0) / grid.spacing_m).astype(np.int64)
        ok = (ix >= 0) & (iz >= 0) & (ix < grid.cols) & (iz < grid.rows)
        above = ok & np.isin(pts["cls"], ABOVE_GROUND)
        np.fmax.at(top, (iz[above], ix[above]), pts["z"][above])
        g = ok & (pts["cls"] == GROUND)
        np.add.at(gsum, (iz[g], ix[g]), pts["z"][g])
        np.add.at(gcnt, (iz[g], ix[g]), 1)
    ground = np.where(gcnt > 0, gsum / np.maximum(gcnt, 1), np.nan).astype(np.float32)
    np.savez_compressed(path, top=top, ground=ground)
    return {"top": top, "ground": ground}


def read_points(path: Path) -> dict:
    """x, y (EPSG:3857 meters), z (NAVD88 m), classification, return number, number of returns."""
    import laspy
    las = laspy.read(io.BytesIO(path.read_bytes()))
    return {"x": np.asarray(las.x), "y": np.asarray(las.y), "z": np.asarray(las.z, dtype=np.float32),
            "cls": np.asarray(las.classification, dtype=np.uint8),
            "ret": np.asarray(las.return_number, dtype=np.uint8),
            "nret": np.asarray(las.number_of_returns, dtype=np.uint8)}
