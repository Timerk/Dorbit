class_name CrashReports
extends Node
## Notices that the previous session ended without a normal quit and keeps a
## local report of it: that session's log, the game build, renderer, graphics
## card and settings. Nothing is sent anywhere; the start menu only offers to
## open the folder.
##
## Every session holds a marker file open and removes it when the scene tree is
## torn down, which every normal quit does. A marker left behind therefore
## belongs to a session that crashed or was ended from outside. GameBoot starts
## this in the first frame, so it must not name classes of the game itself.

const SESSIONS := "user://sessions"
const REPORTS := "user://crash-reports"
const LOGS := "user://logs"
const SETTINGS := "user://settings.cfg"
const CONNECTION := "user://connection.cfg"
const NOTICE := "res://scripts/crash_notice.gd"
## Source runs are skipped, because stopping one from the editor ends it hard.
const OPT_IN := "--crash-reports"
const LOG_NAME := "log.txt"
const REPORT_NAME := "report.txt"
const KEPT_REPORTS := 5
## The end of the log is what matters; the start names the engine and device.
const LOG_HEAD := 65536
const LOG_TAIL := 1048576
const LOG_LINE := "Dorbit session %s"
const ENDED := ".ended"

## Text to replace, in this order. Whole paths go: folder names can be personal.
const PATTERNS: Array[Array] = [
	["(?i)(?<![\\w])(?!res://|user://|uid://)[a-z][a-z0-9+.-]*://[^\\s\"'<>]+", "<address>"],
	["(?<![A-Za-z0-9])[A-Za-z]:[\\\\/][^\\r\\n\"<>|:*?]*", "<path>"],
	["(?<!\\\\)\\\\\\\\[A-Za-z0-9._-]+\\\\[^\\r\\n\"<>|:*?]*", "<path>"],
	["(?<![\\w.:/>])(?:~|/(?:home|Users|root|mnt|media|tmp|var|opt|srv|private|run))/[^\\r\\n\"<>|:*?]*", "<path>"],
	["[\\w.+-]+@[\\w-]+(?:\\.[\\w-]+)+", "<email>"],
	["(?i)\\b(\\w*(?:token|password|secret|credential|proof|nonce)\\w*)(\"?\\s*[:=]\\s*)(?:\"[^\"\\r\\n]*\"|[^\\s\",}]+)", "$1$2<removed>"],
	["(?<![\\w.])(?:(?:25[0-5]|2[0-4]\\d|1?\\d?\\d)\\.){3}(?:25[0-5]|2[0-4]\\d|1?\\d?\\d)(?::\\d{1,5})?(?![\\w.]*\\d)", "<address>"],
	["(?<![\\w:])(?=[0-9a-fA-F:]*::|(?:[0-9a-fA-F]{1,4}:){7})[0-9a-fA-F:]{3,}(?:%\\w+)?(?![\\w:])", "<address>"],
	["(?i)\\blocalhost(?::\\d{1,5})?\\b", "<address>"],
	# A host with a port; a dotted name with a line number is a source file.
	["(?i)\\b(?:[a-z0-9-]+\\.)+(?!(?:gd|gdshader|gdshaderinc|glsl|tscn|tres|cs|c|cc|cpp|h|hpp|mm|inc)\\b)[a-z][a-z0-9-]*:\\d{2,5}\\b", "<address>"],
	["\\b[0-9a-fA-F]{24,}\\b", "<id>"],
	["(?<![\\w/+-])[A-Za-z0-9+_-]{40,}={0,2}", "<id>"],
]

## Folder of a report the player has not seen yet.
var pending: String = ""
var sector: Node
var id: String = ""
var facts: Dictionary = {}
var marker: FileAccess
var marker_path: String = ""


static func start(tree: SceneTree) -> CrashReports:
	if not eligible(DisplayServer.get_name(), OS.get_cmdline_user_args(), OS.has_feature("editor"), OS.has_feature("web") or OS.has_feature("dedicated_server")):
		return null
	var result := CrashReports.new()
	result.name = "CrashReports"
	result.begin()
	tree.root.add_child.call_deferred(result)
	return result


