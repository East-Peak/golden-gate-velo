"""Network fetching, kept apart from processing. Everything is cached on disk."""
from __future__ import annotations

import io
import json
import time
from pathlib import Path

import numpy as np
import requests

from .geo import EAST, NORTH, SOUTH, WEST

CACHE = Path(__file__).resolve().parent.parent / "cache"
UA = "map-ingest-script/0.1"
DEM_URL = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
OVERPASS = [
    "https://overpass.openstreetmap.fr/api/interpreter",
    "https://overpass-api.de/api/interpreter",
    "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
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


def fetch_dem(bounds=None, index_name: str = "dem_tiles.json", workers: int = 1) -> Path:
    """GeoTIFF (float32 meters) in UTM 10N covering the box (or `bounds`); tiles stitched in dem.py."""
    CACHE.mkdir(exist_ok=True)
    w, s, e, n = bounds or utm_bounds()
    tile_px = 1000
    step = tile_px * DEM_PIXEL_M
    jobs = []
    y = s
    while y < n:
        x = w
        while x < e:
            jobs.append((x, y, min(x + step, e), min(y + step, n)))
            x += step
        y += step

    def one(b):
        x, y, x2, y2 = b
        path = CACHE / f"dem_{int(x)}_{int(y)}_{int(x2)}_{int(y2)}.tif"
        if not path.exists():
            size = f"{int((x2 - x) / DEM_PIXEL_M)},{int((y2 - y) / DEM_PIXEL_M)}"
            params = dict(bbox=f"{x},{y},{x2},{y2}", bboxSR=26910, imageSR=26910, size=size,
                          format="tiff", pixelType="F32", noData=-9999,
                          interpolation="RSP_BilinearInterpolation", f="image")
            tmp = path.with_suffix(".part")
            tmp.write_bytes(_get(DEM_URL, params).content)
            tmp.rename(path)
        return b, path

    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(workers) as ex:
        tiles = list(ex.map(one, jobs))
    index = CACHE / index_name
    index.write_text(json.dumps({"pixel_m": DEM_PIXEL_M, "tiles": [[list(b), p.name] for b, p in tiles]}))
    return index


NAIP_URL = "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPPlus/ImageServer/exportImage"
NAIP_PIXEL = 0.75      # EPSG:3857 units (about 0.6 m on the ground here: NAIP's own resolution)
NAIP_TILE_PX = 2000


def box_3857():
    from pyproj import Transformer
    t = Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True)
    x0, y0 = t.transform(WEST, SOUTH)
    x1, y1 = t.transform(EAST, NORTH)
    return x0, y0, x1, y1


