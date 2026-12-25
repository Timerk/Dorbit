extends SceneTree
const Flight = preload("res://flight.gd")
const Damage = preload("res://damage.gd")


func attempt(rounds, reserve, save_ok, alien, multiplier):
	var ship = {"rounds": rounds, "boosts": {"shield": 9}, "repair": true, "clock": 8}
	if reserve > 0:
		ship.boosts.lasers = {"remaining": reserve, "bonus": 0.3}
	var guns = [{"damage": 40, "npc_damage": 10}, {"damage": 100, "npc_damage": 20}]
	var saved = []
	var commit = func(next):
		saved.append(next)
		return save_ok
	var preview = Damage.preview(guns, alien, ship.boosts, multiplier)
	var hit = Flight.fire(ship, guns, alien, multiplier, commit)
	var identical = saved.size() == 1 and saved[0] == ship
	if ship.boosts.has("lasers"):
		ship.boosts.lasers.remaining += 1
	var detached = saved.is_empty() or not saved[0].boosts.has("lasers") or saved[0].boosts.lasers.remaining == reserve - 2
	if ship.boosts.has("lasers"):
		ship.boosts.lasers.remaining -= 1
	return [preview, hit, ship, saved.size(), identical, detached]


func partial(n: int):
	return attempt(2, 1, true, true, 2)


func failure(n: int):
	return attempt(n, 3, false, false, 1)


func stock(n: int):
	var ship = {"rounds": n, "boosts": {}, "repair": true, "clock": 8}
	var writes = []
	var commit = func(next):
		writes.append(next)
		return true
	var empty = Flight.fire(ship, [], false, 1, commit)
	return [attempt(1, 0, true, false, 1), empty, ship, writes.size()]


func reserve(n: int):
	return [attempt(n, n, true, false, 3), attempt(n, 0, true, true, 1)]


func recovery(n: int):
	var guns = [{"damage": n, "npc_damage": 5}, {"damage": 20, "npc_damage": 2}, {"damage": 10, "npc_damage": 3}]
	var ship = {"rounds": 6, "boosts": {"lasers": {"remaining": 4, "bonus": 0.6}}, "repair": true, "clock": 8}
	var before = ship.duplicate(true)
	var writes = []
	var commit = func(next):
		writes.append([ship.duplicate(true), next])
		return writes.size() > 1
	var preview = Damage.preview(guns, true, ship.boosts, 1)
	var pure = ship == before
	var hits = []
	for i in 3:
		hits.append(Flight.fire(ship, guns, true, 1, commit))
	return [preview, pure, hits, writes, ship]
