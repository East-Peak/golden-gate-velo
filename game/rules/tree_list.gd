class_name TreeList
extends RefCounted
## The real trees of a place (data/<place>/trees.json, made by the ingest from lidar and tree
## inventories): position, measured height and crown width, model kind, source and species.
## Nothing here invents a tree. instance_scale() is the contract with the tree models: a model of
## nominal size (crown width, height) is stretched across by crown / nominal crown and up by
## height / nominal height.

var x := PackedFloat32Array()
var z := PackedFloat32Array()
var height_m := PackedFloat32Array()
var crown_m := PackedFloat32Array()
var _kind := PackedByteArray()
var _source := PackedByteArray()
var _species := PackedInt32Array()
var _kinds: Array = []
var _sources: Array = []
var _species_names: Array = []


static func load_dir(dir: String) -> TreeList:
	var path := dir.path_join("trees.json")
	if not FileAccess.file_exists(path):
		return TreeList.new()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return from_dict(data) if data is Dictionary else TreeList.new()


static func from_dict(d: Dictionary) -> TreeList:
	var t := TreeList.new()
	t._kinds = d.kinds
	t._sources = d.sources
	t._species_names = d.get("species", [])
	var col := {}
	for i in d.columns.size():
		col[d.columns[i]] = i
	var rows: Array = d.trees
	for r in rows:
		t.x.append(r[col.x])
		t.z.append(r[col.z])
		t.height_m.append(r[col.height_m])
		t.crown_m.append(r[col.crown_m])
		t._kind.append(int(r[col.kind]))
		t._source.append(int(r[col.source]))
		t._species.append(int(r[col.species]))
	return t


func size() -> int:
	return x.size()


func position(i: int) -> Vector2:
	return Vector2(x[i], z[i])


func kind_name(i: int) -> String:
	return _kinds[_kind[i]]


func source_name(i: int) -> String:
	return _sources[_source[i]]


func species_name(i: int) -> String:
	return "" if _species[i] < 0 else _species_names[_species[i]]


## Instance scale (across, up) that turns a model of `nominal` (crown width, height) into this tree.
static func instance_scale(tree_height_m: float, tree_crown_m: float, nominal: Vector2) -> Vector2:
	return Vector2(tree_crown_m / nominal.x, tree_height_m / nominal.y)
