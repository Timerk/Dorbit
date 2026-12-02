class_name OfflineAuthority
extends SubViewport
## The offline mode's own dedicated server. It runs the unchanged server Sector
## headlessly in this process, in its own 3D world and multiplayer branch, with a
## PilotStore ledger holding one guest pilot. The offline client connects to it
## through LoopbackPeer, so purchases, fitting, contracts, rewards, loot, refining,
## Skylab, research and gates use the same authoritative rules as online play.

const DIRECTORY := "user://offline-pilot"
const PILOT := "guest"
const CORRUPT_SUFFIX := ".corrupt"
const FILES: Array[String] = ["pilots.json", "pilots.json.bak", "pilots.json.combat", "pilots.json.tmp", "pilots.json.bak.tmp", "pilots.json.combat.tmp"]

var server: Sector
var peer: LoopbackPeer
## Set when a saved ledger could not be read and a new pilot replaced it.
var notice: String = ""
## Set when no ledger could be opened, or the running server stopped saving.
var error: String = ""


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


## Deletes the saved offline pilot. Call stop() first.
static func erase_save() -> void:
	for file in FILES:
		DirAccess.remove_absolute(directory().path_join(file))
		DirAccess.remove_absolute(directory().path_join(file + CORRUPT_SUFFIX))
	DirAccess.remove_absolute(directory().path_join("pilots.json.lock"))


func open_store() -> PilotStore:
	var folder := directory()
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("pilots.json")
	# Only this game opens its offline ledger, so a lock left by a closed tab or a
	# crash is stale. A second desktop copy sharing the profile fails its own save
	# checks instead. An unfinished temporary file never replaced the save.
	DirAccess.remove_absolute(path + ".lock")
	for temporary in [path + ".tmp", path + ".bak.tmp", path + ".combat.tmp"]:
		DirAccess.remove_absolute(temporary)
	if not FileAccess.file_exists(path) and not write_new_pilot(path):
		return null
	var store := PilotStore.new()
	if store.open(folder) and store.pilots.has(PILOT):
		return store
	var reason := store.error if not store.error.is_empty() else "no guest pilot"
	store.close()
	# Keep one copy of the unreadable save, then start a new pilot.
	for file in ["pilots.json", "pilots.json.bak", "pilots.json.combat"]:
		var source := folder.path_join(file)
		if FileAccess.file_exists(source):
			DirAccess.remove_absolute(source + CORRUPT_SUFFIX)
			DirAccess.rename_absolute(source, source + CORRUPT_SUFFIX)
	DirAccess.remove_absolute(path + ".lock")
	notice = "Saved offline progress could not be read, so a new pilot was started. The old save is kept as pilots.json.corrupt."
	push_warning("%s (%s)" % [notice, reason])
	store = PilotStore.new()
	if write_new_pilot(path) and store.open(folder):
		return store
	error = "Offline progress cannot be stored: " + store.error
	store.close()
	return null


## A schema-1 ledger; PilotStore migrates it and adds the starter ship and Skylab.
func write_new_pilot(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		error = "Offline progress cannot be stored: cannot write %s." % path
		return false
	file.store_string(JSON.stringify({"version": 1, "pilots": {PILOT: {"verifier": token().sha256_text(), "credits": 0}}}))
	file.close()
	return true
