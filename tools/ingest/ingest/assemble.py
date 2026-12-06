"""Assemble roads, buildings and areas in local coordinates, clipped to the box."""
from __future__ import annotations

import numpy as np
import shapely
from shapely.geometry import Polygon

from . import osm


def clip_road(road: dict, box_poly) -> list[dict]:
    """Split a way into runs of consecutive vertices inside the box (node ids kept)."""
    xs = np.array([p[0] for p in road["xz"]])
    zs = np.array([p[1] for p in road["xz"]])
    inside = shapely.contains_xy(box_poly, xs, zs)
    runs, cur = [], []
    for i, ok in enumerate(inside):
        if ok:
            cur.append(i)
        if (not ok or i == len(inside) - 1) and cur:
            runs.append(cur)
            cur = []
    out = []
    for k, run in enumerate(runs):
        if len(run) < 2:
            continue
        out.append({**road, "id": str(road["id"]) if k == 0 else f"{road['id']}.{k}",
                    "node_ids": [road["node_ids"][i] for i in run],
                    "xz": [tuple(road["xz"][i]) for i in run]})
    return out


def base_height(grid, heights, footprint) -> float:
    """Minimum ground height under a footprint (vertices and interior cell centers)."""
    pts = np.array(footprint, dtype=float)
    lowest = float(np.min(grid.sample(heights, pts[:, 0], pts[:, 1])))
    poly = Polygon(footprint)
    c0 = max(int(np.floor((pts[:, 0].min() - grid.x0) / grid.spacing_m)), 0)
    c1 = min(int(np.ceil((pts[:, 0].max() - grid.x0) / grid.spacing_m)), grid.cols - 1)
    r0 = max(int(np.floor((pts[:, 1].min() - grid.z0) / grid.spacing_m)), 0)
    r1 = min(int(np.ceil((pts[:, 1].max() - grid.z0) / grid.spacing_m)), grid.rows - 1)
    cs, rs = np.meshgrid(np.arange(c0, c1 + 1), np.arange(r0, r1 + 1))
    inside = shapely.contains_xy(poly, grid.x0 + cs * grid.spacing_m, grid.z0 + rs * grid.spacing_m)
    if inside.any():
        lowest = min(lowest, float(heights[rs[inside], cs[inside]].min()))
    return lowest


def clip_area(area: dict, box_poly) -> list[dict]:
    poly = Polygon(area["polygon"], area.get("holes", []))
    if not poly.is_valid:
        poly = poly.buffer(0)
    clipped = poly.intersection(box_poly)
    parts = [clipped] if clipped.geom_type == "Polygon" else [g for g in getattr(clipped, "geoms", []) if g.geom_type == "Polygon"]
    out = []
    for p in parts:
        if p.is_empty or p.area < 1.0:
            continue
        rnd = lambda ring: [(round(x, 2), round(z, 2)) for x, z in ring]
        item = {"kind": area["kind"], "polygon": rnd(osm.ensure_ccw(osm.open_ring(list(p.exterior.coords))))}
        if p.interiors:
            item["holes"] = [rnd(osm.open_ring(list(h.coords))) for h in p.interiors]
        out.append(item)
    return out
