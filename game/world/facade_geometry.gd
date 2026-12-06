class_name FacadeGeometry
extends RefCounted
## Dresses real building boxes by their facade descriptions, as one triangle soup for the facade
## shader (walls, roofs and every detail in one surface, so a tile is one draw plus its outline).
## Street walls get the full treatment: window rhythm and trim from the shader, and real depth where
## it reads from the saddle: recessed garage doors, entries and storefronts, bay windows, cornices and
## tile pent roofs. Party and rear walls stay plain. `detail = false` builds the far version: the same
## boxes with the shader's windows and nothing in relief.
##
## Vertex layout (read by facade.gdshader):
##   VERTEX   world position (the shader adds base_y * (exaggeration - 1), keeping the box unstretched)
##   COLOR    the surface's own color (wall, trim, door, glass frame, tile, roof)
##   UV       (window columns along the wall, meters above the facade's base)
##   UV2      (base_y, 0)
##   CUSTOM0  smooth normal for the outline hull; w = 1 keeps details out of the outline
##   CUSTOM1  (ground_h, floor_h, top of the last floor, style)
##   CUSTOM2  (window width as a share of the column, window height, sill height, column width)
##   CUSTOM3  (trim rgb packed, glass rgb packed, material, top of the masonry base above the facade base or 0)
##
## `garages` collects every dressed garage door as [end, end] in the plane, for driveway cuts.

const PARAPET_M := 0.45
const ROOF_COLOR := Color(0.47, 0.46, 0.45)
const TILE_COLOR := Color(0.70, 0.36, 0.24)
const BAY_FACE_WINDOW := 0.74   # windows fill more of a bay's faces than of the flat wall
const BAY_FACE_M := 1.3         # a bay's front gets a window column per this much width
const PENT_DROP := 0.55         # a tile pent roof falls this much over its projection
const MATERIAL_CODE := {"stucco": 0.0, "wood": 1.0, "brick": 2.0, "stone": 3.0, "terracotta": 4.0, "glass": 5.0}
const STYLE := {"plain": 0.0, "double_hung": 1.0, "picture": 2.0, "punched": 3.0, "ribbon": 4.0, "curtain": 5.0,
	"garage": 6.0, "entry": 7.0, "storefront": 8.0, "lobby": 9.0, "tile": 10.0}
const OPENING_COLOR := {"storefront": Color(0.16, 0.17, 0.18), "lobby": Color(0.20, 0.21, 0.22)}
const PIER_W := 0.55            # a pier between the modules of a long wall
const PIER_DEPTH := 0.14
const MODULE_TONE := 0.04       # modules of a long wall differ in tone by up to this share

var garages: Array = []

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var c0 := PackedFloat32Array()
var c1 := PackedFloat32Array()
var c2 := PackedFloat32Array()
var c3 := PackedFloat32Array()

# per-building state while emitting
var _base_y := 0.0
var _center := Vector3.ZERO
var _p1 := Vector4.ZERO
var _p2 := Vector4.ZERO
var _p3 := Vector4.ZERO


## pts: the footprint (either winding); street: indices of its street walls (FacadeWalls); d: its
## FacadeStyle description; ground_at(p: Vector2) -> float: ground height above the base at p.
func add(pts: PackedVector2Array, height: float, base_y: float, skirt: float, street: PackedInt32Array, d: Dictionary, ground_at: Callable, detail: bool) -> void:
	_base_y = base_y
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	_center = Vector3(c.x, height * 0.5, c.y)
	var base_top: float = d.ground_h + (int(d.base_floors) - 1) * d.floor_h if int(d.base_floors) > 0 else 0.0
	_p3 = Vector4(_pack(d.trim), _pack(d.glass), MATERIAL_CODE.get(d.material, 0.0), base_top)
	var plain := (d.wall as Color) * 0.97
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_to(b) < 0.05:
			continue
		var n := FacadeWalls.outward(pts, i)
		if street.has(i):
			_street_wall(a, b, n, height, skirt, d, ground_at, detail)
		else:
			_style("plain", d, 0.0)
			_quad_on(a, b, n, 0.0, a.distance_to(b), -skirt, height, 0.0, plain, false, 0.0)
	_roof(pts, height, d)


func triangle_count() -> int:
	return verts.size() / 3


func add_to(mesh: ArrayMesh) -> void:
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_CUSTOM1] = c1
	arrays[Mesh.ARRAY_CUSTOM2] = c2
	arrays[Mesh.ARRAY_CUSTOM3] = c3
	var fmt := 0
	for k in 4:
		fmt |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + k * Mesh.ARRAY_FORMAT_CUSTOM_BITS)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, fmt)


