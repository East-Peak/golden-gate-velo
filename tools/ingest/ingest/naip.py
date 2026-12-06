"""The cached NAIP tiles (EPSG:3857, bands R, G, B, NIR) resampled onto a local grid. Reference only:
used to tell vegetation from hard surfaces (NDVI) and to make the accuracy side-by-sides."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import tifffile
from pyproj import Transformer
from scipy.ndimage import map_coordinates


class Mosaic:
    def __init__(self, index_path: Path):
        idx = json.loads(Path(index_path).read_text())
        tiles = [(b, Path(index_path).parent / name) for b, name in idx["tiles"]]
        self.pixel = idx["pixel"]
        self.west = min(b[0] for b, _ in tiles)
        self.north = max(b[3] for b, _ in tiles)
        east = max(b[2] for b, _ in tiles)
        south = min(b[1] for b, _ in tiles)
        h, w = round((self.north - south) / self.pixel), round((east - self.west) / self.pixel)
        self.data = np.zeros((h, w, 4), np.uint8)
        for b, path in tiles:
            arr = tifffile.imread(path)
            if arr.shape[0] == 4:
                arr = np.moveaxis(arr, 0, -1)
            r, c = round((self.north - b[3]) / self.pixel), round((b[0] - self.west) / self.pixel)
            self.data[r:r + arr.shape[0], c:c + arr.shape[1]] = arr[..., :4]

    def sample(self, proj, xs, zs, order=1) -> np.ndarray:
        """Band values (..., 4) as float32 at local points (x east, z south)."""
        lon, lat = proj.to_lonlat(xs, zs)
        mx, my = Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True).transform(lon, lat)
        col = (mx - self.west) / self.pixel - 0.5
        row = (self.north - my) / self.pixel - 0.5
        return np.stack([map_coordinates(self.data[..., b].astype(np.float32), [row, col], order=order, mode="nearest")
                         for b in range(4)], axis=-1)


def ndvi(bands: np.ndarray) -> np.ndarray:
    """(NIR - red) / (NIR + red), 0 where both are dark."""
    r, nir = bands[..., 0].astype(np.float32), bands[..., 3].astype(np.float32)
    s = r + nir
    return np.where(s > 0, (nir - r) / np.maximum(s, 1e-6), 0.0)
