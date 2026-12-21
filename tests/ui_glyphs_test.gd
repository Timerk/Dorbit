extends SceneTree
## Every character in UI string literals must come from Rajdhani or its bundled
## symbol fallback: browsers have no system fonts to fill the gaps. The scan
## covers literal and escaped characters in script and scene strings, including
## multiline ones. Text built from character codes at runtime is outside it;
## the project has no translations.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const SOURCES := ["res://scripts", "res://scenes"]

var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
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
	var sample := "var a := \"\\u2603\" # skipped ☂\nvar b := \"\"\"first\nsecond ★\"\"\"\nvar c := 'it\\'s ✓'\n"
	var found := string_glyphs(sample)
	check(found.get(0x2603) == 1 and found.get(0x2605) == 3 and found.get(0x2713) == 4 and not found.has(0x2602),
		"The scan decodes escapes, follows multiline strings and skips comments: %s" % [found])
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
			var found := string_glyphs(FileAccess.get_file_as_string(directory.path_join(file)))
			for code: int in found:
				glyphs[code] = "%s:%d" % [file, found[code]]


## Non-ASCII characters inside string literals, mapped to the line they first
## appear on. Comments are skipped, triple-quoted strings may span lines, and
## \uXXXX or \UXXXXXX escapes count as the characters they encode.
static func string_glyphs(text: String) -> Dictionary:
	var result := {}
	var quote := ""
	var line := 1
	var index := 0
	while index < text.length():
		var character := text[index]
		if character == "\n":
			line += 1
			# A single-quoted string cannot continue past its line.
			if quote.length() == 1:
				quote = ""
			index += 1
		elif quote.is_empty():
			if character == "#":
				var end := text.find("\n", index)
				index = text.length() if end < 0 else end
			elif character == "\"" or character == "'":
				quote = character.repeat(3) if text.substr(index, 3) == character.repeat(3) else character
				index += quote.length()
			else:
				index += 1
		elif character == "\\":
			var marker := text.substr(index + 1, 1)
			var digits := 4 if marker == "u" else (6 if marker == "U" else 0)
			var hex := text.substr(index + 2, digits)
			if digits > 0 and hex.length() == digits and hex.is_valid_hex_number():
				var code := hex.hex_to_int()
				if code > 127 and not result.has(code):
					result[code] = line
				index += 2 + digits
			else:
				index += 2
		elif text.substr(index, quote.length()) == quote:
			index += quote.length()
			quote = ""
		else:
			var code := character.unicode_at(0)
			if code > 127 and not result.has(code):
				result[code] = line
			index += 1
	return result
