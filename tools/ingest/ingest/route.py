"""The Presidio loop: shortest paths over the road graph through named waypoints."""
from __future__ import annotations

import math
from dataclasses import dataclass

import networkx as nx
import numpy as np

STEP_M = 4.5            # horizontal step; keeps 3D spacing under 5 m on any rideable grade
OFF_ROUTE_PENALTY = 3.0  # cost multiplier for edges off the streets a leg should follow
CORNER_LEAD_M = 30.0     # the corners drop sits this far before the tightest downhill bend
CORNER_WINDOW_M = 25.0
CLIMB_SMOOTH_M = 20.0


@dataclass(frozen=True)
class Leg:
    label: str
    to: tuple              # waypoint spec, see resolve()
    prefer: tuple          # street names this leg should follow


@dataclass(frozen=True)
class Plan:
    start: tuple
    legs: list
    flat_leg: str          # the "flat" drop sits mid-way along this leg
    climb_leg: str         # the "climb" drop sits at the start of this leg
    descent_between: tuple  # the "descent" drop is the highest point from the start of the first leg to the end of the second
    corners_leg: str       # the "corners" drop is before the tightest downhill bend on this leg
    name: str


def build_graph(roads) -> nx.Graph:
    g = nx.Graph()
    for r in roads:
        for (a, b), (pa, pb) in zip(zip(r["node_ids"][:-1], r["node_ids"][1:]), zip(r["xz"][:-1], r["xz"][1:])):
            g.add_node(a, xz=tuple(pa))
            g.add_node(b, xz=tuple(pb))
            if a != b:
                g.add_edge(a, b, length=math.hypot(pa[0] - pb[0], pa[1] - pb[1]), name=r["name"], kind=r["kind"])
    return g


def _street_nodes(g, name):
    return {n for a, b, d in g.edges(data=True) if d["name"] == name for n in (a, b)}


def resolve(g, spec, near):
    """Geocode a waypoint from street names. ('junction', A, B) is a node on both streets;
    with several candidates the one nearest `near` (the previous waypoint's xz) wins.
    ('extreme', A, 'east') is the street's easternmost node (likewise west, north, south)."""
    kind, *names = spec
    if kind == "extreme":                    # ('extreme', street, 'east'|'west'|'north'|'south')
        axis, sign = {"east": (0, 1), "west": (0, -1), "north": (1, -1), "south": (1, 1)}[names[1]]
        return max(_street_nodes(g, names[0]), key=lambda n: sign * g.nodes[n]["xz"][axis])
    assert kind == "junction", spec
    cands = _street_nodes(g, names[0]) & _street_nodes(g, names[1])
    if not cands:
        raise LookupError(f"no junction of {names[0]} and {names[1]}")
    if near is None:
        return min(cands)
    return min(cands, key=lambda n: math.dist(g.nodes[n]["xz"], near))


def leg_path(g, a, b, prefer):
    pref = set(prefer)

    def weight(u, v, d):
        return d["length"] * (1.0 if d["name"] in pref else OFF_ROUTE_PENALTY)

    return nx.shortest_path(g, a, b, weight=weight)


def heading_deg(dx: float, dz: float) -> float:
    """Compass heading of a direction in local coordinates: 0 north (-z), 90 east (+x)."""
    return math.degrees(math.atan2(dx, -dz)) % 360


def max_grade(dist, y, window_m: float) -> float:
    """Largest |rise| / window over any stretch of `window_m` of route distance."""
    dist, y = np.asarray(dist, float), np.asarray(y, float)
    ahead = np.interp(dist + window_m, dist, y, right=np.nan)
    rise = np.abs(ahead - y) / window_m
    return float(np.nanmax(rise))


def _heading_at(pts, i):
    j = min(i + 3, len(pts) - 1)
    i = min(i, j - 1)
    return heading_deg(pts[j, 0] - pts[i, 0], pts[j, 2] - pts[i, 2])


def _turning(pts, cum, i, window_m):
    """Total heading change over `window_m` of route starting at i, in degrees."""
    j = int(np.searchsorted(cum, cum[i] + window_m))
    if j >= len(pts) - 1 or j - i < 3:
        return 0.0
    seg = np.diff(pts[i:j + 1, [0, 2]], axis=0)
    hd = np.unwrap(np.arctan2(seg[:, 0], -seg[:, 1]))
    return float(np.degrees(np.abs(np.diff(hd)).sum()))


