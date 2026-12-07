class_name CaseJudge
extends RefCounted
## Judges a hard-case ride against cases.json, the independent check that the bike was on the right
## level. The ridden sequence is the selected surface each tick (a bridge or tunnel road id) or, on
## the ground, the nearest ground road, with repeats collapsed. It matches when the expected road ids
## appear in it in order (cross streets at intersections may come between) and no bridge or tunnel
## outside the expected list was ever the surface. A checkpoint is the rider's height where it came
## nearest the spot: within tol_m (plus TOL_PER_M for each meter the spot is from a road vertex, as the
## ingest reads it) of y, or at most y_max inside a tunnel.

const MAX_APPROACH_M := 6.0  # the rider must pass at least this near a checkpoint
const TOL_PER_M := 0.04


## {ok, missing: expected ids not found in order, stray: unexpected structure ids ridden}.
## structures maps the id of every bridge or tunnel road to true.
static func sequence(ridden: Array, expected: Array, structures: Dictionary) -> Dictionary:
	var missing: Array = []
	var at := 0
	for id in expected:
		var found := ridden.find(id, at)
		if found < 0:
			missing.append(id)
		else:
			at = found + 1
	var stray: Array = []
	for id in ridden:
		if structures.has(id) and not expected.has(id) and not stray.has(id):
			stray.append(id)
	return {"ok": missing.is_empty() and stray.is_empty(), "missing": missing, "stray": stray}


## {ok, error_m (signed: rider minus expected, or minus y_max), text}.
static func checkpoint(cp: Dictionary, rider_y: float, approach_m: float, vertex_m: float) -> Dictionary:
	if approach_m > MAX_APPROACH_M:
		return {"ok": false, "error_m": NAN, "text": "never within %.0f m of (%.0f, %.0f) (nearest %.1f m)" % [MAX_APPROACH_M, cp.x, cp.z, approach_m]}
	if cp.has("y_max"):
		var over := rider_y - float(cp.y_max)
		return {"ok": over <= 0.0, "error_m": over, "text": "y %.2f, at most %.2f" % [rider_y, cp.y_max]}
	var err := rider_y - float(cp.y)
	var tol := float(cp.tol_m) + TOL_PER_M * vertex_m
	return {"ok": absf(err) <= tol, "error_m": err, "text": "y %.2f, expected %.2f +- %.2f" % [rider_y, cp.y, tol]}
