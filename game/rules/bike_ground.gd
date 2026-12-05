class_name BikeGround
extends RefCounted
## What the ground under the bike is doing: grade is rise over run along the heading.

var grade: float = 0.0
var surface: Surface.Kind = Surface.Kind.PAVED


static func make(grade_: float, surface_: Surface.Kind = Surface.Kind.PAVED) -> BikeGround:
	var g := BikeGround.new()
	g.grade = grade_
	g.surface = surface_
	return g
