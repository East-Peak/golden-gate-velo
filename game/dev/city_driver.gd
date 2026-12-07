class_name CityDriver
extends Node
## --city=<dir> (windowed, vsync off), with --place=sf --at=x,z --to=x,z --label=name: the whole-city
## measurements at one start. Prints the time to ready to ride, then stands HOLD_S and prints the frame
## rate (median and 1% low), saves a saddle view and a high view, rides the street path to --to with
## the speed held at RIDE_KMH between bends (never past EdgeStop's cap) and prints the frame rate
## riding, the worst frame while tiles were being built, each tile's worker read and main-thread
## build time, memory after the ride and the loaded tile, building and tree counts. --view_only
## stands and takes the pictures but does not ride; --high_to=x,z points the high view at a place. Lines start CITY; uptime goes beside them in the
## run script (the Mac is shared, so these are evidence, not limits).

const HOLD_S := 5.0
const SETTLE_FRAMES := 60
const RIDE_KMH := 42.0
const RIDE_TIMEOUT_S := 400.0
const END_SHORT_M := 20.0
const MIN_PATH_STEP_M := 2.0
const HIGH_UP_M := 120.0
const HIGH_BACK_M := 150.0
const HIGH_AHEAD_M := 400.0
const EYE_AHEAD_M := 1.4

var _ride: Node
var _dir: String
var _label: String


func configured(ride: Node, dir: String) -> CityDriver:
	_ride = ride
	_ride.hud.visible = false
	_dir = dir
	_label = str(ride.args.get("label", "start"))
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()
	return self


func _run() -> void:
	var world: WorldBuilder = _ride.world
	var bike: BikeController = _ride.bike
	print("CITY %s ready to ride %d ms after process start (world build %s)" % [_label, _ride.ready_ms, world.stats])
	bike.enabled = false
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	var standing := await _frames(HOLD_S)
	print("CITY %s standing: median %.0f fps, 1%% low %.0f fps (%d frames)" % [_label, standing.median_fps(), standing.one_percent_low_fps(), standing.count()])
	await _pictures(bike, "")
	if _ride.args.has("view_only"):
		_counts(world)
		get_tree().quit()
		return
	bike.enabled = true
	await _ride_to(world, bike)
	bike.enabled = false  # stood still for the pictures, so the saddle view is not left behind a moving bike
	bike.state.speed = 0.0
	await _pictures(bike, "_after_ride")
	_counts(world)
	get_tree().quit()


func _frames(seconds: float) -> FrameStats:
	var frames := FrameStats.new()
	var last := Time.get_ticks_usec()
	var start := last
	while (Time.get_ticks_usec() - start) / 1.0e6 < seconds:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.add((now - last) / 1.0e6)
		last = now
	return frames


## A saddle view and a high view from behind, each drawn a few frames before it is saved.
func _pictures(bike: BikeController, suffix: String) -> void:
	var cam: ChaseCamera = _ride.camera
	var fwd := bike.state.forward()
	var f3 := Vector3(fwd.x, 0.0, fwd.y)
	var eye := bike.global_position + Vector3(0.0, 1.55, 0.0) + f3 * EYE_AHEAD_M
	cam.fixed_view = Transform3D(Basis(), eye).looking_at(eye + Vector3(fwd.x, -0.04, fwd.y) * 30.0, Vector3.UP)
	await _settle()
	_save("%s_saddle%s" % [_label, suffix])
	if _ride.args.has("high_to"):  # the high view looks toward this point instead of along the bike
		var to := str(_ride.args.high_to).split(",")
		var d := (Vector2(float(to[0]), float(to[1])) - Vector2(bike.state.x, bike.state.z)).normalized()
		f3 = Vector3(d.x, 0.0, d.y)
	var high := bike.global_position - f3 * HIGH_BACK_M + Vector3.UP * HIGH_UP_M
	cam.fixed_view = Transform3D(Basis(), high).looking_at(bike.global_position + f3 * HIGH_AHEAD_M, Vector3.UP)
	await _settle()
	_save("%s_high%s" % [_label, suffix])
	cam.fixed_view = null


func _settle() -> void:
	for i in 20:
		await get_tree().process_frame


func _save(name: String) -> void:
	get_viewport().get_texture().get_image().save_png(_dir.path_join(name + ".png"))


