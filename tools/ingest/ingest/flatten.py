"""Road flattening: the height grid is the one truth for where the ground is.

For every kept road the raw DEM profile along the centerline is smoothed, junction
nodes shared between ways are made to agree, and grid cells near the road take the
smoothed centerline height of the nearest point on it, easing back to raw terrain
across a shoulder. Overlapping roads blend by closeness (order independent).
"""
from __future__ import annotations

import numpy as np

DENSE_STEP_M = 1.5
SMOOTH_WINDOW_M = 30.0
CORE_EXTRA_M = 0.5
MIN_CORE_HALF_M = 2.5
SHOULDER_M = 5.0
BLEND_POWER = 4
JUNCTION_FADE_M = 40.0


def densify(xz, step: float):
    """Polyline with spacing <= step that still contains every original vertex.
    Returns (points (N,2), indices of the original vertices in it)."""
    xz = np.asarray(xz, dtype=float)
    out, vert_idx = [xz[0]], [0]
    for a, b in zip(xz[:-1], xz[1:]):
        n = max(1, int(np.ceil(np.hypot(*(b - a)) / step - 1e-9)))
        for k in range(1, n + 1):
            out.append(a + (b - a) * k / n)
        vert_idx.append(len(out) - 1)
    return np.array(out), vert_idx


def smooth_profile(s: np.ndarray, y: np.ndarray, window_m: float) -> np.ndarray:
    """Moving average over arc length with a symmetric window that shrinks toward the
    ends, so a straight slope is reproduced exactly (including at the endpoints)."""
    grid = np.arange(0.0, s[-1] + 0.5, 0.5)
    yg = np.interp(grid, s, y)
    integral = np.concatenate([[0.0], np.cumsum((yg[1:] + yg[:-1]) * 0.25)])   # trapezoids, dx=0.5
    half = np.minimum(window_m / 2, np.minimum(s, s[-1] - s))
    lo, hi = np.interp(s - half, grid, integral), np.interp(s + half, grid, integral)
    with np.errstate(divide="ignore", invalid="ignore"):
        avg = (hi - lo) / (2 * half)
    return np.where(half < 0.25, y, avg)


def _arclen(pts):
    return np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])


def _junction_deltas(profiles, roads):
    """Per-road additive correction so ways sharing an OSM node meet at the same height."""
    at_node = {}
    for ri, r in enumerate(roads):
        for nid, vi in zip(r["node_ids"], profiles[ri]["vert_idx"]):
            at_node.setdefault(nid, []).append((ri, vi))
    anchors = {ri: [] for ri in range(len(roads))}
    for nid, hits in at_node.items():
        if len({ri for ri, _ in hits}) < 2:
            continue
        target = np.mean([profiles[ri]["y"][vi] for ri, vi in hits])
        for ri, vi in hits:
            anchors[ri].append((profiles[ri]["s"][vi], target - profiles[ri]["y"][vi]))
    for ri, pts in anchors.items():
        p = profiles[ri]
        if not pts:
            continue
        real = sorted(pts)
        xs, ds = [a for a, _ in real], [d for _, d in real]
        full = list(real)
        for a, _ in real:                       # fade to zero away from junctions
            for edge in (a - JUNCTION_FADE_M, a + JUNCTION_FADE_M):
                if not any(min(a, edge) < b < max(a, edge) for b in xs):
                    full.append((edge, 0.0))
        full.sort()
        fx, fd = zip(*full)
        p["y"] = p["y"] + np.interp(p["s"], fx, fd)


