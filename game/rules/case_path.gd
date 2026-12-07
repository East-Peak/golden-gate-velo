class_name CasePath
extends RefCounted
## The way a hard-case ride follows (cases.json): its roads in the order given, changing road only
## at a node the two share, from the vertex of the first road nearest the start to the vertex of the
## last road nearest the end. Pass the roads reversed and the ends swapped to ride it the other way.


## {points: PackedVector3Array of [x, riding y, z], meters: how far the way runs on each road (a road
## touched only at a node it shares is ridden for none), problem: "" or what stops the way being
## built}. roads maps id to road.
static func build(roads: Dictionary, ids: Array, start: Vector2, end: Vector2) -> Dictionary:
	var out := PackedVector3Array()
	var meters: Array = []
	for id in ids:
		if not roads.has(str(id)):
			return {"points": out, "meters": meters, "problem": "road %s is not loaded" % id}
	var at := _nearest_vertex(roads[str(ids[0])], start)
	for k in ids.size():
		var road: Dictionary = roads[str(ids[k])]
		var leave := _nearest_vertex(road, end)
		var next_at := -1
		if k < ids.size() - 1:
			var shared := _shared(road, roads[str(ids[k + 1])], at)
			if shared.is_empty():
				return {"points": out, "meters": meters, "problem": "roads %s and %s share no node" % [ids[k], ids[k + 1]]}
			leave = shared[0]
			next_at = shared[1]
		var step := 1 if leave >= at else -1
		var run := 0.0
		for i in range(at, leave + step, step):
			if i != at:
				run += Vector2(road.points[i][0], road.points[i][2]).distance_to(Vector2(road.points[i - step][0], road.points[i - step][2]))
			var p: Array = road.points[i]
			var v := Vector3(p[0], p[1], p[2])
			if out.is_empty() or not out[-1].is_equal_approx(v):
				out.append(v)
		meters.append(run)
		at = next_at
	return {"points": out, "meters": meters, "problem": ""}


## [index on a, index on b] of the node a and b share that is nearest along a to index `from`; [] if none.
static func _shared(a: Dictionary, b: Dictionary, from: int) -> Array:
	var on_b := {}
	for j in b.get("joins", []):
		on_b[int(j[1])] = int(j[0])
	var best: Array = []
	for j in a.get("joins", []):
		if on_b.has(int(j[1])) and (best.is_empty() or absi(int(j[0]) - from) < absi(best[0] - from)):
			best = [int(j[0]), on_b[int(j[1])]]
	return best


static func _nearest_vertex(road: Dictionary, p: Vector2) -> int:
	var best := 0
	var best_d := INF
	for i in road.points.size():
		var d := p.distance_to(Vector2(road.points[i][0], road.points[i][2]))
		if d < best_d:
			best_d = d
			best = i
	return best
