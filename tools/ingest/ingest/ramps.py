"""Garage ramps: a service way on a bridge or in a tunnel that ends at a building is a ramp into it, not a bridge
structure (the Sutter-Stockton garage's exit ramp drew as a deck hanging beside the Stockton tunnel's mouth). They
are not exported."""
from shapely.geometry import Point, Polygon
from shapely.strtree import STRtree

AT_BUILDING_M = 3.0  # an end this near a footprint is at the building


def garage_ramps(roads: list, buildings: list) -> set:
    """The ids of the service structures with an end at a building."""
    polys = [Polygon(b["footprint"]) for b in buildings if len(b["footprint"]) >= 3]
    tree = STRtree(polys)
    out = set()
    for r in roads:
        if r.get("kind") != "service" or r.get("level") not in ("bridge", "tunnel"):
            continue
        for p in (r["points"][0], r["points"][-1]):
            end = Point(p[0], p[2])
            if any(polys[i].distance(end) <= AT_BUILDING_M for i in tree.query(end.buffer(AT_BUILDING_M))):
                out.add(str(r["id"]))
                break
    return out


def drop_garage_ramps(roads: list, buildings: list, ids: set | None = None) -> tuple[list, list]:
    """(the roads without the garage ramps and without joins to them, the ids dropped, in road order)."""
    gone = garage_ramps(roads, buildings) if ids is None else ids
    kept = []
    for r in roads:
        if str(r["id"]) in gone:
            continue
        if any(str(j[1]) in gone for j in r.get("joins", [])):
            r = dict(r, joins=[j for j in r["joins"] if str(j[1]) not in gone])
        kept.append(r)
    return kept, list(dict.fromkeys(str(r["id"]) for r in roads if str(r["id"]) in gone))
