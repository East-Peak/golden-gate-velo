class_name Surface
extends RefCounted
## What the wheels are on. Paved is road and parking; the rest is off-road.

enum Kind { PAVED, GRASS, SAND, WOOD, WATER }


static func from_area_kind(kind: String) -> Kind:
	match kind:
		"sand":
			return Kind.SAND
		"wood":
			return Kind.WOOD
		"water":
			return Kind.WATER
		"parking", "paved":
			return Kind.PAVED
		_:
			return Kind.GRASS


static func is_paved(kind: Kind) -> bool:
	return kind == Kind.PAVED
