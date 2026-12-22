extends SceneTree
## tests/test_profile.gd keeps tests away from a developer's real user:// profile.

const TestProfile := preload("res://tests/test_profile.gd")

var failures: int = 0


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	# Windows reports TEMP with backslashes.
	var temp: Array[String] = ["C:/Users/pilot/AppData/Local/Temp".replace("/", char(92))]
	var real := "C:/Users/pilot/AppData/Roaming/Godot/app_userdata/Dorbit"
	check(not TestProfile.isolated_path(real, temp, ""), "The real Windows profile is not isolated")
	check(TestProfile.isolated_path("c:/users/pilot/appdata/local/temp/dorbit-checks-1/group/Godot/app_userdata/Dorbit", temp, ""), "A profile under TEMP is isolated, whatever the case and separators")
	check(not TestProfile.isolated_path("C:/Users/pilot/AppData/Local/TempOther/Godot/app_userdata/Dorbit", temp, ""), "A sibling of TEMP is not isolated")
	check(TestProfile.isolated_path("/tmp/dorbit-checks-1/godot/app_userdata/Dorbit", [], ""), "A profile under /tmp is isolated")
	check(not TestProfile.isolated_path("/home/pilot/.local/share/godot/app_userdata/Dorbit", ["", "/tmp/"], ""), "The real Linux profile is not isolated, and an empty TEMP matches nothing")
	check(TestProfile.isolated_path(real, temp, "isolated"), "A runner can declare its own isolated profile")
	# This run itself must come from an isolated runner.
	check(TestProfile.isolated(), "The test runner provides an isolated profile")
	print("Test profile: %d failures" % failures)
	quit(1 if failures else 0)
