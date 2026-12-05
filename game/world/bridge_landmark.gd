class_name BridgeLandmark
extends RefCounted
## PLACEHOLDER LANDMARK (a later phase does real landmarks): a Golden Gate Bridge at true size and
## position so the Presidio reads at a glance. 227 m stepped Art Deco towers with portal bracing,
## a deck 67 m above the water and 27 m wide, two main cables with suspenders, International
## Orange. Built from boxes and beams; it stands on the sea, so the exaggeration never moves it.

const ORANGE := Color(0.753, 0.212, 0.173)
const ORANGE_DARK := Color(0.62, 0.17, 0.14)
const DECK := Color(0.26, 0.26, 0.28)
const CONCRETE := Color(0.62, 0.60, 0.57)
const SOUTH_ANCHORAGE := Vector2(37.8106, -122.4775)
const SOUTH_TOWER := Vector2(37.8144, -122.4781)
const NORTH_TOWER := Vector2(37.8255, -122.4792)
const TOWER_H := 227.0
const DECK_Y := 67.0
const DECK_W := 27.0
const CABLE_SAG := 146.0
const NORTH_SIDE_SPAN := 343.0
const SUSPENDER_EVERY_M := 15.0
const LEG_OFFSET := 13.7
# tower steps: [top height, lateral width, axial depth]
const STEPS := [[40.0, 9.5, 12.0], [90.0, 8.4, 10.5], [140.0, 7.4, 9.2], [175.0, 6.4, 8.0], [205.0, 5.6, 7.0], [TOWER_H, 4.6, 6.0]]
const BRACE_Y := [78.0, 112.0, 146.0, 180.0, 212.0]


static func build(geo: GeoLocal) -> MeshInstance3D:
	var s0 := geo.to_local(SOUTH_ANCHORAGE.x, SOUTH_ANCHORAGE.y)
	var t1 := geo.to_local(SOUTH_TOWER.x, SOUTH_TOWER.y)
	var t2 := geo.to_local(NORTH_TOWER.x, NORTH_TOWER.y)
	var main_dir := (t2 - t1).normalized()
	var n_end := t2 + main_dir * NORTH_SIDE_SPAN
	var soup := BoxSoup.new()
	for t: Vector2 in [t1, t2]:
		_tower(soup, t, main_dir)
	var cable_top := TOWER_H - 6.0
	var cable_low := DECK_Y + 10.0
	_span(soup, s0, t1, cable_low, cable_top, 22.0)
	_span(soup, t1, t2, cable_top, cable_top, CABLE_SAG)
	_span(soup, t2, n_end, cable_top, cable_low, 22.0)
	var mi := MeshInstance3D.new()
	mi.name = "GoldenGateBridge_PLACEHOLDER"
	mi.mesh = soup.to_mesh()
	mi.material_override = Look.vertex_color_material(Look.EXAG_NONE, true, true)
	mi.extra_cull_margin = 50.0
	return mi


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


static func _tower(soup: BoxSoup, at: Vector2, dir: Vector2) -> void:
	var lateral := Vector2(-dir.y, dir.x)
	var lat3 := Vector3(lateral.x, 0, lateral.y)
	var ax3 := Vector3(dir.x, 0, dir.y)
	soup.box(_v3(at, -2.0), lat3, Vector3(LEG_OFFSET * 2.0 + 18.0, 44.0, 26.0), ax3, CONCRETE)
	for side: float in [-1.0, 1.0]:
		var base_y := 0.0
		for step in STEPS:
			var h: float = step[0] - base_y
			var c := _v3(at + lateral * LEG_OFFSET * side, base_y + h * 0.5)
			soup.box(c, lat3, Vector3(step[1], h, step[2]), ax3, ORANGE)
			base_y = step[0]
		soup.box(_v3(at + lateral * LEG_OFFSET * side, TOWER_H + 3.0), lat3, Vector3(3.6, 6.0, 4.6), ax3, ORANGE_DARK)
	for y: float in BRACE_Y:
		soup.box(_v3(at, y), lat3, Vector3(LEG_OFFSET * 2.0 - 5.0, 8.0, 5.0), ax3, ORANGE_DARK)
		soup.box(_v3(at, y + 5.5), lat3, Vector3(LEG_OFFSET * 2.0 - 5.0, 2.0, 5.6), ax3, ORANGE)
	soup.box(_v3(at, DECK_Y - 1.0), lat3, Vector3(LEG_OFFSET * 2.0 - 5.0, 7.0, 7.0), ax3, ORANGE_DARK)


## Deck, truss, one cable per side and suspenders between two points. The cable height runs from
## y_a to y_b and sags `sag` meters below that line at mid-span.
static func _span(soup: BoxSoup, a: Vector2, b: Vector2, y_a: float, y_b: float, sag: float) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var lateral := Vector2(-dir.y, dir.x)
	var lat3 := Vector3(lateral.x, 0, lateral.y)
	var ax3 := Vector3(dir.x, 0, dir.y)
	var mid := (a + b) * 0.5
	soup.box(_v3(mid, DECK_Y - 0.6), lat3, Vector3(DECK_W, 1.2, length), ax3, DECK)
	for side: float in [-1.0, 1.0]:
		var edge := mid + lateral * (DECK_W * 0.5 - 0.7) * side
		soup.box(_v3(edge, DECK_Y - 3.2), lat3, Vector3(1.4, 6.5, length), ax3, ORANGE_DARK)
		soup.box(_v3(edge, DECK_Y + 0.7), lat3, Vector3(0.4, 1.4, length), ax3, ORANGE)
	soup.box(_v3(mid, DECK_Y - 6.0), lat3, Vector3(DECK_W - 2.0, 1.0, length), ax3, ORANGE_DARK)
	var steps := maxi(int(length / 18.0), 8)
	for side: float in [-1.0, 1.0]:
		var prev := Vector3.ZERO
		for i in steps + 1:
			var t := float(i) / steps
			var p := a.lerp(b, t) + lateral * LEG_OFFSET * side
			var pt := _v3(p, _cable_y(t, y_a, y_b, sag))
			if i > 0:
				soup.beam(prev, pt, 1.1, ORANGE)
			prev = pt
		var n_susp := int(length / SUSPENDER_EVERY_M)
		for k in range(1, n_susp):
			var t := float(k) / n_susp
			var p := a.lerp(b, t) + lateral * LEG_OFFSET * side
			soup.beam(_v3(p, _cable_y(t, y_a, y_b, sag)), _v3(p, DECK_Y), 0.28, ORANGE)


static func _cable_y(t: float, y_a: float, y_b: float, sag: float) -> float:
	return lerpf(y_a, y_b, t) - 4.0 * sag * t * (1.0 - t)
