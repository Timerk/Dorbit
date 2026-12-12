class_name OfflineAuthority
extends SubViewport
## The offline mode's own dedicated server. It runs the unchanged server Sector
## headlessly in this process, in its own 3D world and multiplayer branch, with
## an OfflineStore holding one guest pilot. The offline client connects to it
## through LoopbackPeer, so purchases, fitting, contracts, rewards, loot, refining,
## Skylab, research and gates use the same authoritative rules as online play.
##
## Only the copy of the game that owns the save (OfflineOwnership) passes
## `saving`. Every other copy plays the same rules in memory.

const DIRECTORY := "user://offline-pilot"
const PILOT := "guest"
## IndexedDB failures are read this often in the browser.
const STORAGE_CHECK_SECONDS := 0.5
const STORAGE_FAILED := "browser storage did not confirm it (%s), so recent changes may be lost when this page closes. Saving in this page has stopped; reload the page to continue from what browser storage kept."

var server: Sector
var peer: LoopbackPeer
var store := OfflineStore.new()
## Why a new pilot was started or progress is not saved, for the player.
var notice: String = ""
## Set when the offline server could not start.
var error: String = ""
var storage_clock := 0.0
## Set when browser storage failed, which a reload recovers from.
var storage_failed := false


## The guest's credential. It guards nothing: the save is the player's own file.
static func token() -> String:
	return "dorbit-offline-guest".sha256_text()


static func directory() -> String:
	return ProjectSettings.globalize_path(DIRECTORY)


## Add it to the tree root: multiplayer branches cannot nest. The offline
## client's sector must be a direct child of its own multiplayer root, so node
## paths match between the two branches. Without `saving`, nothing is written.
func _init(client_name: StringName = &"Sector", saving: bool = true) -> void:
	name = "OfflineAuthority"
	own_world_3d = true
	size = Vector2i(2, 2)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	store.saving = saving
	server = Sector.new()
	server.name = client_name


func _enter_tree() -> void:
	get_tree().set_multiplayer(SceneMultiplayer.new(), get_path())


func _exit_tree() -> void:
	get_tree().set_multiplayer(null, get_path())


func _ready() -> void:
	var opened := store.open_pilot(directory(), PILOT, token().sha256_text())
	notice = store.notice
	if not opened:
		error = "Offline progress cannot be stored: " + store.error
		server.free()
		server = null
		return
	peer = LoopbackPeer.create_server()
	server.dedicated_server = true
	server.local_peer = peer
	server.local_store = store
	add_child(server)
	# Private windows and blocked site data give the page memory-only storage.
	if store.saving and OS.has_feature("web") and not OS.is_userfs_persistent() and notice.is_empty():
		notice = "This browser is not keeping site data, so offline progress lasts only until the page closes."
	if not server.session.active:
		error = "The offline server could not start: " + server.session.status
		stop()


func _process(delta: float) -> void:
	if not running():
		return
	if not store.flush():
		server.session.stop_for_save_failure()
		return
	if not WebStorage.installed or not store.saving:
		return
	storage_clock += delta
	if storage_clock < STORAGE_CHECK_SECONDS:
		return
	storage_clock = 0.0
	var failure := WebStorage.take_error()
	if not failure.is_empty():
		# The game kept running on memory the browser may not have stored.
		# WebStorage already retried, and has stopped copying for this page.
		storage_failed = true
		store.fail(STORAGE_FAILED % failure)
		server.session.stop_for_save_failure()


func running() -> bool:
	return is_instance_valid(server) and server.session.active and error.is_empty() and not store.failed


## True when this session writes the offline save.
func saving() -> bool:
	return store.saving


## The reason the offline server stopped, empty while it runs.
func failure() -> String:
	if not error.is_empty():
		return error
	if store.failed:
		return "Offline progress could not be saved: " + store.error
	return ""


func connect_client() -> LoopbackPeer:
	return peer.connect_client() if running() else null


## Close the save now; a later authority may reopen it in the same frame.
func stop() -> void:
	if is_instance_valid(server):
		# While the tree shuts down, the server has already left it and closed its save.
		if server.session.active and server.is_inside_tree():
			server.session.disconnect_session("Offline server stopped.")
		else:
			store.close()
	queue_free()


## Deletes the offline save, with any damaged copy kept beside it. Call stop()
## first, and only from the copy that owns the save. Returns an error, keeping
## the pilot, when the save cannot be deleted.
static func discard_save() -> String:
	var path := directory().path_join(OfflineStore.FILE)
	DirAccess.remove_absolute(path + ".tmp")
	DirAccess.remove_absolute(path + OfflineStore.CORRUPT_SUFFIX)
	if (FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)) and DirAccess.remove_absolute(path) != OK:
		return "Reset failed: the offline save could not be deleted, so the pilot was kept."
	return ""
