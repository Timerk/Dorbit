extends RefCounted


static func plan(state, event):
	var job = state.shipment
	if job.is_empty() or event.now < job.due or not state.holds.has(job.hull):
		return {}
	var next = state.duplicate(true)
	var hold = next.holds[job.hull]
	var total = 0
	for ore in job.cargo:
		var units = job.cargo[ore]
		hold[ore] = hold.get(ore, 0) + units
		total += units
	next.shipment = {}
	return {"next": next, "receipt": {"hull": job.hull, "delivered": total}}
