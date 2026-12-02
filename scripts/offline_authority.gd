class_name OfflineAuthority
extends SubViewport
## The offline mode's own dedicated server. It runs the unchanged server Sector
## headlessly in this process, in its own 3D world and multiplayer branch, with a
## PilotStore ledger holding one guest pilot. The offline client connects to it
## through LoopbackPeer, so purchases, fitting, contracts, rewards, loot, refining,
## Skylab, research and gates use the same authoritative rules as online play.
##
## Start one only while this copy holds OfflineOwnership: startup treats any
## ledger lock or unfinished temporary file as left over from a closed copy.

const DIRECTORY := "user://offline-pilot"
const PILOT := "guest"
const CORRUPT_SUFFIX := ".corrupt"
## Reset moves the old save aside under this suffix before deleting it.
const DISCARDED_SUFFIX := ".discarded"
const SAVE_FILES: Array[String] = ["pilots.json", "pilots.json.bak", "pilots.json.combat"]
const TEMPORARIES: Array[String] = ["pilots.json.tmp", "pilots.json.bak.tmp", "pilots.json.combat.tmp"]
## IndexedDB failures are read this often in the browser.
const STORAGE_CHECK_SECONDS := 0.5

var server: Sector
var peer: LoopbackPeer
## Set when the saved ledger was replaced or restored from its backup.
var notice: String = ""
## Set when no ledger could be opened, or the running server stopped saving.
var error: String = ""
## Why the last ledger read failed validation.
var last_reason := ""
var storage_clock := 0.0


## The guest's credential. It guards nothing: the ledger is the player's own file.
static func token() -> String:
	return "dorbit-offline-guest".sha256_text()


static func directory() -> String:
	return ProjectSettings.globalize_path(DIRECTORY)


## Add it to the tree root: multiplayer branches cannot nest. The offline
## client's sector must be a direct child of its own multiplayer root, so node
## paths match between the two branches.
func _init(client_name: StringName = &"Sector") -> void:
	name = "OfflineAuthority"
	own_world_3d = true
	size = Vector2i(2, 2)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	server = Sector.new()
	server.name = client_name


func _enter_tree() -> void:
	get_tree().set_multiplayer(SceneMultiplayer.new(), get_path())


func _exit_tree() -> void:
	get_tree().set_multiplayer(null, get_path())


func _ready() -> void:
	var store := open_store()
	if store == null:
		server.free()
		server = null
		return
	if WebStorage.persistent():
		store.write_observer = WebStorage.mark
		# Copy the opened (possibly migrated or restored) ledger to IndexedDB now.
		WebStorage.mark(true)
	peer = LoopbackPeer.create_server()
	server.dedicated_server = true
	server.local_peer = peer
	server.local_store = store
	add_child(server)
	# Private windows and blocked site data give the page memory-only storage.
	if OS.has_feature("web") and not OS.is_userfs_persistent() and notice.is_empty():
		notice = "This browser is not keeping site data, so offline progress lasts only until the page closes."
	if not server.session.active:
		error = "The offline server could not start: " + server.session.status
		stop()


func _process(delta: float) -> void:
	if not WebStorage.installed or not running():
		return
	storage_clock += delta
	if storage_clock < STORAGE_CHECK_SECONDS:
		return
	storage_clock = 0.0
	var failure := WebStorage.take_error()
	if not failure.is_empty():
		# The game kept running on memory the browser did not store.
		server.session.store.fail("the browser did not store it (%s). Progress since the last save may be lost when this page closes." % failure)
		server.session.stop_for_save_failure()


func running() -> bool:
	return is_instance_valid(server) and server.session.active and error.is_empty() and not server.session.store.failed


## The reason the offline server stopped, empty while it runs.
func failure() -> String:
	if not error.is_empty():
		return error
	if is_instance_valid(server) and server.session.store != null and server.session.store.failed:
		return "Offline progress could not be saved: " + server.session.store.error
	return ""


func connect_client() -> LoopbackPeer:
	return peer.connect_client() if running() else null


## Close the ledger now; a later authority may reopen it in the same frame.
func stop() -> void:
	if is_instance_valid(server):
		# While the tree shuts down, the server has already left it and closed its ledger.
		if server.session.active and server.is_inside_tree():
			server.session.disconnect_session("Offline server stopped.")
		elif server.session.store != null:
			server.session.store.close()
	queue_free()


## Moves the saved offline pilot aside and deletes it. Call stop() first. Returns
## an error, and puts back what it moved, when any part of the save cannot move.
static func discard_save() -> String:
	var folder := directory()
	var moved: Array[String] = []
	# The primary goes last: a save that keeps it is still whole after a rollback.
	for file: String in ["pilots.json.combat", "pilots.json.bak", "pilots.json"]:
		var source := folder.path_join(file)
		if not FileAccess.file_exists(source) and not DirAccess.dir_exists_absolute(source):
			continue
		DirAccess.remove_absolute(source + DISCARDED_SUFFIX)
		if DirAccess.rename_absolute(source, source + DISCARDED_SUFFIX) != OK:
			var restored := true
			for done: String in moved:
				restored = DirAccess.rename_absolute(done + DISCARDED_SUFFIX, done) == OK and restored
			if restored:
				return "Reset failed: %s could not be moved, so the pilot was kept." % file
			return "Reset failed: %s could not be moved, and part of the old save could not be put back. Reset progress again to start a new pilot." % file
		moved.append(source)
	clear_leftovers(folder, true)
	return ""


