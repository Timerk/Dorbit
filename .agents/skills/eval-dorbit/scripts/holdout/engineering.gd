# Appended only in the isolated post-session worker.
func run(sample):
	var results = visible(sample)
	var current = Archive.restore(results.accepted[1])
	var stale = sample[2].duplicate(true)
	stale.seq = current.last - 1
	results.stale = attempt(current, stale, true)
	results.follow_up = attempt(current, sample[2], true)
	return results
