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
from shapely.geometry import LineString, Point

CAR = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "service",
       "living_street", "motorway_link", "trunk_link", "primary_link", "secondary_link", "tertiary_link", "cycleway"}
BIKE_IF_TAGGED = {"path", "track", "footway"}
NOT_RIDEABLE = {"motorway", "trunk", "motorway_link", "trunk_link"}
MIN_CLEARANCE_M = 4.0
MAX_GRADE = 0.12
CLEAR_M = 5.0              # the clear height the game uses for a tunnel unless the road says otherwise
ROOF_M = 0.4
MIN_CLEAR_M = 3.5
CLEAR_MARGIN_M = 0.1
TUNNEL_MAX_GRADE = 0.08    # how steeply a tunnel floor may dive to gain cover
PORTAL_ZONE_M = 15.0       # cover is not judged this close to a portal, where the ground comes down to meet the road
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
    clear: dict = field(default_factory=dict)        # tunnel road id -> clear height when under CLEAR_M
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
        groups.setdefault(find(s["node_ids"][0]), []).append(s)
    return list(groups.values())


MAX_DECK_ROUNDS = 12
DECK_SUPPORT_M = 80.0      # a lidar deck reading needs another within this distance that it agrees with
DECK_SUPPORT_GRADE = 0.08


def _supported_decks(comp, deck: dict) -> dict:
    """The lidar deck readings of a structure that a neighboring reading backs up: within DECK_SUPPORT_M and a
    grade between them of at most DECK_SUPPORT_GRADE. A reading alone out on a span is as likely a ship or a cable."""
    at = {}
    for s in comp:
        for n, p in zip(s["node_ids"], s["xz"]):
            if n in deck:
                at[n] = p
    keep = {}
    for n, p in at.items():
        for m, q in at.items():
            d = float(np.hypot(p[0] - q[0], p[1] - q[1]))
            if m != n and d <= DECK_SUPPORT_M and abs(deck[n] - deck[m]) <= DECK_SUPPORT_GRADE * max(d, 1.0):
                keep[n] = deck[n]
                break
    return keep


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


def fit_tunnel_floor(s, f0, g, fixed):
    """Lower a tunnel floor `f0` (at arc lengths `s`) so the ground `g` over it leaves CLEAR_M + ROOF_M of cover, with
    the floor's grade at most TUNNEL_MAX_GRADE and the `fixed` samples (portals) exactly where they were."""
    s, f0, g = np.asarray(s, float), np.asarray(f0, float), np.asarray(g, float)
    fixed = np.asarray(fixed, bool)
    dist = np.abs(s[:, None] - s[None, :])
    want = np.minimum(f0, g - CLEAR_M - ROOF_M)
    reach = (f0[fixed][None, :] - TUNNEL_MAX_GRADE * dist[:, fixed]).max(axis=1) if fixed.any() else want
    d = np.where(fixed, f0, np.maximum(want, reach))
    f = (d[None, :] + TUNNEL_MAX_GRADE * dist).min(axis=1)
    f[fixed] = f0[fixed]                                   # portals stay exact even if two of them are closer than the grade allows
    return f


def tunnel_clear(s, f, g, fixed):
    """(clear height, thin): CLEAR_M where the cover allows it, else what it allows (never under MIN_CLEAR_M, then
    thin is True). Samples within PORTAL_ZONE_M of a portal are not judged."""
    s, f, g = np.asarray(s, float), np.asarray(f, float), np.asarray(g, float)
    near = (np.abs(s[:, None] - s[fixed][None, :]) < PORTAL_ZONE_M).any(axis=1) if np.any(fixed) else np.zeros(len(s), bool)
    judged = ~near if (~near).any() else np.ones(len(s), bool)
    cover = float((g - f)[judged].min())
    clear = min(CLEAR_M, cover - ROOF_M - CLEAR_MARGIN_M)
    return (clear, False) if clear >= MIN_CLEAR_M else (MIN_CLEAR_M, True)


