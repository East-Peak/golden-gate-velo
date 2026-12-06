class_name FacadeStyle
extends RefCounted
## The facade rule table: a building's neighborhood (the assessor's), year built, height and stories,
## street frontage and use become a facade description. Deterministic from the building's id: the id
## seeds the choices a real street varies (bay shape, roof line, colors), so neighbors differ the way
## real ones do and the same building always dresses the same.
##
## Description keys:
##   family, era, kind ("residential" | "commercial"), year_from_data, stories_from_data
##   floors, ground_h, floor_h, roof_zone_h  (ground_h + (floors - 1) * floor_h + roof_zone_h = height)
##   ground: "garage" | "garages" | "storefront" | "lobby"; module_w: one lot's frontage
##   windows: "double_hung" | "picture" | "punched" | "ribbon" | "curtain"; win_w, win_h, sill_h, pitch
##   bay: "angled" | "square" | "none"; bay_w, bay_depth
##   cornice: "heavy" | "bracketed" | "tile_pent" | "parapet" | "none"; cornice_h, cornice_depth
##   material: "stucco" | "wood" | "brick" | "stone" | "terracotta" | "glass"; wall, trim, accent, glass (Color)
##   base_floors: masonry's distinct base (0, 1 or 2 floors, painted in a darker stone); seed: for layout variety

const RICHMOND_HOODS := ["Richmond", "Lake Street", "Sea Cliff", "Jordan Park", "Laurel Heights"]
const MARINA_HOODS := ["Marina", "Cow Hollow"]
const DOWNTOWN_HOODS := ["Financial District", "South of Market", "Downtown", "Union Square", "Chinatown",
	"Rincon Hill", "South Beach", "Tenderloin", "Mission Bay", "Van Ness/Civic Center", "Yerba Buena"]
## Era starts (year built).
const EDWARDIAN_FROM := 1906
const INTERWAR_FROM := 1920
const MIDCENTURY_FROM := 1946
const MODERN_FROM := 1976
## Assumed years where the roll has none.
const DEFAULT_YEAR := {"marina": 1927, "richmond": 1925, "downtown": 1910, "city": 1910}
const DOWNTOWN_TALL_M := 60.0  # a downtown building this tall with no year is taken as modern
const DOWNTOWN_TALL_YEAR := 1980
## Downtown masonry by era, [brick, stone] shares (the rest terracotta): the 1906-15 rebuild was mostly brick
## (its hotels all brick), the 1920s mostly cream terracotta.
const DOWNTOWN_MATERIAL_ODDS := {"victorian": [0.6, 0.3], "edwardian": [0.6, 0.25], "interwar": [0.15, 0.3]}

## Floor heights by kind and era: [ground, upper].
const RESIDENTIAL_FLOORS := {"victorian": [3.2, 3.6], "edwardian": [3.0, 3.3], "interwar": [2.8, 3.0],
	"midcentury": [2.7, 2.75], "modern": [3.0, 3.0]}
const COMMERCIAL_FLOORS := {"victorian": [4.8, 3.9], "edwardian": [4.8, 3.8], "interwar": [4.6, 3.7],
	"midcentury": [4.4, 3.6], "modern": [5.5, 3.9]}
const MIN_FLOOR_M := 2.6
const MAX_FLOOR_M := 4.6
const STORIES_SLACK := 1  # a roll story count this close to the height's own count is believed

const LOT_M := 7.62  # San Francisco's 25 ft lot
const NARROW_FOR_BAY_M := 4.0
## Prewar masonry windows: [width, height, sill, pitch] (m). Small and deep-set in wide bays.
const MASONRY_WINDOW := [1.2, 1.9, 0.9, 3.7]
const TALL_BASE_FLOORS := 8      # a masonry block this many floors high gets a two-floor base
const TRIM_APART := 0.12         # trim differs from its wall by at least this (sum of rgb differences)
const WIDE_APARTMENT_M := 14.0
const WIDE_APARTMENT_UNITS := 6
const CURTAIN_FROM_YEAR := 1960
const CURTAIN_MIN_M := 25.0
const LOBBY_MIN_M := 40.0
const APARTMENT_LOBBY_FLOORS := 6

