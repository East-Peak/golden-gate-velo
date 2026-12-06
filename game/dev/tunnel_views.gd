class_name TunnelViews
extends RefCounted
## Fixed review cameras for a tunnel road, in true (unexaggerated) heights: each mouth from
## OUTSIDE_M back at saddle height, from just inside it looking out, and the ground over the bore
## (at saddle height along it, and from above at the side).

const SADDLE_M := 1.55
const OUTSIDE_M := 40.0
const INSIDE_M := 3.0
const OVER_BACK_M := 30.0
const HIGH_SIDE_M := 60.0
const HIGH_UP_M := 35.0


## [{name, eye, look}] for the tunnel road over the ground hf.
static func plan(road: Dictionary, hf: HeightField) -> Array:
	var pts: Array = road.points
	var out := []
	for mouth in [0, pts.size() - 1]:
		var inward := 1 if mouth == 0 else -1
		var at := _v(pts[mouth])
		var next := _v(pts[mouth + inward])
		var d := Vector3(next.x - at.x, 0.0, next.z - at.z).normalized()
		var name := "mouth_start" if mouth == 0 else "mouth_end"
		var back := at - d * OUTSIDE_M
		out.append({"name": name + "_outside", "eye": Vector3(back.x, hf.height_at(back.x, back.z) + SADDLE_M, back.z), "look": at + Vector3(0.0, 2.5, 0.0)})
		var inside := at + d * INSIDE_M
		var out_look := at - d * 30.0
		out.append({"name": name + "_inside_looking_out", "eye": Vector3(inside.x, at.y + SADDLE_M, inside.z), "look": Vector3(out_look.x, at.y + SADDLE_M, out_look.z)})
	var mid := _v(pts[pts.size() / 2])
	var a := _v(pts[maxi(pts.size() / 2 - 1, 0)])
	var d := Vector3(mid.x - a.x, 0.0, mid.z - a.z).normalized()
	var over := mid - d * OVER_BACK_M
	var ahead := mid + d * OVER_BACK_M
	out.append({"name": "over_the_bore", "eye": Vector3(over.x, hf.height_at(over.x, over.z) + SADDLE_M, over.z), "look": Vector3(ahead.x, hf.height_at(ahead.x, ahead.z) + SADDLE_M, ahead.z)})
	var side := Vector3(-d.z, 0.0, d.x)
	var high := mid + side * HIGH_SIDE_M
	out.append({"name": "over_the_bore_high", "eye": Vector3(high.x, hf.height_at(high.x, high.z) + HIGH_UP_M, high.z), "look": Vector3(mid.x, hf.height_at(mid.x, mid.z), mid.z)})
	return out


static func _v(p: Array) -> Vector3:
	return Vector3(p[0], p[1], p[2])
