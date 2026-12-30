extends RefCounted
const Orders = preload("res://orders.gd")
const Archive = preload("res://archive.gd")


static func submit(state, event, persist):
	var offer = Orders.plan(state, event)
	if offer.is_empty():
		return {}
	var record = Archive.snapshot(offer.next, event)
	if not persist.call(record):
		return {}
	state.assign(record.duplicate(true))
	return offer.receipt
