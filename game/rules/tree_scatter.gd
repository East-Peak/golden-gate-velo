class_name TreeScatter
extends RefCounted
## Deterministic tree positions. A jittered grid keeps trees from clumping into rows or piling up;
## the caller says how likely a tree is at each point and where trees may not stand (roads,
## buildings, water). Positions come back as Vector3(x, z, hash) with a stable 0..1 hash per tree
## for choosing species and size.


## Jittered-grid scatter inside rect. density_at(x, z) -> 0..1 chance; blocked(x, z) -> bool.
static func scatter(rect: Rect2, seed_: int, spacing: float, density_at: Callable, blocked: Callable) -> PackedVector3Array:
	var out := PackedVector3Array()
	var cols := int(ceil(rect.size.x / spacing))
	var rows := int(ceil(rect.size.y / spacing))
	for j in rows:
		for i in cols:
			var h := _hash(seed_, i + int(rect.position.x / spacing) * 7919, j + int(rect.position.y / spacing) * 104729)
			var x := rect.position.x + (i + _frac(h * 1.37)) * spacing
			var z := rect.position.y + (j + _frac(h * 2.71 + 0.3)) * spacing
			if not rect.has_point(Vector2(x, z)):
				continue
			if _frac(h * 5.13 + 0.7) > density_at.call(x, z):
				continue
			if blocked.call(x, z):
				continue
			out.append(Vector3(x, z, _frac(h * 9.77 + 0.1)))
	return out


## Trees at `every` meters along a polyline, alternating sides at `offset` from it. Returns
## Vector3(x, z, hash) in world space when the polyline is in world space; for a straight test
## road along +x the offset shows up directly as z.
static func along(pts: PackedVector2Array, every: float, offset: float, blocked: Callable) -> PackedVector3Array:
	var out := PackedVector3Array()
	var travelled := 0.0
	var next := every * 0.5
	var side := 1.0
	var n := 0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var seg := a.distance_to(b)
		if seg < 0.001:
			continue
		var dir := (b - a) / seg
		var normal := Vector2(-dir.y, dir.x)
		while next <= travelled + seg:
			var p := a + dir * (next - travelled)
			for s in [1.0, -1.0]:
				var q: Vector2 = p + normal * offset * s
				if not blocked.call(q.x, q.y):
					out.append(Vector3(q.x, q.y, _frac(float(n) * 0.618 + 0.13)))
				n += 1
			next += every
		travelled += seg
		side = -side
	return out


static func _hash(seed_: int, i: int, j: int) -> float:
	var h := (seed_ * 374761393 + i * 668265263 + j * 2147483647) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h % 100000) / 100000.0 + 0.00001


static func _frac(x: float) -> float:
	return x - floorf(x)
