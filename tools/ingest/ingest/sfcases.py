"""data/sfcases/: the hard-case rides cut out of data/sf. Routes come from the road joins (ingest.cases), the
checkpoints from the lidar (ingest.lidarcheck), or from the published elevations where there is a published deck: a source the game does not read at run time.

    uv run python -m ingest.sfcases route data/sf          # print each ride's roads and tiles (no lidar)
    uv run python -m ingest.sfcases build data/sf data/sfcases
"""
from __future__ import annotations

import json
import shutil
import sys
from pathlib import Path

import numpy as np

from . import cases, cityplan, lidarcheck, placeview, published_decks, tiles

# name, description, waypoints (lon, lat). The ride is the shortest one over rideable roads through them.
CASES: list[dict] = [
    {"name": "golden_gate_approach", "xz": [(-821, -991), (-1036, -1621)],
     "description": "From the Presidio cycleway onto the Golden Gate Bridge east sidewalk, up the south approach and along the deck to the south tower, where the OSM sidewalk way ends at the edge of the data (about 680 m of deck); deck heights are the published elevations."},
    {"name": "stockton_tunnel", "xz": [(5190, 1110), (5150, 770)],
     "description": "North on Stockton Street into and through the Stockton Tunnel (a tunnel road under Bush Street)."},
    {"name": "bush_over_stockton", "xz": [(5042, 1034), (5392, 978)],
     "description": "East on Bush Street over the top of the Stockton Tunnel: the surface above the bore, not the tunnel."},
    {"name": "division_under_central_freeway", "xz": [(4777, 3416), (5266, 3334)],
     "description": "Division Street passing under the Central Freeway (a ground road under a bridge)."},
    {"name": "filbert_steep", "xz": [(4262, -95), (3972, -49)],
     "description": "Filbert Street over its steepest block (about 17 percent in the DEM)."},
    {"name": "climb_green_street", "xz": [(4594, 64), (4722, 44)],
     "description": "Green Street, a long climb of about 15 percent that the default rider can ride up."},
    {"name": "corner_corbett", "xz": [(1760, 4540), (1950, 5000)],
     "description": "Corbett Avenue through the point where four tiles meet (within a few meters of the corner)."},
    {"name": "market_diagonal", "xz": [(1980, 4331), (3480, 3345)],
     "description": "Market Street, a diagonal ride across several tile seams and near a four-tile corner."},
]
REQUIRED = ("name", "description", "start", "end", "road_ids", "length_m", "tiles", "checkpoints")


def spots_along(points: list, every_m: float = 100.0) -> list:
    """(x, z) spots along a polyline: both ends and one about every `every_m` meters."""
    p = np.array(points)
    d = np.concatenate([[0.0], np.cumsum(np.hypot(np.diff(p[:, 0]), np.diff(p[:, 2])))])
    marks = np.unique(np.append(np.arange(0.0, d[-1], every_m), d[-1]))
    return [(float(np.interp(m, d, p[:, 0])), float(np.interp(m, d, p[:, 2]))) for m in marks]


def ride_tiles(scheme, points: list) -> set:
    return {scheme.tile_of(q[0], q[2]) for q in points}


def validate_case(case: dict) -> None:
    for k in REQUIRED:
        if k not in case:
            raise ValueError(f"case {case.get('name')}: missing {k}")
    if not case["checkpoints"] or not case["road_ids"]:
        raise ValueError(f"case {case['name']}: needs road ids and checkpoints")
    for c in case["checkpoints"]:
        if not ({"x", "z", "source"} <= set(c) and ("y_max" in c or {"y", "tol_m"} <= set(c))):
            raise ValueError(f"case {case['name']}: incomplete checkpoint {c}")


def load_roads(root: Path, tl) -> dict:
    r = placeview.Reader(root)
    roads: dict = {}
    for t in tl:
        for road in r.json(*t, "roads.json"):
            roads[road["id"]] = road
    return roads


def route_case(root: Path, spec: dict) -> dict:
    proj = cityplan.proj()
    wps = [tuple(map(float, w)) for w in spec["xz"]] if "xz" in spec else \
        [tuple(float(v[0]) for v in proj.to_local([lon], [lat])) for lon, lat in spec["waypoints"]]
    r = placeview.Reader(root)
    xs, zs = [w[0] for w in wps], [w[1] for w in wps]
    pad = 600.0
    window = r.tiles_in(min(xs) - pad, min(zs) - pad, max(xs) + pad, max(zs) + pad)
    roads = load_roads(root, window)
    ride = cases.route(roads, [(x, z) for x, z in wps])
    return {**spec, "ride": ride, "roads": {i: roads[i] for i in ride["road_ids"]}}


PUBLISHED_TOL_M = 0.5
PUBLISHED_SOURCE = ("published deck elevation: Strauss 1937 (roadway 266.70 ft above MLLW at mid-span) and GGBHTD (towers "
                    "746 ft above water, 500 ft above the roadway), vertical curve, MLLW to NAVD88 +0.018 m (NOAA 9414290)")


