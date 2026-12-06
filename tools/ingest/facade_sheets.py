"""Facade test sheets: each reference photo beside the game's shot from the same spot and heading, the
before/after pairs, and numbers.md. Photos are fetched from Wikimedia Commons (no login, no key) into
<out>/photos/ and never committed; their title, author, license and URL go in <out>/photos.json for
data/SOURCES.md.

    uv run python facade_sheets.py <out_dir> [block ...]
"""
from __future__ import annotations

import json
import re
import sys
import urllib.parse
from pathlib import Path

import requests
from PIL import Image, ImageDraw

DATA = Path(__file__).resolve().parents[2] / "data" / "facades"
COMMONS = "https://commons.wikimedia.org/w/api.php"
UA = {"User-Agent": "map-ingest-script/0.1"}
PHOTO_PX = 1600
SHEET_H = 760
LABEL_H = 26


def side_by_side(images: list[Image.Image], labels: list[str], height: int = SHEET_H) -> Image.Image:
    """The images scaled to one height, left to right, each with a label strip above it."""
    scaled = [im.convert("RGB").resize((round(im.width * height / im.height), height), Image.LANCZOS) for im in images]
    sheet = Image.new("RGB", (sum(s.width for s in scaled), height + LABEL_H), (18, 18, 22))
    draw = ImageDraw.Draw(sheet)
    x = 0
    for im, label in zip(scaled, labels):
        sheet.paste(im, (x, LABEL_H))
        draw.text((x + 6, 6), label, fill=(240, 240, 240))
        x += im.width
    return sheet


def _plain(html: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", "", html or "")).strip()


def fetch_photo(title: str, folder: Path) -> dict:
    """Downloads a Commons file's thumbnail once; returns {title, author, license, url, path}."""
    folder.mkdir(parents=True, exist_ok=True)
    meta_path = folder / (re.sub(r"[^A-Za-z0-9]+", "_", title) + ".json")
    if meta_path.exists():
        return json.loads(meta_path.read_text())
    params = {"action": "query", "titles": title, "prop": "imageinfo", "iiprop": "url|extmetadata",
              "iiurlwidth": PHOTO_PX, "format": "json"}
    page = next(iter(requests.get(COMMONS, params=params, headers=UA, timeout=60).json()["query"]["pages"].values()))
    ii = page["imageinfo"][0]
    m = ii["extmetadata"]
    path = meta_path.with_suffix(".jpg")
    path.write_bytes(requests.get(ii["thumburl"], headers=UA, timeout=120).content)
    info = {"title": title, "author": _plain(m.get("Artist", {}).get("value")),
            "license": _plain(m.get("LicenseShortName", {}).get("value")),
            "url": "https://commons.wikimedia.org/wiki/" + urllib.parse.quote(title.replace(" ", "_")),
            "path": str(path)}
    meta_path.write_text(json.dumps(info, indent=1))
    return info


def numbers_md(out: Path, blocks: list[str]) -> str:
    lines = ["# Facade test numbers", "",
             "Per block: the block's own buildings (both sides of the street segment), how many had year built and a",
             "usable story count from the assessor's roll versus inferred, triangles per building near (full relief)",
             "and far (painted windows only), draw calls in the frame, and how long dressing the whole place took.", ""]
    for b in blocks:
        p = out / f"{b}_numbers.json"
        if not p.exists():
            continue
        n = json.loads(p.read_text())
        f = max(n["focus"], 1)
        lines += [f"## {n['block']}", "",
                  f"- buildings on the block: {n['focus']} (whole place dressed: {n['buildings']})",
                  f"- year built from data: {n['focus_year_data']}, inferred: {n['focus'] - n['focus_year_data']}",
                  f"- stories from data: {n['focus_stories_data']}, inferred from height: {n['focus'] - n['focus_stories_data']}",
                  f"- triangles per block building: near {n['focus_near_tris'] / f:.0f}, far {n['focus_far_tris'] / f:.0f}",
                  f"- triangles, whole place: near {n['near_tris']}, far {n['far_tris']} ({n['meshes']} meshes)",
                  "- draw calls in frame (dressed / plain): " + ", ".join(
                      f"{k} {v['after']}/{v['before']}" for k, v in n["draw_calls"].items()),
                  f"- dressing time, whole place: {n['build_ms']} ms", "",
                  "| building | height m | year | roll stories | era | floors | from roll | ground | windows | bay | cornice | material |",
                  "|---|---|---|---|---|---|---|---|---|---|---|---|"]
        for d in n["focus_detail"]:
            lines.append(f"| {d['id']} | {d['height_m']} | {d['year']} | {d['stories']} | {d['era']} | {d['floors']} | "
                         f"{'yes' if d['stories_from_data'] else 'no'} | {d['ground']} | {d['windows']} | {d['bay']} | "
                         f"{d['cornice']} | {d['material']} |")
        lines.append("")
    return "\n".join(lines)


def main(out: Path, blocks: list[str]) -> None:
    photos = []
    for b in blocks:
        meta = json.loads((DATA / b / "meta.json").read_text())
        for v in meta["facades"]["views"]:
            info = fetch_photo(v["photo"], out / "photos")
            photos.append(info)
            game = out / f"{b}_{v['name']}_after.png"
            if game.exists():
                credit = f"{info['title'][5:]} - {info['author']} - {info['license']}"
                side_by_side([Image.open(info["path"]), Image.open(game)], [credit[:110], "game, same spot and heading"]
                             ).save(out / f"sheet_{b}_{v['name']}.png")
        for shot in ["oblique", "curb_a", "curb_b"]:
            before, after = out / f"{b}_{shot}_before.png", out / f"{b}_{shot}_after.png"
            if before.exists() and after.exists():
                side_by_side([Image.open(before), Image.open(after)], ["before: plain boxes", "after: rule-dressed"],
                             SHEET_H).save(out / f"sheet_{b}_{shot}.png")
    (out / "photos.json").write_text(json.dumps(photos, indent=1))
    (out / "numbers.md").write_text(numbers_md(out, blocks))
    print("sheets in", out)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:] or ["marina", "richmond", "downtown"])
