"""The hard-case rides: routes over a tiled place's roads (only rideable roads, changing road only at a shared OSM
node, as the game does), and the tiles they need."""
from __future__ import annotations

import networkx as nx
import numpy as np


def _graph(roads: dict) -> nx.Graph:
    g = nx.Graph()
    at_node: dict = {}
    for r in roads.values():
        if not r["rideable"]:
            continue
        p = np.array(r["points"])
        for i, d in enumerate(np.linalg.norm(np.diff(p, axis=0), axis=1)):
            g.add_edge((r["id"], i), (r["id"], i + 1), weight=float(d))
        for idx, node in r["joins"]:
            at_node.setdefault(node, []).append((r["id"], idx))
    for holders in at_node.values():
        for a in holders[1:]:
            g.add_edge(holders[0], a, weight=0.0)
    return g


def snap(roads: dict, x: float, z: float):
    """(road id, vertex index) of the nearest rideable road vertex to (x, z)."""
    best = (np.inf, None)
    for r in roads.values():
        if not r["rideable"]:
            continue
        p = np.array(r["points"])
        d = np.hypot(p[:, 0] - x, p[:, 2] - z)
        i = int(np.argmin(d))
        if d[i] < best[0]:
            best = (float(d[i]), (r["id"], i))
    return best[1]


def route(roads: dict, waypoints: list) -> dict:
    """The shortest ride through the waypoints: ordered road ids, the points ridden, the length."""
    g = _graph(roads)
    nodes = [snap(roads, x, z) for x, z in waypoints]
    path = [nodes[0]]
    for a, b in zip(nodes[:-1], nodes[1:]):
        try:
            leg = nx.shortest_path(g, a, b, weight="weight")
        except (nx.NetworkXNoPath, nx.NodeNotFound) as ex:
            raise ValueError(f"no ride from {a} to {b}") from ex
        path += leg[1:]
    ids, pts = [], []
    for rid, i in path:
        if not ids or ids[-1] != rid:
            ids.append(rid)
        q = roads[rid]["points"][i]
        if not pts or pts[-1] != q:
            pts.append(q)
    arr = np.array(pts)
    return {"road_ids": ids, "points": pts, "length_m": float(np.linalg.norm(np.diff(arr, axis=0), axis=1).sum())}


def nearest_corner(scheme, points: list):
    """(distance in meters, (x, z)) of the tile corner nearest to the polyline of points."""
    from shapely.geometry import LineString, Point
    line = LineString([(p[0], p[2]) for p in points])
    x0, z0, x1, z1 = line.bounds
    best = (np.inf, None)
    for tx in range(int((x0 - scheme.x0) // 768), int((x1 - scheme.x0) // 768) + 2):
        for tz in range(int((z0 - scheme.z0) // 768), int((z1 - scheme.z0) // 768) + 2):
            c = scheme.origin(tx, tz)
            d = line.distance(Point(c))
            if d < best[0]:
                best = (float(d), c)
    return best