func _ride_to(world: WorldBuilder, bike: BikeController) -> void:
	var start := Vector2(bike.state.x, bike.state.z)
	var xz := str(_ride.args.get("to", "%f,%f" % [start.x + 600.0, start.y])).split(",")
	var pts := RoadPath.find(_streets(world.route.roads), start, Vector2(float(xz[0]), float(xz[1])))
	if pts.size() < 2:
		print("CITY %s no street path to %s" % [_label, xz])
		return
	var flat := [[pts[0].x, pts[0].y, pts[0].z]]
	var cum := [0.0]
	for i in range(1, pts.size()):
		var gap := Vector2(pts[i].x, pts[i].z).distance_to(Vector2(flat[-1][0], flat[-1][2]))
		if gap >= MIN_PATH_STEP_M or i == pts.size() - 1:
			flat.append([pts[i].x, pts[i].y, pts[i].z])
			cum.append(cum[-1] + gap)
	var path := Route.from_data([], {"points": flat, "cum_dist": cum}, [], world.streamer.grid.bounds())
	bike.place_at(pts[0].x, pts[0].z, path.heading_at(0.0))
	var streamer := world.streamer
	var loaded_before: int = streamer.stats.loaded
	var reads_before: int = streamer.stats.read_ms.size()
	var frames := FrameStats.new()
	var worst_streaming := 0.0
	var worst_any := 0.0
	var progress := -1.0
	var elapsed := 0.0
	var top := 0.0
	var last := Time.get_ticks_usec()
	var speeds := PackedFloat32Array()
	while progress < path.length() - END_SHORT_M and elapsed < RIDE_TIMEOUT_S:
		var s := bike.state
		var d := Autopilot.decide(s, path, _ride.tuning, progress, 1.0 / 60.0)
		progress = d.progress
		_press("pedal", d.pedal)
		_press("brake", d.brake)
		var ask := BikeInput.stick_for(d.steer, _ride.tuning)
		_press("steer_right", maxf(ask, 0.0))
		_press("steer_left", maxf(-ask, 0.0))
		if d.brake == 0.0:
			_hold(bike, path, progress)
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1.0e6
		last = now
		frames.add(dt)
		worst_any = maxf(worst_any, dt * 1000.0)
		if streamer.last_pump_us >= 1000:
			worst_streaming = maxf(worst_streaming, dt * 1000.0)
		elapsed += dt
		top = maxf(top, bike.state.speed * 3.6)
		speeds.append(bike.state.speed * 3.6)
	for a in ["pedal", "brake", "steer_left", "steer_right"]:
		Input.action_release(a)
	var reads: Array = streamer.stats.read_ms.slice(reads_before)
	var builds: Array = streamer.stats.build_ms.slice(reads_before)
	speeds.sort()
	print("CITY %s riding %.0f m of %.0f m: median %.0f fps, 1%% low %.0f fps, worst frame %.1f ms, worst frame while tiles were built %.1f ms; median speed %.0f km/h, top %.0f km/h, edge-stop ticks %d" % [
		_label, progress, path.length(), frames.median_fps(), frames.one_percent_low_fps(), worst_any, worst_streaming,
		speeds[speeds.size() / 2] if not speeds.is_empty() else 0.0, top, bike.edge_stop_ticks])
	print("CITY %s tiles made ready on the ride %d (load radius %.0f m): worker read %s ms; main-thread build %s ms; worst build piece %.1f ms" % [
		_label, streamer.stats.loaded - loaded_before, _ride.tuning.tile_load_m, _list(reads), _list(builds), streamer.stats.worst_piece_us / 1000.0])


func _hold(bike: BikeController, path: Route, progress: float) -> void:
	var s := bike.state
	var target := RIDE_KMH / 3.6
	var probe := s.duplicate()
	probe.speed = target
	if Autopilot.decide(probe, path, _ride.tuning, progress, 0.0).brake > 0.0:
		return
	var world: WorldBuilder = _ride.world
	var decel: float = _ride.tuning.brake_decel_ms2
	var reach := target * target / (2.0 * decel) + EdgeStop.MARGIN_M + 2.0 * EdgeStop.PROBE_M
	var cap := EdgeStop.speed_cap(EdgeStop.distance_to_unready(world.streamer.grid, world.streamer.is_ready, s.x, s.z, s.heading, reach), decel)
	s.speed = maxf(s.speed, minf(target, cap))


func _counts(world: WorldBuilder) -> void:
	var c := world.streamer.loaded_counts()
	print("CITY %s memory: static %.0f MB, video %.0f MB; loaded tiles %d, buildings %d, trees %d; tiles loaded %d unloaded %d failed %d in all" % [
		_label, OS.get_static_memory_usage() / 1.0e6, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1.0e6,
		c.tiles, c.buildings, c.trees, world.streamer.stats.loaded, world.streamer.stats.unloaded, world.streamer.stats.failed])


static func _list(values: Array) -> String:
	if values.is_empty():
		return "none"
	var sorted := values.duplicate()
	sorted.sort()
	return "median %.0f, worst %.0f, total %.0f over %d" % [sorted[sorted.size() / 2], sorted[-1], values.reduce(func(a: float, b: float) -> float: return a + b, 0.0), values.size()]


## Streets wide enough to read at speed (no footways, paths, service roads or links), one per id.
static func _streets(roads: Array) -> Array:
	return roads.filter(func(r: Dictionary) -> bool: return r.get("rideable", true) and not (RoadMask.PATH_KINDS.has(r.kind) or r.kind == "service" or str(r.kind).ends_with("_link")))


func _press(action: String, strength: float) -> void:
	if strength > 0.0:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)
