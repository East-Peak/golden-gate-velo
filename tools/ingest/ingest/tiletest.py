"""data/tiletest/: the Presidio data re-cut into the tiled format (a 3 x 3 block of tiles along Lincoln Boulevard
by the Golden Gate Bridge approach), the frozen reference for the format and the loader's fixture.

    uv run python -m ingest.tiletest
"""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from shapely.geometry import box

from . import dem, fetch, geo, osm, roadnet, tiles

OUT = Path(__file__).resolve().parents[3] / "data" / "tiletest"
PRESIDIO = Path(__file__).resolve().parents[3] / "data" / "presidio"
CITY_X0, CITY_Z0 = -4923.0, -2157.0      # the city grid: tile (4, 1) starts at the Presidio grid's corner
BLOCK = (4, 1, 3, 3)                     # first tx, first tz, columns, rows of the fixture block
RAW_CACHE = Path(__file__).resolve().parent.parent / "cache" / "overpass.json"


def block_grid() -> geo.Grid:
    n = BLOCK[2] * tiles.CELLS + 1
    return geo.Grid(cols=n, rows=BLOCK[3] * tiles.CELLS + 1, spacing_m=tiles.SPACING_M,
                    x0=CITY_X0 + BLOCK[0] * tiles.SIZE_M, z0=CITY_Z0 + BLOCK[1] * tiles.SIZE_M)


def build(out: Path = OUT) -> dict:
    meta = json.loads((PRESIDIO / "meta.json").read_text())
    proj = geo.LocalProjection(meta["origin_lat"], meta["origin_lon"])
    grid = block_grid()
    rect = box(grid.x0, grid.z0, grid.x1, grid.z1)
    raw = np.maximum(dem.resample_to_grid(dem.Mosaic.from_cache(fetch.fetch_dem()), proj, grid), -5.0)
    parsed = osm.parse(json.loads(RAW_CACHE.read_text()), proj)
    flat, roads, report = roadnet.build(grid, raw, parsed.network, rect)

    pg = meta["grid"]
    assert (pg["x0"], pg["z0"]) == (grid.x0, grid.z0)
    cg = meta["cover"]
    cover = np.fromfile(PRESIDIO / "cover.bin", np.uint8).reshape(cg["rows"], cg["cols"])
    cover = cover[: 2 * (grid.rows - 1) + 1, : 2 * (grid.cols - 1) + 1]

    scheme = tiles.TileScheme(CITY_X0, CITY_Z0, cols=BLOCK[0] + BLOCK[2], rows=BLOCK[1] + BLOCK[3])
    city_h = np.full((scheme.rows * tiles.CELLS + 1, scheme.cols * tiles.CELLS + 1), -5.0, np.float32)
    city_c = np.zeros((scheme.rows * tiles.COVER_PER + 1, scheme.cols * tiles.COVER_PER + 1), np.uint8)
    r0, c0 = BLOCK[1] * tiles.CELLS, BLOCK[0] * tiles.CELLS
    city_h[r0:r0 + grid.rows, c0:c0 + grid.cols] = flat
    city_c[2 * r0:2 * r0 + cover.shape[0], 2 * c0:2 * c0 + cover.shape[1]] = cover

    inside = lambda x, z: grid.x0 <= x <= grid.x1 and grid.z0 <= z <= grid.z1
    buildings = [b for b in json.loads((PRESIDIO / "buildings.json").read_text())
                 if inside(*np.mean(b["footprint"], axis=0))]
    buildings, dropped = roadnet.settle_buildings_over_tunnels(grid, raw, roads, buildings)
    report["buildings_dropped"] = dropped
    t = json.loads((PRESIDIO / "trees.json").read_text())
    rows = [r for r in t["trees"] if inside(r[0], r[1])]
    table = {k: t[k] for k in ("columns", "kinds", "sources", "species")}
    meta_extra = {
        "origin_lat": meta["origin_lat"], "origin_lon": meta["origin_lon"],
        "sources": meta["sources"],
        "notes": ["Fixture: data/presidio re-cut into tiles; tiles outside the block are absent.",
                  "x east, z south, y up; row 0 of height.bin is the north edge, col 0 the west edge.",
                  "cover codes: 0 plain 1 lawn 2 grass 3 scrub 4 forest floor 5 sand 6 paved 7 wetland 8 bare 9 water."],
    }
    result = tiles.write_place(out, scheme, city_h, city_c, roads, buildings, rows, table, meta_extra)
    (out / "structure_report.json").write_text(json.dumps(report, indent=1))
    return result


if __name__ == "__main__":
    print(build()["tiles"]["present"])
