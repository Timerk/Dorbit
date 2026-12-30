extends RefCounted
const Orders = preload("res://orders.gd")


static func preview(state, event):
	var offer = Orders.plan(state, event)
	if offer.is_empty():
		return {}
	return offer.receipt.duplicate(true)
