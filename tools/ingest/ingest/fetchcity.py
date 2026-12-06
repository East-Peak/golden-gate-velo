"""Fetching for the whole-city build. Everything is cached under cache/, one request at a time or a few at most,
with retries and backoff (the public servers rate-limit, and NAIP answers 504 under parallel load)."""
from __future__ import annotations

import json
import time
from pathlib import Path

import requests

from . import cityplan, fetch
from .fetch import CACHE, UA, _get

FOOTPRINTS_URL = "https://data.sf.gov/resource/ynuv-fyni.json"       # Building Footprints, PDDL 1.0
ASSESSOR_URL = "https://data.sf.gov/resource/wv5m-vpq2.json"         # Assessor Historical Secured Property Tax Rolls
PAGE = 50000
OVERPASS_PAUSE_S = 8.0


def paged(url: str, params: dict) -> list:
    """All rows of a Socrata query, PAGE at a time (the order is fixed so the pages do not overlap)."""
    rows, offset = [], 0
    while True:
        page = _get(url, {**params, "$limit": PAGE, "$offset": offset}).json()
        rows += page
        if len(page) < PAGE:
            return rows
        offset += PAGE
        time.sleep(1.0)


def _cached_json(name: str, produce) -> Path:
    CACHE.mkdir(exist_ok=True)
    path = CACHE / name
    if not path.exists():
        tmp = path.with_suffix(".part")
        tmp.write_text(json.dumps(produce()))
        tmp.rename(path)
    return path


def fetch_footprints() -> Path:
    """Every San Francisco building footprint with its lidar-derived height (2010 and later collections)."""
    return _cached_json("sf_footprints.json", lambda: paged(FOOTPRINTS_URL, {
        "$select": "sf16_bldgid,mblr,hgt_median_m,peak_1st_m,gnd_min_m,shape", "$order": "sf16_bldgid"}))


def latest_roll_year() -> str:
    return _get(ASSESSOR_URL, {"$select": "max(closed_roll_year)"}).json()[0]["max_closed_roll_year"]


def fetch_assessor() -> Path:
    """The newest closed roll, one row per assessed parcel (condominiums have one each): year built, stories, use."""
    def produce():
        year = latest_roll_year()
        return paged(ASSESSOR_URL, {
            "$select": "parcel_number,year_property_built,number_of_stories,use_definition,the_geom,closed_roll_year",
            "$where": f"closed_roll_year='{year}'", "$order": "row_id"})
    return _cached_json("sf_assessor.json", produce)


def fetch_street_trees_city() -> Path:
    def produce():
        return paged(fetch.STREET_TREES_URL, {
            "$select": "treeid,legalstatus,species,siteinfo,planttype,mapdbh,latitude,longitude",
            "$where": "latitude is not null", "$order": "treeid"})
    return _cached_json("sf_street_trees.json", produce)


def fetch_vegetation_city() -> Path:
    """The fine-scale vegetation map polygons over the city, paged (the service limits one answer)."""
    def produce():
        feats, offset = [], 0
        while True:
            params = dict(where="1=1", geometry=f"{cityplan.WEST},{cityplan.SOUTH},{cityplan.EAST},{cityplan.NORTH}",
                          geometryType="esriGeometryEnvelope", inSR=4326, spatialRel="esriSpatialRelIntersects",
                          outSR=4326, geometryPrecision=6, outFields="MAP_CLASS_,LIFEFORM_1,STAND_HT_M", f="geojson",
                          resultOffset=offset, resultRecordCount=1000, orderByFields="OBJECTID")
            page = _get(fetch.VEG_URL, params).json()
            feats += page["features"]
            if not page["features"] or not page.get("exceededTransferLimit", len(page["features"]) >= 1000):
                return {"type": "FeatureCollection", "features": feats}
            offset += len(page["features"])
            time.sleep(1.0)
    return _cached_json("sf_vegetation.json", produce)


def _overpass(query: str) -> dict:
    last = None
    for rnd in range(5):
        for url in fetch.OVERPASS:
            try:
                r = requests.post(url, data={"data": query}, headers={"User-Agent": UA}, timeout=600)
                if r.status_code == 200 and r.text.lstrip().startswith("{") and '"elements"' in r.text:
                    return r.json()
                last = f"{url}: HTTP {r.status_code}"
            except requests.RequestException as ex:
                last = f"{url}: {ex!r}"
            print("overpass retry:", last, flush=True)
            time.sleep(OVERPASS_PAUSE_S)
        time.sleep(30 * (rnd + 1))
    raise RuntimeError(f"overpass failed: {last}")


def fetch_osm_city() -> list[Path]:
    """The city's OpenStreetMap ways, relations and tree nodes in polite chunks (one at a time); returns the files."""
    CACHE.mkdir(exist_ok=True)
    out = []
    for i, (s, w, n, e) in enumerate(cityplan.osm_chunks()):
        path = CACHE / f"osm_city_{i:02d}.json"
        if not path.exists():
            q = fetch.OVERPASS_QUERY.format(s=s, w=w, n=n, e=e)
            tmp = path.with_suffix(".part")
            tmp.write_text(json.dumps(_overpass(q)))
            tmp.rename(path)
            time.sleep(OVERPASS_PAUSE_S)
        out.append(path)
    return out


def merge_osm(datas: list[dict]) -> dict:
    """One Overpass answer from several: an element seen in two chunks is kept once."""
    seen, elements, base = set(), [], ""
    for d in datas:
        base = base or d.get("osm3s", {}).get("timestamp_osm_base", "")
        for el in d["elements"]:
            key = (el["type"], el["id"])
            if key not in seen:
                seen.add(key)
                elements.append(el)
    return {"osm3s": {"timestamp_osm_base": base}, "elements": elements}
