"""Writes data/landmarks/landmarks.json: the three landmarks' anchors, named points and hides, from open data.

    cd tools/ingest && PYTHONPATH=. uv run python ../landmarks/survey.py [--out ../../data/landmarks/landmarks.json]

Sources: OpenStreetMap via Overpass (the bridge's towers, pylons and anchorages; ODbL), the built place data/sf
(the rotunda and colonnade footprints, and the fine terrain, from USGS 3DEP) and DataSF building footprints
(Sutro Tower's three footprints, PDDL). Heights are true (unexaggerated). x east, z south, in the data's local plane.
"""
from __future__ import annotations

import argparse
import json
import struct
import time
from pathlib import Path

import requests
from ingest import cityplan
from shapely import minimum_bounding_circle
from shapely.geometry import Polygon, shape

ROOT = Path(__file__).resolve().parents[2]
SF = ROOT / "data" / "sf"
OVERPASS = "https://overpass-api.de/api/interpreter"
FOOTPRINTS = "https://data.sf.gov/resource/ynuv-fyni.json"
UA = "golden-gate-velo-landmarks/1"
MADE_BY = ("Direct3D-S2 (MIT), image to 3D from one photo ({photo}), geometry only, one rented NVIDIA H100 GPU; "
           "cleaned up to true size and north-up, colored by a height rule, nothing modeled by hand")
BRIDGE_PHOTO = "Christoph Strässler, CC BY-SA 2.0"
PALACE_PHOTO = "Gregory Varnum, CC BY-SA 4.0"
SUTRO_PHOTO = "Carol M. Highsmith, public domain"
RETRIES = 4
RETRY_PAUSE_S = 10

BRIDGE_BOX = "37.805,-122.482,37.835,-122.474"
# the bridge's drawn slabs: its two carriageway bridges and the three bridge-level sidewalk ways in data/sf
BRIDGE_SLAB_WAYS = ["537838948", "595194543", "368049578", "1267474226", "970229713"]
TOWERS = {"south_tower": "San Francisco Tower", "north_tower": "Marin Tower"}
PYLONS = ["Pylon S1", "Pylon S2", "Pylon N1", "Pylon N2"]
ANCHORAGES = {"south_anchorage": "South Anchorage", "north_anchorage": "North Anchor"}

# The Palace's rotunda (one footprint), its two colonnade arcs and end pavilions, and the small column rings round
# the rotunda: the 0b city draws all of them as extruded footprints.
PALACE_ROTUNDA = "201006.0000986"
PALACE_COLONNADES = ["201006.0006360", "201006.0006456"]
PALACE_HIDES = [PALACE_ROTUNDA, *PALACE_COLONNADES, "201006.0156555", "201006.0157252", "201006.0175898",
                "201006.0175903", "osm_288371315", "osm_288371321", "osm_288371323", "osm_288371325"]
SUTRO_LEGS = "201006.0062170"  # the triangle where Sutro's three leg bars cross: its corners are the leg feet
SUTRO_IDS = ["201006.0009087", "201006.0062170", "201006.0168289"]


def overpass(query: str) -> list:
    for attempt in range(RETRIES):
        r = requests.post(OVERPASS, data={"data": query}, headers={"User-Agent": UA}, timeout=120)
        if r.ok:
            return r.json()["elements"]
        time.sleep(RETRY_PAUSE_S * (attempt + 1))
    r.raise_for_status()
    raise RuntimeError("unreachable")


def centroid_ll(el: dict) -> tuple[float, float]:
    g = el["geometry"]
    return sum(p["lat"] for p in g) / len(g), sum(p["lon"] for p in g) / len(g)


def mean_ll(points: list[tuple[float, float]]) -> tuple[float, float]:
    return sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points)