func _street_wall(a: Vector2, b: Vector2, n: Vector2, height: float, skirt: float, d: Dictionary, ground_at: Callable, detail: bool) -> void:
	var len := a.distance_to(b)
	var t := (b - a) / len
	var plan := FacadeLayout.plan(len, d)
	var pitch: float = plan.pitch
	var wb := clampf(float(ground_at.call((a + b) * 0.5)), 0.0, maxf(height - 3.0, 0.0))
	var ground_top: float = wb + d.ground_h
	var wall: Color = d.wall
	_style(d.windows, d, d.win_w / pitch, pitch)
	if not detail:
		_quad_on(a, b, n, 0.0, len, -skirt, height, 0.0, wall, false, wb, pitch)
		return
	var modules: Array = plan.modules
	for k in modules.size():
		var m: Dictionary = modules[k]
		var tone := 1.0 + MODULE_TONE * (fmod(float(d.seed) * 0.37 + k * 0.61, 1.0) * 2.0 - 1.0) if modules.size() > 1 else 1.0
		_style(d.windows, d, d.win_w / float(m.pitch), m.pitch)
		_quad_on(a, b, n, m.u0, m.u1, ground_top, height, 0.0, wall * tone, false, wb, m.pitch, m.u0)
	_style(d.windows, d, d.win_w / pitch, pitch)
	for u: float in plan.piers:
		_pier(a, t, n, u, wb, height - float(d.cornice_h) * 0.5, d)
	var cursor := 0.0
	for o: Dictionary in plan.openings:
		_quad_on(a, b, n, cursor, o.u0, -skirt, ground_top, 0.0, wall, false, wb, pitch)
		var mid: Vector2 = a + t * ((o.u0 + o.u1) * 0.5)
		var yb := clampf(float(ground_at.call(mid)), -skirt + 0.1, ground_top - 2.0)
		var yt := minf(yb + float(o.top), ground_top - 0.12)
		_quad_on(a, b, n, o.u0, o.u1, yt, ground_top, 0.0, wall, false, wb, pitch)
		_quad_on(a, b, n, o.u0, o.u1, -skirt, yb, 0.0, wall, false, wb, pitch)
		_recess(a, t, n, o, yb, yt, wb, d)
		if o.kind == "garage":
			garages.append([a + t * float(o.u0), a + t * float(o.u1)])
		_style(d.windows, d, d.win_w / pitch, pitch)
		cursor = o.u1
	_quad_on(a, b, n, cursor, len, -skirt, ground_top, 0.0, wall, false, wb, pitch)
	var bay_top: float = minf(wb + height - d.roof_zone_h, height - 0.1)
	for bay: Dictionary in plan.bays:
		if bay_top - ground_top > 2.0:
			_bay(a, t, n, bay.u0, bay.u1, ground_top + 0.05, bay_top, wb, d)
	_cornice(a, b, n, len, height, d)


## The opening's back face (door, glass) set in by its depth, with its jambs, head and sill.
func _recess(a: Vector2, t: Vector2, n: Vector2, o: Dictionary, yb: float, yt: float, wb: float, d: Dictionary) -> void:
	var depth: float = o.depth
	var kind: String = o.kind
	var color: Color = OPENING_COLOR.get(kind, d.accent)
	var w: float = o.u1 - o.u0
	_style(kind, d, 1.0, w)
	var p0: Vector2 = a + t * o.u0 - n * depth
	var p1: Vector2 = a + t * o.u1 - n * depth
	_quad(_v(p0, yt), _v(p0, yb), _v(p1, yb), _v(p1, yt), Vector2(0, yt - yb), Vector2(0, 0), Vector2(1, 0), Vector2(1, yt - yb), color, n, true)
	_style("plain", d, 0.0)
	var jamb: Color = (d.wall as Color) * 0.82
	var f0: Vector2 = a + t * o.u0
	var f1: Vector2 = a + t * o.u1
	_quad(_v(f0, yt), _v(f0, yb), _v(p0, yb), _v(p0, yt), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, jamb, t, true)
	_quad(_v(f1, yt), _v(p1, yt), _v(p1, yb), _v(f1, yb), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, jamb, -t, true)
	_quad(_v(f0, yt), _v(p0, yt), _v(p1, yt), _v(f1, yt), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, jamb * 0.8, Vector2.ZERO, true, -1.0)
	_quad(_v(f0, yb), _v(f1, yb), _v(p1, yb), _v(p0, yb), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Color(0.62, 0.61, 0.58), Vector2.ZERO, true, 1.0)


