"""Where the city build is: the bounds, the tile scheme, and how the work is cut into requests and regions."""
from __future__ import annotations

from . import geo, tiles

ORIGIN = geo.box_center()                    # (37.7995, -122.466): the Presidio origin, kept for the whole city
WEST, EAST = -122.5150, -122.3550
SOUTH, NORTH = 37.7075, 37.8160              # north reaches the Golden Gate Bridge's south tower
SCHEME = tiles.TileScheme(x0=-4923.0, z0=-2157.0, cols=20, rows=17)
SPACING_M = tiles.SPACING_M
MARGIN_M = 60.0                              # context cut around a tile when its trees and cover are computed
DEM_PIXEL_M = 2.0
DEM_PAD_M = 80.0


def proj() -> geo.LocalProjection:
    return geo.LocalProjection(*ORIGIN)


def scheme_lonlat_bounds():
    """(west, south, east, north) in degrees of the whole tile scheme (a little more than the city bounds)."""
    import numpy as np
    p = proj()
    x1 = SCHEME.x0 + SCHEME.cols * tiles.SIZE_M
    z1 = SCHEME.z0 + SCHEME.rows * tiles.SIZE_M
    xs = np.array([SCHEME.x0, x1, SCHEME.x0, x1])
    zs = np.array([SCHEME.z0, SCHEME.z0, z1, z1])
    lon, lat = p.to_lonlat(xs, zs)
    return float(lon.min()), float(lat.min()), float(lon.max()), float(lat.max())


def utm_bounds():
    """UTM 10N bounds of the whole scheme, padded and snapped to the DEM pixel."""
    from pyproj import Transformer
    w, s, e, n = scheme_lonlat_bounds()
    t = Transformer.from_crs("EPSG:4326", "EPSG:26910", always_xy=True)
    xs, ys = t.transform([w, e, w, e], [s, s, n, n])
    snap = DEM_PIXEL_M
    return ((min(xs) - DEM_PAD_M) // snap * snap, (min(ys) - DEM_PAD_M) // snap * snap,
            -(-(max(xs) + DEM_PAD_M) // snap) * snap, -(-(max(ys) + DEM_PAD_M) // snap) * snap)


def osm_chunks(n_lon: int = 5, n_lat: int = 4):
    """(south, west, north, east) boxes that tile the city bounds, for polite Overpass queries."""
    out = []
    for j in range(n_lat):
        for i in range(n_lon):
            out.append((SOUTH + (NORTH - SOUTH) * j / n_lat, WEST + (EAST - WEST) * i / n_lon,
                        SOUTH + (NORTH - SOUTH) * (j + 1) / n_lat, WEST + (EAST - WEST) * (i + 1) / n_lon))
    return out


def region_grid(tx: int, tz: int, margin_m: float = MARGIN_M) -> geo.Grid:
    """The 3 m node grid of a tile with a margin on every side (same nodes as the city mosaic)."""
    ox, oz = SCHEME.origin(tx, tz)
    k = int(round(margin_m / SPACING_M))
    n = tiles.CELLS + 1 + 2 * k
    return geo.Grid(cols=n, rows=n, spacing_m=SPACING_M, x0=ox - k * SPACING_M, z0=oz - k * SPACING_M)


def city_grid() -> geo.Grid:
    return geo.Grid(cols=SCHEME.cols * tiles.CELLS + 1, rows=SCHEME.rows * tiles.CELLS + 1,
                    spacing_m=SPACING_M, x0=SCHEME.x0, z0=SCHEME.z0)
