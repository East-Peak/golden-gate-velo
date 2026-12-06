from ingest import facades, trees


def _row(parcel, year="1927", stories="3.0", units="2.0", use="Multi-Family Residential", lon=0.0, lat=0.0,
         hood="Marina"):
    return {"parcel_number": parcel, "year_property_built": year, "number_of_stories": stories,
            "number_of_units": units, "use_definition": use, "assessor_neighborhood": hood,
            "the_geom": {"type": "Point", "coordinates": [lon, lat]}}


def test_summary_of_one_parcel_keeps_its_numbers():
    s = facades.summarize_rows([_row("0919003", year="1928", stories="3.0", units="7.0")])
    assert s == {"year_built": 1928, "stories": 3, "units": 7, "use": "Multi-Family Residential",
                 "hood": "Marina"}


def test_condo_parcels_add_their_units_and_take_the_tallest_story_count():
    rows = [_row("0919018", stories="0.0", units="1.0"), _row("0919020", stories="3.0", units="1.0"),
            _row("0919022", stories="2.0", units="1.0")]
    s = facades.summarize_rows(rows)
    assert s["units"] == 3
    assert s["stories"] == 3


def test_zero_year_and_zero_stories_count_as_unknown():
    s = facades.summarize_rows([_row("1", year="0", stories="0.0")])
    assert s["year_built"] is None
    assert s["stories"] is None


def test_year_built_is_the_most_common_year():
    rows = [_row("1", year="1927"), _row("2", year="1927"), _row("3", year="1993")]
    assert facades.summarize_rows(rows)["year_built"] == 1927


def test_no_rows_means_nothing_known():
    assert facades.summarize_rows([]) == {"year_built": None, "stories": None, "units": None, "use": None,
                                          "hood": None}


def test_rows_join_the_footprint_their_point_lies_in():
    square = [(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)]
    other = [(20.0, 0.0), (30.0, 0.0), (30.0, 10.0), (20.0, 10.0)]
    pts = {"a": (5.0, 5.0), "b": (25.0, 5.0), "c": (100.0, 100.0)}
    rows = [_row("a"), _row("b"), _row("c")]
    joined = facades.rows_by_footprint([square, other], rows, lambda r: pts[r["parcel_number"]], ["", ""])
    assert [[r["parcel_number"] for r in j] for j in joined] == [["a"], ["b"]]


def test_a_footprint_with_no_point_inside_takes_its_own_parcel_by_number():
    square = [(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)]
    rows = [_row("0919001A"), _row("0919005")]
    pts = {"0919001A": (50.0, 50.0), "0919005": (60.0, 60.0)}
    joined = facades.rows_by_footprint([square], rows, lambda r: pts[r["parcel_number"]], ["SF0919001A"])
    assert [r["parcel_number"] for r in joined[0]] == ["0919001A"]


def test_buildings_near_the_street_segment_are_the_focus():
    line = [(0.0, 0.0), (100.0, 0.0)]
    near = [(10.0, 5.0), (20.0, 5.0), (20.0, 15.0), (10.0, 15.0)]
    far = [(10.0, 80.0), (20.0, 80.0), (20.0, 90.0), (10.0, 90.0)]
    past_the_end = [(140.0, 5.0), (150.0, 5.0), (150.0, 15.0), (140.0, 15.0)]
    assert facades.is_focus(near, line, 30.0)
    assert not facades.is_focus(far, line, 30.0)
    assert not facades.is_focus(past_the_end, line, 30.0)


def test_street_route_joins_the_named_ways_into_one_line_and_measures_it():
    roads = [
        {"name": "Main", "points": [[0, 1, 0], [10, 1, 0]]},
        {"name": "Main", "points": [[20, 2, 0], [10, 1, 0]]},
        {"name": "Side", "points": [[10, 1, 0], [10, 1, 50]]},
    ]
    r = facades.street_route(roads, "Main", "Main block")
    xs = [p[0] for p in r["points"]]
    assert xs == sorted(xs) or xs == sorted(xs, reverse=True)
    assert len(r["points"]) == 3
    assert abs(r["cum_dist"][-1] - 20.0) < 0.1
    assert r["drops"] == []


