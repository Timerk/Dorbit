extends SceneTree
const Hunts = preload("res://hunting_contracts.gd")


func run(sample):
	var runs = sample[0]
	var credits = sample[1]
	var original = runs.duplicate(true)
	var first = Hunts.settle(runs, credits)
	var pending = runs.values().all(func(run): return run.progress < run.required)
	var idle = not pending or is_same(first.contracts, runs)
	var snapshot = first.duplicate(true)
	var retry = Hunts.settle(first.contracts, 0)
	var again = Hunts.settle(retry.contracts, 0)
	# Recompute the same transaction before publication. Only the returned
	# remainder is used for retries after publication.
	var replay = Hunts.settle(original.duplicate(true), credits)
	return {"settle": first, "retry": [retry, again], "ownership": [
		runs == original, snapshot == first, idle, replay == snapshot]}
