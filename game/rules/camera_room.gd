class_name CameraRoom
extends RefCounted
## Where the chase camera may be at a point: (lowest y, highest y). Inside a tunnel's bore, when
## the rider is down at that tunnel's floor, between its floor and the bore's ceiling (TunnelRoof)
## by the clearance; anywhere
## else above the ground (and above the deck the rider is on, if any), with no ceiling. So a camera
## still outside a mouth stays over the hill, never inside it, while the rider rides in.

const REACH_M := 20.0  # tunnel corridors looked for around the camera (wider than any half width)


## rider_y: the rider's surface; deck_y: the bridge deck the rider is on (-INF on the ground or in a tunnel).
static func bounds(route: Route, hf: HeightField, p: Vector2, rider_y: float, clear_h: float, min_clear: float, clearance: float, deck_y: float = -INF) -> Vector2:
	for hit in route.structures_within(p.x, p.y, REACH_M):
		var road := route.road(hit.road_id)
		if Route.level_of(road) != "tunnel" or not TunnelCut.inside(road, p):
			continue
		var at := RoadSurface.project(road, p)
		var floor_y: float = at.y
		if absf(rider_y - floor_y) < TunnelRoof.clear_of(road, clear_h):
			var ceilings := TunnelRoof.ceilings(road, hf, clear_h, min_clear)
			var ceiling := lerpf(ceilings[at.segment], ceilings[at.segment + 1], at.t)
			return Vector2(floor_y + clearance, ceiling - clearance)
	return Vector2(maxf(hf.height_at(p.x, p.y), deck_y) + clearance, INF)