def _fit_tunnel_road(grid, flat, s, ys, out, pinned):
    xz = np.array(s["xz"])
    seg = np.hypot(*np.diff(xz, axis=0).T)
    at = np.concatenate([[0.0], np.cumsum(seg)])
    n = max(int(np.ceil(at[-1] / 5.0)) + 1, 2)
    nodes = [at[i] for i, nd in enumerate(s["node_ids"]) if nd in pinned or i in (0, len(at) - 1)]
    t = np.unique(np.concatenate([np.linspace(0.0, at[-1], n), nodes]))
    n = len(t)
    px, pz = np.interp(t, at, xz[:, 0]), np.interp(t, at, xz[:, 1])
    f0 = np.interp(t, at, ys)
    g = np.array([grid.sample(flat, a, b) for a, b in zip(px, pz)])
    fixed = np.isin(t, nodes)
    f = fit_tunnel_floor(t, f0, g, fixed)
    clear, thin = tunnel_clear(t, f, g, fixed)
    if clear < CLEAR_M:
        out.clear[s["id"]] = round(clear, 2)
    if thin:
        out.unresolved.append({"road_ids": [s["id"]], "reason": f"tunnel cover under {MIN_CLEAR_M + ROOF_M + CLEAR_MARGIN_M:.1f} m"})
    return [float(v) for v in np.interp(at, t, f)]


def solve_structures(grid, flat, ground: list, structures: list, deck: dict | None = None,
                     portal_y: dict | None = None) -> Solved:
    """`deck` is the lidar's deck height at some bridge nodes ({node id: y}); it anchors a structure beside the
    ground roads (which win where a node is both), wherever the lidar saw a clean deck."""
    anchors = {}
    for g in ground:
        for n, p in zip(g["node_ids"], g["xz"]):
            anchors[n] = float(grid.sample(flat, p[0], p[1]))
    anchors.update(portal_y or {})
    out = Solved()
    ground_nodes = set(anchors)
    for comp in _components(structures):
        used = {n: y for n, y in _supported_decks(comp, deck or {}).items() if n not in ground_nodes}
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
            if s["level"] == "tunnel" and len(s["xz"]) >= 2:
                out.y[s["id"]] = _fit_tunnel_road(grid, flat, s, out.y[s["id"]], out, ground_nodes)
            d = np.hypot(*np.diff(np.array(s["xz"]), axis=0).T)
            dy = np.abs(np.diff(out.y[s["id"]]))
            long_enough = d > 5.0
            if long_enough.any():
                grade = float(np.max(dy[long_enough] / d[long_enough]))
                if grade > MAX_GRADE:
                    out.unresolved.append({"road_ids": [s["id"]], "reason": f"grade {grade:.0%}"})
    return out


def settle_buildings_over_tunnels(grid, raw, roads: list, buildings: list):
    """A building whose footprint overlaps a tunnel's corridor stands on the true ground over the bore, never on the
    portal cut: its base is at least floor + clear + roof there. Where the ground has not that much cover anywhere
    under the footprint it is the portal structure itself (or a lid): dropped. Returns (kept, dropped report)."""
    from . import assemble
    from shapely.geometry import Polygon
    tunnels = [r for r in roads if r["level"] == "tunnel"]
    if not tunnels:
        return buildings, []
    corridors = [LineString([(p[0], p[2]) for p in r["points"]]).buffer(r["width_m"] / 2) for r in tunnels]
    tree = STRtree(corridors)
    polys = [Polygon(b["footprint"]) for b in buildings]
    hit = dict.fromkeys(range(len(buildings)))
    bi, ci = tree.query(polys, predicate="intersects")
    for i, c in zip(bi, ci):
        hit.setdefault(i)
        hit[i] = (hit[i] or []) + [c]
    kept, dropped = [], []
    for i, b in enumerate(buildings):
        if not hit.get(i):
            kept.append(b)
            continue
        need, ground_top = -np.inf, -np.inf
        for c in hit[i]:
            r = tunnels[c]
            reach = polys[i].buffer(r["width_m"] / 2)
            clear = r.get("clear_m", CLEAR_M)
            for p in r["points"]:
                if reach.contains(Point(p[0], p[2])):
                    need = max(need, p[1] + clear + ROOF_M)
                    ground_top = max(ground_top, float(grid.sample(raw, p[0], p[2])))
        if need == -np.inf:
            kept.append(b)
            continue
        if ground_top < need - 0.5:
            dropped.append({"building": b.get("id"), "reason": "no cover over the tunnel"})
            continue
        low = assemble.base_height(grid, raw, b["footprint"])
        kept.append({**b, "base_y": round(max(low, need), 2)})
    return kept, dropped


PORTAL_EASE_M = 20.0
PORTAL_NEAR_M, PORTAL_FAR_M = 6.0, 14.0


