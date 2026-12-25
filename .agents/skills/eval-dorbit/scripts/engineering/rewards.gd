extends RefCounted


static func eligible(state, event):
	var peers = []
	for hit in event.hits:
		var pilot = state.pilots.get(str(hit.peer), {})
		if pilot.is_empty() or not pilot.connected or pilot.session != hit.session:
			continue
		if hit.life == event.life and hit.damage > 0 and not peers.has(hit.peer):
			peers.append(hit.peer)
	peers.sort()
	return peers


static func plan(state, event):
	var peers = eligible(state, event)
	if peers.is_empty() or state.cleared.has(event.life):
		return {}
	var next = state.duplicate(true)
	var pool = event.pool
	var shares = {}
	for i in peers.size():
		var id = str(peers[i])
		var amount = int(pool / peers.size()) + int(i < pool % peers.size())
		next.pilots[id].credits += amount
		next.pilots[id].kills += 1
		shares[id] = amount
	next.cleared.append(event.life)
	return {"next": next, "receipt": {"shares": shares}}
