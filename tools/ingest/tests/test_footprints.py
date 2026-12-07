import pytest

from ingest import footprints
from ingest.geo import LocalProjection

P = LocalProjection(37.7995, -122.466)


def sq(lon, lat, d=0.0001):
    return {"type": "MultiPolygon", "coordinates": [[[[lon, lat], [lon + d, lat], [lon + d, lat + d],
                                                      [lon, lat + d], [lon, lat]]]]}


def row(i, lon, lat, h="9.5", mblr="SF1178020"):
    return {"sf16_bldgid": i, "mblr": mblr, "hgt_median_m": h, "peak_1st_m": "20", "gnd_min_m": "5", "shape": sq(lon, lat)}


def test_footprints_become_ccw_local_polygons_with_the_lidar_height():
    out = footprints.parse_footprints([row("a", -122.466, 37.7995)], P)
    assert len(out) == 1 and out[0]["id"] == "a" and out[0]["height_m"] == 9.5
    assert out[0]["kind"] == "yes" and out[0]["source"] == "datasf"
    from ingest import osm
    assert osm.is_ccw_from_above(out[0]["footprint"])


def test_a_footprint_too_low_to_be_a_building_is_dropped_and_counted():
    stats = {}
    out = footprints.parse_footprints([row("a", -122.466, 37.7995, h="1.2"), row("b", -122.465, 37.7995, h="")], P, stats)
    assert out == [] and stats["dropped_low"] == 1 and stats["dropped_no_height"] == 1


def test_a_multipart_footprint_makes_one_building_per_part():
    shape = {"type": "MultiPolygon", "coordinates": [sq(-122.466, 37.7995)["coordinates"][0],
                                                     sq(-122.464, 37.7995)["coordinates"][0]]}
    r = dict(row("a", 0, 0), shape=shape)
    out = footprints.parse_footprints([r], P)
    assert [b["id"] for b in out] == ["a", "a_1"]


def assess(lon, lat, year="1925", stories="3.0", use="Residential", parcel="1178020"):
    return {"parcel_number": parcel, "year_property_built": year, "number_of_stories": stories,
            "use_definition": use, "the_geom": {"type": "Point", "coordinates": [lon, lat]}}


def test_assessor_rows_inside_a_footprint_give_year_stories_and_use():
    b = footprints.parse_footprints([row("a", -122.466, 37.7995)], P)
    rows = [assess(-122.46595, 37.79955, "1925", "3.0"), assess(-122.46594, 37.79954, "1925", "3.0"),
            assess(-122.46593, 37.79953, "0", "0.0", "Vacant"), assess(-122.40, 37.70)]
    footprints.join_assessor(b, rows, P)
    assert (b[0]["year_built"], b[0]["stories"], b[0]["use"]) == (1925, 3, "Residential")


def test_assessor_falls_back_to_the_parcel_named_by_mblr():
    b = footprints.parse_footprints([row("a", -122.466, 37.7995, mblr="SF1178020")], P)
    footprints.join_assessor(b, [assess(-122.30, 37.70, "1951", "2.0", "Commercial", parcel="1178020")], P)
    assert (b[0]["year_built"], b[0]["use"]) == (1951, "Commercial")


def test_implausible_years_are_unknown():
    b = footprints.parse_footprints([row("a", -122.466, 37.7995)], P)
    footprints.join_assessor(b, [assess(-122.46595, 37.79955, "1066")], P)
    assert b[0].get("year_built", 0) == 0


def test_osm_tags_name_the_kind_and_osm_only_buildings_are_added():
    b = footprints.parse_footprints([row("a", -122.466, 37.7995)], P)
    inside = {"id": "1", "kind": "apartments", "height_m": 12.0, "height_known": True,
              "footprint": [(x, z) for x, z in b[0]["footprint"]]}
    new = {"id": "2", "kind": "commercial", "height_m": 30.0, "height_known": True,
           "footprint": [(500.0, 500.0), (520.0, 500.0), (520.0, 480.0), (500.0, 480.0)]}
    out = footprints.merge_osm(b, [inside, new])
    assert out[0]["kind"] == "apartments" and out[0]["height_m"] == 9.5       # the lidar height stays
    added = [x for x in out if x["source"] == "osm"]
    assert [x["id"] for x in added] == ["osm_2"] and added[0]["height_m"] == 30.0


def test_assessor_rows_with_missing_fields_do_not_break_the_join():
    b = footprints.parse_footprints([row("a", -122.466, 37.7995)], P)
    footprints.join_assessor(b, [{"parcel_number": "9", "the_geom": {"type": "Point", "coordinates": [-122.46595, 37.79955]}}], P)
    assert b[0].get("year_built", 0) == 0 and b[0].get("stories", 0) == 0


def test_lattice_towers_named_in_the_exclusion_list_are_not_buildings():
    sutro = {"id": "201006.0009087", "kind": "tower", "height_m": 210.4}
    house = {"id": "201006.0000001", "kind": "house", "height_m": 9.0}
    kept, dropped = footprints.drop_not_buildings([sutro, house])
    assert kept == [house]
    assert dropped == ["201006.0009087"]
    assert {"201006.0009087", "201006.0062170", "201006.0168289"} <= set(footprints.NOT_BUILDINGS)