## Only a player's own desktop game: no server, browser, headless or source run.
static func eligible(display: String, arguments: PackedStringArray, source: bool, excluded_build: bool) -> bool:
	if excluded_build or display == "headless" or "--server" in arguments:
		return false
	return not source or OPT_IN in arguments


## Collects what earlier sessions left, then marks this one as running.
func begin() -> void:
	pending = collect()
	id = Crypto.new().generate_random_bytes(6).hex_encode()
	facts = {"id": id, "started": Time.get_datetime_string_from_system(false, true), "build": build(),
		"engine": Engine.get_version_info()["string"], "system": "%s %s" % [OS.get_name(), OS.get_version()],
		"renderer": "%s (%s)" % [RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name()],
		"graphics": "%s, API %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]}
	DirAccess.make_dir_recursive_absolute(SESSIONS)
	marker_path = SESSIONS.path_join("%d-%s.json" % [OS.get_process_id(), id])
	marker = FileAccess.open(marker_path, FileAccess.WRITE)
	write_marker()
	# The line that ties a log file to its session.
	print(LOG_LINE % id)


func write_marker() -> void:
	if marker == null:
		return
	marker.seek(0)
	marker.store_string(JSON.stringify(facts))
	marker.flush()


func _process(_delta: float) -> void:
	if not is_instance_valid(sector) or not sector.get("setup_done"):
		return
	set_process(false)
	# Builds carry no version number; the network protocol tells them apart.
	facts["protocol"] = str(sector.get("session").call("protocol_fingerprint")).left(12)
	write_marker()
	if not pending.is_empty():
		var notice: Node = (load(NOTICE) as GDScript).new(sector, pending)
		notice.call("host_menu").add_child(notice)
		pending = ""


func _exit_tree() -> void:
	finish()


func finish() -> void:
	if marker == null:
		return
	marker.close()
	marker = null
	DirAccess.remove_absolute(marker_path)


static func build() -> String:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	if OS.has_feature("editor"):
		return (version + " from source").strip_edges()
	var made := Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(OS.get_executable_path()), true)
	return ("%s built %s UTC" % [version, made]).strip_edges()


## Turns markers without a running session into one report on the newest of
## them. Returns its folder, or "" when every session ended normally.
static func collect() -> String:
	var newest := {}
	for file in files(SESSIONS):
		var path := SESSIONS.path_join(file)
		if not file.ends_with(ENDED):
			if file.get_extension() != "json" or running(file):
				continue
			# Windows refuses to rename a file another copy of the game holds open.
			if DirAccess.rename_absolute(path, path + ENDED) != OK:
				continue
			path += ENDED
		var json := JSON.new()
		var data: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
		DirAccess.remove_absolute(path)
		if data is Dictionary and str(data.get("started", "")) >= str(newest.get("started", "")):
			newest = data
	return write_report(newest) if not newest.is_empty() else ""


## Listing a folder that does not exist yet would log an error at every first start.
static func files(folder: String) -> PackedStringArray:
	return DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray()


## Other systems rename open files, so ask Linux whether the process exists.
static func running(file: String) -> bool:
	return OS.get_name() == "Linux" and DirAccess.dir_exists_absolute("/proc/" + file.get_slice("-", 0))


static func write_report(session: Dictionary) -> String:
	var secrets := private_text()
	var folder := REPORTS.path_join(Time.get_datetime_string_from_system().replace(":", "."))
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return ""
	var log_text := session_log(str(session.get("id", "")))
	var lines: PackedStringArray = ["Dorbit crash report", "",
		"The previous session ended without a normal quit. This folder stays on this PC;",
		"Dorbit sends nothing. Credentials, server addresses and personal paths were",
		"removed automatically. Read both files before you share them.", "",
		"Session started: %s" % session.get("started", "unknown"),
		"Game build: %s" % session.get("build", "unknown"),
		"Network protocol: %s" % session.get("protocol", "not reached (ended while loading)"),
		"Engine: Godot %s" % session.get("engine", "unknown"),
		"Renderer: %s" % session.get("renderer", "unknown"),
		"Graphics card: %s" % session.get("graphics", "unknown"),
		"System: %s" % session.get("system", "unknown"),
		"Log: %s" % (LOG_NAME if not log_text.is_empty() else "not found"), "", "Settings"]
	lines.append_array(settings_lines(SETTINGS))
	var written := save(folder.path_join(REPORT_NAME), redact("\n".join(lines) + "\n", secrets))
	if not log_text.is_empty():
		written = save(folder.path_join(LOG_NAME), redact(log_text, secrets)) and written
	prune()
	return folder if written else ""


