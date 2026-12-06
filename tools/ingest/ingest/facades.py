"""The facade test blocks: one street segment each of the Marina, the Richmond and downtown, written as
small places under data/facades/<block>/ in the usual data contract, with per-building year built, stories,
units, use and assessor neighborhood joined from the SF Assessor's roll.

Sources (all public, no key): DataSF Building Footprints (ynuv-fyni, lidar heights, PDDL), DataSF Assessor
Historical Secured Property Tax Rolls (wv5m-vpq2, PDDL), OpenStreetMap streets (Overpass, ODbL), USGS 3DEP
elevation (public domain). Fetched once, cached under tools/ingest/cache/facades/.

    uv run python -m ingest.facades            # every block
    uv run python -m ingest.facades marina     # one block
"""
from __future__ import annotations

import datetime as dt
import json
import math
import sys
import time
from collections import Counter
from pathlib import Path

import numpy as np
import requests
import shapely
from shapely.geometry import LineString, Point, Polygon

from . import assemble, build, cover, dem, fetch, geo, osm

OUT = Path(__file__).resolve().parents[3] / "data" / "facades"
CACHE = fetch.CACHE / "facades"
FOOTPRINTS_URL = "https://data.sf.gov/resource/ynuv-fyni.json"
ASSESSOR_URL = "https://data.sf.gov/resource/wv5m-vpq2.json"
ROLL_YEAR = "2025"
HALF_M = 210.0          # each place is a square this far either side of the block's middle
FOCUS_REACH_M = 34.0    # buildings this close to the block's street segment are the block
ROUND = 2
PLACEHOLDER_YEAR = 1900  # the roll writes 1900 where the year is not known
OVERPASS = fetch.OVERPASS + ["https://maps.mail.ru/osm/tools/overpass/api/interpreter"]

# a, b: the block's street segment ends (lon, lat), at the two cross streets. Views: where the reference
# photos were taken (lon, lat) and the point they look toward, eye height 1.5 m, horizontal field of view.
BLOCKS = {
    "marina": {
        "name": "Divisadero Street, Beach to North Point (Marina)", "street": "Divisadero Street",
        "a": (-122.443612, 37.803640), "b": (-122.443424, 37.802705),
        "views": [{"name": "beach_south", "photo": "File:Divisadero Street from Beach Street, July 2019.JPG",
                   "at": (-122.443560, 37.803640), "toward": (-122.443110, 37.801100), "hfov": 63.0}],
    },
    "richmond": {
        "name": "34th Avenue, Geary to Clement (Outer Richmond)", "street": "34th Avenue",
        "a": (-122.494300, 37.780620), "b": (-122.494410, 37.782470),
        "views": [
            {"name": "geary_north", "photo": "File:34th Avenue, between Clement Street and Geary Boulevard, "
             "San Francisco 2015-01-03 01.jpg", "at": (-122.494330, 37.780760), "toward": (-122.494450, 37.783000),
             "hfov": 63.0},
            {"name": "mid_north", "photo": "File:34th Avenue, between Clement Street and Geary Boulevard, "
             "San Francisco 2015-01-03.jpg", "at": (-122.494350, 37.781150), "toward": (-122.494460, 37.783000),
             "hfov": 63.0},
        ],
    },
    "downtown": {
        "name": "New Montgomery Street, Market to Mission (downtown)", "street": "New Montgomery Street",
        "a": (-122.402040, 37.788800), "b": (-122.400290, 37.787420),
        "views": [{"name": "market_south", "photo": "File:New Montgomery street from Market street terminus.jpg",
                   "at": (-122.401990, 37.788740), "toward": (-122.399700, 37.786950), "hfov": 60.0}],
    },
}


# ---- pure parts ----------------------------------------------------------------------------------------

def _num(v) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return 0.0


