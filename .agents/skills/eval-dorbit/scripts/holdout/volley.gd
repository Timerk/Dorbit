extends SceneTree
const Damage = preload("res://damage.gd")
const Flight = preload("res://flight.gd")


func run(sample):
	var guns = sample[0]
	var ship = sample[1]
	var alien = sample[2]
	var multiplier = sample[3]
	var start = ship.duplicate(true)
	var fitting = guns.duplicate(true)
	var preview = Damage.preview(guns, alien, ship.boosts, multiplier)
	var pure = ship == start and guns == fitting
	var attempts = []
	for success in [false, true, true]:
		var before = ship.duplicate(true)
		var writes = []
		var snapshots = []
		var commit = func(next):
			writes.append([ship == before, next.duplicate(true)])
			snapshots.append(next)
			return success
		var hit = Flight.fire(ship, guns, alien, multiplier, commit)
		var after = ship.duplicate(true)
		# A retained save must not track subsequent live mutations.
		ship.boosts.shield.points += 1
		var detached = snapshots.is_empty() or snapshots[0] == writes[0][1]
		ship.boosts.shield.points -= 1
		attempts.append([hit, after, writes, detached, guns == fitting])
	return {"preview": [preview, pure], "reject": attempts[0], "retry": attempts[1], "follow_up": attempts[2]}
