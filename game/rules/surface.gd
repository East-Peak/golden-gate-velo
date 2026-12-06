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


## A ground cover code (GroundMask.Cover, as in cover.bin) as what the wheels are on.
static func from_cover(code: int) -> Kind:
	match code:
		GroundMask.Cover.SAND:
			return Kind.SAND
		GroundMask.Cover.WOOD:
			return Kind.WOOD
		GroundMask.Cover.WATER:
			return Kind.WATER
		GroundMask.Cover.PAVED:
			return Kind.PAVED
		_:
			return Kind.GRASS


static func is_paved(kind: Kind) -> bool:
	return kind == Kind.PAVED