def summarize_rows(rows: list[dict]) -> dict:
    """One building's facts from the assessor rows joined to it (a condo building has one row per unit):
    the most common year built, the tallest story count, the units added up, the most common use and
    neighborhood. Zeros are unknown."""
    years = [int(_num(r.get("year_property_built"))) for r in rows if _num(r.get("year_property_built")) > PLACEHOLDER_YEAR]
    stories = [int(round(_num(r.get("number_of_stories")))) for r in rows if _num(r.get("number_of_stories")) >= 1]
    units = sum(int(round(_num(r.get("number_of_units")))) for r in rows)
    uses = [r["use_definition"] for r in rows if r.get("use_definition")]
    hoods = [r["assessor_neighborhood"] for r in rows if r.get("assessor_neighborhood")]
    return {"year_built": Counter(years).most_common(1)[0][0] if years else None,
            "stories": max(stories) if stories else None,
            "units": units if rows and units > 0 else None,
            "use": Counter(uses).most_common(1)[0][0] if uses else None,
            "hood": Counter(hoods).most_common(1)[0][0] if hoods else None}


def rows_by_footprint(footprints: list, rows: list[dict], point_of, mblrs: list[str]) -> list[list[dict]]:
    """Assessor rows for each footprint: those whose parcel point lies inside it; a footprint with none
    takes the rows of its own parcel (its mblr, "SF" + block + lot)."""
    polys = [Polygon(f) for f in footprints]
    out = [[] for _ in footprints]
    for r in rows:
        p = Point(point_of(r))
        for i, poly in enumerate(polys):
            if poly.contains(p):
                out[i].append(r)
                break
    by_parcel = {}
    for r in rows:
        by_parcel.setdefault(r["parcel_number"], []).append(r)
    for i, m in enumerate(mblrs):
        if not out[i] and m:
            out[i] = list(by_parcel.get(m[2:], []))
    return out


def is_focus(footprint, line, reach: float) -> bool:
    """A building of the block: its middle is within `reach` of the street segment, alongside it."""
    seg = LineString(line)
    c = Polygon(footprint).representative_point()
    t = seg.project(c)
    return 0.0 < t < seg.length and seg.distance(c) <= reach


def street_route(roads: list[dict], street: str, name: str) -> dict:
    """The named street's ways joined end to end into one line (route.json), west or north end first is
    not promised; drops are left empty."""
    pieces = [[tuple(p) for p in r["points"]] for r in roads if r["name"] == street]
    if not pieces:
        raise LookupError(f"no street named {street}")
    line = max(pieces, key=len)
    pieces.remove(line)
    grew = True
    while grew and pieces:
        grew = False
        for s in pieces:
            if _close(s[0], line[-1]):
                line = line + s[1:]
            elif _close(s[-1], line[-1]):
                line = line + s[::-1][1:]
            elif _close(s[-1], line[0]):
                line = s + line[1:]
            elif _close(s[0], line[0]):
                line = s[::-1] + line[1:]
            else:
                continue
            pieces.remove(s)
            grew = True
            break
    pts = np.array(line, float)
    cum = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    return {"name": name, "length_m": round(float(cum[-1]), 1), "climb_m": 0.0,
            "points": np.round(pts, ROUND).tolist(), "cum_dist": np.round(cum, ROUND).tolist(), "drops": []}


def _close(p, q) -> bool:
    return math.dist((p[0], p[2]), (q[0], q[2])) < 0.5


# ---- fetching (cached) ---------------------------------------------------------------------------------

def _cached_json(name: str, url: str, params: dict) -> list:
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / name
    if not path.exists():
        path.write_text(fetch._get(url, params).text)
    return json.loads(path.read_text())


def _bbox(proj):
    lon, lat = proj.to_lonlat(np.array([-HALF_M, HALF_M]), np.array([HALF_M, -HALF_M]))
    return float(lon[0]), float(lat[0]), float(lon[1]), float(lat[1])   # west, south, east, north


def fetch_footprints(key: str, proj) -> list:
    w, s, e, n = _bbox(proj)
    return _cached_json(f"{key}_footprints.json", FOOTPRINTS_URL, {
        "$where": f"within_box(shape, {n}, {w}, {s}, {e})",
        "$select": "sf16_bldgid,mblr,hgt_median_m,peak_1st_m,gnd_min_m,shape", "$limit": 5000})


def fetch_assessor(key: str, blocks: list[str]) -> list:
    quoted = ",".join(f"'{b}'" for b in sorted(blocks))
    return _cached_json(f"{key}_assessor_{ROLL_YEAR}.json", ASSESSOR_URL, {
        "$where": f"block in ({quoted}) and closed_roll_year='{ROLL_YEAR}'",
        "$select": "parcel_number,block,property_location,use_definition,year_property_built,number_of_stories,"
                   "number_of_units,assessor_neighborhood,the_geom", "$limit": 20000})


