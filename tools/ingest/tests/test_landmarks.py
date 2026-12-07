import json

from ingest import footprints, landmarks
from ingest.geo import LocalProjection

P = LocalProjection(37.7995, -122.466)


def sq(lon, lat, d=0.0001):
    return {"type": "MultiPolygon", "coordinates": [[[[lon, lat], [lon + d, lat], [lon + d, lat + d], [lon, lat + d], [lon, lat]]]]}


def row(i, lon, lat, h="190.0"):
    return {"sf16_bldgid": i, "mblr": "", "hgt_median_m": h, "shape": sq(lon, lat)}


def test_the_outlines_are_the_dropped_footprints_with_their_lidar_heights():
    ids = sorted(footprints.NOT_BUILDINGS)
    rows = [row(ids[0], -122.45, 37.755, "210.4"), row(ids[1], -122.451, 37.755, "190.8"), row("ordinary", -122.4, 37.7, "12")]
    doc = landmarks.sutro_outlines(rows, P)
    assert [o["id"] for o in doc["outlines"]] == [ids[0], ids[1]]
    assert [o["height_m"] for o in doc["outlines"]] == [210.4, 190.8]
    assert all(len(o["footprint"]) >= 3 and len(o["footprint"][0]) == 2 for o in doc["outlines"])


def test_the_outlines_are_in_the_local_plane_and_json_ready():
    ids = sorted(footprints.NOT_BUILDINGS)
    doc = landmarks.sutro_outlines([row(ids[0], -122.466, 37.7995)], P)
    x, z = doc["outlines"][0]["footprint"][0]
    assert abs(x) < 20 and abs(z) < 20
    json.dumps(doc)


def test_a_missing_footprint_is_an_error():
    import pytest
    with pytest.raises(ValueError, match="Sutro"):
        landmarks.sutro_outlines([row("ordinary", -122.4, 37.7)], P)