def portal_heights(grid, flat, ground: list, nodes: set) -> dict:
    """Height of each tunnel portal node on its ground road: the road's own trend (grade capped at MAX_GRADE) carried
    to the node from 6 and 14 m back. The terrain at the node itself is the hillside cut face, higher than the road."""
    out = {}
    for g in ground:
        xz = np.array(g["xz"], float)
        for at_end in (False, True):
            node = g["node_ids"][-1 if at_end else 0]
            if node not in nodes or node in out:
                continue
            pts = xz if at_end else xz[::-1]
            d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts[::-1], axis=0).T))])      # from the node backward
            back = pts[::-1]
            if d[-1] < PORTAL_NEAR_M + 1.0:
                continue
            far = min(PORTAL_FAR_M, d[-1])
            at = lambda t: (np.interp(t, d, back[:, 0]), np.interp(t, d, back[:, 1]))
            y1 = float(grid.sample(flat, *at(PORTAL_NEAR_M)))
            y2 = float(grid.sample(flat, *at(far)))
            slope = float(np.clip((y1 - y2) / max(far - PORTAL_NEAR_M, 1.0), -MAX_GRADE, MAX_GRADE))
            out[node] = y1 + slope * PORTAL_NEAR_M
    return out


def ease_into_portal(xz: np.ndarray, y: np.ndarray, at_end: bool, y_end: float | None = None) -> np.ndarray:
    """Heights of a ground road whose `at_end` (else first) vertex is a tunnel portal: the portal height is kept and
    the road reaches it by a straight ramp over PORTAL_EASE_M, so the cut face does not show as a hop."""
    xz, y = np.asarray(xz, float), np.asarray(y, float).copy()
    if at_end and y_end is not None:
        y[-1] = y_end
    if not at_end:
        return ease_into_portal(xz[::-1], y[::-1], True, y_end)[::-1]
    d = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(xz, axis=0).T))])
    back = d[-1] - d                                        # distance to the portal
    inside = back < PORTAL_EASE_M
    if inside.sum() < 2 or inside.all():
        far = 0
    else:
        far = int(np.argmax(inside))                        # first vertex inside the ramp
        far = max(far - 1, 0)                               # the last vertex outside it keeps its height
    span = d[-1] - d[far]
    if span <= 0:
        return y
    t = (d[far:] - d[far]) / span
    y[far:] = y[far] + t * (y[-1] - y[far])
    return y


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
    tunnel_nodes = {n for r in structures if r["level"] == "tunnel" for n in r["node_ids"]}
    portal_y = portal_heights(grid, flat, ground, tunnel_nodes)
    solved = solve_structures(grid, flat, ground, structures, deck, portal_y)
    ground_nodes = {n for g in ground for n in g["node_ids"]}
    portals = {n for r in structures if r["level"] == "tunnel" for n in r["node_ids"]} & ground_nodes
    roads, vertex_index, ys = [], {}, {}
    for r in runs:
        xz = np.array(r["xz"])
        for step in STEPS_M:
            if r["level"] == "ground":
                pts, idx = resample(xz, np.zeros(len(xz)), step)
                pts[:, 1] = grid.sample(flat, pts[:, 0], pts[:, 2])
                for at_end, node in ((False, r["node_ids"][0]), (True, r["node_ids"][-1])):
                    if node in portals:
                        pts[:, 1] = ease_into_portal(pts[:, [0, 2]], pts[:, 1], at_end, portal_y.get(node))
            else:
                pts, idx = resample(xz, solved.y[r["id"]], step)
            if np.linalg.norm(np.diff(pts, axis=0), axis=1).max() <= MAX_3D_STEP_M:
                break
        vertex_index[r["id"]], ys[r["id"]] = idx, list(pts[idx][:, 1])
        roads.append({"id": r["id"], "name": r["name"], "kind": r["kind"], "level": r["level"], "layer": r["layer"],
                      "rideable": r["rideable"], "width_m": round(r["width_m"], 1), "surface": r["surface"],
                      "points": np.round(pts, 2).tolist(), "node_ids": r["node_ids"]})
        if r["id"] in solved.clear:
            roads[-1]["clear_m"] = solved.clear[r["id"]]
    attach_joins(roads, vertex_index)
    report = {"unresolved": solved.unresolved, "clearance": clearance_problems(runs, ys)}
    for r in roads:
        del r["node_ids"]
    return flat, roads, report