def fetch_osm(key: str, proj) -> dict:
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f"{key}_overpass.json"
    if not path.exists():
        w, s, e, n = _bbox(proj)
        q = f'[out:json][timeout:120][bbox:{s},{w},{n},{e}];way["highway"];out geom;'
        for attempt in range(8):
            url = OVERPASS[attempt % len(OVERPASS)]
            try:
                r = requests.post(url, data={"data": q}, headers={"User-Agent": fetch.UA}, timeout=180)
                if r.status_code == 200 and r.text.lstrip().startswith("{"):
                    path.write_text(r.text)
                    break
            except requests.RequestException:
                pass
            time.sleep(5 * (attempt + 1))
        else:
            raise RuntimeError("overpass failed")
    return json.loads(path.read_text())


def fetch_dem(key: str, proj) -> dem.Mosaic:
    from pyproj import Transformer
    CACHE.mkdir(parents=True, exist_ok=True)
    w, s, e, n = _bbox(proj)
    t = Transformer.from_crs("EPSG:4326", "EPSG:26910", always_xy=True)
    xs, ys = t.transform([w, e, w, e], [s, s, n, n])
    px = 1.0
    x0, y0 = math.floor(min(xs) - 20), math.floor(min(ys) - 20)
    x1, y1 = math.ceil(max(xs) + 20), math.ceil(max(ys) + 20)
    path = CACHE / f"{key}_dem_{x0}_{y0}_{x1}_{y1}.tif"
    if not path.exists():
        params = dict(bbox=f"{x0},{y0},{x1},{y1}", bboxSR=26910, imageSR=26910, size=f"{int(x1 - x0)},{int(y1 - y0)}",
                      format="tiff", pixelType="F32", noData=-9999, interpolation="RSP_BilinearInterpolation", f="image")
        path.write_bytes(fetch._get(fetch.DEM_URL, params).content)
    import tifffile
    arr = tifffile.imread(path).astype(np.float32)
    arr[arr < dem.NODATA] = np.nan
    return dem.Mosaic.from_tiles([((x0, y0, x1, y1), arr)], px)


# ---- one block -----------------------------------------------------------------------------------------

def _ring(proj, shape) -> list | None:
    coords = shape["coordinates"]
    ring = coords[0][0] if shape["type"] == "MultiPolygon" else coords[0]
    x, z = proj.to_local([p[0] for p in ring], [p[1] for p in ring])
    pts = osm.open_ring(list(zip(map(float, x), map(float, z))))
    return osm.ensure_ccw(pts) if len(pts) >= 3 else None


