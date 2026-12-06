"""Checks every tiled place must pass (data/tiletest, data/sfcases, data/sf): the contract's rules on the real files."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from shapely.geometry import Polygon

from ingest import tiles
from ingest.geo import Grid

N = tiles.CELLS + 1
C = tiles.COVER_PER + 1


class Place:
    def __init__(self, root: Path):
        self.root = root
        self.meta = json.loads((root / "meta.json").read_text())
        t = self.meta["tiles"]
        self.scheme = tiles.TileScheme(t["x0"], t["z0"], t["cols"], t["rows"])
        self.present = [tuple(p) for p in t["present"]]

    def dir(self, tx, tz):
        return self.root / "tiles" / f"{tx}_{tz}"

    def height(self, tx, tz):
        return np.fromfile(self.dir(tx, tz) / "height.bin", "<f4").reshape(N, N)

    def cover(self, tx, tz):
        return np.fromfile(self.dir(tx, tz) / "cover.bin", np.uint8).reshape(C, C)

    def load(self, tx, tz, name):
        return json.loads((self.dir(tx, tz) / name).read_text())

    def roads(self, tx, tz):
        return self.load(tx, tz, "roads.json")


def check_format(p: Place):
    t = p.meta["tiles"]
    assert p.meta["format"] == 1
    assert (t["size_m"], t["cells"], t["spacing_m"]) == (768, 256, 3.0)
    assert len(p.present) == len(set(p.present)) > 0
    on_disk = {tuple(map(int, d.name.split("_"))) for d in (p.root / "tiles").iterdir() if d.is_dir()}
    assert on_disk == set(p.present)
    for tx, tz in p.present:
        assert 0 <= tx < t["cols"] and 0 <= tz < t["rows"]
        assert (p.dir(tx, tz) / "height.bin").stat().st_size == N * N * 4
        assert (p.dir(tx, tz) / "cover.bin").stat().st_size == C * C
        assert p.cover(tx, tz).max() <= 9


def check_shared_edges_are_byte_identical(p: Place):
    present, pairs = set(p.present), 0
    for tx, tz in p.present:
        if (tx + 1, tz) in present:
            assert p.height(tx, tz)[:, -1].tobytes() == p.height(tx + 1, tz)[:, 0].tobytes(), ("height", tx, tz)
            assert p.cover(tx, tz)[:, -1].tobytes() == p.cover(tx + 1, tz)[:, 0].tobytes(), ("cover", tx, tz)
            pairs += 1
        if (tx, tz + 1) in present:
            assert p.height(tx, tz)[-1, :].tobytes() == p.height(tx, tz + 1)[0, :].tobytes(), ("height", tx, tz)
            assert p.cover(tx, tz)[-1, :].tobytes() == p.cover(tx, tz + 1)[0, :].tobytes(), ("cover", tx, tz)
            pairs += 1
        if (tx + 1, tz + 1) in present:
            assert p.height(tx, tz)[-1, -1] == p.height(tx + 1, tz + 1)[0, 0]
    return pairs


def check_roads_are_whole_and_complete(p: Place):
    """The same id has the same points in every tile; a road is in every tile its width touches (that is present)."""
    seen, level_counts, have_by_road = {}, {}, {}
    for tx, tz in p.present:
        for r in p.roads(tx, tz):
            have_by_road.setdefault(r["id"], set()).add((tx, tz))
            assert r["level"] in ("ground", "bridge", "tunnel") and isinstance(r["layer"], int)
            assert isinstance(r["rideable"], bool)
            assert len(r["points"]) >= 2 and all(len(q) == 3 for q in r["points"])
            if r["id"] in seen:
                assert seen[r["id"]]["points"] == r["points"] and seen[r["id"]]["joins"] == r["joins"], r["id"]
            seen[r["id"]] = r
    present = set(p.present)
    for r in seen.values():
        want = {t for t in tiles.tiles_of_road(p.scheme, r) if t in present}
        have = have_by_road[r["id"]]
        assert want == have, (r["id"], want ^ have)
        level_counts[r["level"]] = level_counts.get(r["level"], 0) + 1
    p.road_tiles = have_by_road
    return seen, level_counts


def check_joins(seen: dict, cut: bool = False):
    """A join is a shared OSM node: the other road holds the same node id, and the surfaces meet with no step."""
    by_node = {}
    for r in seen.values():
        for idx, node in r["joins"]:
            assert 0 <= idx < len(r["points"])
            by_node.setdefault(node, []).append((r["id"], idx))
    assert by_node
    for node, holders in by_node.items():
        if cut and len({i for i, _ in holders}) < 2:
            continue                                            # the other road lies outside the cut
        assert len({i for i, _ in holders}) >= 2, node
        ys = [seen[i]["points"][k][1] for i, k in holders]
        xz = {(seen[i]["points"][k][0], seen[i]["points"][k][2]) for i, k in holders}
        assert len(xz) == 1, (node, xz)
        assert max(ys) - min(ys) < 0.05, (node, ys)


def check_steps_and_ground(seen: dict, p: Place):
    heights = {}
    portal_nodes = {n for r in seen.values() if r["level"] == "tunnel" for _, n in r["joins"]}
    for r in seen.values():
        pts = np.array(r["points"])
        assert np.linalg.norm(np.diff(pts, axis=0), axis=1).max() <= 5.0 + 1e-6, r["id"]
        if r["level"] == "ground":
            tx, tz = sorted(p.road_tiles[r["id"]])[0]
            ox, oz = p.scheme.origin(tx, tz)
            h = heights.setdefault((tx, tz), p.height(tx, tz))
            inside = (pts[:, 0] > ox + 3) & (pts[:, 0] < ox + 765) & (pts[:, 2] > oz + 3) & (pts[:, 2] < oz + 765)
            g = Grid(N, N, 3.0, ox, oz)
            if inside.any():
                err = np.abs(pts[inside, 1] - g.sample(h, pts[inside, 0], pts[inside, 2]))
                for i, n in r["joins"]:                          # a ramp into a tunnel portal leaves the hillside's cut face
                    if n in portal_nodes:
                        err[np.hypot(pts[inside, 0] - pts[i, 0], pts[inside, 2] - pts[i, 2]) < 25.0] = 0.0
                assert err.max() < 0.3, (r["id"], err.max())


def check_buildings_and_trees(p: Place):
    nb = nt = 0
    for tx, tz in p.present:
        b = p.load(tx, tz, "buildings.json")
        assert b["columns"] == tiles.BUILDING_COLUMNS
        for row in b["buildings"]:
            assert len(row) == 8 and row[4] > 0 and len(row[7]) >= 6 and len(row[7]) % 2 == 0
            assert row[1] < len(b["kinds"]) and row[2] < len(b["uses"])
            rp = Polygon(list(zip(row[7][0::2], row[7][1::2]))).representative_point()
            assert p.scheme.tile_of(rp.x, rp.y) == (tx, tz)
        nb += len(b["buildings"])
        t = p.load(tx, tz, "trees.json")
        for row in t["trees"]:
            assert p.scheme.tile_of(row[0], row[1]) == (tx, tz)
            assert row[6] < len(t["species"])
        nt += len(t["trees"])
    return nb, nt


def check_far(p: Place):
    f = p.meta["far"]["height"]
    assert (p.root / f["file"]).stat().st_size == f["cols"] * f["rows"] * 4
    far = np.fromfile(p.root / f["file"], "<f4").reshape(f["rows"], f["cols"])
    for tx, tz in p.present:                     # the far grid is the near grid at every 16th node
        near = p.height(tx, tz)[::16, ::16]
        assert np.array_equal(far[tz * 16: tz * 16 + 17, tx * 16: tx * 16 + 17], near)
    m = p.meta["far"]["massing"]
    assert (p.root / m["file"]).stat().st_size == 2 * m["cols"] * m["rows"]
