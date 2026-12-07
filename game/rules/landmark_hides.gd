class_name LandmarkHides
extends RefCounted
## What the tiles leave out: the buildings (exact ids) and the bridge slab ways (id before any .k) of every
## landmark that is drawn as a model. Read-only after creation, so a tile worker thread may ask it.

var _buildings := {}
var _ways := {}


static func for_shown(specs: Array, shown: Dictionary) -> LandmarkHides:
	var h := LandmarkHides.new()
	for spec: LandmarkSpec in specs:
		if shown.get(spec.id, "plain") != "plain":
			h._buildings.merge(spec._hidden_buildings)
			h._ways.merge(spec._hidden_ways)
	return h


func hides_building(id: String) -> bool:
	return _buildings.has(id)


func hides_way(road_id: String) -> bool:
	return _ways.has(road_id.get_slice(".", 0))
