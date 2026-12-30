extends RefCounted

const Commands = preload("res://server/commands.gd")
const Research = preload("res://scripts/research.gd")
const Hunts = preload("res://scripts/hunting_contracts.gd")


static func preview(pilot, event):
	var draft = pilot.duplicate(true)
	return Commands.apply(draft, event)


static func view(pilot):
	var tree = Research.state(pilot.equipment)
	var rewards = {}
	for kind in pilot.hunts:
		rewards[kind] = Hunts.research_reward(pilot.hunts[kind])
	return {"wallet": pilot.credits, "points": tree.points, "spent": Research.spent(tree),
		"reset": Research.reset_price(tree), "rewards": rewards, "rounds": pilot.ammo.duplicate()}
