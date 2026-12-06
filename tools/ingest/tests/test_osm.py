import json

import pytest

from ingest import osm
from ingest.geo import LocalProjection


@pytest.mark.parametrize("tags,ok", [
    ({"highway": "primary"}, True),
    ({"highway": "residential"}, True),
    ({"highway": "service"}, True),
    ({"highway": "service", "service": "parking_aisle"}, False),
    ({"highway": "service", "service": "driveway"}, False),
    ({"highway": "cycleway"}, True),
    ({"highway": "living_street"}, True),
    ({"highway": "footway"}, False),
    ({"highway": "footway", "bicycle": "designated"}, True),
    ({"highway": "path", "bicycle": "yes"}, True),
    ({"highway": "track", "bicycle": "no"}, False),
    ({"highway": "motorway"}, False),
    ({"highway": "trunk"}, False),
    ({"highway": "trunk_link"}, False),
    ({"highway": "motorway_link"}, False),
    ({"highway": "residential", "bridge": "yes"}, False),
    ({"highway": "residential", "tunnel": "yes"}, False),
    ({"highway": "residential", "tunnel": "no", "bridge": "no"}, True),
    ({"highway": "residential", "tunnel": "building_passage"}, False),
    ({"highway": "residential", "covered": "yes"}, True),
])
def test_rideable(tags, ok):
    assert osm.is_rideable(tags) is ok


def test_width_from_tag_then_lanes_then_default():
    assert osm.road_width({"highway": "residential", "width": "6.5"}) == 6.5
    assert osm.road_width({"highway": "residential", "width": "20 ft"}) == pytest.approx(6.096)
    assert osm.road_width({"highway": "tertiary", "lanes": "4"}) == pytest.approx(4 * 3.3)
    assert osm.road_width({"highway": "motorway_link", "lanes": "1"}) == 5      # one travel lane is not the whole ramp
    assert osm.road_width({"highway": "service", "lanes": "1"}) == 5
    assert osm.road_width({"highway": "motorway_link", "lanes": "2"}) == pytest.approx(6.6)
    assert osm.road_width({"highway": "primary"}) == 9
    assert osm.road_width({"highway": "secondary"}) == 9
    assert osm.road_width({"highway": "tertiary"}) == 8
    assert osm.road_width({"highway": "residential"}) == 7
    assert osm.road_width({"highway": "unclassified"}) == 7
    assert osm.road_width({"highway": "service"}) == 5
    assert osm.road_width({"highway": "cycleway"}) == 3.5
    assert osm.road_width({"highway": "path", "bicycle": "yes"}) == 3
    assert osm.road_width({"highway": "residential", "width": "garbage"}) == 7


def test_building_height_rules():
    assert osm.building_height({"building": "yes", "height": "12.5"}) == 12.5
    assert osm.building_height({"building": "yes", "height": "30 ft"}) == pytest.approx(9.144)
    assert osm.building_height({"building": "yes", "building:levels": "3"}) == pytest.approx(9.6)
    assert osm.building_height({"building": "house"}) == 7
    assert osm.building_height({"building": "garage"}) == 3
    assert osm.building_height({"building": "yes"}) == 8
    assert osm.building_height({"building": "yes", "height": "x"}) == 8
    assert osm.building_height({"building": "house", "height": "0.04"}) == 7


def test_skip_building_parts_and_underground():
    assert osm.building_kind({"building": "yes"}) == "yes"
    assert osm.building_kind({"building:part": "yes"}) is None
    assert osm.building_kind({"building": "yes", "location": "underground"}) is None
    assert osm.building_kind({"building": "yes", "layer": "-1"}) is None
    assert osm.building_kind({"building": "no"}) is None
    assert osm.building_kind({"highway": "x"}) is None


