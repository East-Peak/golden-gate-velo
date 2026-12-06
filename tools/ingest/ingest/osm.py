"""Turn an Overpass `out geom` response into roads, buildings and areas (local meters)."""
from __future__ import annotations

import re
from dataclasses import dataclass, field

import numpy as np

from . import roadnet

RIDEABLE = {"primary", "secondary", "tertiary", "unclassified", "residential", "service",
            "living_street", "cycleway"}
BIKE_IF_TAGGED = {"path", "track", "footway"}
ROAD_WIDTH = {"motorway": 11, "trunk": 10, "motorway_link": 5, "trunk_link": 5, "primary_link": 5,
              "secondary_link": 5, "tertiary_link": 5, "primary": 9, "secondary": 9, "tertiary": 8, "residential": 7, "unclassified": 7,
              "living_street": 6, "service": 5, "cycleway": 3.5}
PATH_WIDTH = 3
LANE_M = 3.3
FT = 0.3048
BUILDING_HEIGHT = {"house": 7, "detached": 7, "residential": 8, "garage": 3, "garages": 3, "shed": 3,
                   "roof": 4, "carport": 3, "hut": 3, "cabin": 4, "church": 12, "warehouse": 8}
DEFAULT_BUILDING_HEIGHT = 8
LEVEL_M = 3.2
HARD_SURFACES = {"asphalt", "concrete", "acrylic", "tartan", "paved", "paving_stones"}
# Ground cover only: a park, golf course, marina or residential area says nothing about what covers the ground
# (a park that tags surface=grass does).
AREA_KINDS = [
    ("natural", {"water"}, "water"),
    ("amenity", {"parking"}, "parking"), ("area:highway", None, "paved"), ("place", {"square"}, "paved"),
    ("natural", {"beach", "sand", "shingle"}, "sand"), ("golf", {"bunker"}, "sand"),
    ("natural", {"bare_rock"}, "bare"),
    ("natural", {"wetland"}, "wetland"),
    ("natural", {"wood"}, "wood"), ("landuse", {"forest"}, "wood"),
    ("natural", {"scrub", "heath", "shrubbery"}, "scrub"),
    ("natural", {"grassland"}, "grass"), ("landuse", {"meadow"}, "grass"), ("golf", {"rough"}, "grass"),
    ("landuse", {"grass", "cemetery", "village_green", "recreation_ground"}, "lawn"),
    ("leisure", {"pitch", "garden", "dog_park", "common"}, "lawn"),
    ("golf", {"fairway", "green", "tee", "driving_range"}, "lawn"),
]
# Painted in this order, later over earlier: the general cover first, the specific on top.
AREA_PAINT_ORDER = ["grass", "scrub", "wood", "lawn", "wetland", "sand", "bare", "paved", "parking", "water"]


def _is_bridge_or_tunnel(tags) -> bool:
    return tags.get("bridge", "no") != "no" or tags.get("tunnel", "no") != "no"


def is_rideable(tags: dict) -> bool:
    hw = tags.get("highway")
    if _is_bridge_or_tunnel(tags):
        return False
    if hw in RIDEABLE:
        return tags.get("service") not in ("parking_aisle", "driveway")
    if hw in BIKE_IF_TAGGED:
        return tags.get("bicycle") in ("yes", "designated")
    return False


def _length_m(text) -> float | None:
    """Parse '6.5', '20 ft', "20'" into meters."""
    m = re.fullmatch(r"\s*([0-9]+(?:\.[0-9]+)?)\s*(m|ft|')?\s*", str(text))
    if not m:
        return None
    v = float(m.group(1))
    return v * FT if m.group(2) in ("ft", "'") else v


def road_width(tags: dict) -> float:
    w = _length_m(tags["width"]) if "width" in tags else None
    if w:
        return w
    kind = tags.get("highway")
    if tags.get("lanes", "").isdigit():
        lanes_m = int(tags["lanes"]) * LANE_M
        # lanes counts travel lanes only: a one-lane ramp or alley still has shoulders, curb and room to pass
        return max(lanes_m, ROAD_WIDTH[kind]) if kind in ROAD_WIDTH and (kind.endswith("_link") or kind == "service") else lanes_m
    return ROAD_WIDTH.get(tags.get("highway"), PATH_WIDTH)


def building_kind(tags: dict) -> str | None:
    b = tags.get("building")
    if not b or b == "no":
        return None
    if tags.get("location") == "underground" or tags.get("layer", "0").startswith("-"):
        return None
    return b


def building_height(tags: dict) -> float:
    h = _length_m(tags["height"]) if "height" in tags else None
    if h and h >= 1.0:          # a tagged height under a meter is a typo, not a building
        return h
    lv = tags.get("building:levels", "")
    if re.fullmatch(r"[0-9]+(\.[0-9]+)?", lv) and float(lv) > 0:
        return float(lv) * LEVEL_M
    return BUILDING_HEIGHT.get(tags.get("building"), DEFAULT_BUILDING_HEIGHT)


def height_is_tagged(tags: dict) -> bool:
    """True when building_height reads the height from the tags rather than defaulting it by building type."""
    h = _length_m(tags["height"]) if "height" in tags else None
    lv = tags.get("building:levels", "")
    return bool(h and h >= 1.0) or (re.fullmatch(r"[0-9]+(\.[0-9]+)?", lv) is not None and float(lv) > 0)


