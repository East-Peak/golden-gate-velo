class_name TilePatch
extends RefCounted
## One tile's heights with a border of PAD nodes taken from its neighbors, as a plain HeightField
## in world coordinates. Everything meshed for the tile reads the patch, so normals, grades and
## heights just past the edge come from the neighbor's own nodes, exactly as one unsplit grid would
## give them. Where a neighbor is absent (all water) the tile's own edge node is repeated, which is
## how the unsplit grid clamps at its outer edge.

const PAD := 4  # the coarsest terrain step samples this far past an edge


## tiles: Vector2i -> PackedFloat32Array of (cells + 1) squared nodes, for t and any neighbors.
static func build(grid: TileGrid, t: Vector2i, tiles: Dictionary, pad: int = PAD) -> HeightField:
	var n := grid.cells + 1
	var size := n + 2 * pad
	var own: PackedFloat32Array = tiles[t]
	var h := PackedFloat32Array()
	h.resize(size * size)
	for r in size:
		var gr := r - pad  # row within tile t; may run past it either way
		var dz := -1 if gr < 0 else (1 if gr > grid.cells else 0)
		for c in size:
			var gc := c - pad
			var dx := -1 if gc < 0 else (1 if gc > grid.cells else 0)
			var src: Variant = tiles.get(t + Vector2i(dx, dz)) if (dx != 0 or dz != 0) else own
			if src != null:
				h[r * size + c] = (src as PackedFloat32Array)[(gr - dz * grid.cells) * n + gc - dx * grid.cells]
			else:
				h[r * size + c] = own[clampi(gr, 0, grid.cells) * n + clampi(gc, 0, grid.cells)]
	var o := grid.origin(t)
	return HeightField.from_arrays(size, size, grid.spacing, o.x - pad * grid.spacing, o.y - pad * grid.spacing, h)
