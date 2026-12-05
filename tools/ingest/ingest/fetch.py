"""Network fetching, kept apart from processing. Everything is cached on disk."""
from __future__ import annotations

import io
import json
import time
from pathlib import Path

import requests

from .geo import EAST, NORTH, SOUTH, WEST

CACHE = Path(__file__).resolve().parent.parent / "cache"
UA = "map-ingest-script/0.1"
DEM_URL = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
OVERPASS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
# UTM 10N bounds of the box, padded so the local grid is fully covered.
DEM_PAD_M = 80.0
DEM_PIXEL_M = 2.0


def utm_bounds():
    from pyproj import Transformer
    t = Transformer.from_crs("EPSG:4326", "EPSG:26910", always_xy=True)
    xs, ys = t.transform([WEST, EAST, WEST, EAST], [SOUTH, SOUTH, NORTH, NORTH])
    w, e = min(xs) - DEM_PAD_M, max(xs) + DEM_PAD_M
    s, n = min(ys) - DEM_PAD_M, max(ys) + DEM_PAD_M
    # snap to the pixel size so the raster is a clean multiple
    w, s = (w // DEM_PIXEL_M) * DEM_PIXEL_M, (s // DEM_PIXEL_M) * DEM_PIXEL_M
    e, n = -(-e // DEM_PIXEL_M) * DEM_PIXEL_M, -(-n // DEM_PIXEL_M) * DEM_PIXEL_M
    return w, s, e, n


def fetch_dem() -> Path:
    """GeoTIFF (float32 meters) in UTM 10N covering the box; tiles stitched in dem.py."""
    CACHE.mkdir(exist_ok=True)
    w, s, e, n = utm_bounds()
    tile_px = 1000
    step = tile_px * DEM_PIXEL_M
    tiles = []
    y = s
    while y < n:
        x = w
        while x < e:
            x2, y2 = min(x + step, e), min(y + step, n)
            path = CACHE / f"dem_{int(x)}_{int(y)}_{int(x2)}_{int(y2)}.tif"
            if not path.exists():
                size = f"{int((x2 - x) / DEM_PIXEL_M)},{int((y2 - y) / DEM_PIXEL_M)}"
                params = dict(bbox=f"{x},{y},{x2},{y2}", bboxSR=26910, imageSR=26910, size=size,
                              format="tiff", pixelType="F32", noData=-9999,
                              interpolation="RSP_BilinearInterpolation", f="image")
                r = _get(DEM_URL, params)
                path.write_bytes(r.content)
            tiles.append(((x, y, x2, y2), path))
            x += step
        y += step
    index = CACHE / "dem_tiles.json"
    index.write_text(json.dumps({"pixel_m": DEM_PIXEL_M, "tiles": [[list(b), p.name] for b, p in tiles]}))
    return index


def _get(url, params, tries=4):
    last = None
    for i in range(tries):
        try:
            r = requests.get(url, params=params, headers={"User-Agent": UA}, timeout=180)
            if r.status_code == 200:
                return r
            last = f"HTTP {r.status_code}"
        except requests.RequestException as ex:
            last = repr(ex)
        time.sleep(5 * 2 ** i)
    raise RuntimeError(f"fetch failed: {url}: {last}")


OVERPASS_QUERY = """[out:json][timeout:180][bbox:{s},{w},{n},{e}];
(
  way["highway"];
  way["building"];
  way["natural"~"^(wood|grassland|scrub|beach|sand|water|coastline)$"];
  way["landuse"~"^(forest|grass)$"];
  way["leisure"~"^(park|pitch|golf_course)$"];
  way["amenity"="parking"];
  relation["building"]["type"="multipolygon"];
  relation["natural"~"^(wood|grassland|scrub|beach|sand|water)$"]["type"="multipolygon"];
  relation["landuse"~"^(forest|grass)$"]["type"="multipolygon"];
  relation["leisure"~"^(park|pitch|golf_course)$"]["type"="multipolygon"];
);
out geom;
"""


def fetch_osm() -> Path:
    CACHE.mkdir(exist_ok=True)
    path = CACHE / "overpass.json"
    if path.exists():
        return path
    q = OVERPASS_QUERY.format(s=SOUTH, w=WEST, n=NORTH, e=EAST)
    last = None
    for rnd in range(4):
        for url in OVERPASS:
            try:
                r = requests.post(url, data={"data": q}, headers={"User-Agent": UA}, timeout=240)
                if r.status_code == 200 and r.text.lstrip().startswith("{"):
                    path.write_text(r.text)
                    return path
                last = f"{url}: HTTP {r.status_code}"
            except requests.RequestException as ex:
                last = f"{url}: {ex!r}"
            print("overpass retry:", last, flush=True)
        time.sleep(15 * (rnd + 1))
    raise RuntimeError(f"overpass failed: {last}")


if __name__ == "__main__":
    print(fetch_osm())
    print(fetch_dem())
