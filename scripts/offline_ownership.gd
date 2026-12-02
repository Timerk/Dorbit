class_name OfflineOwnership
extends RefCounted
## Decides once, at start-up, whether this copy of the game writes the offline
## save. Only one copy may: the browser tab that gets the origin-wide Web Lock
## at once (WebStorage), or the desktop copy that creates the lock directory.
## Every other copy plays in memory without saving, and is told so. A desktop
## lock is never cleared automatically: a lock left by a crash looks the same as
## a running copy's. The player clears it with Settings > Recover save lock
## after confirming that no other copy is running (recover()).

enum State {CHECKING, SAVING, UNSAVED}

const LOCK := "owner.lock"
const RECORD := "owner.json"
const CHECKING := "Checking for other copies of Dorbit..."
const WEB_BUSY := "Progress is not saved in this tab: Dorbit is already open in another tab. Close the other tab and reload this one to save here."
const WEB_UNSUPPORTED := "Progress is not saved in this tab: this browser cannot coordinate tabs (%s), so another tab could overwrite the save."
const WEB_FAILED := "Progress is not saved in this tab: the saved pilot could not be loaded from browser storage (%s). Reload the page to try again."
const DESKTOP_BUSY := "Progress is not saved in this window: the offline save is locked by another copy of Dorbit, or by one that closed unexpectedly. If no other copy is running, use Settings > Recover save lock."
const DESKTOP_UNWRITABLE := "Progress is not saved: the offline save folder cannot be written."

var state := State.CHECKING
## Why this copy does not save, for the player.
var message := ""
## Set when a desktop lock that recover() may clear kept this copy from saving.
var lock_blocked := false
var token := Crypto.new().generate_random_bytes(16).hex_encode()


static func lock_path() -> String:
	return OfflineAuthority.directory().path_join(LOCK)


## Returns the decision, CHECKING until a browser answers the lock request.
## Call it every frame while it is CHECKING.
func poll() -> State:
	if state != State.CHECKING:
		return state
	if OS.has_feature("web"):
		match WebStorage.claim():
			"held":
				state = State.SAVING
			"busy":
				unsaved(WEB_BUSY)
			"unsupported":
				unsaved(WEB_UNSUPPORTED % WebStorage.detail())
			"failed":
				unsaved(WEB_FAILED % WebStorage.detail())
		return state
	state = take()
	return state


func saving() -> bool:
	return state == State.SAVING


func unsaved(reason: String) -> void:
	state = State.UNSAVED
	message = reason


func take() -> State:
	DirAccess.make_dir_recursive_absolute(OfflineAuthority.directory())
	var directory := lock_path()
	if DirAccess.make_dir_absolute(directory) != OK:
		if not DirAccess.dir_exists_absolute(directory):
			unsaved(DESKTOP_UNWRITABLE)
			return state
		lock_blocked = true
		unsaved(DESKTOP_BUSY)
		return state
	if not write_owner():
		remove_lock()
		unsaved(DESKTOP_UNWRITABLE)
		return state
	return State.SAVING


## Clears a desktop lock the player has confirmed no running copy holds, and
## takes it. Returns the new decision.
func recover() -> State:
	if not lock_blocked:
		return state
	push_warning("Clearing the offline save lock at the player's request.")
	remove_lock()
	lock_blocked = false
	message = ""
	state = take()
	return state


func read_owner() -> Dictionary:
	var record := lock_path().path_join(RECORD)
	if not FileAccess.file_exists(record):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(record)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


func write_owner() -> bool:
	var file := FileAccess.open(lock_path().path_join(RECORD), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"token": token, "pid": OS.get_process_id(), "exe": OS.get_executable_path().get_file()}))
	file.flush()
	var written := file.get_error() == OK
	file.close()
	return written


static func remove_lock() -> void:
	DirAccess.remove_absolute(lock_path().path_join(RECORD))
	DirAccess.remove_absolute(lock_path())


## Gives up a desktop lock this copy owns. A browser tab keeps its Web Lock
## until the page closes.
func release() -> void:
	if state == State.SAVING and not OS.has_feature("web") and str(read_owner().get("token", "")) == token:
		remove_lock()