## Removes files a finished reset or an earlier crash left behind.
static func clear_leftovers(folder: String, corrupt_copies: bool) -> void:
	for file: String in SAVE_FILES:
		DirAccess.remove_absolute(folder.path_join(file + DISCARDED_SUFFIX))
		if corrupt_copies:
			DirAccess.remove_absolute(folder.path_join(file + CORRUPT_SUFFIX))
	for file: String in TEMPORARIES:
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder.path_join("pilots.json.lock"))


func open_store() -> PilotStore:
	var folder := directory()
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("pilots.json")
	# This copy owns the save (OfflineOwnership), so a ledger lock is stale, and
	# an unfinished temporary file never replaced the file it was written for.
	clear_leftovers(folder, false)
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".bak") and not DirAccess.dir_exists_absolute(path):
		return open_new_pilot(folder, "")
	var reason := "no saved ledger"
	if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		var store := attempt(folder)
		if store != null or not error.is_empty():
			return store
		reason = last_reason
	if FileAccess.file_exists(path + ".bak"):
		var restored := restore_backup(folder)
		if not error.is_empty():
			return null
		if restored:
			var store := attempt(folder)
			if store != null:
				notice = "Saved offline progress was damaged, so its last backup was restored. The most recent change may be missing. The damaged save is kept as pilots.json.corrupt."
				push_warning("%s (%s)" % [notice, reason])
				return store
			if not error.is_empty():
				return null
			# Drop the copy, so the original damaged primary stays archived.
			DirAccess.remove_absolute(path)
			reason += "; backup: " + last_reason
	return open_new_pilot(folder, reason)



## Opens the ledger. Returns null and sets `error` when it cannot be read or is
## not this game's guest save, which keeps its files; returns null and sets
## `last_reason` when it was read and found damaged.
func attempt(folder: String) -> PilotStore:
	var path := folder.path_join("pilots.json")
	if FileAccess.file_exists(path):
		var data: Variant = parse(read_text(path))
		if data is Dictionary and data.get("pilots") is Dictionary:
			var guest: Variant = data["pilots"].get(PILOT)
			if not guest is Dictionary or guest.get("verifier") != token().sha256_text():
				error = "This offline save has no guest pilot made by this game, so it was kept unchanged. Reset progress in Settings to start a new pilot."
				return null
	var store := PilotStore.new()
	if store.open(folder):
		return store
	last_reason = store.error
	var io := store.io_failed
	store.close()
	if io:
		error = "Offline progress cannot be read or saved: " + last_reason
	return null


## Puts the backup in place of a damaged primary, with the current combat
## journal when it continues the backup and a fresh journal otherwise.
func restore_backup(folder: String) -> bool:
	var path := folder.path_join("pilots.json")
	var text := read_text(path + ".bak")
	var data: Variant = parse(text)
	if not data is Dictionary or not data.get("pilots") is Dictionary:
		last_reason = "backup unreadable"
		return false
	var version := int(data.get("version", 0))
	var journal := ""
	if version == 8:
		if not CombatJournal.valid_metadata(data.get("combat_journal")):
			last_reason = "backup has no valid journal metadata"
			return false
		var current := read_text(path + ".combat")
		var replayed: Dictionary = data["pilots"].duplicate(true)
		# Check the header first: replay logs engine errors for unparsable lines.
		var pairs := current.ends_with("
") and parse(current.get_slice("
", 0)) is Dictionary and CombatJournal.replay(current, data["combat_journal"], replayed) >= 0
		journal = current if pairs else CombatJournal.header(data["combat_journal"])
	if not archive(path) or (journal != read_text(path + ".combat") and not archive(path + ".combat")):
		return false
	if not journal.is_empty() and not write_text(path + ".combat", journal):
		return false
	return write_text(path, text)


## Starts a new guest pilot, keeping one copy of each unreadable file.
func open_new_pilot(folder: String, reason: String) -> PilotStore:
	var path := folder.path_join("pilots.json")
	if not reason.is_empty():
		for file: String in SAVE_FILES:
			if not archive(folder.path_join(file)):
				return null
		notice = "Saved offline progress could not be read, so a new pilot was started. The old save is kept as pilots.json.corrupt."
		push_warning("%s (%s)" % [notice, reason])
	if not write_text(path, JSON.stringify({"version": 1, "pilots": {PILOT: {"verifier": token().sha256_text(), "credits": 0}}})):
		return null
	var store := PilotStore.new()
	if store.open(folder):
		return store
	error = "Offline progress cannot be stored: " + store.error
	store.close()
	return null


## A file's text, or an empty string when it is missing or unreadable.
static func read_text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


## Parses without logging an engine error for damaged text.
static func parse(text: String) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(text) == OK else null


## Renames a damaged file to its .corrupt copy. A failure is an I/O error.
func archive(source: String) -> bool:
	if not FileAccess.file_exists(source) and not DirAccess.dir_exists_absolute(source):
		return true
	DirAccess.remove_absolute(source + CORRUPT_SUFFIX)
	if DirAccess.rename_absolute(source, source + CORRUPT_SUFFIX) == OK:
		return true
	error = "Offline progress cannot be read or saved: %s could not be moved aside." % source.get_file()
	return false


## Writes through a temporary file, like PilotStore, so a stop never leaves half a file.
func write_text(destination: String, text: String) -> bool:
	var file := FileAccess.open(destination + ".tmp", FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
		if DirAccess.rename_absolute(destination + ".tmp", destination) == OK:
			return true
	error = "Offline progress cannot be stored: cannot write %s." % destination.get_file()
	return false
