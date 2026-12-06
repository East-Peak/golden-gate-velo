class_name Credits
extends RefCounted
## The one list of credits. CREDITS.md is generated from it (scripts/make_credits.gd; a test fails
## when they disagree) and the in-game credits panel shows it, followed by Godot Engine's license and
## the notices of the third-party code inside the engine, read from the engine itself.

const OSM_LINE := "Map data (c) OpenStreetMap contributors"
const INTRO := "Third-party work used in Golden Gate Velo. Rights details are in data/SOURCES.md."
const ENTRIES: Array[Dictionary] = [
	{
		"title": "Road bike model",
		"lines": [
			"\"Road Bike\" by vinish.dev (https://vinish.dev/free-3d-models/), licensed CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/).",
			"Modified: resized to the game's rider fit, split into parts, simplified, recolored; cockpit, chainrings and front derailleur cage rebuilt (tools/assets/process_bike.py).",
		],
	},
	{
		"title": "Rider body",
		"lines": [
			"Universal Base Characters by Quaternius (https://quaternius.com), CC0 1.0. Credited with thanks, not by obligation.",
		],
	},
	{
		"title": "Map data",
		"lines": [
			"(c) OpenStreetMap contributors (https://www.openstreetmap.org/copyright), available under the Open Database License 1.0 (https://opendatacommons.org/licenses/odbl/1-0/).",
			"The roads, buildings, ground areas and route derived from it are in the data/ folder of the game's repository (https://github.com/East-Peak/golden-gate-velo), under the same license.",
		],
	},
	{
		"title": "Vegetation",
		"lines": [
			"Vegetation: San Mateo County and San Francisco Fine Scale Vegetation Map (2018), Golden Gate National Parks Conservancy, National Park Service, Tukman Geospatial, Aerial Information Systems; CC BY 4.0",
			"License: https://creativecommons.org/licenses/by/4.0/. Used to name tree stands and ground cover.",
		],
	},
	{
		"title": "Elevation and trees",
		"lines": [
			"U.S. Geological Survey, 3D Elevation Program (3DEP): elevation, and lidar (collection CA_SanFrancisco_1_B23, 2023) for every tree's position and size. Public domain.",
		],
	},
	{
		"title": "Ground cover reference",
		"lines": [
			"USDA Farm Service Agency, National Agriculture Imagery Program (NAIP) 2023, used only as a reference to classify ground cover; the imagery is not shipped. Public domain.",
		],
	},
	{
		"title": "Street trees",
		"lines": [
			"San Francisco Street Tree List, San Francisco Public Works, via DataSF (https://data.sf.gov), ODC Public Domain Dedication and License 1.0 (PDDL). Credited as a courtesy.",
		],
	},
	{
		"title": "Engine",
		"lines": [
			"Made with Godot Engine (https://godotengine.org), MIT license (https://godotengine.org/license). The in-game credits panel (C) shows the engine's license text and the notices of the third-party code inside it.",
		],
	},
]


static func markdown() -> String:
	var out := "# Credits\n\n" + INTRO.replace("data/SOURCES.md", "[data/SOURCES.md](data/SOURCES.md)")
	out += " This file is generated from `game/rules/credits.gd`, which also fills the in-game credits panel.\n"
	for entry in ENTRIES:
		out += "\n## %s\n\n" % entry.title
		for line in entry.lines:
			out += "- %s\n" % line
	return out


static func plain_text() -> String:
	var out := INTRO + "\n"
	for entry in ENTRIES:
		out += "\n%s\n" % str(entry.title).to_upper()
		for line in entry.lines:
			out += "%s\n" % line
	return out


## Everything the panel shows: the list, then Godot's license, then the engine's third-party notices.
static func panel_text() -> String:
	var out := plain_text()
	out += "\nGODOT ENGINE\nThis game uses Godot Engine, available under the following license:\n\n"
	out += Engine.get_license_text() + "\n"
	out += "\nTHIRD-PARTY CODE IN GODOT ENGINE\n"
	for component in Engine.get_copyright_info():
		out += "\n%s\n" % component.name
		for part in component.parts:
			out += "%s (%s)\n" % ["; ".join(part.copyright), part.license]
	var licenses := Engine.get_license_info()
	for name in licenses:
		out += "\n%s\n%s\n" % [name, licenses[name]]
	return out
