"""Local tangent-plane coordinates and the height grid layout.

Convention (the contract with the game):
  x = east, z = south (north is -z), y = up, meters, origin at the box center.
  Grid cell (row, col) sits at x = x0 + col*spacing, z = z0 + row*spacing.
  Row 0 is the NORTH edge (most negative z); rows advance toward +z (south).
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from pyproj import Transformer

# Presidio box (WGS84)
WEST, EAST = -122.487, -122.445
SOUTH, NORTH = 37.787, 37.812
SPACING_M = 3.0


class LocalProjection:
    """Azimuthal equidistant plane centered on (lat0, lon0); returns (x east, z south)."""

    def __init__(self, lat0: float, lon0: float):
        self.lat0, self.lon0 = lat0, lon0
        crs = f"+proj=aeqd +lat_0={lat0} +lon_0={lon0} +datum=WGS84 +units=m"
        self._fwd = Transformer.from_crs("EPSG:4326", crs, always_xy=True)
        self._inv = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)

    def to_local(self, lon, lat):
        e, n = self._fwd.transform(np.asarray(lon, dtype=float), np.asarray(lat, dtype=float))
        return e, -n  # x east, z = -north

    def to_lonlat(self, x, z):
        lon, lat = self._inv.transform(np.asarray(x, dtype=float), -np.asarray(z, dtype=float))
        return lon, lat


@dataclass(frozen=True)
class Grid:
    cols: int
    rows: int
    spacing_m: float
    x0: float
    z0: float

    @property
    def x1(self) -> float:
        return self.x0 + (self.cols - 1) * self.spacing_m

    @property
    def z1(self) -> float:
        return self.z0 + (self.rows - 1) * self.spacing_m

    def cell_xz(self):
        """Meshgrid of (X, Z) cell coordinates, shape (rows, cols)."""
        xs = self.x0 + np.arange(self.cols) * self.spacing_m
        zs = self.z0 + np.arange(self.rows) * self.spacing_m
        return np.meshgrid(xs, zs)

    def index_of(self, x, z):
        """Fractional (row, col) of a local point."""
        return (np.asarray(z) - self.z0) / self.spacing_m, (np.asarray(x) - self.x0) / self.spacing_m

    def sample(self, heights: np.ndarray, x, z):
        """Bilinear height at local points (clamped at the grid edge)."""
        r, c = self.index_of(x, z)
        r = np.clip(r, 0, self.rows - 1 - 1e-9)
        c = np.clip(c, 0, self.cols - 1 - 1e-9)
        r0, c0 = np.floor(r).astype(int), np.floor(c).astype(int)
        fr, fc = r - r0, c - c0
        h = heights
        return (h[r0, c0] * (1 - fr) * (1 - fc) + h[r0, c0 + 1] * (1 - fr) * fc
                + h[r0 + 1, c0] * fr * (1 - fc) + h[r0 + 1, c0 + 1] * fr * fc)


def box_center():
    return (SOUTH + NORTH) / 2, (WEST + EAST) / 2


def grid_for_box(proj: LocalProjection, spacing_m: float = SPACING_M) -> Grid:
    """Smallest grid, centered on the origin, covering the whole lon/lat box."""
    lons = np.array([WEST, EAST, WEST, EAST])
    lats = np.array([SOUTH, SOUTH, NORTH, NORTH])
    x, z = proj.to_local(lons, lats)
    half_x = float(np.max(np.abs(x)))
    half_z = float(np.max(np.abs(z)))
    nx = int(np.ceil(half_x / spacing_m))
    nz = int(np.ceil(half_z / spacing_m))
    return Grid(cols=2 * nx + 1, rows=2 * nz + 1, spacing_m=spacing_m,
                x0=-nx * spacing_m, z0=-nz * spacing_m)
