extends SceneTree
## Bundle the engine, dependency and font notices with client or server exports.

## Bundled fonts and their licences, as [component, licence file].
const FONTS := [
	["Rajdhani (assets/ui/fonts/Rajdhani-*.ttf)", "res://assets/ui/fonts/OFL.txt"],
	["Noto Sans Math, symbol subset (assets/ui/fonts/NotoSansMath-UiSymbols.ttf)", "res://assets/ui/fonts/NotoSansMath-OFL.txt"],
]


func _initialize() -> void:
	var path := "res://build/windows/THIRD_PARTY_NOTICES.txt"
	if not OS.get_cmdline_user_args().is_empty():
		path = OS.get_cmdline_user_args()[0]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Could not write third-party notices")
		quit(1)
		return
	file.store_string("Godot Engine\n\n" + Engine.get_license_text())
	file.store_string("\n\nThird-party components\n\n" + JSON.stringify(Engine.get_copyright_info(), "  "))
	file.store_string("\n\nLicense texts\n\n" + JSON.stringify(Engine.get_license_info(), "  "))
	file.store_string("\n\nFonts")
	for font: Array in FONTS:
		file.store_string("\n\n%s\n\n%s" % [font[0], FileAccess.get_file_as_string(font[1]).strip_edges()])
	file.store_string("\n")
	file.close()
	quit()
