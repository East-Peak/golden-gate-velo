import numpy as np
import pytest

from ingest import cityplan, citytile, geo, tiles


def test_slice_pads_with_the_fill_value_off_the_edge_of_the_city():
    city = np.arange(12, dtype="f4").reshape(3, 4)
    g_city = geo.Grid(cols=4, rows=3, spacing_m=3.0, x0=0.0, z0=0.0)
    g = geo.Grid(cols=3, rows=3, spacing_m=3.0, x0=-3.0, z0=3.0)      # one column west of the city, rows 1 to 3
    out = citytile.region_slice(city, g_city, g, fill=-5.0)
    assert out.shape == (3, 3)
    assert out[0].tolist() == [-5.0, 4.0, 5.0] and out[1].tolist() == [-5.0, 8.0, 9.0] and out[2].tolist() == [-5, -5, -5]


def test_tree_rows_keep_names_and_only_the_trees_inside_the_tile():
    trees = [{"x": 10.0, "z": 10.0, "height_m": 5.0, "crown_m": 3.0, "kind": "oak", "source": "lidar+shape", "species": 0},
             {"x": -10.0, "z": 10.0, "height_m": 5.0, "crown_m": 3.0, "kind": "oak", "source": "lidar+shape", "species": -1}]
    rows = citytile.tree_rows(trees, ["Quercus agrifolia"], (0.0, 0.0))
    assert rows == [[10.0, 10.0, 5.0, 3.0, "oak", "lidar+shape", "Quercus agrifolia"]]


def test_global_tree_table_indexes_names():
    table, rows = citytile.global_trees([[1.0, 2.0, 5.0, 3.0, "oak", "lidar+shape", "Quercus agrifolia"],
                                         [3.0, 4.0, 6.0, 3.0, "street", "sf_street_tree", None]])
    assert table["kinds"] == ["cypress", "pine", "eucalyptus", "oak", "street"]
    assert table["sources"] == ["lidar+shape", "sf_street_tree"] and table["species"] == ["Quercus agrifolia"]
    assert rows == [[1.0, 2.0, 5.0, 3.0, 3, 0, 0], [3.0, 4.0, 6.0, 3.0, 4, 1, -1]]


def test_roof_height_is_the_median_of_the_lidar_over_the_footprint():
    g = geo.Grid(cols=21, rows=21, spacing_m=1.0, x0=0.0, z0=0.0)
    top = np.full((21, 21), 10.0, np.float32)
    top[5:15, 5:15] = 22.0
    ground = np.full((21, 21), 10.0, np.float32)
    b = {"id": "o", "source": "osm", "height_known": False, "height_m": 8.0,
         "footprint": [(5.5, 5.5), (14.5, 5.5), (14.5, 14.5), (5.5, 14.5)]}
    other = dict(b, id="p", height_known=True)
    citytile.roof_heights(g, top, ground, [b, other])
    assert b["height_m"] == pytest.approx(12.0, abs=0.5) and other["height_m"] == 8.0


def test_roof_height_keeps_the_tag_default_where_the_lidar_has_nothing():
    g = geo.Grid(cols=21, rows=21, spacing_m=1.0, x0=0.0, z0=0.0)
    nan = np.full((21, 21), np.nan, np.float32)
    b = {"id": "o", "source": "osm", "height_known": False, "height_m": 8.0,
         "footprint": [(5.5, 5.5), (14.5, 5.5), (14.5, 14.5), (5.5, 14.5)]}
    citytile.roof_heights(g, nan, nan, [b])
    assert b["height_m"] == 8.0


def test_a_sliver_footprint_too_thin_to_shrink_keeps_its_default_height():
    g = geo.Grid(cols=21, rows=21, spacing_m=1.0, x0=0.0, z0=0.0)
    top = np.full((21, 21), 20.0, np.float32)
    ground = np.full((21, 21), 10.0, np.float32)
    b = {"id": "o", "source": "osm", "height_known": False, "height_m": 8.0,
         "footprint": [(5.0, 5.0), (15.0, 5.0), (15.0, 5.6), (5.0, 5.6)]}      # 0.6 m wide: empty once shrunk by 0.5
    citytile.roof_heights(g, top, ground, [b])
    assert b["height_m"] == 8.0


def test_the_tile_work_list_is_land_or_road_tiles_in_row_order():
    s = tiles.TileScheme(0.0, 0.0, 2, 2)
    h = np.full((2 * 256 + 1, 2 * 256 + 1), -5.0, np.float32)
    h[300, 10] = 5.0                                              # land in tile (0, 1)
    roads = [{"id": "r", "width_m": 7.0, "points": [[1000.0, 0.0, 100.0], [1100.0, 0.0, 100.0]]}]   # tile (1, 0)
    assert citytile.work_list(s, h, roads) == [(1, 0), (0, 1)]


def test_a_built_place_gives_back_its_cover_trees_and_building_heights():
    from pathlib import Path
    root = Path(__file__).resolve().parents[3] / "data" / "tiletest"
    if not (root / "meta.json").exists():
        pytest.skip("data/tiletest not built")
    import json
    meta = json.loads((root / "meta.json").read_text())
    t = meta["tiles"]
    scheme = tiles.TileScheme(t["x0"], t["z0"], t["cols"], t["rows"])
    cover, table, rows, roofs = citytile.read_built(root, scheme)
    n_trees = sum(len(json.loads((root / "tiles" / f"{a}_{b}" / "trees.json").read_text())["trees"]) for a, b in t["present"])
    assert cover.shape == (scheme.rows * tiles.COVER_PER + 1, scheme.cols * tiles.COVER_PER + 1)
    assert len(rows) == n_trees and table["columns"][:2] == ["x", "z"] and len(roofs) > 300
    a, b = t["present"][0]
    off = tiles.COVER_PER
    assert np.array_equal(cover[b * off: b * off + off + 1, a * off: a * off + off + 1],
                          np.fromfile(root / "tiles" / f"{a}_{b}" / "cover.bin", np.uint8).reshape(off + 1, off + 1))
