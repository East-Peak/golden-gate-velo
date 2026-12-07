class_name TunnelApron
extends RefCounted
## In front of a tunnel's mouth, inside the bore's width, the lidar ground blurs the portal's headwall
## into a slope across the opening. The apron cuts that ground down (TunnelCut) to a floor running
## from the bore's floor out to where the ground across the whole width has come down to the road
## (the centerline's ground), at most max_m, with a retaining wall up to the ground along each side
## (StructureMesh). A mouth whose ground is already down across the width has none.

const STEP_M := 1.0
const SINK_M := 0.05  # ground this little under the floor is cut too, so the two never fight


## Per mouth (start, end): {} for none, else {"at": the mouth's floor point, "out": unit direction out
## of the bore, "side": unit direction across (left of out), "half": half width, "length": meters out,
## "y_end": the floor's height at its end, "left"/"right": the ground along each side every STEP_M}.
static func of(road: Dictionary, ground: HeightField, max_m: float, clear_m: float) -> Array:
	var out := [{}, {}]
	if ground == null or max_m <= 0.0:
		return out
	var pts: Array = road.points
	var half := float(road.width_m) * 0.5
	for e in 2:
		var i := 0 if e == 0 else pts.size() - 1
		var inner: Array = pts[1] if e == 0 else pts[i - 1]
		var at := Vector3(pts[i][0], pts[i][1], pts[i][2])
		var dir := Vector2(at.x - float(inner[0]), at.z - float(inner[2])).normalized()
		var side := Vector2(-dir.y, dir.x)
		var left := PackedFloat32Array()
		var right := PackedFloat32Array()
		var d := 0.0
		var road_y := at.y
		while true:
			var c := Vector2(at.x, at.z) + dir * d
			var l := c + side * half
			var r := c - side * half
			if not (_has(ground, c) and _has(ground, l) and _has(ground, r)):
				break
			left.append(ground.height_at(l.x, l.y))
			right.append(ground.height_at(r.x, r.y))
			road_y = ground.height_at(c.x, c.y) if d > 0.0 else at.y
			if maxf(left[-1], right[-1]) <= road_y + clear_m or d >= max_m - 0.0001:
				break
			d += STEP_M
		if d > 0.0:
			out[e] = {"at": at, "out": dir, "side": side, "half": half, "length": d, "y_end": road_y, "left": left, "right": right}
	return out


## The apron floor's height `along` meters out of the mouth.
static func floor_at(apron: Dictionary, along: float) -> float:
	return lerpf(apron.at.y, apron.y_end, clampf(along / float(apron.length), 0.0, 1.0))


## (meters across from the middle, meters out of the mouth) of p, in the apron's frame.
static func frame(apron: Dictionary, p: Vector2) -> Vector2:
	var rel := p - Vector2(apron.at.x, apron.at.z)
	return Vector2(rel.dot(apron.side), rel.dot(apron.out))


static func _has(ground: HeightField, p: Vector2) -> bool:
	if ground is TiledHeightField:
		return (ground as TiledHeightField).has_ground(p.x, p.y)
	return ground.contains(p.x, p.y)
