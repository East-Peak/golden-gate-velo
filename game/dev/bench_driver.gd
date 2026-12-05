class_name BenchDriver
extends Node
## --bench (windowed): stands the bike at each of the four drop points and then one high viewpoint,
## holds each for HOLD_S with vsync off, and prints average fps, 1% low fps, draw calls and
## primitives per stop, then quits. Run with: godot --path . --resolution 1440x900 -- --bench

const HOLD_S := 4.0
const SETTLE_FRAMES := 30  # frames before measuring, so streaming and shader warmup do not count
const HIGH_VIEW_UP_M := 90.0
const HIGH_VIEW_BACK_M := 70.0
const HIGH_VIEW_AHEAD_M := 250.0

var _ride: Node


func configured(ride: Node) -> BenchDriver:
	_ride = ride
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	run.call_deferred()
	return self


func run() -> void:
	var bike: BikeController = _ride.bike
	var cam: ChaseCamera = _ride.camera
	bike.enabled = false
	print("BENCH %dx%d vsync off, %.0f s per stop, build-to-ready %d ms" % [
		get_viewport().size.x, get_viewport().size.y, HOLD_S, _ride.ready_ms])
	var route: Route = _ride.world.route
	var stops: Array[Dictionary] = []
	for i in route.drops.size():
		stops.append({"name": route.drops[i].key, "drop": i})
	stops.append({"name": "high", "drop": 2, "high": true})
	for stop in stops:
		await _measure(stop, bike, cam)
	get_tree().quit()


func _measure(stop: Dictionary, bike: BikeController, cam: ChaseCamera) -> void:
	cam.fixed_view = null
	bike.teleport_to_drop(stop.drop)
	if stop.has("high"):
		var fwd := Vector3(sin(bike.state.heading), 0.0, -cos(bike.state.heading))
		var eye := bike.global_position - fwd * HIGH_VIEW_BACK_M + Vector3.UP * HIGH_VIEW_UP_M
		var target := bike.global_position + fwd * HIGH_VIEW_AHEAD_M
		cam.fixed_view = Transform3D(Basis.looking_at(target - eye, Vector3.UP), eye)
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	var frames := FrameStats.new()
	var calls := 0
	var prims := 0
	var samples := 0
	var last := Time.get_ticks_usec()
	var start := last
	while (Time.get_ticks_usec() - start) / 1.0e6 < HOLD_S:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frames.add((now - last) / 1.0e6)
		last = now
		calls += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		samples += 1
	print("BENCH %-8s avg %.0f fps  1%% low %.0f fps  draw calls %d  primitives %.2f M  (%d frames)" % [
		stop.name, frames.average_fps(), frames.one_percent_low_fps(), calls / maxi(samples, 1), prims / maxi(samples, 1) / 1.0e6, samples])
