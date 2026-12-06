"""Canopy height model and individual trees from the lidar point cloud.

The San Francisco 2023 collection classifies only ground (2), not vegetation, so the canopy is the
highest unclassified return (class 1) per 1 m cell, minus the bare earth from the collection's own
ground returns, kept only where it is vegetation: outside OSM buildings (buffered), and green in
the NAIP near-infrared (NDVI), which drops roofs, cars, wires, the bridge and other hard surfaces.
Trees are local maxima of the smoothed canopy with a window that widens with height; each crown is
the watershed basin of its top."""
from __future__ import annotations

import numpy as np
from scipy import ndimage

MIN_TREE_M = 3.0         # a top lower than this is a shrub, not a tree
MAX_TREE_M = 65.0        # taller returns are birds, wires or noise
CROWN_FLOOR_M = 2.0      # canopy lower than this is not part of any crown
MIN_CROWN_M = 2.0
SPIKE_SHARE = 0.5        # a top whose smoothed canopy is under this share of its height is one thin spike


def rasterize_max(ix, iz, v, shape) -> np.ndarray:
    """Per-cell maximum of v at integer cells (iz, ix); NaN where no point fell."""
    out = np.full(shape, -np.inf, np.float32)
    ok = (ix >= 0) & (iz >= 0) & (ix < shape[1]) & (iz < shape[0])
    np.maximum.at(out, (iz[ok], ix[ok]), v[ok])
    out[np.isneginf(out)] = np.nan
    return out


def fill_nearest(a: np.ndarray) -> np.ndarray:
    """NaN cells take the value of the nearest valid cell."""
    holes = np.isnan(a)
    if not holes.any():
        return a
    idx = ndimage.distance_transform_edt(holes, return_distances=False, return_indices=True)
    return a[tuple(idx)]


def window_radius_m(h):
    """Search radius for a tree top at height h: small trees sit close, big crowns spread."""
    return np.clip(1.0 + 0.12 * np.asarray(h, float), 1.5, 5.0)


def canopy_surface(chm: np.ndarray, excluded: np.ndarray | None = None) -> np.ndarray:
    """Fill single-cell gaps (lidar pits) with the 3x3 median and smooth lightly, NaN treated as 0.
    Excluded cells (roofs, water, nothing green) are not gaps: they are never filled and stay 0."""
    a = np.nan_to_num(chm, nan=0.0)
    med = ndimage.median_filter(a, size=3)
    a = np.where(a < med - 1.0, med, a)
    s = ndimage.gaussian_filter(a, 0.7)
    if excluded is not None:
        s[excluded] = 0.0
    return s


def detect_trees(chm: np.ndarray, cell_m: float = 1.0, excluded: np.ndarray | None = None) -> list[dict]:
    """Trees in a canopy height model (meters above ground, NaN or 0 where there is none).
    `excluded` marks cells that hold no vegetation whatever the lidar says: no top stands on one and
    no crown spreads over one. Returns dicts with row, col (cell of the top), height_m and crown_m."""
    s = canopy_surface(chm, excluded)
    tops = np.zeros(s.shape, bool)
    radii = np.unique(np.round(window_radius_m(np.arange(0, 70)) / cell_m).astype(int))
    for r in radii:
        yy, xx = np.mgrid[-r:r + 1, -r:r + 1]
        peak = s >= ndimage.maximum_filter(s, footprint=(xx * xx + yy * yy) <= r * r) - 1e-6
        band = np.round(window_radius_m(s) / cell_m).astype(int) == r
        tops |= peak & band
    tops &= s >= MIN_TREE_M
    # plateaus give several equal maxima: keep one per connected group
    lab, n = ndimage.label(tops, structure=np.ones((3, 3)))
    if n == 0:
        return []
    centers = ndimage.center_of_mass(tops, lab, range(1, n + 1))
    markers = np.zeros(s.shape, np.int32)
    keep = []
    for k, (r, c) in enumerate(centers, start=1):
        r, c = int(round(r)), int(round(c))
        if not tops[r, c]:
            rr, cc = np.argwhere(lab == k)[0]
            r, c = int(rr), int(cc)
        markers[r, c] = k
        keep.append((k, r, c))
    crowns = _watershed(s, markers)
    area = ndimage.sum(np.ones_like(s), crowns, index=np.arange(n + 1)) * cell_m * cell_m
    out = []
    for k, r, c in keep:
        h = float(np.nanmax(chm[max(r - 1, 0):r + 2, max(c - 1, 0):c + 2]))
        if not np.isfinite(h) or h < MIN_TREE_M:
            h = float(s[r, c])
        if s[r, c] < SPIKE_SHARE * h:
            continue   # a spike with no crown around it: a pole, mast or wire, not a tree
        crown = max(2.0 * float(np.sqrt(area[k] / np.pi)), MIN_CROWN_M)
        out.append({"row": r, "col": c, "height_m": min(h, MAX_TREE_M),
                    "crown_m": min(crown, 1.2 * h + 4.0)})
    return out


def _watershed(surface: np.ndarray, markers: np.ndarray) -> np.ndarray:
    """Basins of the markers on the inverted canopy, limited to canopy above CROWN_FLOOR_M."""
    top = float(surface.max()) if surface.size else 1.0
    inv = np.clip((top - surface) / max(top, 1e-6) * 65000, 0, 65535).astype(np.uint16)
    m = markers.copy()
    m[(surface < CROWN_FLOOR_M) & (m == 0)] = -1   # background marker
    lab = ndimage.watershed_ift(inv, m)
    lab[surface < CROWN_FLOOR_M] = 0
    lab[lab < 0] = 0
    return lab
