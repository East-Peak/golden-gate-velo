extends RefCounted
## Small synthetic tiled places for tests: one bumpy height mosaic, cut into tiles that share their
## edge rows and columns exactly (as the ingest cuts them), so a split grid can be checked against
## the unsplit one.

const CELLS := 4
const SPACING := 3.0
const X0 := -12.0
const Z0 := 6.0


static func meta(cols: int, rows: int, present: Array = []) -> Dictionary:
	var p := present
	if p.is_empty():
		for tz in rows:
			for tx in cols:
				p.append([tx, tz])
	return {"size_m": CELLS * SPACING, "cells": CELLS, "spacing_m": SPACING, "x0": X0, "z0": Z0, "cols": cols, "rows": rows, "present": p}


## The unsplit mosaic: (cols * CELLS + 1) by (rows * CELLS + 1) nodes of uneven ground.
static func mosaic(cols: int, rows: int) -> HeightField:
	var nc := cols * CELLS + 1
	var nr := rows * CELLS + 1
	var h := PackedFloat32Array()
	for r in nr:
		for c in nc:
			h.append(sin(c * 0.9) * 3.0 + cos(r * 1.3) * 2.0 + float((c * 7 + r * 3) % 5) * 0.4)
	return HeightField.from_arrays(nc, nr, SPACING, X0, Z0, h)


## Tile (tx, tz)'s nodes cut from the mosaic: (CELLS + 1) squared, row 0 north.
static func cut(m: HeightField, tx: int, tz: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for r in CELLS + 1:
		for c in CELLS + 1:
			out.append(m.node_height(tx * CELLS + c, tz * CELLS + r))
	return out
