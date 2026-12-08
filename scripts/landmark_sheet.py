"""Joins the per-way captures of scripts/shots --landmarks into <dir>/capture.json and lays out one sheet per landmark:
photo, plain, modeled, generated in a row, the far view above the near view, each with its triangle count.

    python3 scripts/landmark_sheet.py <dir>

Exits non-zero (after writing what it can) on a missing frame, a fallback that landmarks.json does not mark
unanswered, a capture that is missing, captures of different commits, a GLB that differs from the one captured, a
frame older than its capture run, or a SCRIPT ERROR in a run log. An unanswered way is a labeled empty tile.
"""
import glob
import hashlib
import json
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.expanduser("~/assets-src/landmarks/manifest.json")
WAYS = ["plain", "modeled", "generated"]
VIEWS = ["far", "near"]
TILE_W, TILE_H, LABEL_H = 640, 400, 62
BG, EMPTY, BAD = (20, 20, 24), (44, 44, 52), (120, 20, 20)


def load(path, default=None):
    return json.load(open(path)) if os.path.exists(path) else default


def check_frames(way, cap, root, errors):
    """A capture is trusted only if its GLBs are the files on disk now and its frames were written by its own run."""
    for f in cap["frames"]:
        if f.get("glb"):
            path = os.path.join(root, f["glb"].removeprefix("res://"))
            if not os.path.exists(path):
                errors.append(f"{way}: the recorded GLB {f['glb']} is missing")
            elif hashlib.sha256(open(path, "rb").read()).hexdigest() != f["glb_sha256"]:
                errors.append(f"{way}: {f['glb']} changed since the capture (sha256 differs); capture again")
        if f.get("file") and os.path.exists(f["file"]) and os.path.getmtime(f["file"]) < cap["started"] - 1:
            errors.append(f"{way}: frame {os.path.basename(f['file'])} is older than its capture run; capture again")


def merge(out_dir, errors, root=ROOT):
    """capture.json: every way's capture joined. A way with no capture file, captures of different commits, a GLB
    that is not the one captured and a frame left from an earlier run are errors."""
    frames, commits = [], {}
    for way in WAYS:
        cap = load(os.path.join(out_dir, f"capture_{way}.json"))
        if cap is None:
            errors.append(f"no capture for the {way} way (the game run did not finish)")
            continue
        commits[way] = cap["commit"]
        check_frames(way, cap, root, errors)
        frames += cap["frames"]
    if len(set(commits.values())) > 1:
        errors.append(f"the captures are from different commits: {commits}")
    doc = {"commit": next(iter(commits.values()), ""), "frames": frames}
    json.dump(doc, open(os.path.join(out_dir, "capture.json"), "w"), indent=1)
    for log in glob.glob(os.path.join(out_dir, "run_*.log")):
        if "SCRIPT ERROR" in open(log, errors="replace").read():
            errors.append(f"SCRIPT ERROR in {os.path.basename(log)}")
    return doc


def photo_for(manifest, name):
    return next((m for m in manifest if os.path.basename(m["file"]) == name), None)


def fit(im, w, h):
    im = im.convert("RGB")
    s = min(w / im.width, h / im.height)
    return im.resize((max(1, int(im.width * s)), max(1, int(im.height * s))), Image.LANCZOS)


def tile(label, image=None, fill=BG):
    t = Image.new("RGB", (TILE_W, TILE_H + LABEL_H), fill)
    if image is not None:
        im = fit(image, TILE_W, TILE_H)
        t.paste(im, ((TILE_W - im.width) // 2, (TILE_H - im.height) // 2))
    draw = ImageDraw.Draw(t)
    for i in range(0, len(label), 95):  # long labels wrap
        draw.text((8, TILE_H + 6 + 12 * (i // 95)), label[i:i + 95], fill=(255, 255, 255))
    return t


def way_label(lm, way, frame):
    """The line under a way's tile: its triangle count, then what made it when landmarks.json says (the generated way)."""
    label = triangles_label(way, frame)
    made_by = lm.get("made_by", {}).get(way)
    return f"{label} | made by: {made_by}" if made_by else label


def triangles_label(way, frame):
    n = frame["triangles"]
    if n < 0:
        label = f"{way}: the map's own geometry"
    else:
        label = f"{way}: {n:,} triangles"
    if frame.get("glb_bytes"):
        label += f", {frame['glb_bytes'] / 1e6:.2f} MB"
    if frame.get("beyond_building_draw"):
        label += f"; {len(frame['beyond_building_draw'])} parts beyond the building draw distance, not drawn (named in capture.json)"
    return label


def landmark_tiles(lm, views, frames, manifest, errors):
    """The 2 x 4 grid of tiles (far row, near row) for one landmark."""
    rows = []
    for view in VIEWS:
        photo = photo_for(manifest, views[lm["id"]][view]["photo"])
        if photo is None:
            errors.append(f"{lm['id']} {view}: photo {views[lm['id']][view]['photo']} is not in the manifest")
            row = [tile(f"{view}: no reference photo", fill=BAD)]
        else:
            row = [tile(f"{view} photo: {photo['title'][5:60]} ({photo['license']})", Image.open(photo["file"]))]
        for way in WAYS:
            f = next((x for x in frames if x["id"] == lm["id"] and x["view"] == view and x["asked"] == way), None)
            why = lm["ways"].get(way)
            if f is None or (not f.get("file") or not os.path.exists(f["file"])):
                errors.append(f"{lm['id']} {view} {way}: missing frame" + (f" ({f['error']})" if f and f.get("error") else ""))
                row.append(tile(f"{way}: MISSING", fill=BAD))
            elif f["fallback"] and isinstance(why, dict):
                row.append(tile(f"{way}: unanswered - {why['unanswered']}", fill=EMPTY))
            elif f["fallback"]:
                errors.append(f"{lm['id']} {view} {way}: unexpected fallback to {f['shown']}")
                row.append(tile(f"{way}: UNEXPECTED FALLBACK", Image.open(f["file"]), fill=BAD))
            else:
                row.append(tile(way_label(lm, way, f), Image.open(f["file"])))
        rows.append(row)
    return rows


def main(out_dir):
    errors = []
    doc = merge(out_dir, errors)
    manifest = load(MANIFEST, [])
    if not manifest:
        errors.append(f"no reference manifest at {MANIFEST}")
    views = load(os.path.join(ROOT, "data/landmarks/views.json"))["landmarks"]
    for lm in load(os.path.join(ROOT, "data/landmarks/landmarks.json"))["landmarks"]:
        rows = landmark_tiles(lm, views, doc["frames"], manifest, errors)
        sheet = Image.new("RGB", (TILE_W * 4, (TILE_H + LABEL_H) * 2), BG)
        for r, row in enumerate(rows):
            for c, t in enumerate(row):
                sheet.paste(t, (c * TILE_W, r * (TILE_H + LABEL_H)))
        os.makedirs(os.path.join(out_dir, lm["id"]), exist_ok=True)
        path = os.path.join(out_dir, lm["id"], "sheet.png")
        sheet.save(path)
        print("sheet:", path)
    for e in errors:
        print("LANDMARK SHEET ERROR:", e)
    print("LANDMARK SHEETS", "FAILED" if errors else "OK", f"(commit {doc['commit']})")
    return 1 if errors else 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(main(os.path.abspath(sys.argv[1])))
