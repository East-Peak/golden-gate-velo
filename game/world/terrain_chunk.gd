class_name TerrainChunk
extends RefCounted
## Builds the mesh for a block of the height grid with packed arrays. At step 1 each cell is cut
## into the exact two triangles HeightField.CELL_TRIANGLES describes, so the picture and the
## bike agree; larger steps skip nodes for distant, coarser chunks (their seams are the caller's
## concern). Colors come from the area kind under each vertex.

const COLORS := {
	Surface.Kind.PAVED: Color(0.42, 0.42, 0.44),
	Surface.Kind.GRASS: Color(0.40, 0.55, 0.30),
	Surface.Kind.SAND: Color(0.80, 0.72, 0.52),
	Surface.Kind.WOOD: Color(0.22, 0.38, 0.22),
	Surface.Kind.WATER: Color(0.22, 0.38, 0.45),
}


## Nodes col0..col0+cells_x and row0..row0+cells_z (in grid nodes), sampled every `step` nodes.
static func build_mesh(hf: HeightField, route: Route, col0: int, row0: int, cells_x: int, cells_z: int, step: int = 1) -> ArrayMesh:
	var nx := cells_x / step + 1
	var nz := cells_z / step + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(nx * nz)
	normals.resize(nx * nz)
	colors.resize(nx * nz)
	for j in nz:
		for i in nx:
			var col := col0 + i * step
			var row := row0 + j * step
			var p := hf.node_position(col, row)
			var h := hf.node_height(col, row)
			var k := j * nx + i
			verts[k] = Vector3(p.x, h, p.y)
			var dhdx := (hf.node_height(col + step, row) - hf.node_height(col - step, row)) / (2.0 * step * hf.spacing)
			var dhdz := (hf.node_height(col, row + step) - hf.node_height(col, row - step)) / (2.0 * step * hf.spacing)
			normals[k] = Vector3(-dhdx, 1.0, -dhdz).normalized()
			colors[k] = COLORS[route.area_kind_at(p.x, p.y)]
	var indices := PackedInt32Array()
	indices.resize((nx - 1) * (nz - 1) * 6)
	var w := 0
	for j in nz - 1:
		for i in nx - 1:
			var a := j * nx + i  # node (0,0) of the cell
			var b := a + 1  # (1,0)
			var c := a + nx + 1  # (1,1)
			var d := a + nx  # (0,1)
			indices[w] = a
			indices[w + 1] = b
			indices[w + 2] = c
			indices[w + 3] = a
			indices[w + 4] = c
			indices[w + 5] = d
			w += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
