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

## Tiled places (format 1)

A tiled place is a folder whose `meta.json` has `"format": 1` and a `tiles` key: `data/sf/` (the city, not in git),
`data/sfcases/` (the hard-case tiles, in git) and `data/tiletest/` (the Presidio re-cut, the fixture; rebuild with
`uv run python -m ingest.tiletest`). `data/tiletest` and this section are the frozen reference. Code: `ingest/tiles.py`
(writer), `ingest/roadnet.py` (roads, structures), checks in `tests/placecheck.py`.

Coordinates are as for the Presidio (meters on the tangent plane at `origin_lat`/`origin_lon`, x east, z south, y up),
one origin for the city: 37.7995, -122.466. `meta.json`: `format`, `origin_lat`, `origin_lon`, `sources`, `notes`,
`height_min`, `height_max`, `tiles` = `{size_m: 768, cells: 256, spacing_m: 3, x0, z0, cols, rows, present: [[tx, tz]...]}`,
`cover` = `{cells: 512, spacing_m: 1.5}`, `far`. Tile `(tx, tz)` covers x from `x0 + tx*768`, z from `z0 + tz*768`.
A tile is present if it holds land (any node above 0.3 m) or any road or structure; absent tiles are open water.
The city grid is x0 -4923, z0 -2157 (so tile (4, 1) starts at the Presidio grid's corner).

Per present tile, `tiles/<tx>_<tz>/`:

- `height.bin`: float32 little-endian, 257 x 257 nodes at 3 m, row 0 north, col 0 west. The last row and column are the
  neighbor's first row and column: byte-identical (cut from one city mosaic). Flattened under ground-level roads
  (and freeways at ground level), never under bridges; bay floor clamped to -5. There is no halo: read the neighbor's
  file for normals and grades across an edge.
- `cover.bin`: uint8, 513 x 513 at 1.5 m, same corner and edge rule. 0 plain, 1 lawn, 2 grass, 3 scrub, 4 forest
  floor, 5 sand, 6 paved, 7 wetland, 8 bare, 9 water.
- `roads.json`: list of `{id, name, kind, level, layer, rideable, width_m, surface, points, joins}`. A road is in every
  present tile its width touches, and stored whole: the same `id`, `points` and `joins` in each (load one copy). `id` is
  the OSM way id, with `.k` appended for the k-th run when a way was cut at the edge of the data. `points` are `[x, y, z]`,
  at most 5 m apart in 3D, y the riding surface. `level` is `ground`, `bridge` or `tunnel`; `layer` is OSM's integer
  (0 default); `rideable` is false for motorways and trunk roads and their links. `joins` is `[[point_index, osm_node_id]]`
  for every OSM node shared with another road; two roads that share a node id meet at the same x, y, z (no step).
  Ground roads sit on the terrain (`height.bin`) within 0.3 m. Bridge and tunnel y comes from solving each connected
  structure (anchors where it joins ground roads, smooth by distance between); the unresolved ones (no anchor, one
  anchor, grade over 12 percent) and every crossing with under 4 m of clearance are written to `structure_report.json`
  beside `meta.json` (in the fixture; the city build writes `report/structures.json`).
  A tunnel floor dives (grade at most 8 percent) to leave 5 m clear plus a 0.4 m roof under the ground above, and meets
  the ground roads at its portals exactly (a ground road eases into a portal over 20 m). Where the cover still falls
  short, the tunnel road carries an optional `clear_m` (cover minus roof minus 0.1 m, never under 3.5 m); the game
  uses 5.0 when it is absent. A tunnel that cannot reach 3.5 m is in the report. A building over a bore stands on the
  true ground above it (base at least floor + clear + roof); one with no cover is a portal structure and is dropped
  (listed under `buildings_dropped` in the report).
- `buildings.json`: `{columns, kinds, uses, buildings}`. `columns` is `[id, kind, use, base_y, height_m, year_built,
  stories, footprint]`; a row is `["7", kind_index, use_index, 3.46, 20.0, 1925, 5, [x, z, x, z, ...]]`. `kind` indexes
  `kinds` (the OSM building tag); `use` indexes `uses` and is -1 when unknown; `year_built` and `stories` are 0 when
  unknown. `footprint` is a flat open ring in absolute city meters (1 decimal), counterclockwise seen from above (north up).
  `base_y` is the lowest ground under the footprint, `height_m` the building's height above it. A building is stored in
  the one tile that holds its representative point and may overhang the neighbor.
- `trees.json`: `{columns, kinds, sources, species, trees}` with `columns` `[x, z, height_m, crown_m, kind, source,
  species]`; `kind` and `source` index the tables, `species` indexes this tile's own `species` list (-1 none). Each tree
  is in the tile that holds it.

`far/`, loaded once: `height.bin` is float32, the near grid at every 16th node (48 m), over the whole scheme
(`(rows*16+1) x (cols*16+1)`, row 0 north), -5 where there is no tile; `massing.bin` is uint8, two planes of
`rows*16 x cols*16` cells of 48 m: plane 0 the tallest building in the cell in meters (capped at 255), plane 1 the share
of the cell the footprints cover (0 to 255). Near terrain replaces far wherever a near tile is loaded.

## The whole-city build

`ingest/city.py` makes `data/sf/` (not in git) in four resumable stages, every download cached under `cache/`:

    uv run python -m ingest.city world      # DEM, OSM chunks, footprints, assessor: roads, heights, buildings, areas
    uv run python -m ingest.city naip       # NAIP 4-band tiles for tiles with land, two requests at a time
    uv run python -m ingest.city tiles --procs 6   # per tile: trees and cover on the tile plus a 60 m margin
    uv run python -m ingest.city assemble   # writes data/sf/ (tiles, far/, meta.json, report/)

Buildings: DataSF Building Footprints (lidar-derived `hgt_median_m`) are the footprints and heights; the Assessor's newest
roll gives `year_built` (median of the parcels inside), `stories` (largest) and `use` (commonest); OSM tags name the `kind`;
OSM buildings the footprints do not cover are added (`osm_` ids) with their tagged height or the 2023 lidar's median
surface. Roads: all car streets and cycleways, bridges, tunnels, motorways and trunk roads; bridge and tunnel heights are
solved per connected structure (`roadnet.py`), bridges anchored also by the lidar deck where the lidar sees one; unresolved
structures and crossings under 4 m are in `report/structures.json`. Terrain is the 3DEP DEM flattened under ground-level
roads only. Trees and cover use the Presidio methods unchanged. `placeview.py` draws the city and close-ups;
`numbers.py` measures a place; `cases.py` routes the hard-case rides.

Not buildings: `footprints.NOT_BUILDINGS` names footprints that are structures the footprint map draws as one solid
prism, and the `world` stage drops them (counted as `not_buildings_dropped`). It holds the three parts of Sutro Tower
(`201006.0009087`, `201006.0062170`, `201006.0168289`), a lattice mast 183 to 210 m tall on Twin Peaks that drew as a
solid slab. Keep the list short and name what each id is. To apply a change to a built place without rebuilding it,
`uv run python -m ingest.city exclude --out data/sf` rewrites the tiles that held one and recomputes `far/massing.bin`.

Garage ramps: a service way on a bridge or in a tunnel with an end within 3 m of a building footprint is a ramp into
that building, not a bridge structure, and is not exported (`ramps.garage_ramps`; the `world` stage counts them as
`garage_ramps_dropped`). In San Francisco that is four ramps, among them the Sutter-Stockton garage's exit ramp beside the
Stockton tunnel's south mouth (OSM way 28843606, "Garage Exit Ramp"). The same `exclude` stage drops them from a built
place's roads without a rebuild.

Golden Gate Bridge deck: not read from the lidar (OSM nodes on the suspended spans are 100 to 200 m apart, too far for a
reading to be backed up, and at the south tower the densest slab of returns is the pier). `published_decks.py` lays every
`bridge` way named "Golden Gate Bridge ..." on one vertical parabola through published heights (Strauss 1937: roadway 266.70 ft
above MLLW at mid-span; GGBHTD: roadway 246 ft at each tower; MLLW to NAVD88 +0.018 m; sources in `data/SOURCES.md`), at every
exported point, and a ground road that ends at the deck rises to it over 20 m with the terrain cut to match (the same ramp as a
tunnel portal; this removed the 1.7 m pit at the abutment). The data stops at the south tower for the sidewalks (OSM's next node
is past the city polygon). `uv run python -m ingest.city exclude --out data/sf` applies the same rule to a built place
(`tiles.redeck_from_place`), without touching `far/`.

## The hard-case rides (`data/sfcases/`)

`uv run python -m ingest.sfcases build data/sf data/sfcases` routes each ride over the rideable roads (`ingest/cases.py`),
copies the tiles it crosses plus the whole-city `far/` layer, and reads checkpoints from the 2023 lidar. `cases.json`:
`{format, origin_lat, origin_lon, cases: [{name, description, start {x,z}, end {x,z}, road_ids (in riding order),
length_m, tiles, nearest_tile_corner {distance_m, x, z}, checkpoints}]}`. A checkpoint is `{x, z, y, tol_m, source,
road}`: the riding surface at that spot is within `tol_m` of `y` (plus 0.04 m per meter the spot is from a road
vertex). Inside a tunnel the lidar sees only the ground above, so a checkpoint there has `y_max` instead: the riding
surface must be at or below it. Ground checkpoints are lidar ground returns; the terrain itself is the 3DEP DEM, which
comes from the same family of lidar, so they check the flattening and the joins, not the DEM. Rides: `golden_gate_approach`
(Presidio cycleway onto the deck and along it to the south tower, deck checkpoints from the published elevations), `stockton_tunnel`, `bush_over_stockton` (the road over the same bore),
`division_under_central_freeway`, `filbert_steep`, `climb_green_street`, `corner_corbett` (passes within a meter of a
four-tile corner and crosses all four tiles) and `market_diagonal` (seam crossings at speed).
