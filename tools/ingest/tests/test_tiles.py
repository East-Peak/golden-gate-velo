import json

import numpy as np
import pytest

from ingest import tiles


def scheme(cols=3, rows=2):
    return tiles.TileScheme(x0=-1000.0, z0=-500.0, cols=cols, rows=rows)


def test_tile_of_uses_768_m_squares_from_the_corner():
    s = scheme()
    assert s.tile_of(-1000.0, -500.0) == (0, 0)
    assert s.tile_of(-1000 + 767.9, -500 + 768.1) == (0, 1)
    assert s.tile_of(-1000 + 768.0, -500.0) == (1, 0)
    assert s.origin(2, 1) == (-1000 + 1536.0, -500 + 768.0)


def test_cut_gives_neighbors_byte_identical_shared_edges():
    s = scheme()
    rng = np.random.default_rng(1)
    mosaic = rng.random((2 * 256 + 1, 3 * 256 + 1)).astype("<f4")
    a, b, below = s.cut(mosaic, 0, 0), s.cut(mosaic, 1, 0), s.cut(mosaic, 0, 1)
    assert a.shape == (257, 257)
    assert a[:, -1].tobytes() == b[:, 0].tobytes()
    assert a[-1, :].tobytes() == below[0, :].tobytes()


def test_cover_cuts_at_513():
    s = scheme()
    mosaic = np.zeros((2 * 512 + 1, 3 * 512 + 1), np.uint8)
    assert s.cut(mosaic, 2, 1, per=512).shape == (513, 513)


def road(i, pts, width=7.0):
    return {"id": i, "width_m": width, "points": pts}


def test_a_road_belongs_to_every_tile_its_width_touches():
    s = scheme()
    # runs along z=-100 inside tile row 0, ending 2 m short of the x=-232 tile edge; 7 m wide: touches
    r = road("a", [[-300.0, 0.0, -100.0], [-234.0, 0.0, -100.0]])
    assert tiles.tiles_of_road(s, r) == {(0, 0), (1, 0)}
    far = road("b", [[-300.0, 0.0, -100.0], [-240.0, 0.0, -100.0]])
    assert tiles.tiles_of_road(s, far) == {(0, 0)}


def test_a_road_cutting_a_tile_corner_touches_all_four_tiles():
    s = scheme()
    r = road("d", [[-232.0 - 20, 0, 268.0 - 20], [-232.0 + 20, 0, 268.0 + 20]])
    assert tiles.tiles_of_road(s, r) == {(0, 0), (1, 0), (0, 1), (1, 1)}


def test_present_is_land_or_any_road():
    s = scheme()
    sea = np.full((2 * 256 + 1, 3 * 256 + 1), -5.0, np.float32)
    land = sea.copy()
    land[10, 10] = 5.0
    assert tiles.present_tiles(s, sea, {}) == set()
    assert tiles.present_tiles(s, land, {}) == {(0, 0)}
    assert tiles.present_tiles(s, sea, {(2, 1): ["r"]}) == {(2, 1)}


def test_building_rows_are_compact_and_assigned_by_representative_point():
    s = scheme()
    b = {"id": "7", "kind": "apartments", "base_y": 3.456, "height_m": 20.04, "year_built": 1925,
         "use": "MIXED", "stories": 5, "footprint": [[-990.0, -490.0], [-980.04, -490.0], [-980.0, -480.0]]}
    placed = tiles.assign_buildings(s, [b])
    assert list(placed) == [(0, 0)]
    enc = tiles.encode_buildings(placed[(0, 0)])
    assert enc["columns"] == ["id", "kind", "use", "base_y", "height_m", "year_built", "stories", "footprint"]
    row = enc["buildings"][0]
    assert row == ["7", enc["kinds"].index("apartments"), enc["uses"].index("MIXED"), 3.46, 20.0, 1925, 5,
                   [-990.0, -490.0, -980.0, -490.0, -980.0, -480.0]]


def test_building_without_public_attributes_uses_zero_and_minus_one():
    b = {"id": "8", "kind": "yes", "base_y": 1.0, "height_m": 8.0, "footprint": [[0, 0], [1, 0], [1, 1]]}
    enc = tiles.encode_buildings([b])
    assert enc["buildings"][0][2:7] == [-1, 1.0, 8.0, 0, 0]


def test_trees_keep_only_the_species_a_tile_uses():
    table = {"kinds": ["a", "b"], "sources": ["s"], "species": ["x", "y", "z"],
             "columns": ["x", "z", "height_m", "crown_m", "kind", "source", "species"]}
    rows = [[0.0, 0.0, 5.0, 3.0, 1, 0, 2], [1.0, 1.0, 5.0, 3.0, 0, 0, -1]]
    enc = tiles.encode_trees(rows, table)
    assert enc["species"] == ["z"] and enc["trees"][0][6] == 0 and enc["trees"][1][6] == -1
    assert enc["kinds"] == ["a", "b"] and enc["columns"] == table["columns"]


def test_far_grid_samples_every_16th_node_so_it_lines_up_with_the_tiles():
    s = scheme()
    far = s.far_heights(np.zeros((2 * 256 + 1, 3 * 256 + 1), "<f4"))
    assert far.shape == (2 * 16 + 1, 3 * 16 + 1)
    m = np.random.default_rng(0).random((2 * 256 + 1, 3 * 256 + 1)).astype("<f4")
    assert np.array_equal(s.far_heights(m), m[::16, ::16])


