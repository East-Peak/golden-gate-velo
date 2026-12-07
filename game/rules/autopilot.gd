class_name Autopilot
extends RefCounted
## Decides what a rider would press to follow the route: pure pursuit for steering (with the
## feed-forward lean the model needs), and braking so the speed fits the tightest bend ahead.
## It only returns the same asks a player makes (steer in model units: the caller presses the stick
## position BikeInput.stick_for gives, through the real input actions).

const GRAVITY := 9.81
const LOOK_BASE_M := 5.0
const LOOK_PER_MS := 0.7
const LOOK_MIN_M := 2.5  # the shortest it looks, into corners that come close together
const LOOK_CUT_SHARE := 1.0  # the straight line to where it looks strays from the way by at most this share of the half width
const LOOK_STEP_M := 1.0
const ROAD_NEAR_M := 8.0  # the road it reads the half width of is this near (a route with no roads: no limit)
const COMFORT_LATERAL := 4.0  # m/s^2 it is happy to corner at
const BRAKE_FRACTION := 0.5  # share of the bike's braking it plans on
const SCAN_STEP_M := 3.0
const SCAN_AHEAD_M := 120.0
const CURVATURE_SPAN_M := 4.0
const MIN_CORNER_SPEED_MS := 2.0  # even a hairpin is taken at a walking-plus pace, never a stop
const TURN_IN_M := 12.0  # the rider starts turning this far before a corner, so be slow by then
const MAX_PROGRESS_JUMP_M := 8.0
const PROPORTIONAL_GAIN := 0.6
const MIN_FULL_LEAN := 0.01  # rad: keeps the lean feed-forward finite at a standstill
const KEY_PRESS_STEER := 0.2  # on keys: press when the ask is at least this much
const KEY_RELEASE_STEER := 0.05  # and let go once it falls below this
const CAP_COAST := 0.95  # under a speed cap it stops pedaling from this share of the cap


## {pedal, sprint, brake, steer, progress}. Pass the previous call's progress and the tick length so
## a hairpin, where the loop passes close to itself, cannot make the rider's place jump along the route.
## cap_ms is a speed the rider holds under (down a steep street): it coasts near it and brakes above it.
static func decide(s: BikeState, route: Route, t: Tuning, last_progress: float = -1.0, dt: float = 0.0, cap_ms: float = INF) -> Dictionary:
	var progress := _progress(s, route, last_progress, dt)
	var aim := _pursuit(s, route, progress)
	var turning := _too_fast_to_turn(s, aim)
	var steer := _steer(s, t, aim)
	var flat_out := absf(steer) >= 1.0 and s.speed > MIN_CORNER_SPEED_MS  # turning as hard as it can: no pedaling wide
	var brake := 1.0 if s.speed > cap_ms or turning else _brake(s, route, t, progress)
	var pedal := 0.0 if s.speed >= cap_ms * CAP_COAST or turning or flat_out else 1.0
	return {"pedal": pedal, "sprint": false, "brake": brake, "steer": steer, "progress": progress}


static func _progress(s: BikeState, route: Route, last: float, dt: float) -> float:
	var nearest := route.route_progress(s.x, s.z)
	if last < 0.0:
		return nearest
	var length := route.length()
	var expected := fposmod(last + s.speed * dt, length)
	var jump := fposmod(nearest - expected + length * 0.5, length) - length * 0.5
	return expected if absf(jump) > MAX_PROGRESS_JUMP_M else nearest


