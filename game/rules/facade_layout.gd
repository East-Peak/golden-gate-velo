class_name FacadeLayout
extends RefCounted
## Lays one street wall out from a facade description: the openings cut into the ground floor (garage
## doors, recessed entries, storefronts, a lobby), the bays that project from the floors above, and
## the window columns. u runs along the wall in meters from its start; heights are above the base.
## A wall longer than LONG_WALL_M is broken into modules of varied width, each with its own window
## rhythm, with a pier between them (and, along shops, varied storefronts and recessed entries).
##   {openings: [{u0, u1, top, depth, kind}], bays: [{u0, u1}], columns, pitch,
##    modules: [{u0, u1, pitch}], piers: [u]}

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
const LONG_WALL_M := 20.0
const MODULE_MIN_M := 6.0
const MODULE_MAX_M := 12.0
const MODULE_PITCH_SPREAD := 0.12   # a module's window pitch is the description's within this share
const SHOP_BAY_MIN_M := 4.5
const SHOP_BAY_MAX_M := 7.5
const SHOP_ENTRY_SHARE := 0.5       # this share of shop modules start with a recessed entry


static func plan(wall_len: float, d: Dictionary) -> Dictionary:
	var columns := maxi(1, roundi(wall_len / float(d.pitch)))
	var out := {"openings": [], "bays": [], "columns": columns, "pitch": wall_len / columns,
		"modules": [{"u0": 0.0, "u1": wall_len, "pitch": wall_len / columns}], "piers": []}
	if wall_len < MIN_WALL_M:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = int(d.get("seed", 0)) + int(wall_len * 100.0)
	if wall_len > LONG_WALL_M and d.ground in ["storefront", "lobby"]:
		_modules(out, wall_len, d, rng)
	match d.ground:
		"storefront":
			if out.modules.size() > 1:
				_shops(out, d, rng)
			else:
				_storefronts(out, wall_len, d)
		"lobby":
			out.openings.append({"u0": LOBBY_PIER_M, "u1": wall_len - LOBBY_PIER_M, "top": d.ground_h - 0.5, "depth": LOBBY_DEPTH, "kind": "lobby"})
		_:
			_lots(out, wall_len, d)
			if wall_len > LONG_WALL_M:
				_lot_modules(out, wall_len, d, rng)
	return out


## A long row of lots: each lot is a module with its own rhythm, piers on the lot lines.
static func _lot_modules(out: Dictionary, wall_len: float, d: Dictionary, rng: RandomNumberGenerator) -> void:
	var m := maxi(1, roundi(wall_len / float(d.module_w)))
	var mw := wall_len / m
	out.modules = []
	out.piers = []
	for k in m:
		var target := float(d.pitch) * (1.0 + rng.randf_range(-MODULE_PITCH_SPREAD, MODULE_PITCH_SPREAD))
		out.modules.append({"u0": k * mw, "u1": (k + 1) * mw, "pitch": mw / maxi(1, roundi(mw / target))})
		if k > 0:
			out.piers.append(k * mw)


## Varied module widths filling the wall exactly, each with a pitch near the description's.
static func _modules(out: Dictionary, wall_len: float, d: Dictionary, rng: RandomNumberGenerator) -> void:
	var widths: Array[float] = []
	var total := 0.0
	while total < wall_len - MODULE_MIN_M * 0.5:
		var w := rng.randf_range(MODULE_MIN_M, MODULE_MAX_M)
		widths.append(w)
		total += w
	var scale := wall_len / total
	var u := 0.0
	out.modules = []
	out.piers = []
	for i in widths.size():
		var w := widths[i] * scale
		var target := float(d.pitch) * (1.0 + rng.randf_range(-MODULE_PITCH_SPREAD, MODULE_PITCH_SPREAD))
		var cols := maxi(1, roundi(w / target))
		out.modules.append({"u0": u, "u1": u + w, "pitch": w / cols})
		u += w
		if i < widths.size() - 1:
			out.piers.append(u)


## Shops along a long wall: per module, storefronts of that module's own width, some modules opening
## with a recessed entry.
static func _shops(out: Dictionary, d: Dictionary, rng: RandomNumberGenerator) -> void:
	var top := minf(maxf(d.ground_h - TRANSOM_M, 2.4), d.ground_h)
	for m: Dictionary in out.modules:
		var s: float = m.u0 + STOREFRONT_PIER_M
		var e: float = m.u1 - STOREFRONT_PIER_M
		if rng.randf() < SHOP_ENTRY_SHARE:
			out.openings.append(_op(s, ENTRY_W, minf(ENTRY_H, top), ENTRY_DEPTH, "entry"))
			s += ENTRY_W + 2.0 * STOREFRONT_PIER_M
		var n := maxi(1, roundi((e - s) / rng.randf_range(SHOP_BAY_MIN_M, SHOP_BAY_MAX_M)))
		var w := (e - s) / n
		for k in n:
			out.openings.append({"u0": s + k * w + (STOREFRONT_PIER_M if k > 0 else 0.0), "u1": s + (k + 1) * w - (STOREFRONT_PIER_M if k < n - 1 else 0.0),
				"top": top, "depth": STOREFRONT_DEPTH, "kind": "storefront"})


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