@pytest.mark.parametrize("tags,kind", [
    ({"natural": "wood"}, "wood"), ({"landuse": "forest"}, "wood"),
    # mown and maintained grass
    ({"landuse": "grass"}, "lawn"), ({"leisure": "pitch"}, "lawn"), ({"leisure": "pitch", "surface": "grass"}, "lawn"),
    ({"leisure": "garden"}, "lawn"), ({"leisure": "dog_park"}, "lawn"), ({"leisure": "common"}, "lawn"),
    ({"landuse": "cemetery"}, "lawn"), ({"landuse": "village_green"}, "lawn"),
    ({"landuse": "recreation_ground"}, "lawn"),
    ({"golf": "fairway"}, "lawn"), ({"golf": "green"}, "lawn"), ({"golf": "tee"}, "lawn"),
    ({"golf": "driving_range"}, "lawn"),
    # wild grass and scrub
    ({"natural": "grassland"}, "grass"), ({"landuse": "meadow"}, "grass"), ({"golf": "rough"}, "grass"),
    ({"natural": "scrub"}, "scrub"), ({"natural": "heath"}, "scrub"), ({"natural": "shrubbery"}, "scrub"),
    ({"natural": "beach"}, "sand"), ({"natural": "sand"}, "sand"), ({"golf": "bunker"}, "sand"),
    ({"natural": "shingle"}, "sand"),
    ({"natural": "wetland", "wetland": "marsh"}, "wetland"), ({"natural": "wetland", "wetland": "tidalflat"}, "wetland"),
    ({"natural": "bare_rock"}, "bare"),
    ({"natural": "water"}, "water"),
    ({"amenity": "parking"}, "parking"), ({"area:highway": "traffic_island"}, "paved"),
    ({"place": "square"}, "paved"),
    ({"leisure": "pitch", "surface": "asphalt"}, "paved"), ({"leisure": "pitch", "surface": "acrylic"}, "paved"),
    ({"leisure": "track", "surface": "tartan"}, "paved"),
    # a park, a golf course or a marina says nothing about the ground cover
    ({"leisure": "park"}, None), ({"leisure": "golf_course"}, None), ({"leisure": "marina"}, None),
    # ...unless it says its surface: Marina Green is a park tagged surface=grass
    ({"leisure": "park", "surface": "grass"}, "lawn"),
    ({"landuse": "residential"}, None), ({"man_made": "pier"}, None),
    ({"building": "yes"}, None), ({"natural": "cliff"}, None),
])
def test_area_kind(tags, kind):
    assert osm.area_kind(tags) == kind


def test_area_paint_order_puts_specific_cover_over_general():
    order = osm.AREA_PAINT_ORDER
    assert order.index("grass") < order.index("scrub") < order.index("wood") < order.index("lawn")
    assert order.index("lawn") < order.index("sand") < order.index("parking")
    assert set(order) == {"grass", "scrub", "wood", "lawn", "wetland", "sand", "bare", "paved", "parking", "water"}


def test_parse_keeps_mapped_trees_with_their_species():
    proj = LocalProjection(37.8, -122.46)
    data = {"elements": [
        {"type": "node", "id": 7, "lat": 37.8, "lon": -122.46, "tags": {"natural": "tree", "species": "Phoenix canariensis"}},
        {"type": "node", "id": 8, "lat": 37.8, "lon": -122.459, "tags": {"natural": "tree", "leaf_type": "needleleaved"}},
    ]}
    p = osm.parse(data, proj)
    assert [t["id"] for t in p.trees] == [7, 8]
    assert p.trees[0]["species"] == "Phoenix canariensis" and p.trees[1]["leaf_type"] == "needleleaved"
    assert abs(p.trees[0]["x"]) < 1e-6 and p.trees[1]["x"] > 80


