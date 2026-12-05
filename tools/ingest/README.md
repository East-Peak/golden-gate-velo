# Presidio map ingest

Turns USGS 3DEP elevation and OpenStreetMap (Overpass) into `data/presidio/`. Python 3.12, uv.

    cd tools/ingest
    uv run python -m ingest.build     # fetches once (cache/ is gitignored), writes data/presidio/
    uv run python preview.py          # data/presidio/preview.png
    uv run pytest                     # unit tests (no network) + checks on the real outputs

Coordinates: meters on a tangent plane at the box center. x east, z south (north is -z), y up (meters above the DEM datum).
`height.bin` is float32 little-endian, row-major, 3 m spacing, row 0 = north edge, col 0 = west edge; cell (row, col) is at
x = x0 + col*spacing, z = z0 + row*spacing (see `meta.json`). It is already flattened under roads.
Files: `meta.json`, `roads.json`, `buildings.json` (CCW footprints), `areas.json`, `route.json` (loop, cum_dist, 4 drops;
plus a per-point `streets` list). Rights record: `data/SOURCES.md`.