## A bay window: angled (45 degree sides) or squared, from the top of the ground floor to the top of
## the last floor, with a soffit under it and a cap on top.
func _bay(a: Vector2, t: Vector2, n: Vector2, u0: float, u1: float, y0: float, y1: float, wb: float, d: Dictionary) -> void:
	var dep: float = d.bay_depth
	var inset := dep if d.bay == "angled" else 0.0
	var q0 := a + t * u0
	var q3 := a + t * u1
	var q1 := a + t * (u0 + inset) + n * dep
	var q2 := a + t * (u1 - inset) + n * dep
	var wall: Color = d.wall
	var faces := [[q0, q1], [q1, q2], [q2, q3]]
	for f: Array in faces:
		var p: Vector2 = f[0]
		var q: Vector2 = f[1]
		var fw := p.distance_to(q)
		if fw < 0.05:
			continue
		var cols := maxi(1, roundi(fw / BAY_FACE_M))
		var e := (q - p) / fw
		var fn := Vector2(e.y, -e.x)
		if fn.dot(n) < 0.0:
			fn = -fn
		_style(d.windows, d, BAY_FACE_WINDOW, fw / cols)
		_quad(_v(p, y1), _v(p, y0), _v(q, y0), _v(q, y1), Vector2(0, y1 - wb), Vector2(0, y0 - wb), Vector2(cols, y0 - wb), Vector2(cols, y1 - wb), wall, fn, true)
	_style("plain", d, 0.0)
	var trim: Color = d.trim
	_poly_h([q0, q1, q2, q3], y0, trim * 0.85, -1.0)
	var cap := 0.12
	_poly_h([q0 - t * cap, q1 + (n - t) * cap, q2 + (n + t) * cap, q3 + t * cap], y1, trim, 1.0)


## The roof line along a street wall: a projecting cornice box, a tile pent roof or a parapet coping.
func _cornice(a: Vector2, b: Vector2, n: Vector2, len: float, height: float, d: Dictionary) -> void:
	var kind: String = d.cornice
	if kind == "none":
		return
	var dep: float = d.cornice_depth
	var trim: Color = d.trim
	_style("plain", d, 0.0)
	match kind:
		"heavy", "bracketed":
			var h := 0.55 * float(d.cornice_h)
			_box_strip(a, b, n, height - h, height, dep, trim)
		"parapet":
			_box_strip(a, b, n, height - 0.2, height + 0.05, dep, trim)
		"tile_pent":
			var top := height - 0.25
			var low := top - PENT_DROP
			_style("tile", d, 0.0, 0.25)
			var o0 := a + n * dep
			var o1 := b + n * dep
			var up := Vector3(n.x * PENT_DROP, dep, n.y * PENT_DROP).normalized()
			_quad(_v(a, top), _v(o0, low), _v(o1, low), _v(b, top), Vector2(0, 0), Vector2(0, 1), Vector2(len / 0.25, 1), Vector2(len / 0.25, 0), TILE_COLOR, Vector2(up.x, up.z), true, up.y)
			_style("plain", d, 0.0)
			_quad(_v(a, low), _v(b, low), _v(o1, low), _v(o0, low), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, trim * 0.8, Vector2.ZERO, true, -1.0)
			_box_strip(a, b, n, height - 0.12, height + 0.04, 0.08, trim)


## A horizontal strip projecting `dep` from the wall between heights y0 and y1: front, soffit, top, ends.
func _box_strip(a: Vector2, b: Vector2, n: Vector2, y0: float, y1: float, dep: float, color: Color) -> void:
	var o0 := a + n * dep
	var o1 := b + n * dep
	var len := a.distance_to(b)
	_quad(_v(o0, y1), _v(o0, y0), _v(o1, y0), _v(o1, y1), Vector2(0, y1), Vector2(0, y0), Vector2(len, y0), Vector2(len, y1), color, n, true)
	_quad(_v(a, y0), _v(b, y0), _v(o1, y0), _v(o0, y0), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color * 0.78, Vector2.ZERO, true, -1.0)
	_quad(_v(a, y1), _v(o0, y1), _v(o1, y1), _v(b, y1), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color, Vector2.ZERO, true, 1.0)
	var t := (b - a) / maxf(len, 0.001)
	_quad(_v(a, y1), _v(a, y0), _v(o0, y0), _v(o0, y1), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color * 0.9, -t, true)
	_quad(_v(b, y1), _v(o1, y1), _v(o1, y0), _v(b, y0), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color * 0.9, t, true)


func _roof(pts: PackedVector2Array, height: float, d: Dictionary) -> void:
	_style("plain", d, 0.0)
	var low := height - PARAPET_M
	var tri := Geometry2D.triangulate_polygon(pts)
	for k in range(0, tri.size(), 3):
		_tri(_v(pts[tri[k]], low), _v(pts[tri[k + 1]], low), _v(pts[tri[k + 2]], low), ROOF_COLOR, Vector3.UP, false)
	var inner := (d.wall as Color) * 0.85
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		if a.distance_to(b) < 0.05:
			continue
		var n := FacadeWalls.outward(pts, i)
		_quad(_v(a, height), _v(b, height), _v(b, low), _v(a, low), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, inner, -n, false)


