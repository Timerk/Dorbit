extends SceneTree
## Optional timing workload: one pilot's economy save against growing ledgers.
## A server ledger keeps every registered pilot, so a save that touches one
## pilot should not cost more as offline pilots accumulate. No thresholds.
##
## Run it in a disposable profile (see PERFORMANCE.md):
##   godot --headless --path . --script res://tests/ledger_commit_benchmark.gd

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const SIZES := [10, 100, 500]
const SAMPLES := 40


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	var root := ProjectSettings.globalize_path("user://ledger-commit-benchmark-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(root)
	var failed := false
	for size: int in SIZES:
		var directory := root.path_join("pilots-%d" % size)
		DirAccess.make_dir_absolute(directory)
		var pilots := {}
		for index in range(size):
			pilots["pilot%d" % index] = {"credits": 1000, "verifier": ("token%d" % index).sha256_text()}
		var file := FileAccess.open(directory.path_join("pilots.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"version": 1, "pilots": pilots}))
		file.close()
		var store := PilotStore.new()
		if not store.open(directory):
			push_error(store.error)
			failed = true
			break
		var samples: Array[float] = []
		for sample in range(SAMPLES):
			var started := Time.get_ticks_usec()
			if not store.commit({"pilot0": 1000 + sample + 1}):
				push_error(store.error)
				failed = true
				break
			samples.append((Time.get_ticks_usec() - started) / 1000.0)
		if failed:
			break
		samples.sort()
		var total := 0.0
		for value in samples: total += value
		print("LEDGER_COMMIT_BENCHMARK=", JSON.stringify({"pilots": size,
			"snapshot_bytes": store.saved_text.to_utf8_buffer().size(),
			"commit_mean_ms": snappedf(total / samples.size(), 0.001),
			"commit_median_ms": snappedf(samples[samples.size() / 2], 0.001),
			"commit_p95_ms": snappedf(samples[ceili(samples.size() * 0.95) - 1], 0.001)}))
		store.close()
		for name in DirAccess.get_files_at(directory): DirAccess.remove_absolute(directory.path_join(name))
		DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(root)
	quit(int(failed))
