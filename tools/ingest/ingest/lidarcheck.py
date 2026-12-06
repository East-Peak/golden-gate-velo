"""Heights from the 3DEP lidar point cloud at chosen points: the independent check on a road surface's y (the game
and the ingest never read these points for the road itself, only for the terrain and canopy)."""
from __future__ import annotations

import numpy as np
from pyproj import Transformer
from scipy.spatial import cKDTree

from . import ept

MIN_RETURNS = 5


def densest_window(z: np.ndarray, width: float, min_count: int = MIN_RETURNS):
    """Median of the returns in the densest `width`-tall slab (a deck, not the cars and lamps above it)."""
    z = np.sort(np.asarray(z, float))
    if len(z) < min_count:
        return None
    hi = np.searchsorted(z, z + width, side="right")
    counts = hi - np.arange(len(z))
    i = int(np.argmax(counts))
    return float(np.median(z[i:hi[i]])) if counts[i] >= min_count else None


def surface_at(pts: dict, x: float, y: float, mode: str, radius: float = 2.5):
    """Surface height at (x, y) in the points' own plane (meters). mode "ground": median of ground-class returns
    (bare earth, a road on the ground); "deck": the densest slab of the other classes (a bridge deck)."""
    near = np.hypot(pts["x"] - x, pts["y"] - y) <= radius
    if mode == "ground":
        sel = near & (pts["cls"] == ept.GROUND)
        return float(np.median(pts["z"][sel])) if sel.sum() >= 3 else None
    sel = near & (pts["cls"] != ept.GROUND)
    return densest_window(pts["z"][sel], 0.5)


def read_region(proj, x0, z0, x1, z1, max_depth: int = 8) -> dict:
    """All lidar points (EPSG:3857 x, y; z NAVD88; class) over a local-meters box."""
    to_3857 = Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True)
    lon, lat = proj.to_lonlat(np.array([x0, x1, x0, x1]), np.array([z0, z0, z1, z1]))
    mx, my = to_3857.transform(lon, lat)
    box = (float(min(mx)) - 10, float(min(my)) - 10, float(max(mx)) + 10, float(max(my)) + 10)
    cube = ept.info()["bounds"]
    keys = ept.select_nodes(ept.load_hierarchy(cube, box, max_depth), cube, box, max_depth)
    parts = [ept.read_points(p) for p in ept.fetch_nodes(keys)]
    return {k: np.concatenate([p[k] for p in parts]) for k in ("x", "y", "z", "cls")} if parts else \
        {"x": np.zeros(0), "y": np.zeros(0), "z": np.zeros(0, np.float32), "cls": np.zeros(0, np.uint8)}


def checkpoints(proj, points: list, radius: float = 2.5) -> list:
    """For [(x, z, mode)] in local meters, the lidar height of each (None if the lidar has too little there)."""
    xs, zs = np.array([p[0] for p in points]), np.array([p[1] for p in points])
    pts = read_region(proj, xs.min() - 5, zs.min() - 5, xs.max() + 5, zs.max() + 5)
    lon, lat = proj.to_lonlat(xs, zs)
    mx, my = Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True).transform(lon, lat)
    tree = cKDTree(np.c_[pts["x"], pts["y"]])
    out = []
    for (x, z, mode), px, py in zip(points, mx, my):
        # 3857 stretches meters by 1/cos(lat): search a ground radius in those units
        idx = tree.query_ball_point([px, py], radius / np.cos(np.radians(proj.lat0)))
        sub = {k: v[idx] for k, v in pts.items()}
        out.append(surface_at(sub, px, py, mode, radius / np.cos(np.radians(proj.lat0))))
    return out
