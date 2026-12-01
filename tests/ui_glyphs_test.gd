extends SceneTree
## Every character in UI string literals must come from Rajdhani or its bundled
## symbol fallback: browsers have no system fonts to fill the gaps.

const SOURCES := ["res://scripts", "res://scenes"]

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	run()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run() -> void:
	for font: FontFile in [StationUi.FONT, StationUi.BOLD]:
		check(font.fallbacks.has(StationUi.SYMBOLS), "%s falls back to the bundled symbols" % font.resource_path.get_file())
	# Godot sizes lines by the tallest font in the chain, so the fallback must
	# not change Rajdhani's ascent or descent on desktop.
	for font: FontFile in [StationUi.FONT, StationUi.BOLD]:
		var plain := FontFile.new()
		plain.data = FileAccess.get_file_as_bytes(font.resource_path)
		for pixels in [12, 14, 18, 24, 56]:
			check(is_equal_approx(font.get_ascent(pixels), plain.get_ascent(pixels)) and is_equal_approx(font.get_descent(pixels), plain.get_descent(pixels)), "The symbol fallback keeps %s line metrics at %d px" % [font.resource_path.get_file(), pixels])
	check(MainMenu.BOLD == StationUi.BOLD and MainMenu.REGULAR == StationUi.FONT, "The main menu shares the fonts that carry the fallback")
	var glyphs := {}
	for directory: String in SOURCES:
		collect(directory, glyphs)
	# Guards the scan itself: these appear in the main menu, radar and Skylab.
	for expected: String in ["→", "↑", "↓", "●", "○"]:
		check(glyphs.has(expected.unicode_at(0)), "The scan finds UI glyph %s" % expected)
	for code: int in glyphs:
		for font: FontFile in [StationUi.FONT, StationUi.BOLD]:
			check(font.has_char(code) or StationUi.SYMBOLS.has_char(code), "U+%04X %s (%s) renders without system fonts in %s" % [code, String.chr(code), glyphs[code], font.resource_path.get_file()])
	check(not StationUi.SYMBOLS.has_char("A".unicode_at(0)), "The symbol subset leaves Latin text to Rajdhani")
	print("UI glyphs: %d non-ASCII characters, %d checks, %d failures" % [glyphs.size(), checks, failures])
	quit(1 if failures else 0)


func collect(directory: String, glyphs: Dictionary) -> void:
	for child: String in DirAccess.get_directories_at(directory):
		collect(directory.path_join(child), glyphs)
	for file: String in DirAccess.get_files_at(directory):
		if file.get_extension() in ["gd", "tscn"]:
			var lines := FileAccess.get_file_as_string(directory.path_join(file)).split("\n")
			for number in lines.size():
				for code: int in string_glyphs(lines[number]):
					glyphs[code] = "%s:%d" % [file, number + 1]


## Non-ASCII characters inside string literals, skipping comments.
static func string_glyphs(line: String) -> Array[int]:
	var result: Array[int] = []
	var quote := ""
	var index := 0
	while index < line.length():
		var character := line[index]
		if quote.is_empty():
			if character == "#":
				break
			if character == "\"" or character == "'":
				quote = character
		elif character == "\\":
			index += 1
		elif character == quote:
			quote = ""
		elif character.unicode_at(0) > 127:
			result.append(character.unicode_at(0))
		index += 1
	return result
