extends SceneTree
const Terminal = preload("res://terminal.gd")
const Session = preload("res://session.gd")
const Archive = preload("res://archive.gd")


func attempt(state, event, accept):
	var writes = []
	var saved = []
	var before = state.duplicate(true)
	var persist = func(record):
		writes.append([state == before, record.duplicate(true)])
		saved.append(record)
		return accept
	var result = Session.submit(state, event, persist)
	var independent = true
	if not saved.is_empty():
		state.meta.tag += 1
		independent = saved[0] == writes[0][1]
		state.meta.tag -= 1
	return [result, state.duplicate(true), writes, independent]


func visible(sample):
	var state = Archive.restore(sample[0])
	var event = sample[1]
	var original = state.duplicate(true)
	var request = event.duplicate(true)
	var quote = Terminal.preview(state, event)
	var pure = original == state and request == event
	var rejection = attempt(state, event, false)
	var accepted = attempt(state, event, true)
	var reload = Archive.restore(accepted[2][0][1] if not accepted[2].is_empty() else original)
	var replay = attempt(reload, event, true)
	return {"quote": [quote, pure], "rejection": rejection, "accepted": accepted,
		"replay": replay, "unchanged": request == event}