def test_massing_cells_hold_height_and_coverage():
    s = scheme(cols=1, rows=1)
    fp = [[-1000 + 10, -500 + 10], [-1000 + 34, -500 + 10], [-1000 + 34, -500 + 34], [-1000 + 10, -500 + 34]]
    b = {"id": "1", "kind": "yes", "base_y": 0, "height_m": 30.0, "footprint": fp}
    m = s.massing([b])
    assert m.shape == (2, 16, 16) and m.dtype == np.uint8
    assert m[0, 0, 0] == 30 and 0 < m[1, 0, 0] <= 255 and m[0, 5, 5] == 0


def test_write_place_records_format_and_present_tiles(tmp_path):
    s = scheme(cols=2, rows=1)
    h = np.zeros((257, 513), "<f4")
    h[:, 0] = 10.0
    c = np.zeros((513, 1025), np.uint8)
    meta = tiles.write_place(tmp_path, s, h, c, roads=[], buildings=[], trees=[], tree_table=None,
                             meta_extra={"origin_lat": 1.0, "origin_lon": 2.0})
    assert meta["format"] == 1
    saved = json.loads((tmp_path / "meta.json").read_text())
    assert saved["tiles"]["present"] == [[0, 0]]
    assert saved["tiles"]["size_m"] == 768 and saved["tiles"]["cells"] == 256
    assert (tmp_path / "tiles" / "0_0" / "height.bin").stat().st_size == 257 * 257 * 4
    assert (tmp_path / "tiles" / "0_0" / "cover.bin").stat().st_size == 513 * 513
    assert not (tmp_path / "tiles" / "1_0").exists()
    assert (tmp_path / "far" / "height.bin").exists()


def test_a_building_never_stands_below_the_bay_surface():
    bs = [{"id": "a", "base_y": -5.0}, {"id": "b", "base_y": -1.2}, {"id": "c", "base_y": 3.0}, {"id": "d", "base_y": -1.07}]
    n = tiles.settle_on_bay(bs)
    assert [b["base_y"] for b in bs] == [-1.07, -1.07, 3.0, -1.07] and n == 2


def test_a_building_is_assigned_from_the_footprint_as_stored_not_before_rounding():
    s = scheme()
    edge = 768.0
    # the tile edge is x = -232: unrounded the representative point is in tile 0; stored to 0.1 m it reads -232.0
    b = {"id": "e", "kind": "yes", "base_y": 1.0, "height_m": 5.0,
         "footprint": [(-232.04, 10.0), (-232.01, 10.0), (-232.01, 20.0), (-232.04, 20.0)]}
    stored = tiles.encode_buildings([b])["buildings"][0][7]
    from shapely.geometry import Polygon
    rp = Polygon(list(zip(stored[0::2], stored[1::2]))).representative_point()
    where = tiles.assign_buildings(s, [b])
    assert list(where) == [s.tile_of(rp.x, rp.y)], (where.keys(), rp)


def test_buildings_read_back_as_they_were_written():
    b = {"id": "a", "kind": "house", "use": "res", "base_y": 3.25, "height_m": 9.4, "year_built": 1920, "stories": 2,
         "footprint": [(0.0, 0.0), (10.0, 0.0), (10.0, 8.0)]}
    plain = {"id": "b", "kind": "yes", "base_y": 1.0, "height_m": 5.0, "footprint": [(1.0, 1.0), (2.0, 1.0), (2.0, 2.0)]}
    back = tiles.decode_buildings(tiles.encode_buildings([b, plain]))
    assert tiles.encode_buildings(back) == tiles.encode_buildings([b, plain])
    assert back[0]["footprint"] == [(0.0, 0.0), (10.0, 0.0), (10.0, 8.0)]


def test_a_built_place_drops_its_not_buildings_without_a_rebuild(tmp_path):
    s = scheme(cols=1, rows=1)
    h = np.full((257, 257), 10.0, "<f4")
    c = np.zeros((513, 513), np.uint8)
    sq = lambda x: [(x, 0.0), (x + 20.0, 0.0), (x + 20.0, 20.0), (x, 20.0)]
    house = {"id": "h", "kind": "house", "base_y": 10.0, "height_m": 9.0, "footprint": [(-990.0 + x, -490.0 + z) for x, z in sq(0)]}
    sutro = {"id": "201006.0009087", "kind": "tower", "base_y": 10.0, "height_m": 210.0,
             "footprint": [(-900.0 + x, -400.0 + z) for x, z in sq(0)]}
    tiles.write_place(tmp_path, s, h, c, roads=[], buildings=[house, sutro], trees=[], tree_table=None, meta_extra={})
    assert tiles.drop_not_buildings_from_place(tmp_path) == ["201006.0009087"]
    left = json.loads((tmp_path / "tiles" / "0_0" / "buildings.json").read_text())
    assert [r[0] for r in left["buildings"]] == ["h"]
    massing = np.fromfile(tmp_path / "far" / "massing.bin", np.uint8).reshape(2, 16, 16)
    assert massing[0].max() == 9, "the tower's 210 m cell is gone from the far massing"
    assert tiles.drop_not_buildings_from_place(tmp_path) == [], "a second run changes nothing"