## A wall-plane quad on edge a->b between u0..u1 along it and y0..y1, pushed out by `out` meters; its
## window columns count from `origin` along the wall.
func _quad_on(a: Vector2, b: Vector2, n: Vector2, u0: float, u1: float, y0: float, y1: float, out: float, color: Color, detail: bool, wb: float, pitch: float = 1.0, origin: float = 0.0) -> void:
	if u1 - u0 < 0.01 or y1 - y0 < 0.01:
		return
	var t := (b - a).normalized()
	var p := a + t * u0 + n * out
	var q := a + t * u1 + n * out
	var c0u := (u0 - origin) / pitch
	var c1u := (u1 - origin) / pitch
	_quad(_v(p, y1), _v(p, y0), _v(q, y0), _v(q, y1), Vector2(c0u, y1 - wb), Vector2(c0u, y0 - wb), Vector2(c1u, y0 - wb), Vector2(c1u, y1 - wb), color, n, detail)


## A shallow pier (pilaster) at u along the wall, from the facade base to y1: front and two sides.
func _pier(a: Vector2, t: Vector2, n: Vector2, u: float, wb: float, y1: float, d: Dictionary) -> void:
	_style("plain", d, 0.0)
	var color: Color = (d.wall as Color).lerp(d.trim, 0.35)
	var p0 := a + t * (u - PIER_W * 0.5)
	var p1 := a + t * (u + PIER_W * 0.5)
	var o0 := p0 + n * PIER_DEPTH
	var o1 := p1 + n * PIER_DEPTH
	_quad(_v(o0, y1), _v(o0, wb), _v(o1, wb), _v(o1, y1), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color, n, true)
	_quad(_v(p0, y1), _v(p0, wb), _v(o0, wb), _v(o0, y1), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color * 0.88, -t, true)
	_quad(_v(p1, y1), _v(o1, y1), _v(o1, wb), _v(p1, wb), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color * 0.88, t, true)


func _poly_h(ring: Array, y: float, color: Color, up: float) -> void:
	var c := Vector2.ZERO
	for p: Vector2 in ring:
		c += p
	c /= ring.size()
	for i in ring.size() - 1:
		_tri(_v(c, y), _v(ring[i], y), _v(ring[i + 1], y), color, Vector3(0, up, 0), true)
	_tri(_v(c, y), _v(ring[ring.size() - 1], y), _v(ring[0], y), color, Vector3(0, up, 0), true)


## Sets the facade parameters the next triangles carry.
func _style(name: String, d: Dictionary, win_share: float, pitch: float = 1.0) -> void:
	var top: float = d.ground_h + (d.floors - 1) * d.floor_h
	_p1 = Vector4(d.ground_h, d.floor_h, top, STYLE[name])
	_p2 = Vector4(win_share, d.win_h, d.sill_h, pitch)


## Quad a-b-c-d with the given outward normal (horizontal n, or vertical when `up` is set).
func _quad(a: Vector3, b: Vector3, c: Vector3, dd: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color, n: Vector2, detail: bool, up: float = 0.0) -> void:
	var normal := Vector3(n.x, up, n.y).normalized()
	_emit(a, b, c, ua, ub, uc, color, normal, detail)
	_emit(a, c, dd, ua, uc, ud, color, normal, detail)


func _tri(a: Vector3, b: Vector3, c: Vector3, color: Color, normal: Vector3, detail: bool) -> void:
	_emit(a, b, c, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, color, normal, detail)


## Front faces wind clockwise seen from outside (the geometric normal points inward).
func _emit(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, color: Color, normal: Vector3, detail: bool) -> void:
	var g := (b - a).cross(c - a)
	if g.length_squared() < 1e-10:
		return
	if g.dot(normal) > 0.0:
		var tv := b
		b = c
		c = tv
		var tu := ub
		ub = uc
		uc = tu
	for pair in [[a, ua], [b, ub], [c, uc]]:
		var v: Vector3 = pair[0]
		verts.append(Vector3(v.x, v.y + _base_y, v.z))
		normals.append(normal)
		colors.append(color)
		uvs.append(pair[1])
		uv2s.append(Vector2(_base_y, 0.0))
		var r := (v - _center).normalized()
		c0.append_array([r.x, r.y, r.z, 1.0 if detail else 0.0])
		c1.append_array([_p1.x, _p1.y, _p1.z, _p1.w])
		c2.append_array([_p2.x, _p2.y, _p2.z, _p2.w])
		c3.append_array([_p3.x, _p3.y, _p3.z, _p3.w])


static func _v(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## An sRGB color as one float (8 bits a channel; exact in a 32-bit float).
static func _pack(c: Color) -> float:
	return float(c.r8 * 65536 + c.g8 * 256 + c.b8)
