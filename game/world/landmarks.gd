class_name Landmarks
extends Node3D
## The world-level landmark nodes: one per landmark, built once at the start and never unloaded. Each is drawn the
## way asked (--landmarks) or, with no model for that way, plain: the tiles' own bridge slab and Palace footprints,
## or for Sutro Tower its outlines from the plain file. A model sits at its anchor and follows the exaggeration slider
## live (LandmarkPlacement). The tiles ask hides() what a drawn model replaces.

var _specs: Array[LandmarkSpec] = []
var _nodes := {}  # id -> Node3D
var _reports := {}  # id -> {asked, shown, fallback, unanswered}
var _shown := {}  # id -> way
var _tuning: Tuning


func setup(specs: Array[LandmarkSpec], way: String, tuning: Tuning) -> void:
	_specs = specs
	_tuning = tuning
	for spec in specs:
		var r := LandmarkWay.resolve(spec, way, func(p: String) -> bool: return ResourceLoader.exists(p))
		var node := Node3D.new()
		node.name = spec.id
		add_child(node)
		_nodes[spec.id] = node
		if r.shown != "plain":
			var model := LandmarkModel.load_node(spec.way_path(r.shown))
			if model == null:
				r.shown = "plain"
				r.fallback = true
			else:
				node.add_child(model)
		if r.shown == "plain":
			_add_plain(spec, node)
			if r.fallback:
				print("LANDMARKS %s: the %s way is not available (%s); drawing plain" % [spec.id, way, r.unanswered if r.unanswered != "" else "no model file"])
		_shown[spec.id] = r.shown
		_reports[spec.id] = r
	tuning.changed.connect(apply_exaggeration)
	apply_exaggeration()


func node_of(id: String) -> Node3D:
	return _nodes.get(id)


## {asked, shown, fallback, unanswered} for the landmark.
func report(id: String) -> Dictionary:
	return _reports[id]


func hides() -> LandmarkHides:
	return LandmarkHides.for_shown(_specs, _shown)


func apply_exaggeration() -> void:
	for spec in _specs:
		if _shown[spec.id] != "plain":
			(_nodes[spec.id] as Node3D).transform = LandmarkPlacement.transform_for(spec, _tuning.terrain_exaggeration)


func _add_plain(spec: LandmarkSpec, node: Node3D) -> void:
	if spec.plain_path == "" or not FileAccess.file_exists(spec.plain_path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(spec.plain_path))
	var mi := LandmarkPlain.build(data, spec.base_y) if data is Dictionary else null
	if mi != null:
		node.add_child(mi)
