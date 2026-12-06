"""The figures of a tiled place for the evidence file: counts, kilometers of road by level, bytes by layer."""
from __future__ import annotations

import collections
import json
import sys
from pathlib import Path

import numpy as np

from . import placeview

LAYER_FILES = {"height": "height.bin", "cover": "cover.bin", "roads": "roads.json",
               "buildings": "buildings.json", "trees": "trees.json"}


def measure(root: Path) -> dict:
    r = placeview.Reader(root)
    out = {"tiles": len(r.present), "buildings": 0, "with_year_built": 0, "with_stories": 0, "with_use": 0,
           "height_zero_buildings": 0, "trees": 0}
    sources = collections.Counter()
    seen = {}
    size = collections.Counter()
    for t in r.present:
        d = r.tile_dir(*t)
        for layer, name in LAYER_FILES.items():
            size[layer] += (d / name).stat().st_size
        b = r.json(*t, "buildings.json")
        for row in b["buildings"]:
            out["buildings"] += 1
            out["with_year_built"] += row[5] > 0
            out["with_stories"] += row[6] > 0
            out["with_use"] += row[2] >= 0
            out["height_zero_buildings"] += row[4] <= 0
        tr = r.json(*t, "trees.json")
        out["trees"] += len(tr["trees"])
        for row in tr["trees"]:
            sources[tr["sources"][row[5]]] += 1
        for road in r.json(*t, "roads.json"):
            seen[road["id"]] = road
    km = collections.Counter()
    for road in seen.values():
        p = np.array(road["points"])
        km[road["level"] + ("" if road["rideable"] else "_not_rideable")] += float(np.linalg.norm(np.diff(p, axis=0), axis=1).sum()) / 1000
    for f in (root / "far").iterdir():
        size["far"] += f.stat().st_size
    out.update(roads=len(seen), road_km={k: round(v, 1) for k, v in sorted(km.items())},
               trees_by_source=dict(sources), bytes=dict(size), bytes_total=int(sum(size.values())))
    out["road_km"].setdefault("ground", 0.0)
    out["road_km"].update({lv: round(sum(v for k, v in km.items() if k.split("_")[0] == lv), 1) for lv in ("ground", "bridge", "tunnel")})
    return out


def markdown(n: dict, timings: dict, where: str) -> str:
    lines = ["# San Francisco ingest: the numbers", "", "| Figure | Value |", "|---|---|",
             f"| Tiles | {n['tiles']} |", f"| Buildings | {n['buildings']} |",
             f"| Buildings with year built | {n['with_year_built']} |", f"| Buildings with stories | {n['with_stories']} |",
             f"| Buildings with a use | {n['with_use']} |", f"| Buildings with height zero | {n['height_zero_buildings']} |",
             f"| Trees | {n['trees']} |", f"| Roads | {n['roads']} |"]
    lines += ["", "Trees by source", ""] + [f"- {k}: {v}" for k, v in sorted(n["trees_by_source"].items())]
    lines += ["", "Road kilometers by level (not-rideable freeways are inside their level too)", ""]
    lines += [f"- {k}: {v}" for k, v in n["road_km"].items()]
    lines += ["", "Bytes on disk by layer", ""] + [f"- {k}: {v:,}" for k, v in n["bytes"].items()]
    lines += [f"- total: {n['bytes_total']:,}", "", "Ingest wall time by stage (seconds)", ""]
    lines += [f"- {k}: {v}" for k, v in timings.items()]
    lines += ["", "Where it ran and what it cost", "", where, ""]
    return "\n".join(lines)


if __name__ == "__main__":
    root = Path(sys.argv[1])
    print(json.dumps(measure(root), indent=1))
