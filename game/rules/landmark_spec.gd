class_name LandmarkSpec
extends RefCounted
## One landmark of data/landmarks/landmarks.json: where it stands in the data's local plane (x east, z south),
## whether it rides the terrain or the datum, its named points, which ways have a model file and what the world
## must leave out of the plain way when it is drawn (hides).

const WAYS := ["plain", "modeled", "generated"]

var id := ""
var name := ""
var anchor := Vector2.ZERO
var base := "terrain"  # "terrain": sits at base_y times the exaggeration; "datum": its Y scale is the exaggeration
var base_y := 0.0
var points := {}  # name -> Vector2 (x, z)
var plain_path := ""  # data the plain way draws where the built place no longer holds it ("" if none)
var _ways := {}
var _hidden_buildings := {}
var _hidden_ways := {}


static func from_dict(d: Dictionary) -> LandmarkSpec:
	var s := LandmarkSpec.new()
	s.id = str(d.id)
	s.name = str(d.name)
	s.anchor = Vector2(float(d.anchor.x), float(d.anchor.z))
	s.base = str(d.base)
	s.base_y = float(d.base_y)
	for key in d.points:
		s.points[key] = Vector2(float(d.points[key].x), float(d.points[key].z))
	s.plain_path = "res://" + str(d.plain) if d.has("plain") else ""
	s._ways = d.ways
	for b in d.hides.get("buildings", []):
		s._hidden_buildings[str(b)] = true
	for w in d.hides.get("ways", []):
		s._hidden_ways[str(w)] = true
	return s


## Every landmark in the file, in file order; [] if it is missing or not JSON.
static func load_all(path: String) -> Array[LandmarkSpec]:
	var out: Array[LandmarkSpec] = []
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if data is Dictionary:
		for d in data.landmarks:
			out.append(from_dict(d))
	return out


func hides_building(building_id: String) -> bool:
	return _hidden_buildings.has(building_id)


## A road id is "<osm way>" or "<osm way>.<k>": the part before the first dot names the way.
func hides_way(road_id: String) -> bool:
	return _hidden_ways.has(road_id.get_slice(".", 0))


## The model file of a way ("modeled" or "generated") as a res:// path, "" if it is unanswered or not listed.
func way_path(way: String) -> String:
	var p: Variant = _ways.get(way, "")
	return "res://" + p if p is String and p != "" else ""


## Why a way is unanswered ("" if it is not).
func unanswered(way: String) -> String:
	var p: Variant = _ways.get(way, "")
	return str(p.unanswered) if p is Dictionary else ""


## Names of the named points farther than limit_m from `from` (sorted), e.g. what a building draw distance leaves out.
func points_beyond(from: Vector2, limit_m: float) -> Array:
	var out: Array = points.keys().filter(func(k: String) -> bool: return points[k].distance_to(from) > limit_m)
	out.sort()
	return out
