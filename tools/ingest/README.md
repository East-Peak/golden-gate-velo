# Presidio map ingest

Turns USGS 3DEP elevation and OpenStreetMap (Overpass) into `data/presidio/`. Python 3.12, uv.

    cd tools/ingest
    uv run python -m ingest.build     # fetches once (cache/ is gitignored), writes data/presidio/
    uv run python preview.py          # data/presidio/preview.png
    uv run pytest                     # unit tests (no network) + checks on the real outputs

Coordinates: meters on a tangent plane at the box center. x east, z south (north is -z), y up (meters above the DEM datum).
`height.bin` is float32 little-endian, row-major, 3 m spacing, row 0 = north edge, col 0 = west edge; cell (row, col) is at
x = x0 + col*spacing, z = z0 + row*spacing (see `meta.json`). It is already flattened under roads.
Files: `meta.json`, `roads.json`, `buildings.json` (CCW footprints), `areas.json` (in paint order), `route.json` (loop,
cum_dist, 4 loop drops plus a fifth, `marina`, on Marina Boulevard; plus a per-point `streets` list), `trees.json` (every
tree from data: columns x, z, height_m, crown_m, kind index, source index, species index, with the tables), `cover.bin`
(uint8 ground cover per height-grid node, codes in `ingest/cover.py`). Rights record: `data/SOURCES.md`.

The first build downloads about 1.3 GB of lidar (USGS 3DEP Entwine tiles, depth 8) and 18 NAIP tiles; the NAIP server
returns 504s under parallel load, so it is fetched two requests at a time in 1000 px quarters (expect 15 to 30 minutes).
`uv run python accuracy.py` with `scripts/accuracy` makes the NAIP-versus-game side-by-sides in `screenshots/accuracy/`.