## windows: [win_w, win_h, sill_h, pitch] (m). Curtain and ribbon heights follow the floor.
const WINDOWS := {"double_hung": [0.95, 1.65, 0.8, 1.55], "picture": [2.3, 1.5, 0.8, 2.9],
	"punched": [1.25, 2.0, 0.8, 2.0], "ribbon": [1.3, 1.4, 0.9, 1.5], "curtain": [1.5, 0.0, 0.0, 1.5]}
const CURTAIN_SPANDREL_M := 0.9
## bay: [width, depth] (m).
const BAYS := {"angled": [3.4, 0.8], "square": [3.0, 0.7]}
## cornice: [zone height, projection] (m). The zone is the top of the wall above the last floor.
const CORNICES := {"heavy": [1.5, 1.0], "bracketed": [0.9, 0.55], "tile_pent": [0.9, 0.6],
	"parapet": [0.6, 0.12], "none": [0.25, 0.0]}

## Palettes, sRGB, from what these streets look like: [walls], [trims], [accents (garage and entry doors)].
const PALETTES := {
	"marina_stucco": [
		[Color(0.90, 0.86, 0.76), Color(0.88, 0.78, 0.72), Color(0.92, 0.82, 0.68), Color(0.92, 0.91, 0.87),
		 Color(0.80, 0.76, 0.66), Color(0.72, 0.73, 0.71), Color(0.76, 0.81, 0.74), Color(0.62, 0.45, 0.37),
		 Color(0.85, 0.71, 0.63), Color(0.84, 0.80, 0.70)],
		[Color(0.95, 0.94, 0.90), Color(0.52, 0.36, 0.26), Color(0.30, 0.34, 0.30), Color(0.70, 0.66, 0.56),
		 Color(0.36, 0.38, 0.42)],
		[Color(0.93, 0.92, 0.88), Color(0.48, 0.33, 0.22), Color(0.27, 0.32, 0.28), Color(0.62, 0.58, 0.50)]],
	"richmond_stucco": [
		[Color(0.86, 0.82, 0.66), Color(0.80, 0.80, 0.70), Color(0.70, 0.75, 0.66), Color(0.62, 0.66, 0.60),
		 Color(0.70, 0.67, 0.55), Color(0.78, 0.72, 0.62), Color(0.68, 0.69, 0.70), Color(0.82, 0.74, 0.70),
		 Color(0.90, 0.89, 0.84), Color(0.74, 0.70, 0.64)],
		[Color(0.94, 0.93, 0.89), Color(0.55, 0.45, 0.35), Color(0.36, 0.38, 0.40), Color(0.80, 0.76, 0.66),
		 Color(0.48, 0.52, 0.48)],
		[Color(0.94, 0.93, 0.90), Color(0.52, 0.38, 0.26), Color(0.40, 0.42, 0.44), Color(0.72, 0.70, 0.66)]],
	"midcentury_stucco": [
		[Color(0.80, 0.85, 0.80), Color(0.88, 0.80, 0.76), Color(0.80, 0.83, 0.87), Color(0.90, 0.88, 0.80),
		 Color(0.74, 0.74, 0.72), Color(0.84, 0.80, 0.70), Color(0.68, 0.72, 0.70), Color(0.93, 0.92, 0.89)],
		[Color(0.96, 0.96, 0.94), Color(0.55, 0.55, 0.53), Color(0.40, 0.33, 0.27)],
		[Color(0.95, 0.95, 0.93), Color(0.58, 0.60, 0.62), Color(0.45, 0.36, 0.28)]],
	"edwardian_wood": [
		[Color(0.88, 0.87, 0.82), Color(0.70, 0.74, 0.76), Color(0.74, 0.76, 0.66), Color(0.86, 0.80, 0.68),
		 Color(0.62, 0.64, 0.66), Color(0.80, 0.74, 0.70)],
		[Color(0.96, 0.95, 0.92), Color(0.30, 0.32, 0.34)],
		[Color(0.35, 0.25, 0.20), Color(0.95, 0.94, 0.90), Color(0.24, 0.30, 0.36)]],
	"downtown_brick": [
		[Color(0.42, 0.33, 0.29), Color(0.48, 0.38, 0.33), Color(0.38, 0.32, 0.30), Color(0.45, 0.40, 0.36)],
		[Color(0.66, 0.64, 0.60), Color(0.60, 0.58, 0.55)],
		[Color(0.16, 0.16, 0.16)]],
	"downtown_stone": [
		[Color(0.48, 0.46, 0.43), Color(0.42, 0.41, 0.40), Color(0.50, 0.48, 0.45), Color(0.36, 0.36, 0.37)],
		[Color(0.74, 0.72, 0.68), Color(0.34, 0.34, 0.34)],
		[Color(0.14, 0.14, 0.14)]],
	"downtown_terracotta": [
		[Color(0.78, 0.74, 0.67), Color(0.74, 0.70, 0.62), Color(0.80, 0.78, 0.72)],
		[Color(0.62, 0.60, 0.56), Color(0.92, 0.90, 0.85)],
		[Color(0.16, 0.16, 0.16)]],
	"downtown_modern": [
		[Color(0.26, 0.28, 0.31), Color(0.38, 0.37, 0.36), Color(0.52, 0.51, 0.49), Color(0.30, 0.33, 0.37),
		 Color(0.60, 0.56, 0.53)],
		[Color(0.50, 0.51, 0.53), Color(0.18, 0.19, 0.21)],
		[Color(0.13, 0.14, 0.16)]],
	"city": [
		[Color(0.82, 0.86, 0.87), Color(0.91, 0.83, 0.75), Color(0.86, 0.88, 0.80), Color(0.92, 0.89, 0.78),
		 Color(0.87, 0.80, 0.82), Color(0.92, 0.92, 0.90)],
		[Color(0.96, 0.95, 0.92)],
		[Color(0.94, 0.93, 0.90), Color(0.45, 0.35, 0.27)]],
}
## Glass: [modern curtain wall tints], [punched and residential windows].
const CURTAIN_GLASS := [Color(0.20, 0.24, 0.27), Color(0.24, 0.26, 0.27), Color(0.17, 0.19, 0.22), Color(0.28, 0.31, 0.33)]
const WINDOW_GLASS := Color(0.12, 0.13, 0.14)
const WALL_JITTER := 0.07  # brightness spread between neighbors painted from the same color