def test_a_multipolygon_keeps_its_inner_rings_as_holes():
    proj = LocalProjection(37.8, -122.46)
    sq = lambda d: [{"lat": 37.8 + a, "lon": -122.46 + b} for a, b in
                    [(-d, -d), (-d, d), (d, d), (d, -d), (-d, -d)]]
    data = {"elements": [{"type": "relation", "id": 9, "tags": {"type": "multipolygon", "natural": "wood"},
                          "members": [{"type": "way", "role": "outer", "geometry": sq(0.001)},
                                      {"type": "way", "role": "inner", "geometry": sq(0.0003)}]}]}
    areas = osm.parse(data, proj).areas
    assert len(areas) == 1 and areas[0]["kind"] == "wood"
    assert len(areas[0]["holes"]) == 1 and len(areas[0]["holes"][0]) == 4
    from shapely.geometry import Point, Polygon
    poly = Polygon(areas[0]["polygon"], areas[0]["holes"])
    assert not poly.contains(Point(0, 0)) and poly.contains(Point(60, 0))


def test_ring_is_ccw_seen_from_above_in_local_xz():
    # x east, z south: looking down from +y with north up, CCW = east -> north -> west -> south.
    east_north_west_south = [(10, 0), (0, -10), (-10, 0), (0, 10)]
    assert osm.is_ccw_from_above(east_north_west_south)
    assert not osm.is_ccw_from_above(east_north_west_south[::-1])
    out = osm.ensure_ccw(east_north_west_south[::-1])
    assert osm.is_ccw_from_above(out)


def test_ring_drops_repeated_closing_point():
    ring = [(0, 0), (4, 0), (4, 4), (0, 4), (0, 0)]
    assert len(osm.open_ring(ring)) == 4


def test_parse_overpass_small_extract():
    proj = LocalProjection(37.8, -122.46)
    data = {"elements": [
        {"type": "way", "id": 1, "nodes": [10, 11, 12], "tags": {"highway": "residential", "name": "A St"},
         "geometry": [{"lat": 37.8, "lon": -122.46}, {"lat": 37.8, "lon": -122.459}, {"lat": 37.8, "lon": -122.458}]},
        {"type": "way", "id": 2, "nodes": [20, 21], "tags": {"highway": "residential", "bridge": "yes"},
         "geometry": [{"lat": 37.8, "lon": -122.46}, {"lat": 37.801, "lon": -122.46}]},
        {"type": "way", "id": 3, "nodes": [30, 31, 32, 33, 30], "tags": {"building": "house"},
         "geometry": [{"lat": 37.8, "lon": -122.46}, {"lat": 37.8, "lon": -122.4599},
                      {"lat": 37.8001, "lon": -122.4599}, {"lat": 37.8001, "lon": -122.46}, {"lat": 37.8, "lon": -122.46}]},
        {"type": "way", "id": 4, "nodes": [40, 41, 42, 43, 40], "tags": {"natural": "wood"},
         "geometry": [{"lat": 37.8, "lon": -122.46}, {"lat": 37.8, "lon": -122.4599},
                      {"lat": 37.8001, "lon": -122.4599}, {"lat": 37.8001, "lon": -122.46}, {"lat": 37.8, "lon": -122.46}]},
    ]}
    p = osm.parse(data, proj)
    assert [r["id"] for r in p.roads] == [1]
    assert p.roads[0]["name"] == "A St" and p.roads[0]["width_m"] == 7
    assert p.roads[0]["node_ids"] == [10, 11, 12]
    assert len(p.buildings) == 1 and p.buildings[0]["height_m"] == 7
    assert len(p.buildings[0]["footprint"]) == 4
    assert osm.is_ccw_from_above(p.buildings[0]["footprint"])
    assert [a["kind"] for a in p.areas] == ["wood"]


def test_height_is_tagged_only_when_the_tags_give_one():
    assert osm.height_is_tagged({"building": "yes", "height": "12"})
    assert osm.height_is_tagged({"building": "yes", "building:levels": "4"})
    assert not osm.height_is_tagged({"building": "house"})
    assert not osm.height_is_tagged({"building": "yes", "height": "0.04"})