## The curvature pure pursuit asks for now: the arc from the bike to the point it steers at. It
## looks no farther than where the straight line there would stray from the way by more than
## LOOK_CUT_SHARE of the road's half width: two close corners on a narrow street are not cut.
static func _pursuit(s: BikeState, route: Route, progress: float) -> Dictionary:
	var road = route.nearest_road(s.x, s.z, ROAD_NEAR_M)
	var room: float = (road.half_width if road != null else INF) * LOOK_CUT_SHARE
	var way := PackedVector2Array([Vector2(s.x, s.z)])  # the bike, then the way every LOOK_STEP_M
	var full := LOOK_BASE_M + LOOK_PER_MS * s.speed
	var u := LOOK_STEP_M
	while u < full:
		var q := route.point_at(progress + u)
		way.append(Vector2(q.x, q.z))
		u += LOOK_STEP_M
	var target := route.point_at(progress + full)
	var end := Vector2(target.x, target.z)
	while way.size() > 1 and (way.size() - 1) * LOOK_STEP_M >= LOOK_MIN_M and _cut(way, end) > room:
		end = way[way.size() - 1]
		way.remove_at(way.size() - 1)
	var to := end - way[0]
	var err := wrapf(atan2(to.x, -to.y) - s.heading, -PI, PI)
	return {"err": err, "curvature": 2.0 * sin(err) / maxf(to.length(), 1.0)}


## How far the way (from its first point, the bike) strays from the straight line to end.
static func _cut(way: PackedVector2Array, end: Vector2) -> float:
	var worst := 0.0
	for i in range(1, way.size()):
		worst = maxf(worst, Geometry2D.get_closest_point_to_segment(way[i], way[0], end).distance_to(way[i]))
	return worst


## Still turning harder than a comfortable lean allows at this speed (out of a corner with no
## radius, where the way ahead is already straight and the bend scan sees nothing): slow down to
## finish the turn rather than pedal wide of the line.
static func _too_fast_to_turn(s: BikeState, aim: Dictionary) -> bool:
	var k := absf(float(aim.curvature))
	return k > 0.0 and s.speed * s.speed > maxf(COMFORT_LATERAL / k, MIN_CORNER_SPEED_MS * MIN_CORNER_SPEED_MS)


static func _steer(s: BikeState, t: Tuning, aim: Dictionary) -> float:
	var err: float = aim.err
	var curvature: float = aim.curvature
	var full_lean := maxf(BikeModel.lean_target(1.0, s.speed, t), MIN_FULL_LEAN)
	var lean_steer := atan(s.speed * s.speed * curvature / GRAVITY) / full_lean
	var bar_steer := atan(t.wheelbase_m * curvature) / deg_to_rad(t.max_steer_angle_deg)
	var blend := smoothstep(t.low_speed_blend_start_ms, t.low_speed_blend_end_ms, s.speed)
	return clampf(lerpf(bar_steer, lean_steer, blend) + PROPORTIONAL_GAIN * err, -1.0, 1.0)


static func _brake(s: BikeState, route: Route, t: Tuning, progress: float) -> float:
	var decel := t.brake_decel_ms2 * BRAKE_FRACTION
	var d := SCAN_STEP_M
	while d <= SCAN_AHEAD_M:
		var curvature := _curvature(route, progress + d)
		if curvature > 0.0:
			var allowed_sq := maxf(COMFORT_LATERAL / curvature, MIN_CORNER_SPEED_MS * MIN_CORNER_SPEED_MS)
			if s.speed * s.speed > allowed_sq + 2.0 * decel * maxf(d - TURN_IN_M, 0.0):
				return 1.0
		d += SCAN_STEP_M
	return 0.0


static func _curvature(route: Route, dist: float) -> float:
	var h0 := route.heading_at(dist - CURVATURE_SPAN_M)
	var h1 := route.heading_at(dist + CURVATURE_SPAN_M)
	return absf(wrapf(h1 - h0, -PI, PI)) / (2.0 * CURVATURE_SPAN_M)


## The steer as a keyboard player would press it: full left, full right or nothing. A press starts
## only for a firm ask and is held until the ask fades (hysteresis), never on the wrong side.
static func as_keys(steer: float, held: float) -> float:
	if absf(steer) >= KEY_PRESS_STEER:
		return signf(steer)
	if held != 0.0 and signf(held) == signf(steer) and absf(steer) >= KEY_RELEASE_STEER:
		return held
	return 0.0
