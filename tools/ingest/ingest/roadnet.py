"""The road network of the tiled build: every street, bridge, tunnel and freeway with its level, layer and
joins, and the riding-surface heights of bridges and tunnels solved per connected structure.

A structure (a connected set of bridge ways, or of tunnel ways) is anchored where it shares an OpenStreetMap node
with a ground-level road (ground height there); between anchors the surface runs smoothly by distance along the
structure (a harmonic interpolation, which is plain linear for a single span). Anything that could not be resolved
is written to a report, never grounded silently.
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
from scipy.sparse import lil_matrix
from scipy.sparse.linalg import spsolve
from shapely import STRtree
from shapely.geometry import LineString

CAR = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "service",
       "living_street", "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link", "cycleway"}
BIKE_IF_TAGGED = {"path", "track", "footway"}
NOT_RIDEABLE = {"motorway", "trunk", "motorway_link", "trunk_link"}
MIN_CLEARANCE_M = 4.0
MAX_GRADE = 0.12
STEPS_M = (4.5, 3.5, 2.5, 1.5)        # horizontal steps tried so that 3D spacing stays at most 5 m
MAX_3D_STEP_M = 5.0


def classify(tags: dict) -> dict | None:
    """Level, layer and rideable for an OSM highway way we keep; None for what is not a road for riding or
    for stacking (footways, steps, driveways, parking aisles)."""
    hw = tags.get("highway")
    if hw in CAR:
        if hw == "service" and tags.get("service") in ("parking_aisle", "driveway"):
            return None
    elif hw in BIKE_IF_TAGGED:
        if tags.get("bicycle") not in ("yes", "designated"):
            return None
    else:
        return None
    tunnel, bridge = tags.get("tunnel", "no"), tags.get("bridge", "no")
    level = "ground"
    if tunnel not in ("no", "building_passage"):
        level = "tunnel"
    elif bridge != "no":
        level = "bridge"
    try:
        layer = int(float(tags.get("layer", "0")))
    except ValueError:
        layer = 0
    return {"level": level, "layer": layer, "rideable": hw not in NOT_RIDEABLE}


def resample(xz: np.ndarray, y: np.ndarray, max_step: float):
    """Points (N, 3) as x, y, z with horizontal spacing <= max_step and y linear between vertices; and the
    index of each original vertex in them."""
    xz = np.asarray(xz, float)
    out, idx = [(xz[0, 0], y[0], xz[0, 1])], [0]
    for k in range(1, len(xz)):
        a, b = xz[k - 1], xz[k]
        n = max(1, int(np.ceil(np.hypot(*(b - a)) / max_step - 1e-9)))
        for i in range(1, n + 1):
            t = i / n
            out.append((a[0] + (b[0] - a[0]) * t, y[k - 1] + (y[k] - y[k - 1]) * t, a[1] + (b[1] - a[1]) * t))
        idx.append(len(out) - 1)
    return np.array(out), idx


def attach_joins(roads: list, vertex_index: dict) -> None:
    """Set road["joins"] = [[point_index, node_id], ...] for every node shared with another road."""
    holders: dict[int, set] = {}
    for r in roads:
        for n in set(r["node_ids"]):
            holders.setdefault(n, set()).add(r["id"])
    for r in roads:
        r["joins"] = [[vertex_index[r["id"]][i], n] for i, n in enumerate(r["node_ids"]) if len(holders[n]) > 1]


@dataclass
class Solved:
    y: dict = field(default_factory=dict)            # road id -> y at each original vertex
    unresolved: list = field(default_factory=list)   # {"road_ids", "reason"}


def _components(structures):
    parent = {}

    def find(a):
        while parent.setdefault(a, a) != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    for s in structures:
        for n in s["node_ids"]:
            parent[find(n)] = find(s["node_ids"][0])
    groups: dict = {}
    for s in structures:
        groups.setdefault((s["level"], find(s["node_ids"][0])), []).append(s)
    return list(groups.values())


MAX_DECK_ROUNDS = 12


def _steep_nodes(comp, y) -> set:
    """Nodes at either end of a segment longer than 5 m that climbs more than MAX_GRADE."""
    bad = set()
    for s in comp:
        for (n1, p1), (n2, p2) in zip(zip(s["node_ids"], s["xz"]), zip(s["node_ids"][1:], s["xz"][1:])):
            d = np.hypot(p1[0] - p2[0], p1[1] - p2[1])
            if d > 5.0 and abs(y[n1] - y[n2]) / d > MAX_GRADE:
                bad |= {n1, n2}
    return bad


def _solve_component(grid, flat, comp, anchors):
    """y per OSM node of one structure: Dirichlet at anchors, weights 1/length along each way."""
    nodes, xz_of = {}, {}
    for s in comp:
        for n, p in zip(s["node_ids"], s["xz"]):
            nodes.setdefault(n, len(nodes))
            xz_of[n] = p
    known = {n: anchors[n] for n in nodes if n in anchors}
    if not known:
        return {n: float(grid.sample(flat, p[0], p[1])) for n, p in xz_of.items()}, "no anchor"
    unknown = [n for n in nodes if n not in known]
    col = {n: i for i, n in enumerate(unknown)}
    A = lil_matrix((len(unknown), len(unknown)))
    b = np.zeros(len(unknown))
    for s in comp:
        for (n1, p1), (n2, p2) in zip(zip(s["node_ids"], s["xz"]), zip(s["node_ids"][1:], s["xz"][1:])):
            if n1 == n2:
                continue
            w = 1.0 / max(np.hypot(p1[0] - p2[0], p1[1] - p2[1]), 1e-3)
            for u, v in ((n1, n2), (n2, n1)):
                if u in col:
                    A[col[u], col[u]] += w
                    if v in col:
                        A[col[u], col[v]] -= w
                    else:
                        b[col[u]] += w * known[v]
    sol = np.atleast_1d(spsolve(A.tocsr(), b)) if unknown else []
    y = dict(known)
    y.update({n: float(sol[i]) for n, i in col.items()})
    return y, ("one anchor" if len(known) == 1 else None)


def solve_structures(grid, flat, ground: list, structures: list, deck: dict | None = None) -> Solved:
    """`deck` is the lidar's deck height at some bridge nodes ({node id: y}); it anchors a structure beside the
    ground roads (which win where a node is both), wherever the lidar saw a clean deck."""
    anchors = {}
    for g in ground:
        for n, p in zip(g["node_ids"], g["xz"]):
            anchors[n] = float(grid.sample(flat, p[0], p[1]))
    out = Solved()
    ground_nodes = set(anchors)
    for comp in _components(structures):
        used = {n: y for n, y in (deck or {}).items() if n not in ground_nodes}
        for _ in range(MAX_DECK_ROUNDS):
            known = {**{n: y for n, y in anchors.items() if n in ground_nodes}, **used}
            y, problem = _solve_component(grid, flat, comp, known)
            bad = _steep_nodes(comp, y) & set(used)
            if not bad:
                break
            used = {n: v for n, v in used.items() if n not in bad}       # a lidar deck that makes a cliff is wrong
        ids = [s["id"] for s in comp]
        if problem:
            out.unresolved.append({"road_ids": ids, "reason": problem})
        for s in comp:
            out.y[s["id"]] = [y[n] for n in s["node_ids"]]
            d = np.hypot(*np.diff(np.array(s["xz"]), axis=0).T)
            dy = np.abs(np.diff(out.y[s["id"]]))
            long_enough = d > 5.0
            if long_enough.any():
                grade = float(np.max(dy[long_enough] / d[long_enough]))
                if grade > MAX_GRADE:
                    out.unresolved.append({"road_ids": [s["id"]], "reason": f"grade {grade:.0%}"})
    return out


def _y_at(road_xz, road_y, line, point):
    s = line.project(point)
    cum = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(np.array(road_xz), axis=0).T))])
    return float(np.interp(s, cum, road_y))


def _upper_lower(a, ya, b, yb):
    """Which of two crossing roads should be on top: a bridge is above everything else, a tunnel below."""
    rank = {"tunnel": 0, "ground": 1, "bridge": 2}
    ra, rb = rank[a["level"]], rank[b["level"]]
    if ra == rb:
        ra, rb = (a["layer"], b["layer"]) if a["layer"] != b["layer"] else (ya, yb)
    return (a, ya, b, yb) if ra > rb else (b, yb, a, ya)


def clearance_problems(roads: list, ys: dict, min_m: float = MIN_CLEARANCE_M) -> list:
    """Every crossing (not at a shared node) where a structure and another road are closer than min_m."""
    lines = [LineString(r["xz"]) for r in roads]
    tree = STRtree(lines)
    bad = []
    for i, j in zip(*tree.query(lines, predicate="intersects")):
        if i >= j:
            continue
        a, b = roads[i], roads[j]
        if a["level"] == b["level"] == "ground":
            continue
        shared = set(a["node_ids"]) & set(b["node_ids"])
        pts = lines[i].intersection(lines[j])
        for p in getattr(pts, "geoms", [pts]):
            if p.geom_type != "Point":
                continue
            if any(np.hypot(p.x - q[0], p.y - q[1]) < 1.0 for n, q in zip(a["node_ids"], a["xz"]) if n in shared):
                continue
            ya = _y_at(a["xz"], ys[a["id"]], lines[i], p)
            yb = _y_at(b["xz"], ys[b["id"]], lines[j], p)
            up, yu, low, yl = _upper_lower(a, ya, b, yb)
            if yu - yl < min_m:
                bad.append({"upper": up["id"], "lower": low["id"], "clearance_m": round(yu - yl, 2),
                            "x": round(p.x, 1), "z": round(p.y, 1)})
    return bad


def build(grid, raw: np.ndarray, ways: list, clip_poly, deck_fn=None):
    """Roads of a place: ways clipped to the polygon, ground heights flattened into the terrain, structures solved.
    `deck_fn(bridge ways, flat)` may give lidar deck heights at their nodes. Returns (flat heights, roads ready for
    roads.json, report)."""
    from . import assemble, flatten
    runs = [r for w in ways for r in assemble.clip_road(w, clip_poly)]
    ground = [r for r in runs if r["level"] == "ground"]
    structures = [r for r in runs if r["level"] != "ground"]
    flat, _ = flatten.flatten(grid, raw, ground)
    deck = deck_fn([r for r in structures if r["level"] == "bridge"], flat) if deck_fn else None
    solved = solve_structures(grid, flat, ground, structures, deck)
    roads, vertex_index, ys = [], {}, {}
    for r in runs:
        xz = np.array(r["xz"])
        for step in STEPS_M:
            if r["level"] == "ground":
                pts, idx = resample(xz, np.zeros(len(xz)), step)
                pts[:, 1] = grid.sample(flat, pts[:, 0], pts[:, 2])
            else:
                pts, idx = resample(xz, solved.y[r["id"]], step)
            if np.linalg.norm(np.diff(pts, axis=0), axis=1).max() <= MAX_3D_STEP_M:
                break
        vertex_index[r["id"]], ys[r["id"]] = idx, list(pts[idx][:, 1])
        roads.append({"id": r["id"], "name": r["name"], "kind": r["kind"], "level": r["level"], "layer": r["layer"],
                      "rideable": r["rideable"], "width_m": round(r["width_m"], 1), "surface": r["surface"],
                      "points": np.round(pts, 2).tolist(), "node_ids": r["node_ids"]})
    attach_joins(roads, vertex_index)
    report = {"unresolved": solved.unresolved, "clearance": clearance_problems(runs, ys)}
    for r in roads:
        del r["node_ids"]
    return flat, roads, report
