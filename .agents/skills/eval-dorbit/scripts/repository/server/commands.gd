extends RefCounted

const Hunts = preload("res://scripts/hunting_contracts.gd")
const Research = preload("res://scripts/research.gd")
const Supply = preload("res://server/supply.gd")


# Apply to a private working copy. A receipt is the authorization to persist.
static func apply(pilot, event):
	if event.seq <= pilot.revision:
		return {}
	match event.action:
		"kill":
			if not pilot.hunts.has(event.kind) or Hunts.ready(pilot.hunts[event.kind]):
				return {}
			var run = Hunts.after_kill(pilot.hunts[event.kind], event.kind)
			pilot.hunts[event.kind] = run
			return {"progress": run.progress}
		"claim":
			var payout = Hunts.settle(pilot.hunts, pilot.credits)
			if payout.paid.is_empty():
				return {}
			pilot.hunts = payout.contracts
			pilot.credits = payout.credits
			Research.add_points(pilot.equipment, payout.research)
			return {"paid": payout.paid, "credits": payout.reward, "points": payout.research}
		"learn":
			if Research.learn(pilot.equipment, pilot.stock, event.skill) != "":
				return {}
			return {"level": pilot.equipment.research.skills[event.skill]}
		"reset":
			var tree = Research.state(pilot.equipment)
			var price = Research.reset_price(tree)
			if Research.spent(tree) == 0 or pilot.credits < price:
				return {}
			pilot.credits -= price
			Research.reset(pilot.equipment)
			return {"charged": price}
		"buy":
			return Supply.purchase(pilot, event.kind, event.batches)
	return {}
