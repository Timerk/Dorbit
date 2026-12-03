class_name OfflineStore
extends PilotStore
## The offline mode's save: one small file, `pilots.json`, rewritten whole
## through a temporary file and a rename after every change. It keeps the
## dedicated server's rules (PilotStore) but none of its crash protection: no
## combat journal, backup or lock directory. Only one copy of the game writes it
## (OfflineOwnership).
##
## Purchases, fitting, rewards, contracts and other station or kill results are
## written at once. Ammo and boost use in combat is written at most once per
## FLUSH_MSEC, so a crash or a closed tab can lose up to about a second of it.
## A failed write is reported (`failed`, `error`) and never shown as saved.

const FILE := "pilots.json"
const CORRUPT_SUFFIX := ".corrupt"
## Combat changes reach the file this long after the first unsaved one.
const FLUSH_MSEC := 1000

## False plays in memory: the save may be read, but nothing is written, moved or
## deleted. Set before open().
var saving := true
## Why this session started a new pilot or does not save, for the player.
var notice := ""
## Ticks (msec) of the oldest combat change not yet written, or -1.
var unsaved_since := -1


## The guest pilot's text for a new save, migrated in memory by load_ledger().
static func new_pilot_text(id: String, verifier: String) -> String:
	return JSON.stringify({"version": 1, "pilots": {id: {"verifier": verifier, "credits": 0}}})


## Opens the save in `directory` for the pilot `id`, whose verifier must match.
## A missing save starts a new pilot. An invalid one is kept aside as
## pilots.json.corrupt, and a new pilot starts. A file that cannot be read is
## left alone, and this session plays in memory. Returns false only when even a
## new pilot cannot be set up.
func open_pilot(directory: String, id: String, verifier: String) -> bool:
	if failed: return false
	if locked: return fail("Offline save already open.")
	path = directory.path_join(FILE)
	var text := new_pilot_text(id, verifier)
	if saving:
		DirAccess.make_dir_recursive_absolute(directory)
		# Only one copy writes, so a temporary file is from a write that stopped
		# before its rename; the save it was meant to replace is still whole.
		DirAccess.remove_absolute(path + ".tmp")
	if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		var read := read_save()
		var problem: String = read["error"]
		if not problem.is_empty():
			# Not the same as damage: leave the file alone and play in memory.
			saving = false
			notice = "Offline progress cannot be read (%s), so this session is not saved and the save file is left unchanged." % problem
			push_warning(notice)
		else:
			var saved: String = read["text"]
			var reason := invalid_reason(saved, id, verifier)
			if reason.is_empty():
				text = saved
			elif not saving:
				pass # Another copy owns the file; leave it as it is.
			elif keep_corrupt():
				notice = "Saved offline progress was damaged, so a new pilot was started. The old save is kept as pilots.json.corrupt."
				push_warning("%s (%s)" % [notice, reason])
			else:
				saving = false
				notice = "Saved offline progress is damaged and could not be moved aside, so this session is not saved and the file is left unchanged."
				push_warning("%s (%s)" % [notice, reason])
	var data: Variant = load_ledger(text, true)
	if not data is Dictionary:
		return false
	pilots = data["pilots"]
	locked = true
	if data["version"] < 8:
		if data["version"] == 7:
			for pilot: Dictionary in pilots.values(): Skylab.advance(pilot, Skylab.now())
		if not persist(pilots): return false
		schedule_labs(Skylab.now())
		return true
	return advance_labs(Skylab.now())


## Reads the whole save: {"text": String, "error": String}. A file that cannot
## be opened, or a read that stops short or reports an error, sets "error".
func read_save() -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"text": "", "error": error_string(FileAccess.get_open_error())}
	var length := file.get_length()
	var bytes := read_bytes(file, length)
	var status := file.get_error()
	file.close()
	if bytes.size() != length or (status != OK and status != ERR_FILE_EOF):
		return {"text": "", "error": "read %d of %d bytes: %s" % [bytes.size(), length, error_string(status)]}
	return {"text": bytes.get_string_from_utf8(), "error": ""}


## The read itself, separate so tests can make it fail.
func read_bytes(file: FileAccess, length: int) -> PackedByteArray:
	return file.get_buffer(length)


## Why `text` is not a save for this guest pilot, or an empty string.
static func invalid_reason(text: String, id: String, verifier: String) -> String:
	var check := PilotStore.new()
	var data: Variant = check.load_ledger(text, true)
	if not data is Dictionary:
		return check.error
	var pilot: Variant = data["pilots"].get(id)
	if data["pilots"].size() != 1 or not pilot is Dictionary or pilot.get("verifier") != verifier:
		return "the save has no guest pilot made by this game"
	return ""


## Renames the damaged save to pilots.json.corrupt, replacing an older copy.
func keep_corrupt() -> bool:
	DirAccess.remove_absolute(path + CORRUPT_SUFFIX)
	return DirAccess.rename_absolute(path, path + CORRUPT_SUFFIX) == OK


func open(_directory: String) -> bool:
	return fail("Open the offline save with open_pilot().")


## Applies combat ammo and boost use in memory; flush() writes it soon after.
func commit_combat(ammo: Dictionary, boosts: Dictionary = {}) -> bool:
	if failed or not locked: return false
	if not CombatJournal.valid_updates(pilots, ammo, boosts): return fail("Invalid server combat update.")
	CombatJournal.apply_updates(pilots, ammo, boosts)
	if unsaved_since < 0:
		unsaved_since = Time.get_ticks_msec()
	return true


## Writes combat changes once the oldest is FLUSH_MSEC old. Returns false when
## the write failed. Call it every frame.
func flush(now_msec: int = Time.get_ticks_msec()) -> bool:
	if failed or not locked: return not failed
	if unsaved_since < 0 or now_msec - unsaved_since < FLUSH_MSEC:
		return true
	return persist(pilots)


## Rewrites the whole save, including any combat changes not yet written.
func persist(next: Dictionary) -> bool:
	combat_tick_verified = false
	if failed or not locked:
		return false
	if saving and not replace_file(path, JSON.stringify({"version": 8, "pilots": next}, "\t") + "\n"):
		return false
	pilots = next
	unsaved_since = -1
	return true


func close() -> bool:
	end_combat_tick()
	if locked:
		if not failed and unsaved_since >= 0 and not persist(pilots): push_error(error)
		locked = false
	return not failed