def area_kind(tags: dict) -> str | None:
    if tags.get("leisure") in ("pitch", "track") and tags.get("surface") in HARD_SURFACES:
        return "paved"
    if tags.get("leisure") == "park" and tags.get("surface") == "grass":
        return "lawn"
    for key, values, kind in AREA_KINDS:
        if key in tags and (values is None or tags[key] in values):
            return kind
    return None


def _signed_area(ring) -> float:
    a = np.asarray(ring, dtype=float)
    x, z = a[:, 0], a[:, 1]
    return 0.5 * float(np.sum(x * np.roll(z, -1) - np.roll(x, -1) * z))


def is_ccw_from_above(ring) -> bool:
    """Seen from +y with north up (north = -z): CCW means east -> north -> west.
    In (x, z) with z south, that is a NEGATIVE shoelace sum."""
    return _signed_area(ring) < 0


def ensure_ccw(ring):
    ring = [tuple(p) for p in ring]
    return ring if is_ccw_from_above(ring) else ring[::-1]


def open_ring(ring):
    ring = [tuple(p) for p in ring]
    return ring[:-1] if len(ring) > 1 and ring[0] == ring[-1] else ring


@dataclass
class Parsed:
    roads: list = field(default_factory=list)
    buildings: list = field(default_factory=list)
    areas: list = field(default_factory=list)
    trees: list = field(default_factory=list)   # mapped single trees: id, x, z and any species tags
    network: list = field(default_factory=list)  # every way roadnet keeps (ground, bridge, tunnel, motorway)


def _local(proj, geom):
    lon = [g["lon"] for g in geom]
    lat = [g["lat"] for g in geom]
    x, z = proj.to_local(lon, lat)
    return list(zip(map(float, x), map(float, z)))


def _rings(proj, rel, role="outer"):
    """Closed rings of one role ("outer" or "inner") of a multipolygon relation, merging open member
    ways end to end."""
    segs = [_local(proj, m["geometry"]) for m in rel.get("members", [])
            if m.get("role") == role and m.get("geometry")]
    rings, open_ = [], []
    for s in segs:
        (rings if s[0] == s[-1] and len(s) > 3 else open_).append(s)
    while open_:
        cur = open_.pop()
        grew = True
        while grew and cur[0] != cur[-1]:
            grew = False
            for i, s in enumerate(open_):
                if s[0] == cur[-1]:
                    cur = cur + s[1:]
                elif s[-1] == cur[-1]:
                    cur = cur + s[::-1][1:]
                elif s[-1] == cur[0]:
                    cur = s + cur[1:]
                elif s[0] == cur[0]:
                    cur = s[::-1] + cur[1:]
                else:
                    continue
                open_.pop(i)
                grew = True
                break
        if cur[0] == cur[-1] and len(cur) > 3:
            rings.append(cur)
    return rings


def _holes_in(ring, inner) -> list:
    """The inner rings that lie inside this outer ring (a multipolygon's clearings)."""
    from shapely.geometry import Polygon
    outer = Polygon(ring)
    return [r for r in inner if len(r) >= 3 and outer.contains(Polygon(r).representative_point())]


def parse(data: dict, proj) -> Parsed:
    out = Parsed()
    for el in data["elements"]:
        tags = el.get("tags", {})
        if el["type"] == "node":
            if tags.get("natural") == "tree":
                (x,), (z,) = proj.to_local([el["lon"]], [el["lat"]])
                out.trees.append({"id": el["id"], "x": float(x), "z": float(z),
                                  **{k: tags[k] for k in ("species", "genus", "leaf_type", "height") if k in tags}})
            continue
        if el["type"] == "way" and "highway" in tags:
            info = roadnet.classify(tags)
            if info and len(el.get("geometry", [])) >= 2:
                out.network.append({
                    "id": el["id"], "name": tags.get("name", ""), "kind": tags["highway"], **info,
                    "width_m": road_width(tags), "surface": tags.get("surface", ""),
                    "node_ids": list(el["nodes"]), "xz": _local(proj, el["geometry"]),
                })
            if is_rideable(tags) and len(el.get("geometry", [])) >= 2:
                out.roads.append({
                    "id": el["id"], "name": tags.get("name", ""), "kind": tags["highway"],
                    "width_m": road_width(tags), "surface": tags.get("surface", ""),
                    "node_ids": list(el["nodes"]), "xz": _local(proj, el["geometry"]),
                })
            continue
        inner = []
        if el["type"] == "way":
            rings = [_local(proj, el["geometry"])] if el.get("geometry") else []
        elif el["type"] == "relation":
            rings = _rings(proj, el)
            inner = [open_ring(r) for r in _rings(proj, el, "inner")]
        else:
            continue
        bkind = building_kind(tags)
        akind = area_kind(tags)
        for i, ring in enumerate(rings):
            ring = open_ring(ring)
            if len(ring) < 3 or ring[0] == ring[-1]:
                continue
            if _signed_area(ring) == 0:
                continue
            if bkind:
                out.buildings.append({
                    "id": el["id"] if i == 0 else f"{el['id']}_{i}", "name": tags.get("name", ""),
                    "kind": bkind, "height_m": building_height(tags),
                    "height_known": height_is_tagged(tags),
                    "footprint": ensure_ccw(ring),
                })
            elif akind:
                area = {"kind": akind, "polygon": ensure_ccw(ring)}
                holes = _holes_in(ring, inner)
                if holes:
                    area["holes"] = holes
                out.areas.append(area)
    return out
