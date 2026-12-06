extends GutTest
## One list of credits feeds both CREDITS.md and the in-game credits panel, so a player of the web
## build (which ships no Markdown) sees every attribution the licenses ask for.

const VEGETATION := "Vegetation: San Mateo County and San Francisco Fine Scale Vegetation Map (2018), Golden Gate National Parks Conservancy, National Park Service, Tukman Geospatial, Aerial Information Systems; CC BY 4.0"


func test_credits_md_is_generated_from_the_list() -> void:
	var on_disk := FileAccess.get_file_as_string("res://CREDITS.md")
	assert_eq(on_disk, Credits.markdown(), "CREDITS.md is stale: run godot --headless -s scripts/make_credits.gd")


## The rights record wraps its lines; word for word means the same words, whatever the line breaks.
func test_the_vegetation_credit_is_word_for_word_the_rights_record() -> void:
	var regex := RegEx.create_from_string("\\s+")
	var record := regex.sub(FileAccess.get_file_as_string("res://data/SOURCES.md"), " ", true)
	assert_true(record.contains(VEGETATION))
	assert_true(Credits.plain_text().contains(VEGETATION))


func test_the_panel_names_every_source_the_licenses_ask_for() -> void:
	var text := Credits.plain_text()
	for needle in [
		"\"Road Bike\" by vinish.dev", "https://creativecommons.org/licenses/by/4.0/", "Modified",
		"Quaternius", "CC0",
		"(c) OpenStreetMap contributors", "https://www.openstreetmap.org/copyright",
		"https://opendatacommons.org/licenses/odbl/1-0/", "data/",
		"3D Elevation Program", "lidar", "NAIP", "San Francisco Street Tree List", "PDDL",
		"Godot Engine",
	]:
		assert_true(text.contains(needle), needle)


func test_the_panel_carries_godots_license_and_third_party_notices() -> void:
	var text := Credits.panel_text()
	assert_true(text.contains(Credits.plain_text()))
	assert_true(text.contains("This game uses Godot Engine, available under the following license:"))
	assert_true(text.contains(Engine.get_license_text()))
	var info := Engine.get_license_info()
	for name in info:
		assert_true(text.contains(info[name]), "license text of %s" % name)
	for component in Engine.get_copyright_info():
		assert_true(text.contains(component.name), component.name)


func test_the_osm_line_for_screens() -> void:
	assert_eq(Credits.OSM_LINE, "Map data (c) OpenStreetMap contributors")
