"""Plain-way geometry for landmarks the built place no longer holds.

    uv run python -m ingest.landmarks sutro [--out ../../data/landmarks/plain/sutro_tower.json]

Sutro Tower's three DataSF footprints (footprints.NOT_BUILDINGS: the lattice mast the footprint map draws as solid
prisms, which the city build drops) with their lidar heights, in the data's local plane, for the game's plain way.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from . import cityplan, fetchcity, footprints
from .fetch import _get

OUT = Path(__file__).resolve().parents[3] / "data" / "landmarks" / "plain" / "sutro_tower.json"
DECIMALS = 2


def sutro_outlines(rows: list, proj) -> dict:
    wanted = [r for r in rows if str(r["sf16_bldgid"]) in footprints.NOT_BUILDINGS]
    outlines = footprints.parse_footprints(wanted, proj)
    if not outlines:
        raise ValueError("none of Sutro Tower's footprints are in the rows")
    return {"id": "sutro_tower", "source": "DataSF building footprints ynuv-fyni (PDDL 1.0): the footprints.NOT_BUILDINGS ids",
            "outlines": [{"id": b["id"], "height_m": round(b["height_m"], DECIMALS),
                          "footprint": [[round(x, DECIMALS), round(z, DECIMALS)] for x, z in b["footprint"]]} for b in outlines]}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=["sutro"])
    ap.add_argument("--out", default=str(OUT))
    out = Path(ap.parse_args().out)
    ids = ",".join(f"'{i}'" for i in footprints.NOT_BUILDINGS)
    rows = _get(fetchcity.FOOTPRINTS_URL, {"$where": f"sf16_bldgid in ({ids})", "$select": "sf16_bldgid,mblr,hgt_median_m,shape"}).json()
    doc = sutro_outlines(rows, cityplan.proj())
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, separators=(",", ":")) + "\n")
    print(out, [(o["id"], o["height_m"], len(o["footprint"])) for o in doc["outlines"]])


if __name__ == "__main__":
    main()
