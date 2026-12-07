class_name LandmarkPlain
extends RefCounted
## The plain way for a landmark the built place no longer holds (Sutro Tower): its footprints extruded like any
## building, from the landmark's base height. Coordinates are the data's own, so the node stays at the origin and the
## building shader lifts the base with the exaggeration, as it does for every building.


## One mesh of every outline in data ({outlines: [{id, height_m, footprint}]}), or null if there are none.
static func build(data: Dictionary, base_y: float) -> MeshInstance3D:
	var geo := BuildingGeometry.new()
	for o: Dictionary in data.outlines:
		var fp: Array = o.footprint
		var b := {"id": str(o.id), "kind": "yes"}
		var center := BuildingBatch.centroid(fp)
		geo.add(fp, float(o.height_m), base_y, Tuning.LANDMARK_PLAIN_SKIRT_M, BuildingBatch.wall_color(b, center), BuildingBatch.roof_color(b, center), "flat")
	var mesh := ArrayMesh.new()
	geo.walls.add_to(mesh)
	var wall_surfaces := mesh.get_surface_count()
	geo.roofs.add_to(mesh)
	if mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = "plain_outlines"
	mi.mesh = mesh
	if wall_surfaces > 0:
		mi.set_surface_override_material(0, Look.wall_material())
	if mesh.get_surface_count() > wall_surfaces:
		mi.set_surface_override_material(wall_surfaces, Look.vertex_color_material(Look.EXAG_VERTEX, true, true))
	return mi
