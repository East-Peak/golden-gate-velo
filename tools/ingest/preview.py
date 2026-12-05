"""Quick-look render of data/presidio/ -> data/presidio/preview.png (north up, west left)."""
from __future__ import annotations

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib.colors import LightSource
from matplotlib.patches import Polygon as MplPolygon

DATA = Path(__file__).resolve().parents[2] / "data" / "presidio"
AREA_COLORS = {"wood": "#4f8a4b", "grass": "#a9cf8a", "sand": "#ecd9a0", "water": "#7fb3e0", "parking": "#bdbdbd"}
DROP_COLORS = {"flat": "#1b9e77", "climb": "#d95f02", "descent": "#7570b3", "corners": "#e7298a"}


def main(out: Path = DATA / "preview.png"):
    meta = json.loads((DATA / "meta.json").read_text())
    g = meta["grid"]
    h = np.fromfile(DATA / "height.bin", dtype="<f4").reshape(g["rows"], g["cols"])
    roads = json.loads((DATA / "roads.json").read_text())
    buildings = json.loads((DATA / "buildings.json").read_text())
    areas = json.loads((DATA / "areas.json").read_text())
    route = json.loads((DATA / "route.json").read_text())

    x1 = g["x0"] + (g["cols"] - 1) * g["spacing_m"]
    z1 = g["z0"] + (g["rows"] - 1) * g["spacing_m"]
    extent = [g["x0"], x1, z1, g["z0"]]                      # row 0 (north) drawn at the top
    fig, ax = plt.subplots(figsize=(18, 13.5), dpi=100)
    shade = LightSource(azdeg=315, altdeg=40).hillshade(h, vert_exag=3, dx=g["spacing_m"], dy=g["spacing_m"])
    ax.imshow(shade, extent=extent, cmap="gray", vmin=0, vmax=1, interpolation="bilinear")
    ax.imshow(np.ma.masked_less(h, 0.3), extent=extent, cmap="terrain", vmin=-10, vmax=130, alpha=0.35)
    for a in areas:
        ax.add_patch(MplPolygon(a["polygon"], closed=True, fc=AREA_COLORS[a["kind"]], ec="none",
                                alpha=0.55 if a["kind"] != "water" else 0.6))
    for b in buildings:
        ax.add_patch(MplPolygon(b["footprint"], closed=True, fc="#8a7f78", ec="#4a4440", lw=0.2))
    for r in roads:
        p = np.array(r["points"])
        ax.plot(p[:, 0], p[:, 2], color="#fafafa", lw=max(0.6, r["width_m"] / 5), solid_capstyle="round")
    rp = np.array(route["points"])
    ax.plot(rp[:, 0], rp[:, 2], color="#e41a1c", lw=3.2, solid_capstyle="round", zorder=5)
    for d in route["drops"]:
        c = DROP_COLORS[d["key"]]
        ax.scatter([d["x"]], [d["z"]], s=140, c=c, edgecolors="black", linewidths=1.2, zorder=7)
        ax.annotate(d["key"].upper(), (d["x"], d["z"]), xytext=(10, 10), textcoords="offset points", fontsize=12,
                    fontweight="bold", color="black", zorder=8,
                    bbox=dict(boxstyle="round,pad=0.2", fc=c, ec="black", alpha=0.9))
    ax.set_xlim(g["x0"], x1)
    ax.set_ylim(z1, g["z0"])
    ax.set_aspect("equal")
    ax.set_xlabel("x east (m)")
    ax.set_ylabel("z south (m), north is up")
    ax.set_title(f"Presidio: {route['name']}  {route['length_m'] / 1000:.1f} km, climb {route['climb_m']:.0f} m")
    fig.savefig(out, bbox_inches="tight", dpi=100)
    print(out)


if __name__ == "__main__":
    main()
