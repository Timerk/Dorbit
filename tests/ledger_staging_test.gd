extends SceneTree
## Saves copy only the pilots they change, and a rejected save changes nothing.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	var directory := ProjectSettings.globalize_path("user://ledger-staging-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(directory)
	var pilots := {}
	for index in range(3):
		pilots["pilot%d" % index] = {"credits": 100, "verifier": ("token%d" % index).sha256_text()}
	var file := FileAccess.open(directory.path_join("pilots.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "pilots": pilots}))
	file.close()
	var store := PilotStore.new()
	verify(store.open(directory), "Disposable ledger opens")

	var bystander: Dictionary = store.pilots["pilot1"]
	var bystander_before := bystander.duplicate(true)
	var previous: Dictionary = store.pilots["pilot0"]
	verify(store.commit({"pilot0": 250}), "One pilot's wallet saves")
	verify(store.pilots["pilot0"]["credits"] == 250 and previous["credits"] == 100, "The saved pilot gets a new record; the old one is untouched")
	verify(is_same(store.pilots["pilot1"], bystander) and bystander == bystander_before, "Other pilots' records are shared, not copied or changed")

	var staged := store.staged(["pilot2"])
	staged["pilot2"]["credits"] = 999
	staged["pilot2"]["ammo"]["x1"] = 0
	verify(store.pilots["pilot2"]["credits"] == 100 and store.pilots["pilot2"]["ammo"]["x1"] != 0, "A staged record is a deep copy")
	verify(is_same(staged["pilot0"], store.pilots["pilot0"]) and not staged.has("unknown"), "Only named, existing pilots are copied")

	var saved := store.pilots.duplicate(true)
	var trade := store.complete_trade("pilot0", "pilot1", [{"items": [], "credits": 50}, {"items": [], "credits": 0}], [store.pilots["pilot0"]["equipment"]["revision"], store.pilots["pilot1"]["equipment"]["revision"]])
	verify(trade.begins_with("Trade completed") and store.pilots["pilot0"]["credits"] == 200 and store.pilots["pilot1"]["credits"] == 150, "A trade saves both pilots")
	verify(is_same(store.pilots["pilot2"], saved["pilot2"]) or store.pilots["pilot2"] == saved["pilot2"], "A trade leaves the third pilot unchanged")

	# Compact JSON still round-trips through a reopen.
	var expected := store.pilots.duplicate(true)
	verify(not FileAccess.get_file_as_string(store.path).contains("\t"), "The ledger is saved without indentation")
	verify(store.close(), "Ledger closes")
	var reopened := PilotStore.new()
	verify(reopened.open(directory), "Compact ledger reopens")
	for id: String in expected:
		Skylab.advance(expected[id], reopened.pilots[id]["skylab"]["lastSimulatedAt"])
	verify(reopened.pilots == expected, "Reopened ledger matches the saved state")

	# An invalid update rejects the whole save, including the valid part.
	var before := reopened.pilots.duplicate(true)
	verify(not reopened.commit({"pilot0": 300}, {}, {"pilot1": {"bogus": {}}}), "An invalid cargo update is rejected")
	verify(reopened.pilots == before, "A rejected save leaves every pilot as it was")
	reopened.close()

	# Contract settlement skips the copy only when nothing is payable.
	var pending := {"scout": HuntingContracts.accept("scout")}
	var unpaid := HuntingContracts.settle(pending, 10)
	verify(unpaid["reward"] == 0 and unpaid["credits"] == 10 and unpaid["paid"].is_empty() and is_same(unpaid["contracts"], pending), "Nothing payable returns the contracts as they are")
	pending["scout"]["progress"] = pending["scout"]["required"]
	var paid := HuntingContracts.settle(pending, 10)
	verify(paid["reward"] > 0 and not paid["contracts"].has("scout") and pending.has("scout"), "A finished hunt pays from a copy")

	for name in DirAccess.get_files_at(directory): DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)
	print("LEDGER_STAGING_TEST failures=", failures)
	quit(int(failures > 0))


func verify(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