def total_climb(cum, y) -> float:
    """Total ascent, from the profile smoothed over CLIMB_SMOOTH_M so DEM jitter adds nothing."""
    grid = np.arange(0, cum[-1], 1.0)
    yg = np.interp(grid, cum, y)
    k = int(CLIMB_SMOOTH_M)
    sm = np.convolve(np.pad(yg, k // 2, mode="edge"), np.ones(k) / k, mode="valid")
    return float(np.clip(np.diff(sm), 0, None).sum())


def build_route(grid, heights, roads, plan: Plan) -> dict:
    g = build_graph(roads)
    waypoints, near = [], None
    for spec in [plan.start] + [leg.to for leg in plan.legs]:
        n = resolve(g, spec, near)
        waypoints.append(n)
        near = g.nodes[n]["xz"]
    # the loop returns to its own start node
    waypoints[-1] = waypoints[0]

    verts, street, leg_of = [g.nodes[waypoints[0]]["xz"]], [""], [-1]
    leg_start = {}
    for li, leg in enumerate(plan.legs):
        path = leg_path(g, waypoints[li], waypoints[li + 1], leg.prefer)
        leg_start[leg.label] = len(verts) - 1
        for u, v in zip(path[:-1], path[1:]):
            a, b = np.array(g.nodes[u]["xz"]), np.array(g.nodes[v]["xz"])
            n = max(1, math.ceil(np.linalg.norm(b - a) / STEP_M))
            for k in range(1, n + 1):
                verts.append(tuple(a + (b - a) * k / n))
                street.append(g[u][v]["name"])
                leg_of.append(li)
    leg_start["__end__"] = len(verts) - 1
    xz = np.array(verts)
    y = grid.sample(heights, xz[:, 0], xz[:, 1])
    pts = np.c_[xz[:, 0], y, xz[:, 1]]
    cum = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    labels = [leg.label for leg in plan.legs]

    def leg_range(label):
        i = labels.index(label)
        end = leg_start[labels[i + 1]] if i + 1 < len(labels) else leg_start["__end__"]
        return leg_start[label], end

    drops = []

    def add(key, label, i):
        i = int(i)
        drops.append({"key": key, "name": f"{label} ({street[i] or street[i + 1]})", "dist_m": round(float(cum[i]), 1),
                      "x": round(float(pts[i, 0]), 2), "y": round(float(pts[i, 1]), 2), "z": round(float(pts[i, 2]), 2),
                      "heading_deg": round(_heading_at(pts, i), 1)})

    a, b = leg_range(plan.flat_leg)
    add("flat", "Flat", (a + b) // 2)
    add("climb", "Foot of the climb", leg_range(plan.climb_leg)[0] + 1)
    a = leg_range(plan.descent_between[0])[0]
    b = leg_range(plan.descent_between[1])[1]
    add("descent", "Top of the descent", a + int(np.argmax(y[a:b + 1])))
    a, b = leg_range(plan.corners_leg)
    grade = np.gradient(y, cum)
    idx = np.arange(a, max(a + 1, b - 4))
    down = idx[grade[idx] <= -0.01]
    pool = down if len(down) else idx
    bend = pool[int(np.argmax([_turning(pts, cum, i, CORNER_WINDOW_M) for i in pool]))]
    lead = int(np.searchsorted(cum, cum[bend] - CORNER_LEAD_M))
    add("corners", "Downhill corners", max(a, lead))

    return {"name": plan.name, "length_m": round(float(cum[-1]), 1), "climb_m": round(total_climb(cum, y), 1),
            "points": np.round(pts, 2).tolist(), "cum_dist": np.round(cum, 2).tolist(), "drops": drops,
            "streets": street}


COMPASS = {"north": 0.0, "east": 90.0, "south": 180.0, "west": 270.0}


def street_drop(roads, street: str, near_xz, facing: str, key: str, label: str) -> dict:
    """A drop point off the loop: the point of `street` nearest `near_xz`, heading along the street
    in the direction closest to `facing` (a compass word)."""
    best = None
    for r in roads:
        if r["name"] != street:
            continue
        pts = np.asarray(r["points"], float)
        for i in range(len(pts) - 1):
            d = math.dist((pts[i, 0], pts[i, 2]), near_xz)
            if best is None or d < best[0]:
                best = (d, pts, i)
    if best is None:
        raise LookupError(f"no street named {street}")
    _, pts, i = best
    h = heading_deg(pts[i + 1, 0] - pts[i, 0], pts[i + 1, 2] - pts[i, 2])
    want = COMPASS[facing]
    if abs((h - want + 180) % 360 - 180) > 90:
        h = (h + 180) % 360
    return {"key": key, "name": f"{label} ({street})", "x": round(float(pts[i, 0]), 2),
            "y": round(float(pts[i, 1]), 2), "z": round(float(pts[i, 2]), 2), "heading_deg": round(h, 1)}


PRESIDIO_PLAN = Plan(
    start=("junction", "Mason Street", "Halleck Street"),
    legs=[
        Leg("mason_west", ("junction", "Mason Street", "Crissy Field Avenue"), ("Mason Street",)),
        Leg("crissy_ave", ("junction", "Crissy Field Avenue", "Lincoln Boulevard"), ("Crissy Field Avenue",)),
        Leg("lincoln_up", ("junction", "Lincoln Boulevard", "Merchant Road"), ("Lincoln Boulevard",)),
        Leg("lincoln_down", ("junction", "Lincoln Boulevard", "Pershing Drive"), ("Lincoln Boulevard",)),
        Leg("baker_climb", ("junction", "Battery Caulfield Road", "Washington Boulevard"),
            ("Pershing Drive", "Howard Court", "", "Battery Caulfield Road")),
        Leg("washington", ("junction", "Washington Boulevard", "Arguello Boulevard"), ("Washington Boulevard",)),
        Leg("arguello", ("junction", "Arguello Boulevard", "Moraga Avenue"), ("Arguello Boulevard",)),
        Leg("main_post", ("junction", "Halleck Street", "Lincoln Boulevard"),
            ("Moraga Avenue", "Montgomery Street", "Lincoln Boulevard", "Arguello Boulevard")),
        Leg("halleck", ("junction", "Halleck Street", "Mason Street"), ("Halleck Street",)),
        Leg("home", ("junction", "Mason Street", "Halleck Street"), ("Mason Street",)),
    ],
    flat_leg="mason_west", climb_leg="crissy_ave", descent_between=("crissy_ave", "lincoln_down"),
    corners_leg="arguello", name="Presidio loop",
)
