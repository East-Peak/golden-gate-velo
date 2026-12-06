class_name TileRoads
extends RefCounted
## Which roads a tiled place holds. Every tile lists each road its width touches, whole, so a road
## comes in with the first loaded tile that holds it and goes when the last one is dropped, unless
## the rider is on it (hold), in which case it goes when the rider leaves it.

var _by_tile := {}  # Vector2i -> road ids
var _holders := {}  # road id -> count of loaded tiles holding it
var _held := ""


## The roads of a newly loaded tile that were not here before (to add to the Route).
func add_tile(t: Vector2i, tile_roads: Array) -> Array:
	var fresh := []
	var ids: Array[String] = []
	for r in tile_roads:
		var id := str(r.id)
		ids.append(id)
		_holders[id] = _holders.get(id, 0) + 1
		if _holders[id] == 1 and id != _held:
			fresh.append(r)
	_by_tile[t] = ids
	return fresh


## Ids of roads no longer held by anything (to remove from the Route).
func remove_tile(t: Vector2i) -> Array[String]:
	var gone: Array[String] = []
	for id: String in _by_tile.get(t, []):
		_holders[id] -= 1
		if _holders[id] == 0:
			_holders.erase(id)
			if id != _held:
				gone.append(id)
	_by_tile.erase(t)
	return gone


## The rider is now on road id ("" for the ground); returns the ids that this lets go.
func hold(id: String) -> Array[String]:
	var gone: Array[String] = []
	if _held != "" and _held != id and not _holders.has(_held):
		gone.append(_held)
	_held = id
	return gone
