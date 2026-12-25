extends SceneTree
## Session markers, local crash reports and their redaction. Child processes end
## normally and hard, so the marker is checked against real exits. Headless.

const TestProfile := preload("res://tests/test_profile.gd")
const HEX := "3f7a9c21d04be8563f7a9c21d04be8563f7a9c21d04be8563f7a9c21d04be856"

var passed := 0
var failed := 0


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		printerr("FAIL: " + label)


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--child="):
			await child(argument.get_slice("=", 1))
			return
	eligibility()
	redaction()
	exits()
	report()
	await notice()
	print("Crash reports: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func eligibility() -> void:
	check(CrashReports.eligible("windows", [], false, false), "A desktop game is watched")
	check(not CrashReports.eligible("headless", [], false, false), "Headless runs are not")
	check(not CrashReports.eligible("windows", ["--server"], false, false), "A server is not")
	check(not CrashReports.eligible("windows", [], false, true), "Browser and dedicated server builds are not")
	check(not CrashReports.eligible("windows", [], true, false), "Source runs are not")
	check(CrashReports.eligible("windows", ["--crash-reports"], true, false), "Source runs can opt in")
	check(CrashReports.start(self) == null and not DirAccess.dir_exists_absolute(CrashReports.SESSIONS), "This headless run leaves no marker")
	var boot := FileAccess.get_file_as_string("res://scripts/game_boot.gd")
	check(boot.find("has_feature(\"web\")") < boot.find(".call(\"start\", get_tree())") and boot.find("swap.call_deferred") < boot.find(".call(\"start\", get_tree())"),
		"Boot leaves for servers and browsers before it starts watching")


func redaction() -> void:
	var gone := {
		"open C:\\Users\\Jane Doe\\Desktop\\My Secret Plan\\pilot.json": ["Jane", "Secret", "pilot.json", "Desktop"],
		"at C:/Users/jane/Games (new)/O'Neil/Dorbit.exe": ["jane", "Games", "Neil"],
		"D:\\Private\\x.gd:12 failed": ["Private"],
		"\\\\nas-jane\\share\\saves": ["nas-jane", "saves"],
		"home /home/jane/.local/share/x and": ["jane", "share"],
		"from ~/games/dorbit": ["games"],
		"Connecting to 203.0.113.9:24500 now": ["203.0.113.9", "24500"],
		"peer 192.168.1.20.": ["192.168"],
		"peer [2001:db8::8a2e:370:7334]:24500": ["2001", "7334"],
		"peer fe80::1%eth0 and ::1": ["fe80", "eth0"],
		"peer 2001:db8:1:2:3:4:5:6 lost": ["db8"],
		"Joined play.example-server.net:24500": ["example-server"],
		"see https://user:pw@example.org/a?b=c": ["example", "pw"],
		"file:///C:/Users/jane/x": ["jane"],
		"{\"id\": \"p1\", \"token\": \"abc123\", \"proof\":\"zz\"}": ["abc123", "zz"],
		"pilot_token=hunter2 next": ["hunter2"],
		"digest " + HEX: [HEX],
		"mail jane@example.com": ["jane", "example"],
	}
	for text: String in gone:
		var clean := CrashReports.redact(text)
		for piece: String in gone[text]:
			check(not clean.contains(piece), "\"%s\" is removed from: %s" % [piece, clean])
	for text: String in ["   at: draw_radar (res://scripts/flight_navigation.gd:955)", "ERROR: Condition \"!is_inside_tree()\" is true.",
			"Vulkan 1.3.260 - Forward+ - Using Device #0: AMD - AMD Radeon RX 7600", "Could not save user://settings.cfg",
			"at 12:33:44 in core/object/object.cpp:1023", "   [1] SectorVisuals::laser (res://scripts/sector_visuals.gd:88)",
			"graphics/render_scale = 0.85", "Driver 32.0.21025.1024"]:
		check(CrashReports.redact(text) == text, "Useful lines stay whole: " + CrashReports.redact(text))
	var names: Dictionary[String, String] = {"jane": "<user>", "jane-pc": "<computer>", "play.example": "<address>", "a+b": "<pilot>"}
	check(CrashReports.redact("Jane on JANE-PC joined play.example as a+b; janet stays", names)
		== "<user> on <computer> joined <address> as <pilot>; janet stays", "Known names go in any case, but not inside other words")


func spawn(how: String) -> void:
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/crash_reports_test.gd", "--", "--child=" + how])


func child(how: String) -> void:
	var reports := CrashReports.new()
	reports.begin()
	root.add_child(reports)
	await process_frame
	match how:
		"quit":
			quit()
		"scene":
			change_scene_to_packed(PackedScene.new())
			quit()
		"kill":
			OS.kill(OS.get_process_id())


func exits() -> void:
	check(CrashReports.collect().is_empty() and CrashReports.session_log("333333333333").is_empty(), "A first start has nothing to collect")
	spawn("quit")
	check(DirAccess.get_files_at(CrashReports.SESSIONS).is_empty() and CrashReports.collect().is_empty(), "A normal quit removes its marker")
	check(not DirAccess.dir_exists_absolute(CrashReports.REPORTS), "and writes no report")
	spawn("kill")
	check(DirAccess.get_files_at(CrashReports.SESSIONS).size() == 1, "A killed session leaves its marker")
	# A second copy starts while the first still plays.
	var playing := CrashReports.new()
	playing.begin()
	check(not playing.pending.is_empty(), "The next start finds it and writes a report")
	var text := FileAccess.get_file_as_string(playing.pending.path_join(CrashReports.REPORT_NAME))
	check(text.contains("Engine: Godot 4.") and text.contains("Graphics card:") and text.contains("Renderer:") and text.contains("Game build:"), "The report names the build, engine, renderer and card")
	check(CrashReports.collect().is_empty() and FileAccess.file_exists(playing.marker_path), "A copy that is still running is left alone")
	var path := playing.marker_path
	playing.finish()
	playing.free()
	check(not FileAccess.file_exists(path) and CrashReports.collect().is_empty(), "One crash is offered once")


func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func report() -> void:
	var credential := ProjectSettings.globalize_path("user://my-pilot-file.json")
	write(credential, JSON.stringify({"id": "captain-jane", "token": "short-token"}))
	OS.set_environment("DORBIT_PILOT_FILE", credential)
	OS.set_environment("USERNAME", "jdoe")
	OS.set_environment("COMPUTERNAME", "JANES-PC")
	write(CrashReports.CONNECTION, "[connection]\n\naddress=\"friends-server\"\nport=24500\n")
	write(CrashReports.SETTINGS, "[graphics]\n\nshadow_quality=2\nresolution=Vector2i(2560, 1440)\n\n[interface]\n\nnote=\"typed by jane\"\n\n[bindings]\n\nfire=1\n")
	write("user://logs/other.log", "Dorbit session 000000000000\nOTHER LOG\n")
	write("user://logs/crashed.log", "Godot Engine v4.7.2\n" + CrashReports.LOG_LINE % "abcdefabcdef" + "\njdoe on janes-pc loaded %s\nConnected to friends-server as captain-jane with short-token\nERROR: LAST LINE\n   at: res://scripts/hud.gd:10\n" % credential)
	write(CrashReports.SESSIONS.path_join("1-abcdefabcdef.json"), JSON.stringify({"id": "abcdefabcdef", "started": "2026-12-01 10:00:00", "graphics": "AMD Radeon RX 7600", "build": "built today"}))
	write(CrashReports.SESSIONS.path_join("2-broken.json"), "{half a file")
	var folder := CrashReports.collect()
	check(not folder.is_empty() and folder.begins_with(CrashReports.REPORTS), "An older and a broken marker give one report")
	check(DirAccess.get_files_at(CrashReports.SESSIONS).is_empty(), "and both are cleared")
	var log_text := FileAccess.get_file_as_string(folder.path_join(CrashReports.LOG_NAME))
	var text := FileAccess.get_file_as_string(folder.path_join(CrashReports.REPORT_NAME))
	check(log_text.contains("ERROR: LAST LINE\n   at: res://scripts/hud.gd:10") and not log_text.contains("OTHER"), "It holds the log of the session that crashed")
	check(text.contains("AMD Radeon RX 7600") and text.contains("graphics/shadow_quality = 2") and text.contains("resolution = (2560, 1440)"), "and its settings")
	for piece: String in ["jdoe", "janes-pc", "friends-server", "captain-jane", "short-token", "my-pilot-file", "typed by", "fire =", OS.get_user_data_dir(), OS.get_user_data_dir().replace("/", "\\")]:
		check(not (log_text + text).to_lower().contains(piece.to_lower()), "No \"%s\" in the report" % piece)
	write("user://logs/long.log", CrashReports.LOG_LINE % "111111111111" + "\n" + "x y z\n".repeat(300000) + "THE END")
	var long := CrashReports.session_log("111111111111")
	check(long.length() < 1200000 and long.ends_with("THE END") and long.contains("bytes left out"), "A huge log keeps its start and end")
	check(CrashReports.session_log("222222222222").is_empty() and CrashReports.session_log("").is_empty(), "A missing log is not guessed")
	for index in 7:
		write(CrashReports.REPORTS.path_join("2020-01-0%dT00.00.00/%s" % [index + 1, CrashReports.REPORT_NAME]), "old")
	CrashReports.prune()
	check(DirAccess.get_directories_at(CrashReports.REPORTS).size() == CrashReports.KEPT_REPORTS and DirAccess.dir_exists_absolute(folder), "Only the latest reports are kept")


func notice() -> void:
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	root.add_child(sector)
	await process_frame
	var offer := CrashNotice.new(sector, "user://crash-reports/none")
	offer.host_menu().add_child(offer)
	await process_frame
	check(offer.get_parent() == sector.session.menu and offer.is_visible_in_tree(), "An online client sees the offer on its connection form")
	sector.main_menu.show_home()
	await process_frame
	await process_frame
	check(offer.get_parent() == sector.main_menu.home and offer.is_visible_in_tree(), "It follows to the hangar")
	check(offer.get_viewport_rect().encloses(offer.get_global_rect()) and not offer.get_global_rect().intersects(sector.main_menu.start_button.get_global_rect()), "and leaves LAUNCH free")
	check(offer.open_button.focus_mode == Control.FOCUS_ALL and offer.dismiss_button.focus_mode == Control.FOCUS_ALL, "Both answers work without a mouse")
	offer.dismiss_button.pressed.emit()
	await process_frame
	check(not is_instance_valid(offer), "Dismiss closes the offer")
	sector.queue_free()
	await TestProfile.drain_audio(self)