static func family(hood: Variant) -> String:
	if hood == null:
		return "city"
	var h := str(hood)
	for list_family in [[MARINA_HOODS, "marina"], [RICHMOND_HOODS, "richmond"], [DOWNTOWN_HOODS, "downtown"]]:
		for name: String in list_family[0]:
			if h.contains(name):
				return list_family[1]
	return "city"


static func era(year: int) -> String:
	if year < EDWARDIAN_FROM:
		return "victorian"
	if year < INTERWAR_FROM:
		return "edwardian"
	if year < MIDCENTURY_FROM:
		return "interwar"
	if year < MODERN_FROM:
		return "midcentury"
	return "modern"


## b: a building record (id, height_m, year_built, stories, units, use, hood; unknowns null).
## frontage_m: how much of it faces a street.
static func describe(b: Dictionary, frontage_m: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(b.get("id", "")))
	var d := {}
	var height := float(b.get("height_m", 8.0))
	d.family = family(b.get("hood"))
	d.seed = rng.randi() % 100000
	d.year_from_data = b.get("year_built") != null
	var year: int = int(b.year_built) if d.year_from_data else DEFAULT_YEAR[d.family]
	if not d.year_from_data and d.family == "downtown" and height >= DOWNTOWN_TALL_M:
		year = DOWNTOWN_TALL_YEAR
	d.era = era(year)
	var use := str(b.get("use", "")) if b.get("use") != null else ""
	d.kind = "commercial" if (use.contains("Commercial") or use.contains("Office") or use.contains("Hotel") or use.contains("Industrial") or use.contains("Government")) else "residential"
	_cornice(d, rng, year, height)
	_floors(d, b, height)
	_ground(d, b, frontage_m, height)
	_windows(d, year, height)
	_bay(d, rng, frontage_m)
	_palette(d, rng, use.contains("Hotel"))
	_masonry(d)
	return d


