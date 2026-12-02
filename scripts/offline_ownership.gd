class_name OfflineOwnership
extends RefCounted
## Lets one copy of the game at a time use the offline save. Browser tabs claim
## an origin-wide Web Lock (WebStorage). Desktop copies sharing a profile take a
## lock directory and refresh its owner record; a record nobody has refreshed
## for STALE_SECONDS belongs to a copy that has closed or crashed, and may be
## taken over. Ownership lasts through resets until release().

enum State {CHECKING, HELD, BUSY}

const LOCK := "owner.lock"
const RECORD := "owner.json"
const HEARTBEAT_SECONDS := 2.0
const STALE_SECONDS := 15.0
const WEB_BUSY := "Dorbit is already open in another tab. Close that tab to play here: this one loads your pilot when it closes."
const DESKTOP_BUSY := "Another copy of Dorbit is using this offline save. Close it to play here: this window loads your pilot when it closes."
const LOST := "Another copy of Dorbit took over this offline save."
const CHECKING := "Checking for other copies of Dorbit..."

var state := State.CHECKING
## Set when another copy replaced this copy's desktop owner record.
var lost := false
## Set when storage is unusable, so the save cannot open and needs no guard.
var unguarded := false
var token := Crypto.new().generate_random_bytes(16).hex_encode()
var next_check := 0.0
var unreadable_since := -1.0


static func lock_path() -> String:
	return OfflineAuthority.directory().path_join(LOCK)


static func busy_message() -> String:
	return WEB_BUSY if OS.has_feature("web") else DESKTOP_BUSY


## Takes ownership when it is free, and keeps a held lock fresh. Call it every
## frame; the desktop checks only every HEARTBEAT_SECONDS.
func poll() -> State:
	if OS.has_feature("web"):
		if state != State.HELD:
			match WebStorage.claim():
				"held", "unsupported":
					state = State.HELD
				"busy", "loading":
					state = State.BUSY
		return state
	var now := Time.get_unix_time_from_system()
	if now < next_check:
		return state
	next_check = now + HEARTBEAT_SECONDS
	if state == State.HELD:
		if unguarded:
			return state
		if str(read_owner().get("token", "")) != token:
			lost = true
			state = State.BUSY
		else:
			write_owner(now)
		return state
	if not lost:
		state = take(now)
	return state


func take(now: float) -> State:
	DirAccess.make_dir_recursive_absolute(OfflineAuthority.directory())
	if not DirAccess.dir_exists_absolute(OfflineAuthority.directory()):
		unguarded = true
		return State.HELD
	var directory := lock_path()
	if DirAccess.make_dir_absolute(directory) != OK:
		var owner := read_owner()
		if owner.is_empty():
			# Its owner writes the record right after creating the lock; only a
			# record that stays missing marks a copy that crashed in between.
			if unreadable_since < 0.0:
				unreadable_since = now
			if now - unreadable_since < STALE_SECONDS:
				return State.BUSY
		elif str(owner.get("token", "")) != token and absf(now - float(owner.get("time", 0.0))) < STALE_SECONDS:
			return State.BUSY
		unreadable_since = -1.0
		remove_lock()
		if DirAccess.make_dir_absolute(directory) != OK:
			return State.BUSY
	unguarded = not write_owner(now)
	return State.HELD


func read_owner() -> Dictionary:
	var text := OfflineAuthority.read_text(lock_path().path_join(RECORD))
	var data: Variant = OfflineAuthority.parse(text)
	return data if data is Dictionary else {}


## Replaces the record atomically, so a reader never sees it half written.
func write_owner(now: float) -> bool:
	var record := lock_path().path_join(RECORD)
	var file := FileAccess.open(record + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"token": token, "time": now, "pid": OS.get_process_id()}))
	file.close()
	return DirAccess.rename_absolute(record + ".tmp", record) == OK


static func remove_lock() -> void:
	var directory := lock_path()
	DirAccess.remove_absolute(directory.path_join(RECORD))
	DirAccess.remove_absolute(directory.path_join(RECORD + ".tmp"))
	DirAccess.remove_absolute(directory)


## Gives up a desktop lock this copy still owns. A browser tab keeps its Web
## Lock until the page closes.
func release() -> void:
	if state == State.HELD and not OS.has_feature("web") and str(read_owner().get("token", "")) == token:
		remove_lock()
	state = State.CHECKING
	next_check = 0.0