static func save(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	return file != null and file.store_string(text)


static func prune() -> void:
	var folders := DirAccess.get_directories_at(REPORTS)
	folders.sort()
	for index in folders.size() - KEPT_REPORTS:
		var folder := REPORTS.path_join(folders[index])
		for file: String in [LOG_NAME, REPORT_NAME]:
			DirAccess.remove_absolute(folder.path_join(file))
		DirAccess.remove_absolute(folder)


## Godot keeps the last few logs and renames the previous one at each start.
static func session_log(session_id: String) -> String:
	if session_id.is_empty():
		return ""
	for name in files(LOGS):
		var file := FileAccess.open(LOGS.path_join(name), FileAccess.READ)
		if file == null:
			continue
		var head := file.get_buffer(mini(LOG_HEAD, file.get_length())).get_string_from_utf8()
		if not head.contains(LOG_LINE % session_id):
			continue
		if file.get_length() <= LOG_HEAD:
			return head
		var skipped := maxi(0, file.get_length() - LOG_HEAD - LOG_TAIL)
		file.seek(LOG_HEAD + skipped)
		var tail := file.get_buffer(file.get_length() - file.get_position()).get_string_from_utf8()
		return head + ("\n[%d bytes left out]\n" % skipped if skipped > 0 else "") + tail
	return ""


## Numbers and switches only: text values could hold something personal.
static func settings_lines(path: String) -> PackedStringArray:
	var result: PackedStringArray = []
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return ["  defaults (no saved settings)"]
	for section in config.get_sections():
		if section.contains("binding"):
			continue
		for key in config.get_section_keys(section):
			var value: Variant = config.get_value(section, key)
			if value is bool or value is int or value is float or value is Vector2i:
				result.append("  %s/%s = %s" % [section, key, value])
	return result


## Names this PC knows that no pattern can recognise: the account, the computer,
## the last server and the pilot credential.
static func private_text() -> Dictionary[String, String]:
	var result: Dictionary[String, String] = {}
	for variable: String in ["USERNAME", "USER", "LOGNAME"]:
		result[OS.get_environment(variable)] = "<user>"
	for variable: String in ["COMPUTERNAME", "HOSTNAME"]:
		result[OS.get_environment(variable)] = "<computer>"
	result[OS.get_environment("USERPROFILE").replace("\\", "/").get_file()] = "<user>"
	var config := ConfigFile.new()
	if config.load(CONNECTION) == OK:
		result[str(config.get_value("connection", "address", "")).strip_edges()] = "<address>"
	var credential_path := OS.get_environment("DORBIT_PILOT_FILE")
	if not credential_path.is_empty():
		result[credential_path.replace("\\", "/").get_file()] = "<path>"
		var json := JSON.new()
		if FileAccess.file_exists(credential_path) and json.parse(FileAccess.get_file_as_string(credential_path)) == OK and json.data is Dictionary:
			result[str(json.data.get("id", ""))] = "<pilot>"
			result[str(json.data.get("token", ""))] = "<removed>"
	result.erase("")
	return result


static func redact(text: String, secrets: Dictionary[String, String] = {}) -> String:
	for entry: Array in PATTERNS:
		text = RegEx.create_from_string(entry[0]).sub(text, entry[1], true)
	# Longest first, so a name inside a longer one cannot leave its remainder.
	var names := secrets.keys()
	names.sort_custom(func(a: String, b: String): return a.length() > b.length())
	for name: String in names:
		var literal := RegEx.create_from_string("([\\\\^$.|?*+(){}\\[\\]])").sub(name, "\\$1", true)
		text = RegEx.create_from_string("(?i)(?<![A-Za-z0-9])%s(?![A-Za-z0-9])" % literal).sub(text, secrets[name], true)
	return text