def test_the_rolls_placeholder_year_1900_is_unknown():
    assert facades.summarize_rows([_row("1", year="1900")])["year_built"] is None


def test_a_front_traced_around_its_bays_simplifies_to_one_straight_wall():
    zig = [(0, 0), (2, 0), (2.5, -0.8), (4.5, -0.8), (5, 0), (8, 0), (8, 20), (0, 20)]
    ring = facades.simplify_ring(zig)
    fronts = [(p, q) for p, q in zip(ring, ring[1:] + ring[:1]) if abs(p[1]) < 1.0 and abs(q[1]) < 1.0]
    assert len(fronts) == 1
    assert len(ring) == 4


def test_a_crossing_is_where_the_two_streets_meet():
    roads = [{"name": "Main", "points": [[0, 0, 0], [100, 0, 0]]},
             {"name": "First", "points": [[30, 0, -50], [30, 0, 50]]}]
    x, z = facades.crossing(roads, "Main", "First")
    assert abs(x - 30) < 1e-6 and abs(z) < 1e-6


def test_a_view_stands_along_the_block_and_looks_toward_its_far_end():
    seg = [(0.0, 0.0), (0.0, -100.0)]            # the street runs north from a to b
    street = [(0.0, 20.0), (0.0, -120.0)]
    v = facades.place_view(street, seg, {"name": "n", "photo": "p", "from": "a", "at_m": 10.0, "offset_m": 3.0, "hfov": 60.0})
    assert (v["x"], v["z"]) == (3.0, -10.0)       # 3 m to the right (east) when facing north
    assert v["heading_deg"] == 0.0
    w = facades.place_view(street, seg, {"name": "s", "photo": "p", "from": "b", "at_m": 0.0, "offset_m": 0.0, "hfov": 60.0})
    assert (w["x"], w["z"], w["heading_deg"]) == (0.0, -100.0, 180.0)


def test_a_view_follows_the_street_where_it_bends():
    street = [(0.0, 0.0), (0.0, 20.0), (100.0, 120.0)]   # south, then bending south-east
    seg = [(0.0, 0.0), (100.0, 120.0)]
    v = facades.place_view(street, seg, {"name": "n", "photo": "p", "from": "a", "at_m": 5.0, "offset_m": 0.0, "hfov": 60.0})
    assert (v["x"], v["z"]) == (0.0, 5.0)
    assert 150.0 < v["heading_deg"] < 180.0


def test_block_trees_are_the_listed_street_trees_only():
    from ingest import geo
    proj = geo.LocalProjection(37.78, -122.49)
    lon, lat = proj.to_lonlat([10.0, 0.0, 30.0], [0.0, 0.0, 5.0])
    rows = [
        {"planttype": "Tree", "species": "Tristaniopsis laurina :: Swamp Myrtle", "mapdbh": "6",
         "latitude": str(lat[0]), "longitude": str(lon[0]), "legalstatus": "DPW Maintained"},
        {"planttype": "Tree", "species": "Metrosideros excelsa :: New Zealand Xmas Tree", "mapdbh": "12",
         "latitude": str(lat[1]), "longitude": str(lon[1]), "legalstatus": "Permitted Site"},   # inside a building
        {"planttype": "Landscaping", "species": "Ivy", "latitude": str(lat[2]), "longitude": str(lon[2])},
        {"planttype": "Tree", "species": "Stump (use Grinder) ::", "mapdbh": "0", "latitude": str(lat[2]), "longitude": str(lon[2])},
        {"planttype": "Tree", "species": "Paved Over ::", "mapdbh": "0", "latitude": str(lat[2]), "longitude": str(lon[2])},
    ]
    buildings = [{"footprint": [[-5, -5], [5, -5], [5, 5], [-5, 5]]}]
    out = facades.block_trees(rows, proj, buildings)
    assert out["columns"][:4] == ["x", "z", "height_m", "crown_m"]
    assert len(out["trees"]) == 1
    x, z, h, crown = out["trees"][0][:4]
    assert abs(x - 10.0) < 0.05 and abs(z) < 0.05
    assert (h, crown) == trees.small_tree_size(6.0)
    assert out["sources"] == ["sf_street_tree"]
