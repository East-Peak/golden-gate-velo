class_name RoadPath
extends RefCounted
## The shortest rideable way along the roads between two points (for scripted rides): the road
## network is the graph of shared nodes (joins), each road joining its consecutive nodes along its
## own points. Ends snap to the nearest node.


## Points [x, y, z] from the node nearest `from` to the node nearest `to`; empty if unconnected.
static func find(roads: Array, from: Vector2, to: Vector2) -> PackedVector3Array:
	var edges := {}  # node -> [[other node, length, points from node to other]]
	var pos := {}  # node -> Vector2
	for r in roads:
		if not r.get("rideable", true):
			continue
		var js: Array = r.get("joins", [])
		js = js.duplicate()
		js.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for k in js.size():
			var p: Array = r.points[int(js[k][0])]
			pos[int(js[k][1])] = Vector2(p[0], p[2])
		for k in js.size() - 1:
			var i0 := int(js[k][0])
			var i1 := int(js[k + 1][0])
			var pts := PackedVector3Array()
			for i in range(i0, i1 + 1):
				var q: Array = r.points[i]
				pts.append(Vector3(q[0], q[1], q[2]))
			var rev := pts.duplicate()
			rev.reverse()
			_edge(edges, int(js[k][1]), int(js[k + 1][1]), pts)
			_edge(edges, int(js[k + 1][1]), int(js[k][1]), rev)
	var a: Variant = _nearest(pos, from)
	var b: Variant = _nearest(pos, to)
	if a == null or b == null:
		return PackedVector3Array()
	var dist := {a: 0.0}
	var back := {}  # node -> [previous node, points]
	var open := [a]
	while not open.is_empty():
		var best := 0
		for i in open.size():
			if dist[open[i]] < dist[open[best]]:
				best = i
		var n: int = open.pop_at(best)
		if n == b:
			break
		for e: Array in edges.get(n, []):
			var d: float = dist[n] + length(e[1])
			if d < dist.get(e[0], INF):
				if not dist.has(e[0]):
					open.append(e[0])
				dist[e[0]] = d
				back[e[0]] = [n, e[1]]
	if not dist.has(b):
		return PackedVector3Array()
	var chain: Array = []
	var at: int = b
	while at != a:
		chain.push_front(back[at][1])
		at = back[at][0]
	var out := PackedVector3Array()
	for part: PackedVector3Array in chain:
		for i in part.size():
			if out.is_empty() or i > 0:
				out.append(part[i])
	if out.is_empty():
		out.append(Vector3(pos[a].x, 0.0, pos[a].y))
	return out


static func length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in points.size() - 1:
		total += Vector2(points[i].x, points[i].z).distance_to(Vector2(points[i + 1].x, points[i + 1].z))
	return total


static func _edge(edges: Dictionary, a: int, b: int, pts: PackedVector3Array) -> void:
	if not edges.has(a):
		edges[a] = []
	edges[a].append([b, pts])


static func _nearest(pos: Dictionary, p: Vector2) -> Variant:
	var best: Variant = null
	var best_d := INF
	for n in pos:
		var d: float = pos[n].distance_to(p)
		if d < best_d:
			best_d = d
			best = n
	return best
