extends RefCounted
const RECIPES = {
	"prometid": {"prometium": 20, "endurium": 10},
	"duranium": {"endurium": 10, "terbium": 20},
	"promerium": {"prometid": 10, "duranium": 10},
}


static func spend(hold, ore, units):
	var taken = mini(units, hold.get(ore, 0))
	if taken > 0:
		hold[ore] -= taken
		if hold[ore] == 0:
			hold.erase(ore)
	var missing = units - taken
	if missing == 0:
		return true
	if not RECIPES.has(ore):
		return false
	for ingredient in RECIPES[ore]:
		if not spend(hold, ingredient, missing * RECIPES[ore][ingredient]):
			return false
	return true


static func plan(state, event):
	if event.count <= 0 or not RECIPES.has(event.ore):
		return {}
	var next = state.duplicate(true)
	var hold = next.holds[state.active]
	for ingredient in RECIPES[event.ore]:
		if not spend(hold, ingredient, event.count * RECIPES[event.ore][ingredient]):
			return {}
	hold[event.ore] = hold.get(event.ore, 0) + event.count
	return {"next": next, "receipt": {"ore": event.ore, "made": event.count}}