## A curtain-wall tower is glazed on every side; masonry blocks and houses keep blank lot-line walls.
static func all_sides(d: Dictionary) -> bool:
	return d.windows == "curtain"


static func _apart(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > TRIM_APART


## Prewar downtown masonry: small deep-set windows in wide bays over a one- or two-floor base.
static func _masonry(d: Dictionary) -> void:
	d.base_floors = 0
	if d.material not in ["brick", "stone", "terracotta"]:
		return
	d.base_floors = 2 if d.floors >= TALL_BASE_FLOORS else 1
	if d.windows == "punched":
		d.win_w = MASONRY_WINDOW[0]
		d.win_h = minf(MASONRY_WINDOW[1], d.floor_h - 1.2)
		d.sill_h = MASONRY_WINDOW[2]
		d.pitch = MASONRY_WINDOW[3]


static func _cornice(d: Dictionary, rng: RandomNumberGenerator, year: int, height: float) -> void:
	var c := "parapet"
	var curtain: bool = d.kind == "commercial" and year >= CURTAIN_FROM_YEAR and height >= CURTAIN_MIN_M
	if curtain:
		c = "none"
	elif d.kind == "commercial" and d.era in ["victorian", "edwardian", "interwar"] and d.family == "downtown":
		c = "heavy"
	elif d.era in ["victorian", "edwardian"]:
		c = "bracketed"
	elif d.era == "interwar":
		var pent_share := 0.5 if d.family == "marina" else 0.3
		c = "tile_pent" if rng.randf() < pent_share else "parapet"
	d.cornice = c
	d.cornice_h = CORNICES[c][0]
	d.cornice_depth = CORNICES[c][1]


static func _floors(d: Dictionary, b: Dictionary, height: float) -> void:
	var table: Dictionary = COMMERCIAL_FLOORS if d.kind == "commercial" else RESIDENTIAL_FLOORS
	var ground: float = table[d.era][0]
	var upper: float = table[d.era][1]
	var roof: float = d.cornice_h
	var rest := height - roof - ground
	var estimate := 1 + maxi(0, roundi(rest / upper))
	var floors := estimate
	d.stories_from_data = false
	var stories := int(b.stories) if b.get("stories") != null else 0
	# A residential roll often counts the living floors over the garage, not the garage itself.
	var readings := [stories, stories + 1] if d.kind == "residential" else [stories]
	for n: int in readings:
		if d.stories_from_data or stories < 1 or absi(n - estimate) > STORIES_SLACK:
			continue
		var fh := rest / maxf(n - 1, 1)
		if n == 1 or (fh >= MIN_FLOOR_M and fh <= MAX_FLOOR_M):
			floors = n
			d.stories_from_data = true
	if floors <= 1 or rest <= 0.0:
		floors = 1
		ground = clampf(height - roof, 2.0, height)
		roof = height - ground
		d.floor_h = upper
	else:
		d.floor_h = rest / (floors - 1)
	d.floors = floors
	d.ground_h = ground
	d.roof_zone_h = roof


static func _ground(d: Dictionary, b: Dictionary, frontage_m: float, height: float) -> void:
	var units := int(b.units) if b.get("units") != null else 0
	if d.kind == "commercial":
		d.ground = "lobby" if d.era == "modern" and height >= LOBBY_MIN_M else "storefront"
	elif d.floors >= APARTMENT_LOBBY_FLOORS:
		d.ground = "lobby"
	elif units >= WIDE_APARTMENT_UNITS and frontage_m >= WIDE_APARTMENT_M:
		d.ground = "garages"
	else:
		d.ground = "garage"
	d.module_w = LOT_M


static func _windows(d: Dictionary, year: int, height: float) -> void:
	var w := "double_hung"
	if d.kind == "commercial":
		if year >= CURTAIN_FROM_YEAR and height >= CURTAIN_MIN_M:
			w = "curtain"
		elif d.era in ["midcentury", "modern"]:
			w = "ribbon"
		else:
			w = "punched"
	elif d.era in ["midcentury", "modern"]:
		w = "picture"
	d.windows = w
	var spec: Array = WINDOWS[w]
	d.win_w = spec[0]
	d.win_h = spec[1]
	d.sill_h = spec[2]
	d.pitch = spec[3]
	if w == "curtain":
		d.win_h = d.floor_h - CURTAIN_SPANDREL_M
	elif w == "ribbon":
		d.win_h = minf(spec[1], d.floor_h - 1.4)


static func _bay(d: Dictionary, rng: RandomNumberGenerator, frontage_m: float) -> void:
	var bay := "none"
	var roll := rng.randf()
	if d.kind == "residential" and frontage_m >= NARROW_FOR_BAY_M and d.floors >= 2 and d.ground != "lobby":
		match d.era:
			"victorian":
				bay = "angled"
			"edwardian":
				bay = "angled" if roll < 0.6 else "square"
			"interwar":
				if d.family == "richmond":
					bay = "angled"
				elif d.family == "marina":
					bay = "square" if roll < 0.6 else "angled"
				else:
					bay = "angled" if roll < 0.5 else "square"
			"midcentury":
				bay = "square" if roll < 0.5 else "none"
			_:
				bay = "square" if roll < 0.4 else "none"
	d.bay = bay
	d.bay_w = BAYS[bay][0] if bay != "none" else 0.0
	d.bay_depth = BAYS[bay][1] if bay != "none" else 0.0


static func _palette(d: Dictionary, rng: RandomNumberGenerator, hotel: bool) -> void:
	var key := "city"
	if d.windows == "curtain":
		key = "downtown_modern"
		d.material = "glass"
	elif d.kind == "commercial" and d.family == "downtown":
		var r := rng.randf()
		var odds: Array = DOWNTOWN_MATERIAL_ODDS.get(d.era, DOWNTOWN_MATERIAL_ODDS.edwardian)
		key = "downtown_brick" if r < odds[0] else ("downtown_stone" if r < odds[0] + odds[1] else "downtown_terracotta")
		if d.era in ["victorian", "edwardian"] and hotel:
			key = "downtown_brick"
		d.material = key.trim_prefix("downtown_")
	elif d.era in ["victorian", "edwardian"] and d.kind == "residential":
		key = "edwardian_wood"
		d.material = "wood"
	elif d.era == "midcentury" or d.era == "modern":
		key = "midcentury_stucco"
		d.material = "stucco"
	elif d.family == "marina":
		key = "marina_stucco"
		d.material = "stucco"
	elif d.family == "richmond":
		key = "richmond_stucco"
		d.material = "stucco"
	else:
		d.material = "stucco"
	var p: Array = PALETTES[key]
	var base: Color = p[0][rng.randi() % p[0].size()]
	var v := 1.0 + WALL_JITTER * (rng.randf() * 2.0 - 1.0)
	d.wall = Color(clampf(base.r * v, 0, 1), clampf(base.g * v, 0, 1), clampf(base.b * v, 0, 1))
	var pick := rng.randi()
	d.trim = p[1][pick % p[1].size()]
	for k in p[1].size():   # trim stands apart from its wall: the next listed trim that does
		var t: Color = p[1][(pick + k) % p[1].size()]
		if _apart(t, d.wall):
			d.trim = t
			break
	if not _apart(d.trim, d.wall):
		d.trim = (d.trim as Color).darkened(0.3)
	d.accent = p[2][rng.randi() % p[2].size()]
	d.glass = CURTAIN_GLASS[rng.randi() % CURTAIN_GLASS.size()] if d.windows == "curtain" else WINDOW_GLASS
