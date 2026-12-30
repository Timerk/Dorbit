extends RefCounted


static func restore(record):
	var state = record.duplicate(true)
	if not state.has("last"):
		state.last = 0
	return state


static func snapshot(next, event):
	var record = next.duplicate(true)
	record.last = event.seq
	return record
