class_name LandmarkDeck
extends RefCounted
## Samples a placed bridge model's `roadway` mesh against road points: the top surface of the mesh under each
## point against the point's true height times the exaggeration (the height the road is drawn at).


## {sampled (points with deck under them), max_error (m)}. The node must be in the tree, at its placement.
static func compare(model: Node3D, points: Array, e: float) -> Dictionary:
	var mi: MeshInstance3D = model.find_child("roadway", true, false)
	if mi == null:
		return {"sampled": 0, "max_error": INF}
	var faces := mi.mesh.get_faces()
	var world := PackedVector3Array()
	for v in faces:
		world.append(mi.global_transform * v)
	var out := {"sampled": 0, "max_error": 0.0}
	for p: Vector3 in points:
		var top := -INF
		for i in range(0, world.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3(p.x, 1.0e4, p.z), Vector3.DOWN, world[i], world[i + 1], world[i + 2])
			if hit != null:
				top = maxf(top, (hit as Vector3).y)
		if top > -INF:
			out.sampled += 1
			out.max_error = maxf(out.max_error, absf(top - p.y * e))
	return out
