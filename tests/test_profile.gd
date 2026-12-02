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
