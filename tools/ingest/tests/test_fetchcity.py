from ingest import fetchcity


def test_merge_keeps_an_element_seen_in_two_chunks_once():
    a = {"osm3s": {"timestamp_osm_base": "T"}, "elements": [{"type": "way", "id": 1}, {"type": "node", "id": 1}]}
    b = {"osm3s": {}, "elements": [{"type": "way", "id": 1}, {"type": "way", "id": 2}]}
    m = fetchcity.merge_osm([a, b])
    assert [(e["type"], e["id"]) for e in m["elements"]] == [("way", 1), ("node", 1), ("way", 2)]
    assert m["osm3s"]["timestamp_osm_base"] == "T"


def test_paged_stops_on_a_short_page(monkeypatch):
    calls = []

    class R:
        def __init__(self, rows):
            self.rows = rows

        def json(self):
            return self.rows

    pages = [[1] * fetchcity.PAGE, [2] * 3]
    monkeypatch.setattr(fetchcity, "_get", lambda url, params: (calls.append(params["$offset"]), R(pages[len(calls) - 1]))[1])
    monkeypatch.setattr(fetchcity.time, "sleep", lambda s: None)
    rows = fetchcity.paged("u", {})
    assert len(rows) == fetchcity.PAGE + 3 and calls == [0, fetchcity.PAGE]