def terrain_at(x: float, z: float) -> float:
    """Fine terrain height (m) at the local point, bilinear from the tile's 3 m grid."""
    meta = json.loads((SF / "meta.json").read_text())["tiles"]
    size, cells, sp = meta["size_m"], meta["cells"], meta["spacing_m"]
    tx, tz = int((x - meta["x0"]) // size), int((z - meta["z0"]) // size)
    raw = (SF / "tiles" / f"{tx}_{tz}" / "height.bin").read_bytes()
    n = cells + 1
    h = struct.unpack(f"<{n * n}f", raw)
    fx, fz = (x - meta["x0"] - tx * size) / sp, (z - meta["z0"] - tz * size) / sp
    c, r = int(fx), int(fz)
    u, v = fx - c, fz - r
    at = lambda rr, cc: h[rr * n + cc]
    return (at(r, c) * (1 - u) * (1 - v) + at(r, c + 1) * u * (1 - v) + at(r + 1, c) * (1 - u) * v + at(r + 1, c + 1) * u * v)


class Frame:
    def __init__(self) -> None:
        self.proj = cityplan.proj()

    def point(self, lat: float, lon: float, **extra) -> dict:
        x, z = self.proj.to_local(lon, lat)
        return {"lat": round(lat, 7), "lon": round(lon, 7), "x": round(float(x), 2), "z": round(float(z), 2), **extra}

    def from_xz(self, x: float, z: float, **extra) -> dict:
        lon, lat = self.proj.to_lonlat(x, z)
        return self.point(float(lat), float(lon), **extra)


def building_rows(ids: list[str], strict: bool = True) -> dict[str, list]:
    """id -> flat footprint [x0, z0, x1, z1, ...] of each building in data/sf (strict: every id must be there)."""
    found: dict[str, list] = {}
    for f in (SF / "tiles").glob("*/buildings.json"):
        d = json.loads(f.read_text())
        col = {n: i for i, n in enumerate(d["columns"])}
        for r in d["buildings"]:
            if str(r[col["id"]]) in ids:
                found[str(r[col["id"]])] = r[col["footprint"]]
    missing = set(ids) - set(found)
    assert not (strict and missing), f"not in data/sf: {sorted(missing)}"
    return found


def bridge(fr: Frame) -> dict:
    els = overpass(f'[out:json][timeout:90];(way["bridge:support"]({BRIDGE_BOX});way["name"~"San Francisco Tower|Marin Tower"]({BRIDGE_BOX}););out geom tags;')
    points: dict = {}
    towers = [e for e in els if e["tags"].get("name") in TOWERS.values()]
    legs = [e for e in els if e["tags"].get("man_made") == "tower" and e["tags"].get("bridge:support") == "pier"]
    for key, name in TOWERS.items():
        foot = centroid_ll(next(e for e in towers if e["tags"]["name"] == name))
        near = [centroid_ll(e) for e in legs if abs(centroid_ll(e)[0] - foot[0]) < 0.0003]
        mid = mean_ll(near)
        points[key] = fr.point(*mid, what=f"{name} center at water level: the middle of its two legs' footprints")
        east = [p for p in near if p[1] > mid[1]]
        west = [p for p in near if p[1] <= mid[1]]
        points[key + "_leg_east"] = fr.point(*mean_ll(east), what=f"{name}'s east leg")
        points[key + "_leg_west"] = fr.point(*mean_ll(west), what=f"{name}'s west leg")
    for key, name in ANCHORAGES.items():
        el = next(e for e in els if e["tags"].get("name") == name)
        points[key] = fr.point(*centroid_ll(el), what=f"{name} block, footprint center")
    for name in PYLONS:
        two = sorted((centroid_ll(e) for e in els if e["tags"].get("name") == name), key=lambda p: p[1])
        label = name.lower().replace("pylon ", "pylon_")
        points[label + "_west"] = fr.point(*two[0], what=f"{name}, west column")
        points[label + "_east"] = fr.point(*two[1], what=f"{name}, east column")
    anchor = points["south_tower"]
    hidden = sorted(building_rows([f"osm_{e['id']}" for e in els], strict=False))
    return {
        "id": "golden_gate_bridge", "name": "Golden Gate Bridge",
        "anchor": {**{k: anchor[k] for k in ("lat", "lon", "x", "z")}, "what": "center of the south (San Francisco) tower at water level"},
        "base": "datum", "base_y": 0.0, "points": points,
        "ways": {"modeled": "game/landmarks/golden_gate_bridge/modeled.glb", "generated": "game/landmarks/golden_gate_bridge/generated.glb"},
        "made_by": {"generated": MADE_BY.format(photo=BRIDGE_PHOTO)},
        "hides": {"buildings": hidden, "ways": BRIDGE_SLAB_WAYS,
                  "generated": {"buildings": hidden, "ways": []}},  # the mesh has no riding surface: the slab stays drawn
        "sources": ["OpenStreetMap via Overpass (ODbL): tower, pylon and anchorage footprints (also the buildings the map draws from them); way ids"],
    }


def palace(fr: Frame) -> dict:
    rows = building_rows(PALACE_HIDES)
    ring = Polygon(list(zip(rows[PALACE_ROTUNDA][0::2], rows[PALACE_ROTUNDA][1::2])))
    circle = minimum_bounding_circle(ring)
    cx, cz = circle.centroid.x, circle.centroid.y
    y = terrain_at(cx, cz)
    points = {"rotunda_center": fr.from_xz(cx, cz, what="center of the rotunda floor: the middle of its footprint's bounding circle")}
    for label, bid in zip(("colonnade_north_end", "colonnade_south_end"), PALACE_COLONNADES):
        pts = list(zip(rows[bid][0::2], rows[bid][1::2]))
        far = max(pts, key=lambda p: (p[0] - cx) ** 2 + (p[1] - cz) ** 2)
        points[label] = fr.from_xz(*far, what="far end of the colonnade arc, its tip farthest from the rotunda")
    a = points["rotunda_center"]
    return {
        "id": "palace_of_fine_arts", "name": "Palace of Fine Arts",
        "anchor": {**{k: a[k] for k in ("lat", "lon", "x", "z")}, "what": "center of the rotunda floor"},
        "base": "terrain", "base_y": round(y, 2), "points": points,
        "ways": {"modeled": "game/landmarks/palace_of_fine_arts/modeled.glb", "generated": "game/landmarks/palace_of_fine_arts/generated.glb"},
        "made_by": {"generated": MADE_BY.format(photo=PALACE_PHOTO)},
        "hides": {"buildings": PALACE_HIDES, "ways": [], "generated": {"buildings": [PALACE_ROTUNDA], "ways": []}},  # the generated model is the rotunda only
        "sources": ["DataSF building footprints (PDDL) as built into data/sf: ids", "USGS 3DEP terrain via data/sf: base_y"],
    }


def sutro(fr: Frame) -> dict:
    r = requests.get(FOOTPRINTS, params={"$where": "sf16_bldgid in (%s)" % ",".join(f"'{i}'" for i in SUTRO_IDS)}, headers={"User-Agent": UA}, timeout=60)
    r.raise_for_status()
    legs = next(shape(x["shape"]) for x in r.json() if x["sf16_bldgid"] == SUTRO_LEGS)
    ring = list(next(iter(legs.geoms)).exterior.coords)[:-1]
    assert len(ring) == 3, "the leg triangle has three corners"
    pts = [fr.point(lat, lon) for lon, lat in ring]
    cx = sum(p["x"] for p in pts) / 3
    cz = sum(p["z"] for p in pts) / 3
    pts.sort(key=lambda p: (p["x"] - cx, p["z"] - cz))
    points = {f"leg_{i + 1}_foot": {**p, "what": "a leg foot: a corner of the triangle where the three leg bars cross (DataSF 201006.0062170)"} for i, p in enumerate(pts)}
    a = fr.from_xz(cx, cz)
    return {
        "id": "sutro_tower", "name": "Sutro Tower",
        "anchor": {**{k: a[k] for k in ("lat", "lon", "x", "z")}, "what": "centroid of the three leg feet"},
        "base": "terrain", "base_y": round(terrain_at(cx, cz), 2), "points": points,
        "ways": {"modeled": "game/landmarks/sutro_tower/modeled.glb", "generated": "game/landmarks/sutro_tower/generated.glb"},
        "made_by": {"generated": MADE_BY.format(photo=SUTRO_PHOTO)},
        "hides": {"buildings": [], "ways": []},
        "plain": "data/landmarks/plain/sutro_tower.json",
        "sources": ["DataSF building footprints (PDDL): the leg triangle", "USGS 3DEP terrain via data/sf: base_y"],
    }


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(ROOT / "data" / "landmarks" / "landmarks.json"))
    out = Path(ap.parse_args().out)
    fr = Frame()
    doc = {"format": 1, "origin_lat": cityplan.ORIGIN[0], "origin_lon": cityplan.ORIGIN[1],
           "note": "x east, z south (north is -z), y up, meters, in the data's local plane; base_y is the true height of the anchor.",
           "landmarks": [bridge(fr), palace(fr), sutro(fr)]}
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, indent=1) + "\n")
    for lm in doc["landmarks"]:
        print(lm["id"], lm["anchor"], "base_y", lm["base_y"])


if __name__ == "__main__":
    main()