def fetch_naip(workers: int = 2, box=None, index_name: str = "naip_tiles.json", want=None) -> Path:
    """USDA NAIP 4-band (R, G, B, NIR) GeoTIFF tiles in EPSG:3857 covering the box. Reference imagery for
    checking and classifying ground cover; it is never shipped."""
    from concurrent.futures import ThreadPoolExecutor
    CACHE.mkdir(exist_ok=True)
    x0, y0, x1, y1 = box or box_3857()
    step = NAIP_TILE_PX * NAIP_PIXEL
    x0, y0 = (x0 // step) * step, (y0 // step) * step
    jobs = []
    y = y0
    while y < y1:
        x = x0
        while x < x1:
            if want is None or want((x, y, x + step, y + step)):
                jobs.append((x, y, x + step, y + step))
            x += step
        y += step

    def one(b):
        path = CACHE / f"naip_{int(b[0])}_{int(b[1])}.tif"
        if not path.exists():
            # the server times out on cold 2000 px requests: ask for four 1000 px quarters
            import tifffile
            half, px = step / 2, NAIP_TILE_PX // 2
            img = np.zeros((NAIP_TILE_PX, NAIP_TILE_PX, 4), np.uint8)
            for qy in range(2):
                for qx in range(2):
                    qb = (b[0] + qx * half, b[1] + qy * half, b[0] + (qx + 1) * half, b[1] + (qy + 1) * half)
                    if want is not None and not want(qb):
                        continue                                  # open water: no imagery is served, do not ask
                    params = dict(bbox=",".join(str(v) for v in qb), bboxSR=3857, imageSR=3857,
                                  size=f"{px},{px}", format="tiff", pixelType="U8",
                                  bandIds="0,1,2,3", interpolation="RSP_BilinearInterpolation", f="image")
                    try:
                        r = _get(NAIP_URL, params, tries=4)
                    except RuntimeError:
                        # open bay with no imagery answers 504 every time; build.py fails if land is left blank
                        print("NAIP quarter left blank (no imagery served):", qb, flush=True)
                        continue
                    if not r.content.startswith((b"II", b"MM")):
                        raise RuntimeError(f"NAIP tile {qb}: not a TIFF")
                    arr = tifffile.imread(io.BytesIO(r.content))
                    if arr.shape[0] == 4:
                        arr = np.moveaxis(arr, 0, -1)
                    img[(1 - qy) * px:(2 - qy) * px, qx * px:(qx + 1) * px] = arr[..., :4]   # north is up
            tifffile.imwrite(path.with_suffix(".part.tif"), img)
            path.with_suffix(".part.tif").rename(path)
        return [list(b), path.name]

    with ThreadPoolExecutor(workers) as ex:
        tiles = list(ex.map(one, jobs))
    index = CACHE / index_name
    index.write_text(json.dumps({"pixel": NAIP_PIXEL, "tiles": tiles}))
    return index


VEG_URL = ("https://services1.arcgis.com/fBc8EJBxQRMcHlei/arcgis/rest/services/"
           "GOGA_San_Mateo_County_and_San_Francisco_Fine_Scale_Vegetation/FeatureServer/0/query")
STREET_TREES_URL = "https://data.sf.gov/resource/tkzw-k3nq.json"


def fetch_vegetation() -> Path:
    """Fine-scale vegetation map polygons (2018) over the box, GeoJSON in WGS84."""
    CACHE.mkdir(exist_ok=True)
    path = CACHE / "vegetation.geojson"
    if not path.exists():
        params = dict(where="1=1", geometry=f"{WEST},{SOUTH},{EAST},{NORTH}", geometryType="esriGeometryEnvelope",
                      inSR=4326, spatialRel="esriSpatialRelIntersects", outSR=4326, geometryPrecision=6,
                      outFields="MAP_CLASS_,LIFEFORM_1,STAND_HT_M", f="geojson")
        r = _get(VEG_URL, params)
        if '"features"' not in r.text[:2000] and '"features"' not in r.text:
            raise RuntimeError("vegetation map: no features in the response")
        path.write_text(r.text)
    return path


def fetch_street_trees() -> Path:
    """San Francisco Public Works street tree inventory rows inside the box (DataSF, PDDL)."""
    CACHE.mkdir(exist_ok=True)
    path = CACHE / "street_trees.json"
    if not path.exists():
        params = {"$where": f"latitude between {SOUTH} and {NORTH} and longitude between {WEST} and {EAST}",
                  "$select": "treeid,legalstatus,species,siteinfo,planttype,mapdbh,latitude,longitude,data_as_of",
                  "$limit": 50000, "$order": "treeid"}
        rows = _get(STREET_TREES_URL, params).json()
        path.write_text(json.dumps(rows))
    return path


def _get(url, params, tries=8):
    last = None
    for i in range(tries):
        try:
            r = requests.get(url, params=params, headers={"User-Agent": UA}, timeout=300)
            if r.status_code == 200:
                return r
            last = f"HTTP {r.status_code}"
        except requests.RequestException as ex:
            last = repr(ex)
        time.sleep(min(5 * 2 ** i, 90))
    raise RuntimeError(f"fetch failed: {url}: {last}")


OVERPASS_QUERY = """[out:json][timeout:180][bbox:{s},{w},{n},{e}];
(
  way["highway"];
  way["building"];
  way["natural"];
  way["landuse"];
  way["leisure"];
  way["golf"];
  way["amenity"="parking"];
  way["area:highway"];
  way["place"="square"];
  way["man_made"~"^(pier|breakwater)$"];
  node["natural"="tree"];
  relation["building"]["type"="multipolygon"];
  relation["natural"]["type"="multipolygon"];
  relation["landuse"]["type"="multipolygon"];
  relation["leisure"]["type"="multipolygon"];
  relation["amenity"="parking"]["type"="multipolygon"];
);
out geom;
"""


def fetch_osm() -> Path:
    import hashlib
    CACHE.mkdir(exist_ok=True)
    q = OVERPASS_QUERY.format(s=SOUTH, w=WEST, n=NORTH, e=EAST)
    path = CACHE / f"overpass_{hashlib.sha1(q.encode()).hexdigest()[:10]}.json"
    if path.exists():
        return path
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
    print(fetch_vegetation())
    print(fetch_street_trees())
    print(fetch_naip())