def checkpoints_for(ride: dict, roads: dict, proj, published=None) -> list:
    """Heights at spots along the ride: lidar ground returns on ground roads, the lidar's deck on bridges; inside a
    tunnel the lidar sees only the ground above, so there the checkpoint is a ceiling (the road must be at least 3 m
    below it). A deck `published` covers is checked against its published elevation instead, never the lidar."""
    pts = ride["points"]
    spots = []
    for x, z in spots_along(pts):
        _, rid = min((np.hypot(q[0] - x, q[2] - z), rid) for rid in ride["road_ids"] for q in roads[rid]["points"])
        lv = roads[rid]["level"]
        py = float(published.y_at(np.array([[x, z]]))[0]) if published and lv == "bridge" and published.covers(roads[rid]) else np.nan
        spots.append((x, z, rid, lv, py))
    asks = [(x, z, "deck" if lv == "bridge" else "ground") for x, z, _, lv, py in spots if np.isnan(py)]
    ys = iter(lidarcheck.checkpoints(proj, asks) if asks else [])
    tunnel_pts = np.array([q for rid in ride["road_ids"] if roads[rid]["level"] == "tunnel" for q in roads[rid]["points"]]
                          or [[1e9, 0, 1e9]])
    out = []
    for x, z, rid, lv, py in spots:
        if np.isfinite(py):
            out.append({"x": round(x, 1), "z": round(z, 1), "y": round(py, 2), "tol_m": PUBLISHED_TOL_M,
                        "source": PUBLISHED_SOURCE, "road": rid})
            continue
        y = next(ys)
        if y is None:
            continue
        if lv != "tunnel" and np.hypot(tunnel_pts[:, 0] - x, tunnel_pts[:, 2] - z).min() < 15.0:
            continue                                  # a portal's cut face: the lidar sees the hillside, not the road
        if lv == "tunnel":
            out.append({"x": round(x, 1), "z": round(z, 1), "y_max": round(y - 3.0, 2),
                        "source": "3DEP lidar 2023 ground above the tunnel minus 3 m: the riding surface must be at or below this",
                        "road": rid})
        else:
            out.append({"x": round(x, 1), "z": round(z, 1), "y": round(y, 2), "tol_m": 2.5 if lv == "bridge" else 0.75,
                        "source": "3DEP lidar 2023, " + ("densest slab of returns (deck)" if lv == "bridge" else "ground class median"),
                        "road": rid})
    return out
    return out


def cut_place(src: Path, dst: Path, tl: set) -> None:
    """The tiles `tl` of place `src` in `dst`, with the whole-city far/ layer."""
    meta = json.loads((src / "meta.json").read_text())
    dst.mkdir(parents=True, exist_ok=True)
    (dst / "tiles").mkdir(exist_ok=True)
    for tx, tz in sorted(tl):
        shutil.copytree(src / "tiles" / f"{tx}_{tz}", dst / "tiles" / f"{tx}_{tz}", dirs_exist_ok=True)
    shutil.copytree(src / "far", dst / "far", dirs_exist_ok=True)
    meta["tiles"]["present"] = [list(t) for t in sorted(tl)]
    meta["notes"] = meta.get("notes", []) + ["data/sfcases: the tiles of five hard-case rides cut from data/sf; see cases.json."]
    (dst / "meta.json").write_text(json.dumps(meta, indent=1))


def build(src: Path, dst: Path) -> list:
    proj = cityplan.proj()
    scheme = cityplan.SCHEME
    done, tl = [], set()
    for spec in CASES:
        c = route_case(src, spec)
        ride = c["ride"]
        t = ride_tiles(scheme, ride["points"])
        cps = checkpoints_for(ride, c["roads"], proj, published_decks.GoldenGateDeck(proj))
        case = {"name": spec["name"], "description": spec["description"],
                "start": dict(zip(("x", "z"), map(lambda v: round(float(v), 1), (ride["points"][0][0], ride["points"][0][2])))),
                "end": dict(zip(("x", "z"), map(lambda v: round(float(v), 1), (ride["points"][-1][0], ride["points"][-1][2])))),
                "road_ids": ride["road_ids"], "length_m": round(ride["length_m"], 1),
                "tiles": [list(x) for x in sorted(t)], "checkpoints": cps}
        dist, at = cases.nearest_corner(scheme, ride["points"])
        case["nearest_tile_corner"] = {"distance_m": round(float(dist), 1), "x": round(float(at[0]), 1), "z": round(float(at[1]), 1)}
        case.update({k: v for k, v in spec.items() if k not in ("waypoints", "xz", "name", "description")})
        validate_case(case)
        done.append(case)
        tl |= t
    cut_place(src, dst, tl)
    (dst / "cases.json").write_text(json.dumps({"format": 1, "origin_lat": proj.lat0, "origin_lon": proj.lon0,
                                                "cases": done}, indent=1))
    return done


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "route":
        for spec in CASES:
            c = route_case(Path(sys.argv[2]), spec)
            print(spec["name"], c["ride"]["road_ids"], round(c["ride"]["length_m"]), sorted(ride_tiles(cityplan.SCHEME, c["ride"]["points"])))
    else:
        build(Path(sys.argv[2]), Path(sys.argv[3]))
