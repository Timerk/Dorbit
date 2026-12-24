extends RefCounted
## Read-only projections. Only the chosen copy changes in the hypothetical fitting.

const Rules := Equipment.Engineering


static func project(inventory: Dictionary, id: String, rank: int, boosts: Dictionary) -> Dictionary:
	var item: Dictionary = inventory.get("items", {}).get(id, {})
	var options := Rules.choices(item)
	var level := int(item.get("level", 0))
	if options.is_empty() or rank <= level or rank > Rules.MAX_LEVEL:
		return {}
	if item.has("specialization"):
		options = [item["specialization"]]
	var ship: String = item["ship"]
	if ship != inventory["active_ship"]:
		boosts = {}
	var columns := {"Now": metrics(inventory, item, boosts)}
	var fitting := inventory.duplicate()
	fitting["items"] = inventory["items"].duplicate()
	var copy := item.duplicate()
	fitting["items"][id] = copy
	# All paths cost the same. Price each step separately, including rounding.
	var bill := {"credits": 0}
	var gate := ""
	for step in range(level, rank):
		var cost := Rules.cost(copy, inventory)
		bill["credits"] += cost["credits"]
		for key: String in cost["stock"]:
			bill[key] = bill.get(key, 0) + cost["stock"][key]
		# Isolate prerequisites from affordability so a shortfall cannot mask a later gate.
		if gate.is_empty():
			gate = Rules.blocker(inventory, copy, options[0], cost["credits"], cost["stock"])
		copy["level"] = step + 1
		copy["specialization"] = options[0]
	for path: String in options:
		copy["specialization"] = path
		columns[path] = metrics(fitting, copy, boosts)
	return {"columns": columns, "bill": bill, "gate": gate}


static func metrics(inventory: Dictionary, item: Dictionary, boosts: Dictionary) -> Dictionary:
	var info := Rules.stats(item)
	var ship: String = item["ship"]
	var stats := {} if ship.is_empty() else ResourceBoosts.stats(Equipment.stats(inventory, ship), boosts)
	var values := {}
	if info["kind"] == "laser":
		values["Damage"] = info["damage"]
		values["Against aliens"] = info["damage"] * (1.0 + info.get("npc_bonus", 0.0))
		if not stats.is_empty():
			values["Ship damage"] = ResourceBoosts.laser_damage(stats["lasers"], false, boosts)
			values["Ship vs aliens"] = ResourceBoosts.laser_damage(stats["lasers"], true, boosts)
	elif info["shield"] > 0:
		values["Capacity"] = info["shield"]
		values["Regen bonus"] = info.get("regen_bonus", 0.0) * 100
		if not stats.is_empty():
			values["Ship capacity"] = stats["shield"]
			values["Ship absorption"] = stats["absorption"] * 100
			# SpaceShip.tick_combat recovers a full unmodified shield in 12 seconds.
			values["Ship regen / s"] = stats["shield"] / 12.0 * (1.0 + stats["regen_bonus"])
	else:
		values["Cruise · m/s"] = info["speed"]
		values["Boost · m/s"] = info["speed"] + info.get("boost_extra", 0.0)
		if not stats.is_empty():
			values["Ship cruise · m/s"] = stats["speed"]
			values["Ship boost · m/s"] = stats["boost"]
	return values