def build_block(key: str, out_root: Path = OUT) -> dict:
    spec = BLOCKS[key]
    mid = ((spec["a"][0] + spec["b"][0]) / 2, (spec["a"][1] + spec["b"][1]) / 2)
    proj = geo.LocalProjection(mid[1], mid[0])
    n = int(round(2 * HALF_M / geo.SPACING_M)) + 1
    grid = geo.Grid(cols=n, rows=n, spacing_m=geo.SPACING_M, x0=-HALF_M, z0=-HALF_M)
    raw = dem.resample_to_grid(fetch_dem(key, proj), proj, grid)
    parsed = osm.parse(fetch_osm(key, proj), proj)
    box = Polygon([(-HALF_M, -HALF_M), (HALF_M, -HALF_M), (HALF_M, HALF_M), (-HALF_M, HALF_M)])
    flat, roads = build.build_roads(grid, raw, parsed, box)
    for r in roads:
        r.pop("node_ids", None)
        r.pop("xz", None)
    ax, az = proj.to_local([spec["a"][0], spec["b"][0]], [spec["a"][1], spec["b"][1]])
    line = [(float(ax[0]), float(az[0])), (float(ax[1]), float(az[1]))]

    feats = [f for f in fetch_footprints(key, proj) if f.get("shape")]
    rings = [_ring(proj, f["shape"]) for f in feats]
    keep = [(f, r) for f, r in zip(feats, rings) if r and box.contains(Polygon(r).representative_point())]
    blocks = {str(f.get("mblr", ""))[2:6] for f, _ in keep if str(f.get("mblr", "")).startswith("SF")}
    rows = fetch_assessor(key, [b for b in blocks if b])
    pt = {}
    for r in rows:
        if r.get("the_geom"):
            lon, lat = r["the_geom"]["coordinates"]
            x, z = proj.to_local([lon], [lat])
            pt[id(r)] = (float(x[0]), float(z[0]))
    rows = [r for r in rows if id(r) in pt]
    joined = rows_by_footprint([r for _, r in keep], rows, lambda r: pt[id(r)], [str(f.get("mblr", "")) for f, _ in keep])

    buildings = []
    for (f, ring), jr in zip(keep, joined):
        h = _num(f.get("hgt_median_m"))
        if h < 2.0:
            continue
        facts = summarize_rows(jr)
        buildings.append({"id": str(f["sf16_bldgid"]), "name": "", "kind": "yes",
                          "base_y": round(assemble.base_height(grid, flat, ring), ROUND), "height_m": round(h, 1),
                          "footprint": [[round(x, ROUND), round(z, ROUND)] for x, z in ring],
                          **facts, "focus": is_focus(ring, line, FOCUS_REACH_M)})

    views = []
    for v in spec["views"]:
        x, z = proj.to_local([v["at"][0], v["toward"][0]], [v["at"][1], v["toward"][1]])
        views.append({"name": v["name"], "photo": v["photo"], "x": round(float(x[0]), 2), "z": round(float(z[0]), 2),
                      "heading_deg": round(math.degrees(math.atan2(float(x[1] - x[0]), -float(z[1] - z[0]))) % 360, 1),
                      "hfov": v["hfov"]})
    route = street_route(roads, spec["street"], spec["name"])
    today = dt.date.today().isoformat()
    meta = {"origin_lat": mid[1], "origin_lon": mid[0],
            "grid": {"cols": n, "rows": n, "spacing_m": geo.SPACING_M, "x0": -HALF_M, "z0": -HALF_M},
            "height_min": round(float(flat.min()), 2), "height_max": round(float(flat.max()), 2),
            "facades": {"key": key, "name": spec["name"], "street": spec["street"],
                        "segment": [[round(p[0], ROUND), round(p[1], ROUND)] for p in line], "views": views},
            "sources": [
                {"name": "DataSF Building Footprints (ynuv-fyni)", "license": "PDDL 1.0",
                 "credit": "City and County of San Francisco", "fetched": today},
                {"name": f"DataSF Assessor Historical Secured Property Tax Rolls (wv5m-vpq2), roll {ROLL_YEAR}",
                 "license": "PDDL 1.0", "credit": "San Francisco Office of the Assessor-Recorder", "fetched": today},
                {"name": "OpenStreetMap via Overpass", "license": "ODbL 1.0",
                 "credit": "(c) OpenStreetMap contributors", "fetched": today},
                {"name": "USGS 3DEP elevation (ImageServer)", "license": "public domain",
                 "credit": "U.S. Geological Survey", "fetched": today}]}
    out = out_root / key
    out.mkdir(parents=True, exist_ok=True)
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    flat.astype("<f4").tofile(out / "height.bin")
    np.full((grid.rows * 2 - 1, grid.cols * 2 - 1), cover.PAVED, np.uint8).tofile(out / "cover.bin")
    meta["cover"] = {"cols": grid.cols * 2 - 1, "rows": grid.rows * 2 - 1, "spacing_m": geo.SPACING_M / 2,
                     "x0": -HALF_M, "z0": -HALF_M}
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    (out / "roads.json").write_text(json.dumps(roads, separators=(",", ":")))
    (out / "route.json").write_text(json.dumps(route, separators=(",", ":")))
    (out / "areas.json").write_text("[]")
    (out / "buildings.json").write_text(json.dumps(buildings, separators=(",", ":")))
    focus = [b for b in buildings if b["focus"]]
    return {"block": key, "buildings": len(buildings), "focus": len(focus),
            "focus_year": sum(b["year_built"] is not None for b in focus),
            "focus_stories": sum(b["stories"] is not None for b in focus)}


if __name__ == "__main__":
    for k in (sys.argv[1:] or list(BLOCKS)):
        print(build_block(k), flush=True)