def flatten(grid, raw: np.ndarray, roads: list, adjust=None):
    """Return (flattened heights, {road id: (dense points (N,2), y (N,))}). `adjust(profiles, roads)` may change the
    centerline profiles (each {pts, vert_idx, s, y}) once junctions agree, before the terrain is cut to them."""
    profiles = []
    for r in roads:
        pts, vidx = densify(r["xz"], DENSE_STEP_M)
        s = _arclen(pts)
        y_raw = grid.sample(raw, pts[:, 0], pts[:, 1])
        profiles.append({"pts": pts, "vert_idx": vidx, "s": s, "y": smooth_profile(s, y_raw, SMOOTH_WINDOW_M)})
    _junction_deltas(profiles, roads)
    if adjust is not None:
        adjust(profiles, roads)

    num = np.zeros(raw.size)
    den = np.zeros(raw.size)
    wmax = np.zeros(raw.size)
    for r, p in zip(roads, profiles):
        core = max(r["width_m"] / 2 + CORE_EXTRA_M, MIN_CORE_HALF_M)
        idx, dist, yy = _road_cells(grid, p["pts"], p["y"], core + SHOULDER_M)
        w = np.clip(1.0 - (dist - core) / SHOULDER_M, 0.0, 1.0)
        keep = w > 0
        idx, w, yy = idx[keep], w[keep], yy[keep]
        k = w ** BLEND_POWER
        num[idx] += k * yy
        den[idx] += k
        wmax[idx] = np.maximum(wmax[idx], w)
    flat = raw.astype(np.float64).ravel().copy()
    hit = den > 0
    flat[hit] = flat[hit] * (1 - wmax[hit]) + (num[hit] / den[hit]) * wmax[hit]
    out = flat.reshape(raw.shape).astype(np.float32)
    return out, {r["id"]: (p["pts"], p["y"]) for r, p in zip(roads, profiles)}


def _road_cells(grid, pts, y, reach):
    """For every grid cell within `reach` of the polyline: (flat index, distance to the
    nearest point of the polyline, centerline height interpolated at that point)."""
    sp = grid.spacing_m
    all_idx, all_d, all_y = [], [], []
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        lo = np.minimum(a, b) - reach
        hi = np.maximum(a, b) + reach
        c0 = max(int(np.ceil((lo[0] - grid.x0) / sp)), 0)
        c1 = min(int(np.floor((hi[0] - grid.x0) / sp)), grid.cols - 1)
        r0 = max(int(np.ceil((lo[1] - grid.z0) / sp)), 0)
        r1 = min(int(np.floor((hi[1] - grid.z0) / sp)), grid.rows - 1)
        if c0 > c1 or r0 > r1:
            continue
        cs, rs = np.meshgrid(np.arange(c0, c1 + 1), np.arange(r0, r1 + 1))
        px, pz = grid.x0 + cs * sp, grid.z0 + rs * sp
        d = b - a
        L2 = d @ d
        t = np.clip(((px - a[0]) * d[0] + (pz - a[1]) * d[1]) / L2, 0, 1) if L2 > 0 else np.zeros_like(px, float)
        dist = np.hypot(px - (a[0] + t * d[0]), pz - (a[1] + t * d[1]))
        m = dist <= reach
        all_idx.append((rs * grid.cols + cs)[m])
        all_d.append(dist[m])
        all_y.append((y[i] + t * (y[i + 1] - y[i]))[m])
    if not all_idx:
        e = np.array([], dtype=float)
        return e.astype(int), e, e
    idx, dist, yy = map(np.concatenate, (all_idx, all_d, all_y))
    order = np.lexsort((dist, idx))                    # nearest candidate first per cell
    idx, dist, yy = idx[order], dist[order], yy[order]
    first = np.concatenate([[True], idx[1:] != idx[:-1]])
    return idx[first], dist[first], yy[first]


def resample_polyline(points: np.ndarray, max_step: float) -> np.ndarray:
    """Insert points so consecutive spacing (3D) is <= max_step. Original points stay."""
    points = np.asarray(points, dtype=float)
    out = [points[0]]
    for a, b in zip(points[:-1], points[1:]):
        n = max(1, int(np.ceil(np.linalg.norm(b - a) / max_step - 1e-9)))
        for k in range(1, n + 1):
            out.append(a + (b - a) * k / n)
    return np.array(out)
