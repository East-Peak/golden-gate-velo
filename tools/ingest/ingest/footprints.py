"""The city's buildings: San Francisco's footprints with lidar-derived heights (DataSF, PDDL), the Assessor's year
built, stories and use (DataSF, PDDL), kinds from OpenStreetMap tags, and the OSM buildings the footprint map lacks."""
from __future__ import annotations

import collections

import numpy as np
import shapely
from shapely import STRtree
from shapely.geometry import Point, Polygon, shape

from . import osm

MIN_HEIGHT_M = 2.0           # a footprint whose lidar median is lower is a slab or a courtyard, not a building
YEARS = (1800, 2026)
OSM_ONLY_OVERLAP = 0.3       # an OSM building is new to the map if footprints cover less than this share of it
SIMPLIFY_M = 0.1

# Footprints that are not buildings: lattice towers the footprint map draws as one solid prism (README, "Not buildings").
NOT_BUILDINGS = {
    "201006.0009087": "Sutro Tower (lattice mast, 210 m)",
    "201006.0062170": "Sutro Tower (lattice mast, 191 m)",
    "201006.0168289": "Sutro Tower (lattice mast, 183 m)",
}


def _local_ring(ring, proj):
    lon, lat = np.array(ring).T
    x, z = proj.to_local(lon, lat)
    return list(zip(map(float, x), map(float, z)))


def parse_footprints(rows, proj, stats: dict | None = None) -> list[dict]:
    stats = stats if stats is not None else {}
    out = []
    for r in rows:
        try:
            h = float(r["hgt_median_m"])
        except (KeyError, ValueError):
            stats["dropped_no_height"] = stats.get("dropped_no_height", 0) + 1
            continue
        if h < MIN_HEIGHT_M:
            stats["dropped_low"] = stats.get("dropped_low", 0) + 1
            continue
        geom = shape(r["shape"])
        for k, part in enumerate(getattr(geom, "geoms", [geom])):
            ring = osm.open_ring(_local_ring(part.exterior.coords, proj))
            poly = Polygon(ring)
            if not poly.is_valid:
                poly = poly.buffer(0)
            if poly.is_empty or poly.geom_type != "Polygon" or poly.area < 4.0:
                continue
            poly = poly.simplify(SIMPLIFY_M)
            fp = osm.ensure_ccw(osm.open_ring(list(poly.exterior.coords)))
            out.append({"id": str(r["sf16_bldgid"]) if k == 0 else f"{r['sf16_bldgid']}_{k}", "kind": "yes",
                        "source": "datasf", "mblr": r.get("mblr", ""), "height_m": h, "footprint": fp})
    return out


def _plausible(year) -> int:
    try:
        y = int(float(year))
    except (TypeError, ValueError):
        return 0
    return y if YEARS[0] <= y <= YEARS[1] else 0


def _summary(rows):
    years = sorted(y for y in (_plausible(r.get("year_property_built")) for r in rows) if y)
    stories = [int(float(r["number_of_stories"])) for r in rows if str(r.get("number_of_stories", "")).replace(".", "", 1).isdigit()]
    uses = collections.Counter(r["use_definition"] for r in rows if r.get("use_definition"))
    return {"year_built": years[len(years) // 2] if years else 0, "stories": max(stories) if stories else 0,
            "use": uses.most_common(1)[0][0] if uses else ""}


def join_assessor(buildings: list, rows: list, proj) -> None:
    """Year built (the median of the parcels inside), stories (the most) and use (the commonest) per building."""
    polys = [Polygon(b["footprint"]).buffer(0) for b in buildings]
    tree = STRtree(polys)
    geo = [r for r in rows if r.get("the_geom") and r["the_geom"].get("coordinates")]
    lon, lat = np.array([r["the_geom"]["coordinates"] for r in geo]).T if geo else (np.array([]), np.array([]))
    x, z = proj.to_local(lon, lat)
    inside = collections.defaultdict(list)
    for pi, bi in zip(*tree.query(shapely.points(x, z), predicate="within")):
        inside[int(bi)].append(geo[int(pi)])
    by_parcel = collections.defaultdict(list)
    for r in rows:
        by_parcel[r.get("parcel_number", "")].append(r)
    for i, b in enumerate(buildings):
        match = inside.get(i) or by_parcel.get(b["mblr"][2:], [])
        if match:
            b.update(_summary(match))


def merge_osm(buildings: list, osm_buildings: list) -> list:
    """OSM tags name a footprint's kind; an OSM building the footprints do not cover is added (source osm)."""
    polys = [Polygon(b["footprint"]).buffer(0) for b in buildings]
    tree = STRtree(polys)
    added = []
    for o in osm_buildings:
        op = Polygon(o["footprint"]).buffer(0)
        if op.is_empty:
            continue
        hit = tree.query(op, predicate="intersects")
        covered = sum(op.intersection(polys[i]).area for i in hit) / op.area
        if covered < OSM_ONLY_OVERLAP:
            added.append({"id": f"osm_{o['id']}", "kind": o["kind"], "source": "osm", "mblr": "",
                          "height_m": o["height_m"], "height_known": o.get("height_known", False),
                          "footprint": o["footprint"]})
        elif o["kind"] != "yes":
            rp = op.representative_point()
            for i in tree.query(rp, predicate="within"):
                if buildings[i]["kind"] == "yes":
                    buildings[i]["kind"] = o["kind"]
    return buildings + added


def drop_not_buildings(buildings: list) -> tuple[list, list]:
    """(the buildings, the ids dropped because NOT_BUILDINGS names them)."""
    kept = [b for b in buildings if str(b["id"]) not in NOT_BUILDINGS]
    return kept, [str(b["id"]) for b in buildings if str(b["id"]) in NOT_BUILDINGS]
