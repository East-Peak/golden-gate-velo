"""Read the cached 3DEP tiles (UTM 10N) and resample them onto the local grid."""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import tifffile
from pyproj import Transformer
from scipy.ndimage import map_coordinates

NODATA = -9000.0


@dataclass
class Mosaic:
    data: np.ndarray   # (rows, cols), north-up, float32 meters
    west: float        # UTM easting of the west edge
    north: float       # UTM northing of the north edge
    pixel_m: float

    @classmethod
    def from_tiles(cls, tiles, pixel_m):
        west = min(b[0] for b, _ in tiles)
        north = max(b[3] for b, _ in tiles)
        east = max(b[2] for b, _ in tiles)
        south = min(b[1] for b, _ in tiles)
        out = np.full((round((north - south) / pixel_m), round((east - west) / pixel_m)), np.nan, np.float32)
        for (x, y, x2, y2), arr in tiles:
            r, c = round((north - y2) / pixel_m), round((x - west) / pixel_m)
            out[r:r + arr.shape[0], c:c + arr.shape[1]] = arr
        return cls(out, west, north, pixel_m)

    @classmethod
    def from_cache(cls, index_path: Path):
        idx = json.loads(Path(index_path).read_text())
        tiles = []
        for bbox, name in idx["tiles"]:
            arr = tifffile.imread(Path(index_path).parent / name).astype(np.float32)
            arr[arr < NODATA] = np.nan
            tiles.append((tuple(bbox), arr))
        return cls.from_tiles(tiles, idx["pixel_m"])


def resample_to_grid(mosaic: Mosaic, proj, grid) -> np.ndarray:
    """Bilinear heights at each local grid cell center-point, shape (rows, cols)."""
    X, Z = grid.cell_xz()
    lon, lat = proj.to_lonlat(X, Z)
    e, n = Transformer.from_crs("EPSG:4326", "EPSG:26910", always_xy=True).transform(lon, lat)
    # pixel centers sit at +0.5
    col = (e - mosaic.west) / mosaic.pixel_m - 0.5
    row = (mosaic.north - n) / mosaic.pixel_m - 0.5
    return map_coordinates(mosaic.data, [row, col], order=1, mode="nearest").astype(np.float32)
