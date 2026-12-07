"""A service way on a bridge or in a tunnel that ends at a building is a ramp into it (a garage ramp), not a
bridge structure: it is not exported."""
import json

from ingest import ramps, tiles


def _road(rid, kind="service", level="bridge", pts=((0, 30, 0), (0, 30, 20)), joins=()):
    return {"id": rid, "kind": kind, "level": level, "width_m": 5, "points": [list(p) for p in pts],
            "joins": [list(j) for j in joins]}


GARAGE = {"id": "g", "footprint": [(-10, 21), (10, 21), (10, 40), (-10, 40)]}  # starts 1 m past the ramp's end


def test_a_service_bridge_ending_at_a_building_is_a_ramp_and_others_are_kept():
    roads = [_road("ramp"), _road("far", pts=((100, 30, 0), (100, 30, 20))),
             _road("street", kind="residential"), _road("ground", level="ground"),
             _road("next", kind="residential", level="ground", joins=((0, 7), (1, 8))),
             _road("other", kind="residential", level="ground", joins=((1, 8), (0, 9)))]
    roads[0]["joins"] = [[1, 7]]
    kept, dropped = ramps.drop_garage_ramps(roads, [GARAGE])
    assert dropped == ["ramp"]
    assert [r["id"] for r in kept] == ["far", "street", "ground", "next", "other"]
    assert kept[3]["joins"] == [[1, 8]], "no join is left at a node only the ramp shared"
    assert kept[4]["joins"] == [[1, 8], [0, 9]], "a join whose partner lies outside a cut place stays"


def test_a_built_place_loses_its_ramps_without_a_rebuild(tmp_path):
    root = tmp_path / "place"
    for t, roads in {"0_0": [_road("ramp"), _road("street", kind="residential")], "1_0": [_road("ramp")]}.items():
        (root / "tiles" / t).mkdir(parents=True)
        (root / "tiles" / t / "roads.json").write_text(json.dumps(roads))
        blds = [dict(GARAGE, kind="garage", base_y=21.9, height_m=29.5, year_built=0, stories=0)] if t == "0_0" else []
        (root / "tiles" / t / "buildings.json").write_text(json.dumps(tiles.encode_buildings(blds)))
    (root / "meta.json").write_text(json.dumps({"tiles": {"present": [[0, 0], [1, 0]]}}))
    assert tiles.drop_garage_ramps_from_place(root) == ["ramp"]
    assert [r["id"] for r in json.loads((root / "tiles" / "0_0" / "roads.json").read_text())] == ["street"]
    assert json.loads((root / "tiles" / "1_0" / "roads.json").read_text()) == []
    assert tiles.drop_garage_ramps_from_place(root) == []
