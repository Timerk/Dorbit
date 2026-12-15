extends RefCounted
## Tests save settings, HUD layouts and pilot files under user://. Run directly
## with the normal APPDATA, they would overwrite the developer's real profile,
## so test bases call guard() first. tools/check-game.py gives every group a
## temporary profile; other runners set DORBIT_TEST_PROFILE=isolated once they
## have pointed APPDATA and XDG_DATA_HOME somewhere disposable.


static func isolated() -> bool:
	var roots: Array[String] = []
	for variable: String in ["TEMP", "TMP", "TMPDIR"]:
		roots.append(OS.get_environment(variable))
	return isolated_path(ProjectSettings.globalize_path("user://"), roots, OS.get_environment("DORBIT_TEST_PROFILE"))


## True when the runner declared the profile isolated or user_dir lies inside a
## temporary directory.
static func isolated_path(user_dir: String, temp_roots: Array[String], declared: String) -> bool:
	if declared == "isolated":
		return true
	var user := normalized(user_dir)
	for root: String in temp_roots + ["/tmp"]:
		var prefix := normalized(root).trim_suffix("/")
		if not prefix.is_empty() and user.begins_with(prefix + "/"):
			return true
	return false


static func normalized(path: String) -> String:
	return path.replace("\\", "/").to_lower()


## Quits with an error unless user:// lies in a temporary or declared profile.
static func guard(tree: SceneTree) -> bool:
	if isolated():
		return true
	printerr("ERROR: Refusing to run against the real profile at %s. Run tests through tools/check-game.py, or point APPDATA and XDG_DATA_HOME at a temporary directory." % ProjectSettings.globalize_path("user://"))
	tree.quit(1)
	return false


## A process frame can be much shorter than a Dummy audio block. Let the
## mixer consume pending stops and retire the playbacks before freeing Godot.
static func drain_audio(tree: SceneTree) -> void:
	if "--mix-audio" not in OS.get_cmdline_user_args() or AudioServer.get_driver_name() != "Dummy":
		return
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 0.5
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, tap)
	var until := Time.get_ticks_msec() + 1000
	while tap.get_frames_available() < AudioServer.get_mix_rate() * 0.2 and Time.get_ticks_msec() < until:
		await tree.process_frame
	AudioServer.remove_bus_effect(0, slot)
