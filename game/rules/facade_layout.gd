class_name FacadeLayout
extends RefCounted
## Lays one street wall out from a facade description: the openings cut into the ground floor (garage
## doors, recessed entries, storefronts, a lobby), the bays that project from the floors above, and
## the window columns. u runs along the wall in meters from its start; heights are above the base.
##   {openings: [{u0, u1, top, depth, kind}], bays: [{u0, u1}], columns, pitch}

const MIN_WALL_M := 2.5
const GARAGE_W := 2.5
const GARAGE_H := 2.3
const GARAGE_DEPTH := 0.45
const ENTRY_W := 1.1
const ENTRY_H := 2.4
const ENTRY_DEPTH := 0.9
const LOBBY_ENTRY_W := 1.6
const MODULE_FOR_BOTH_M := 3.8   # narrower modules get a garage only
const BAY_MARGIN_M := 0.6        # bays keep this much wall either side within their lot
const STOREFRONT_BAY_M := 6.0
const STOREFRONT_PIER_M := 0.35  # half a pier, each side of a storefront
const STOREFRONT_DEPTH := 0.3
const TRANSOM_M := 0.7           # wall over a storefront, below the second floor
const LOBBY_PIER_M := 1.2
const LOBBY_DEPTH := 0.6


static func plan(wall_len: float, d: Dictionary) -> Dictionary:
	var columns := maxi(1, roundi(wall_len / float(d.pitch)))
	var out := {"openings": [], "bays": [], "columns": columns, "pitch": wall_len / columns}
	if wall_len < MIN_WALL_M:
		return out
	match d.ground:
		"storefront":
			_storefronts(out, wall_len, d)
		"lobby":
			out.openings.append({"u0": LOBBY_PIER_M, "u1": wall_len - LOBBY_PIER_M, "top": d.ground_h - 0.5, "depth": LOBBY_DEPTH, "kind": "lobby"})
		_:
			_lots(out, wall_len, d)
	return out


static func _storefronts(out: Dictionary, wall_len: float, d: Dictionary) -> void:
	var n := maxi(1, roundi(wall_len / STOREFRONT_BAY_M))
	var w := wall_len / n
	var top := maxf(d.ground_h - TRANSOM_M, 2.4)
	for k in n:
		var s := k * w
		out.openings.append({"u0": s + STOREFRONT_PIER_M, "u1": s + w - STOREFRONT_PIER_M, "top": minf(top, d.ground_h), "depth": STOREFRONT_DEPTH, "kind": "storefront"})


## Residential lots: each lot-wide module gets a garage and an entry (mirrored lot to lot), and a bay
## above. An apartment house ("garages") has its lobby entry in the middle lot.
static func _lots(out: Dictionary, wall_len: float, d: Dictionary) -> void:
	var m := maxi(1, roundi(wall_len / float(d.module_w)))
	var mw := wall_len / m
	var ground_top: float = d.ground_h - 0.25
	for k in m:
		var s := k * mw
		var ops: Array = []
		if d.ground == "garages" and k == m / 2:
			ops.append(_op(s + (mw - LOBBY_ENTRY_W) * 0.5, LOBBY_ENTRY_W, minf(ENTRY_H, ground_top), ENTRY_DEPTH, "entry"))
		elif mw >= MODULE_FOR_BOTH_M:
			var gw := minf(GARAGE_W, mw * 0.5)
			var g := _op(s + mw * 0.36 - gw * 0.5, gw, minf(GARAGE_H, ground_top), GARAGE_DEPTH, "garage")
			var e := _op(s + mw * 0.80 - ENTRY_W * 0.5, ENTRY_W, minf(ENTRY_H, ground_top), ENTRY_DEPTH, "entry")
			if k % 2 == 1:  # the next lot is the mirror image
				g = _mirror(g, s, mw)
				e = _mirror(e, s, mw)
			ops.append(g)
			ops.append(e)
		else:
			var gw2 := minf(GARAGE_W, mw - 0.6)
			ops.append(_op(s + (mw - gw2) * 0.5, gw2, minf(GARAGE_H, ground_top), GARAGE_DEPTH, "garage"))
		ops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.u0 < b.u0)
		out.openings.append_array(ops)
		if d.bay != "none":
			var bw := minf(float(d.bay_w), mw - 2.0 * BAY_MARGIN_M)
			if bw > 1.5:
				out.bays.append({"u0": s + (mw - bw) * 0.5, "u1": s + (mw + bw) * 0.5})


static func _op(u0: float, w: float, top: float, depth: float, kind: String) -> Dictionary:
	return {"u0": u0, "u1": u0 + w, "top": top, "depth": depth, "kind": kind}


static func _mirror(o: Dictionary, s: float, mw: float) -> Dictionary:
	var u0: float = s + mw - (o.u1 - s)
	return {"u0": u0, "u1": u0 + (o.u1 - o.u0), "top": o.top, "depth": o.depth, "kind": o.kind}
