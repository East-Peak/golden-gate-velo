class_name Look
extends RefCounted
## The one place surface looks are made. Everything in the scene asks for its material here, so the
## look agent can swap in the cel shader by changing these functions and nothing else.

static var _cache := {}


## A flat-colored opaque material.
static func material(color: Color) -> Material:
	var key := color.to_html()
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 1.0
		_cache[key] = m
	return _cache[key]


## For meshes that carry their own color per vertex (terrain, ribbons).
static func vertex_color_material() -> Material:
	if not _cache.has("vertex"):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 1.0
		_cache["vertex"] = m
	return _cache["vertex"]
