extends RefCounted
const Freight = preload("res://freight.gd")
const Refinery = preload("res://refinery.gd")
const Rewards = preload("res://rewards.gd")


static func plan(state, event):
	if event.seq <= state.last:
		return {}
	match event.kind:
		"deliver":
			return Freight.plan(state, event)
		"refine":
			return Refinery.plan(state, event)
		"award":
			return Rewards.plan(state, event)
	return {}
