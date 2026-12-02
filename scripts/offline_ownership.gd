class_name OfflineOwnership
extends RefCounted
## Decides once, at start-up, whether this copy of the game writes the offline
## save. Only one copy may: the browser tab that gets the origin-wide Web Lock
## at once (WebStorage), or the desktop copy that creates the lock directory.
## Every other copy plays in memory without saving, and is told so. A running
## copy's lock is never taken over. A desktop lock is cleared only when the
## process that made it is gone, as after a crash.

enum State {CHECKING, SAVING, UNSAVED}

const LOCK := "owner.lock"
const RECORD := "owner.json"
## A lock without a record this old was left by a copy that crashed while taking it.
const UNRECORDED_STALE_SECONDS := 30
const CHECKING := "Checking for other copies of Dorbit..."
const WEB_BUSY := "Progress is not saved in this tab: Dorbit is already open in another tab. Close the other tab and reload this one to save here."
const WEB_UNSUPPORTED := "Progress is not saved in this tab: this browser cannot coordinate tabs (%s), so another tab could overwrite the save."
const WEB_FAILED := "Progress is not saved in this tab: the saved pilot could not be loaded from browser storage (%s). Reload the page to try again."
const DESKTOP_BUSY := "Progress is not saved in this window: another copy of Dorbit is using the offline save. Close it and restart Dorbit to save here."
const DESKTOP_UNWRITABLE := "Progress is not saved: the offline save folder cannot be written."

var state := State.CHECKING
## Why this copy does not save, for the player.
var message := ""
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
		if not stale():
			unsaved(DESKTOP_BUSY)
			return state
		push_warning("Clearing an offline save lock left by a copy of Dorbit that is no longer running.")
		remove_lock()
		if DirAccess.make_dir_absolute(directory) != OK:
			unsaved(DESKTOP_BUSY)
			return state
	if not write_owner():
		remove_lock()
		unsaved(DESKTOP_UNWRITABLE)
		return state
	return State.SAVING


## True when the lock's owner process is gone. Unknown counts as running.
func stale() -> bool:
	var owner := read_owner()
	if owner.is_empty():
		# The owner writes its record right after creating the lock.
		var created := FileAccess.get_modified_time(lock_path())
		return created > 0 and Time.get_unix_time_from_system() - created > UNRECORDED_STALE_SECONDS
	var pid: Variant = owner.get("pid")
	if not pid is float and not pid is int:
		return false
	return not running(int(pid), str(owner.get("exe", "")))


## Whether process `pid` runs the executable named `exe`. A reused PID running
## another program does not count. Returns true when it cannot be checked.
static func running(pid: int, exe: String) -> bool:
	if pid == OS.get_process_id():
		return true
	var output := []
	if OS.has_feature("windows"):
		# tasklist prints a localized notice, without the PID, when none matches.
		if OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], output) != OK or output.is_empty():
			return true
		var line := str(output[0])
		if not line.contains("\"%d\"" % pid):
			return false
		return exe.is_empty() or line.to_lower().begins_with("\"%s\"" % exe.to_lower())
	if DirAccess.dir_exists_absolute("/proc/self"):
		if not DirAccess.dir_exists_absolute("/proc/%d" % pid):
			return false
		# comm holds at most the first 15 characters of the name.
		var comm := FileAccess.get_file_as_string("/proc/%d/comm" % pid).strip_edges()
		return comm.is_empty() or exe.is_empty() or exe.begins_with(comm)
	var code := OS.execute("ps", ["-p", str(pid), "-o", "comm="], output)
	if code == -1:
		return true
	var name := str(output[0]).strip_edges().get_file() if not output.is_empty() else ""
	if code != 0 or name.is_empty():
		return false
	return exe.is_empty() or exe.begins_with(name) or name.begins_with(exe)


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
